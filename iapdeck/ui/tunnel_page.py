"""Pestaña de un túnel IAP suelto hacia cualquier puerto de una VM."""

from __future__ import annotations

from gi.repository import Gdk, GLib, Gtk

from ..commands import tunnel_cmd
from ..model import Instance
from ..tunnel import IapTunnel
from .async_util import run_in_thread
from .session_view import SessionView


class TunnelPage(Gtk.Box):
    def __init__(self, inst: Instance, remote_port: int, local_port: int | None = None):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.inst = inst
        self.remote_port = remote_port
        self.preferred_local = local_port or None
        self.title = f"{inst.name}:{remote_port}"
        self.on_state_changed = None
        self._closed = False
        self._attempt = 0
        self._watch_id = 0
        self.is_connected = False
        self.tunnel = IapTunnel(lambda port: tunnel_cmd(inst, remote_port, port))

        self.view = SessionView("network-transmit-receive-symbolic",
                                f"{inst.name}:{remote_port}", [
                                    ("local", "Dirección local"), ("remote", "Destino"),
                                    ("host", "Equipo")])
        self.view.set_row("remote", f"{inst.name}:{remote_port} por IAP")
        self.view.set_row("host", f"{inst.project} · {inst.zone}"
                          + (f" · {inst.internal_ip}" if inst.internal_ip else ""))
        self.append(self.view)
        self.copy_btn = self.view.add_button("Copiar dirección", "suggested-action")
        self.copy_btn.connect("clicked", lambda _b: self._copy())
        self.start_btn = self.view.add_button("Abrir túnel", "suggested-action")
        self.start_btn.connect("clicked", lambda _b: self.connect_session())
        self.stop_btn = self.view.add_button("Cerrar túnel")
        self.stop_btn.connect("clicked", lambda _b: self._stop("Túnel cerrado"))
        self._set_state("Preparando…", busy=True)

    def _set_state(self, text, *, busy=False, connected=False, error=False, port=None):
        head, _, detail = text.partition("\n")
        state = "error" if error else "connected" if connected else "busy" if busy else "idle"
        self.view.set_state(state, head.rstrip(":. "), detail.strip())
        self.view.set_row("local", f"localhost:{port}" if port else None)
        self.copy_btn.set_visible(connected)
        self.start_btn.set_visible(not busy and not connected)
        self.stop_btn.set_visible(busy or connected)
        self.is_connected = connected
        if self.on_state_changed:
            self.on_state_changed(self, connected or busy)

    def connect_session(self):
        self._attempt += 1
        attempt = self._attempt
        self._clear_watch()
        self._set_state("Abriendo túnel IAP…", busy=True)
        run_in_thread(lambda: self.tunnel.start(local_port=self.preferred_local),
                      lambda port, err: self._on_started(attempt, port, err))

    def _clear_watch(self):
        if self._watch_id:
            GLib.source_remove(self._watch_id)
            self._watch_id = 0

    def _on_started(self, attempt, port, error):
        if self._closed or attempt != self._attempt:
            return
        if error:
            self._set_state(f"No se pudo abrir el túnel:\n{error}", error=True)
            return
        self._set_state("Escuchando\nConecta tus herramientas a la dirección local",
                        connected=True, port=port)
        self._watch_id = GLib.timeout_add_seconds(3, self._watch)

    def _watch(self):
        if not self.tunnel.alive:
            self._watch_id = 0
            self._set_state("El túnel se cerró inesperadamente", error=True)
            return False
        return True

    def _copy(self):
        if self.tunnel.port and self.tunnel.alive:
            Gdk.Display.get_default().get_clipboard().set(f"localhost:{self.tunnel.port}")
            root = self.get_root()
            if hasattr(root, "toast"):
                root.toast(f"Copiado localhost:{self.tunnel.port}")

    def _stop(self, text):
        self._attempt += 1
        self._clear_watch()
        self.tunnel.stop()
        self._set_state(text)

    def focus(self):
        pass

    def close(self):
        self._closed = True
        self._clear_watch()
        self.tunnel.stop()
