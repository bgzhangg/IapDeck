"""Pestaña de sesión RDP: túnel IAP + ventana de FreeRDP."""

from __future__ import annotations

import subprocess

from gi.repository import Adw, GLib, Gtk

from .. import secrets
from ..commands import rdp_args, rdp_cmd, tunnel_cmd
from ..config import Config
from ..model import Instance
from ..tunnel import IapTunnel
from .async_util import run_in_thread
from .dialogs import ask_rdp_credentials

RDP_PORT = 3389
# Códigos de salida de FreeRDP 3 (client/common, XF_EXIT_*).
NORMAL_EXIT_CODES = {0, 1, 2, 3, 11, 12}  # desconexión, cierre de sesión, inactividad, usuario
AUTH_FAILURE_CODES = {132, 134}  # AUTH_FAILURE, LOGON_FAILURE
ACCOUNT_LOCKED_CODE = 135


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

        self.status = Adw.StatusPage(icon_name="computer-symbolic", vexpand=True)
        self.status.set_title(inst.name)
        self.append(self.status)

        buttons = Gtk.Box(spacing=12, halign=Gtk.Align.CENTER)
        self.reconnect_btn = Gtk.Button(label="Reconectar")
        self.reconnect_btn.add_css_class("pill")
        self.reconnect_btn.add_css_class("suggested-action")
        self.reconnect_btn.connect("clicked", lambda _b: self.connect_session())
        self.creds_btn = Gtk.Button(label="Cambiar credenciales")
        self.creds_btn.add_css_class("pill")
        self.creds_btn.connect("clicked", lambda _b: self.connect_session(force_prompt=True))
        self.disconnect_btn = Gtk.Button(label="Desconectar")
        self.disconnect_btn.add_css_class("pill")
        self.disconnect_btn.add_css_class("destructive-action")
        self.disconnect_btn.connect("clicked", lambda _b: self._disconnect("Desconectado."))
        for b in (self.reconnect_btn, self.creds_btn, self.disconnect_btn):
            buttons.append(b)
        self.status.set_child(buttons)
        self._set_state("Preparando…", busy=True)

    # --- estado -----------------------------------------------------------
    def _set_state(self, text: str, *, busy=False, connected=False, error=False):
        self.status.set_description(GLib.markup_escape_text(text))
        self.status.set_icon_name("dialog-error-symbolic" if error else "computer-symbolic")
        self.reconnect_btn.set_visible(not busy and not connected)
        self.creds_btn.set_visible(not busy and not connected)
        self.disconnect_btn.set_visible(busy or connected)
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
            self._set_state("Conexión cancelada.")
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
        run_in_thread(self.tunnel.start,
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
        self._set_state("Sesión RDP abierta en su propia ventana.\n"
                        f"Túnel IAP activo en localhost:{port}.", connected=True)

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
            self._set_state("Usuario o contraseña incorrectos.", error=True)
        elif code == ACCOUNT_LOCKED_CODE:
            self._set_state("La cuenta está bloqueada en la VM.", error=True)
        elif code not in NORMAL_EXIT_CODES:
            self._set_state(f"La sesión RDP terminó con un error (código {code}).", error=True)
        else:
            self._set_state("Sesión RDP cerrada.")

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
