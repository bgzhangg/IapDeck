"""Pestaña con la salida del puerto serie de una VM (útil si no arranca)."""

from __future__ import annotations

from gi.repository import Adw, GLib, Gtk, Pango

from ..commands import parse_serial_next_start, serial_output_cmd
from ..model import Instance
from .async_util import run_command_full, run_in_thread

FOLLOW_SECONDS = 5
MAX_CHARS = 2_000_000  # evita que el buffer crezca sin límite


class SerialPage(Gtk.Box):
    def __init__(self, inst: Instance):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.inst = inst
        self.title = f"{inst.name} (serie)"
        self.on_state_changed = None
        self._next_start = 0
        self._timer = 0
        self._busy = False
        self._closed = False
        self._generation = 0

        bar = Gtk.Box(spacing=6, margin_start=6, margin_end=6, margin_top=6, margin_bottom=6)
        self.status = Gtk.Label(xalign=0, hexpand=True, ellipsize=Pango.EllipsizeMode.END)
        self.status.add_css_class("dim-label")
        self.follow = Gtk.ToggleButton(icon_name="media-playback-start-symbolic", active=True,
                                       tooltip_text=f"Seguir la salida (cada {FOLLOW_SECONDS} s)")
        self.follow.connect("toggled", lambda _b: self._schedule())
        reload_btn = Gtk.Button(icon_name="view-refresh-symbolic", tooltip_text="Recargar todo")
        reload_btn.connect("clicked", lambda _b: self.connect_session())
        for w in (self.status, self.follow, reload_btn):
            bar.append(w)
        self.append(bar)

        self.view = Gtk.TextView(editable=False, monospace=True, cursor_visible=False,
                                 wrap_mode=Gtk.WrapMode.CHAR, left_margin=8, right_margin=8)
        self.scroller = Gtk.ScrolledWindow(child=self.view, vexpand=True)
        self.append(self.scroller)

    def connect_session(self):
        self._generation += 1
        self._busy = False
        self._next_start = 0
        self.view.get_buffer().set_text("")
        self._fetch()
        self._schedule()

    def _schedule(self):
        if self._timer:
            GLib.source_remove(self._timer)
            self._timer = 0
        if self.follow.get_active() and not self._closed:
            self._timer = GLib.timeout_add_seconds(FOLLOW_SECONDS, self._tick)

    def _tick(self):
        self._fetch()
        return True

    def _fetch(self):
        if self._busy or self._closed:
            return
        self._busy = True
        generation, start = self._generation, self._next_start
        self.status.set_text("Leyendo puerto serie…")
        run_in_thread(lambda: run_command_full(serial_output_cmd(self.inst, start)),
                      lambda result, error: self._on_output(generation, result, error))

    def _on_output(self, generation, result, error):
        if self._closed or generation != self._generation:
            return
        self._busy = False
        if error:
            self.status.set_text(f"Error: {error}")
            if self.on_state_changed:
                self.on_state_changed(self, False)
            return
        stdout, stderr = result
        nxt = parse_serial_next_start(stderr)
        if nxt is not None:
            self._next_start = nxt
        buf = self.view.get_buffer()
        adj = self.scroller.get_vadjustment()
        at_bottom = adj.get_value() >= adj.get_upper() - adj.get_page_size() - 20
        if stdout:
            buf.insert(buf.get_end_iter(), stdout)
            excess = buf.get_char_count() - MAX_CHARS
            if excess > 0:
                buf.delete(buf.get_start_iter(), buf.get_iter_at_offset(excess))
        if at_bottom:
            GLib.idle_add(lambda: adj.set_value(adj.get_upper()) and False)
        self.status.set_text(f"Puerto serie 1 · {buf.get_char_count():,} caracteres".replace(",", "."))
        if self.on_state_changed:
            self.on_state_changed(self, True)

    def focus(self):
        self.view.grab_focus()

    def close(self):
        self._closed = True
        if self._timer:
            GLib.source_remove(self._timer)
            self._timer = 0
