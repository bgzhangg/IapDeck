"""Pestaña de sesión RDP: túnel IAP + ventana de FreeRDP."""

from __future__ import annotations

import subprocess

from gi.repository import GLib, Gtk

from .. import secrets
from ..commands import rdp_args, rdp_cmd, tunnel_cmd
from ..config import Config
from ..model import Instance
from ..tunnel import IapTunnel, port_open
from .async_util import run_in_thread
from .dialogs import ask_rdp_credentials
from .session_view import SessionView

RDP_PORT = 3389
# Códigos de salida de FreeRDP 3 (client/common, XF_EXIT_*).
NORMAL_EXIT_CODES = {0, 1, 2, 3, 11, 12}  # desconexión, cierre de sesión, inactividad, usuario
AUTH_FAILURE_CODES = {132, 134}  # AUTH_FAILURE, LOGON_FAILURE
ACCOUNT_LOCKED_CODE = 135
DISPLAY_LABELS = {"dynamic": "Ajustar a la ventana", "fullscreen": "Pantalla completa",
                  "fixed": "Tamaño fijo"}


class RdpPage(Gtk.Box):
    def __init__(self, inst: Instance, config: Config):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.inst = inst
        self.config = config
        self.title = inst.name
        self.on_state_changed = None  # callback(page, connected: bool)
        self.tunnel = IapTunnel(lambda port: tunnel_cmd(inst, RDP_PORT, port))
        self.rdp: subprocess.Popen | None = None
        self._watch_id = 0
        self._closed = False
        self._attempt = 0
        self.is_connected = False

        self.view = SessionView("computer-symbolic", inst.name, [
            ("host", "Equipo"), ("tunnel", "Túnel IAP"), ("user", "Usuario"),
            ("display", "Pantalla")])
        self.view.set_row("host", f"{inst.project} · {inst.zone}"
                          + (f" · {inst.internal_ip}" if inst.internal_ip else ""))
        self.append(self.view)
        self.reconnect_btn = self.view.add_button("Reconectar", "suggested-action")
        self.reconnect_btn.connect("clicked", lambda _b: self.connect_session())
        self.creds_btn = self.view.add_button("Cambiar credenciales")
        self.creds_btn.connect("clicked", lambda _b: self.connect_session(force_prompt=True))
        self.disconnect_btn = self.view.add_button("Desconectar")
        self.disconnect_btn.connect("clicked", lambda _b: self._disconnect("Desconectado"))
        self._refresh_rows()
        self._set_state("Preparando…", busy=True)

    # --- estado -----------------------------------------------------------
    def _refresh_rows(self, port: int | None = None):
        user = self.config.rdp_user(self.inst.key)
        who = user["username"] or None
        if who and user["domain"]:
            who = f"{user['domain']}\\{who}"
        self.view.set_row("user", who)
        self.view.set_row("tunnel", f"localhost:{port} → {self.inst.name}:{RDP_PORT}" if port else None)
        opts = self.config.rdp_settings(self.inst.key)
        display = DISPLAY_LABELS.get(opts["display"], opts["display"])
        if opts["display"] == "fixed":
            display += f" · {opts['width']}×{opts['height']}"
        if opts["display"] == "fullscreen" and opts["multimon"]:
            display += " · todos los monitores"
        if opts["scale"] != 100:
            display += f" · escala {opts['scale']} %"
        self.view.set_row("display", display)

    def _set_state(self, text: str, *, busy=False, connected=False, error=False):
        # La primera línea es el estado; el resto (p. ej. el error de gcloud), el detalle.
        head, _, detail = text.partition("\n")
        head = head.rstrip(":. ")
        state = "error" if error else "connected" if connected else "busy" if busy else "idle"
        self.view.set_state(state, head, detail.strip())
        self.reconnect_btn.set_visible(not busy and not connected)
        self.creds_btn.set_visible(not busy and not connected)
        self.disconnect_btn.set_visible(busy or connected)
        if not (busy or connected):
            self._refresh_rows()
        self.is_connected = connected  # solo una sesión realmente abierta
        if self.on_state_changed:
            self.on_state_changed(self, connected or busy)

    # --- flujo de conexión --------------------------------------------------
    # Cada intento tiene un número; las respuestas de intentos anteriores
    # (tras Desconectar, Reconectar o cerrar la pestaña) se descartan.
    def _new_attempt(self) -> int:
        self._attempt += 1
        return self._attempt

    def _stale(self, attempt: int) -> bool:
        return self._closed or attempt != self._attempt

    def connect_session(self, force_prompt: bool = False):
        self._stop_processes()
        attempt = self._new_attempt()
        user = self.config.rdp_user(self.inst.key)
        self._set_state("Preparando…", busy=True)

        def lookup():
            return None if force_prompt or not user["username"] else secrets.lookup(self.inst.key)

        def got_password(password, _err):
            if self._stale(attempt):
                return
            if user["username"] and password:
                self._start(attempt, user["username"], password, user["domain"])
                return
            self._set_state("Esperando credenciales…", busy=True)
            ask_rdp_credentials(self.get_root(), self.inst, user["username"], user["domain"],
                                lambda creds: self._on_credentials(attempt, creds))

        run_in_thread(lookup, got_password)  # el llavero puede tardar en arrancar

    def _on_credentials(self, attempt, creds):
        if self._stale(attempt):
            return
        if creds is None:
            self._set_state("Conexión cancelada")
            return
        username, password, domain, remember = creds
        self.config.set_rdp_user(self.inst.key, username, domain)
        self.config.save()
        if remember:
            try:
                secrets.store(self.inst.key, password)
            except Exception as exc:  # noqa: BLE001
                self._toast(f"No se pudo guardar la contraseña en el llavero: {exc}")
        else:
            secrets.clear(self.inst.key)
        self._start(attempt, username, password, domain)

    def _start(self, attempt, username, password, domain):
        self._set_state("Abriendo túnel IAP…", busy=True)
        port = self.config.rdp_port(self.inst.key, lambda p: not port_open(p))
        self.config.save()
        run_in_thread(lambda: self.tunnel.start_preferring(port),
                      lambda port, err: self._on_tunnel(attempt, port, err, username, password, domain))

    def _on_tunnel(self, attempt, port, error, username, password, domain):
        if self._stale(attempt):
            if not error and attempt == self._attempt:
                self.tunnel.stop()
            return
        if error:
            self._set_state(f"No se pudo abrir el túnel IAP:\n{error}", error=True)
            return
        self._set_state(f"Iniciando FreeRDP en localhost:{port}…", busy=True)
        try:
            self.rdp = subprocess.Popen(rdp_cmd(), stdin=subprocess.PIPE,
                                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.rdp.stdin.write(rdp_args("localhost", port, username, password, domain,
                                          f"{self.inst.name} ({self.inst.project})",
                                          self.config.rdp_settings(self.inst.key)).encode())
            self.rdp.stdin.close()
        except (OSError, BrokenPipeError) as exc:
            self.tunnel.stop()
            self._set_state(f"No se pudo iniciar FreeRDP: {exc}", error=True)
            return
        self._watch_id = GLib.child_watch_add(GLib.PRIORITY_DEFAULT, self.rdp.pid, self._on_rdp_exit)
        self._refresh_rows(port)
        self._set_state("Conectado · la sesión está abierta en su propia ventana", connected=True)

    def _on_rdp_exit(self, _pid, status):
        self._watch_id = 0
        try:
            code = GLib.spawn_check_wait_status(status) and 0
        except GLib.Error as exc:
            code = exc.code
        if self.rdp:
            self.rdp.returncode = code
        self.rdp = None
        self.tunnel.stop()
        if self._closed:
            return
        if code in AUTH_FAILURE_CODES:
            secrets.clear(self.inst.key)
            self._set_state("Usuario o contraseña incorrectos", error=True)
        elif code == ACCOUNT_LOCKED_CODE:
            self._set_state("La cuenta está bloqueada en la VM", error=True)
        elif code not in NORMAL_EXIT_CODES:
            self._set_state(f"La sesión terminó con un error (código {code})", error=True)
        else:
            self._set_state("Sesión cerrada")

    # --- cierre -----------------------------------------------------------
    def _stop_processes(self):
        if self._watch_id:
            GLib.source_remove(self._watch_id)
            self._watch_id = 0
        if self.rdp and self.rdp.poll() is None:
            self.rdp.terminate()
            try:
                self.rdp.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.rdp.kill()
        self.rdp = None
        self.tunnel.stop()

    def _disconnect(self, text):
        self._new_attempt()
        self._stop_processes()
        self._set_state(text)

    def _toast(self, text):
        root = self.get_root()
        if hasattr(root, "toast"):
            root.toast(text)

    def focus(self):
        pass

    def close(self):
        self._closed = True
        self._stop_processes()
