"""Pestaña de un túnel IAP suelto hacia cualquier puerto de una VM."""

from __future__ import annotations

from gi.repository import Adw, Gdk, GLib, Gtk

from ..commands import tunnel_cmd
from ..model import Instance
from ..tunnel import IapTunnel
from .async_util import run_in_thread


class TunnelPage(Gtk.Box):
    def __init__(self, inst: Instance, remote_port: int, local_port: int | None = None):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.inst = inst
        self.remote_port = remote_port
        self.preferred_local = local_port or None
        self.title = f"{inst.name}:{remote_port}"
        self.on_state_changed = None
        self._closed = False
        self.tunnel = IapTunnel(lambda port: tunnel_cmd(inst, remote_port, port))

        self.status = Adw.StatusPage(icon_name="network-transmit-receive-symbolic", vexpand=True,
                                     title=f"Túnel a {inst.name}:{remote_port}")
        self.append(self.status)
        buttons = Gtk.Box(spacing=12, halign=Gtk.Align.CENTER)
        self.copy_btn = Gtk.Button(label="Copiar dirección")
        self.copy_btn.add_css_class("pill")
        self.copy_btn.connect("clicked", lambda _b: self._copy())
        self.start_btn = Gtk.Button(label="Abrir túnel")
        self.start_btn.add_css_class("pill")
        self.start_btn.add_css_class("suggested-action")
        self.start_btn.connect("clicked", lambda _b: self.connect_session())
        self.stop_btn = Gtk.Button(label="Cerrar túnel")
        self.stop_btn.add_css_class("pill")
        self.stop_btn.add_css_class("destructive-action")
        self.stop_btn.connect("clicked", lambda _b: self._stop("Túnel cerrado."))
        for b in (self.copy_btn, self.start_btn, self.stop_btn):
            buttons.append(b)
        self.status.set_child(buttons)
        self._set_state("Preparando…", busy=True)

    def _set_state(self, text, *, busy=False, connected=False, error=False):
        self.status.set_description(GLib.markup_escape_text(text))
        self.status.set_icon_name("dialog-error-symbolic" if error
                                  else "network-transmit-receive-symbolic")
        self.copy_btn.set_visible(connected)
        self.start_btn.set_visible(not busy and not connected)
        self.stop_btn.set_visible(busy or connected)
        if self.on_state_changed:
            self.on_state_changed(self, connected or busy)

    def connect_session(self):
        self._set_state("Abriendo túnel IAP…", busy=True)
        run_in_thread(lambda: self.tunnel.start(local_port=self.preferred_local), self._on_started)

    def _on_started(self, port, error):
        if self._closed:
            self.tunnel.stop()
            return
        if error:
            self._set_state(f"No se pudo abrir el túnel:\n{error}", error=True)
            return
        self._set_state(f"Escuchando en localhost:{port}\n"
                        f"Conecta tus herramientas a esa dirección; el tráfico va a "
                        f"{self.inst.name}:{self.remote_port} por IAP.", connected=True)
        GLib.timeout_add_seconds(3, self._watch)

    def _watch(self):
        if self._closed or self.tunnel.port is None:
            return False
        if not self.tunnel.alive:
            self._set_state("El túnel se cerró inesperadamente.", error=True)
            return False
        return True

    def _copy(self):
        if self.tunnel.port:
            Gdk.Display.get_default().get_clipboard().set(f"localhost:{self.tunnel.port}")
            root = self.get_root()
            if hasattr(root, "toast"):
                root.toast(f"Copiado localhost:{self.tunnel.port}")

    def _stop(self, text):
        self.tunnel.stop()
        self.tunnel.port = None
        self._set_state(text)

    def focus(self):
        pass

    def close(self):
        self._closed = True
        self.tunnel.stop()
