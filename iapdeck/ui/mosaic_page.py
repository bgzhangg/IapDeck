"""Pestaña con varias terminales SSH en mosaico y escritura simultánea opcional."""

from __future__ import annotations

import math

from gi.repository import Gtk, Pango

from ..model import Instance
from .ssh_page import SshPage


class MosaicPage(Gtk.Box):
    def __init__(self, title: str, instances: list[Instance], font_size: int,
                 ssh_settings: dict[str, dict]):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.title = title
        self.on_state_changed = None
        self.pages: list[SshPage] = []
        self._connected: dict[int, bool] = {}
        self._closed = False
        self._forwarding = False

        bar = Gtk.Box(spacing=6, margin_start=6, margin_end=6, margin_top=6, margin_bottom=6)
        info = Gtk.Label(label=f"{len(instances)} terminales", xalign=0, hexpand=True)
        info.add_css_class("dim-label")
        self.broadcast = Gtk.ToggleButton(label="Escribir en todas",
                                          tooltip_text="Lo que escribas en una terminal se envía a todas")
        self.broadcast.connect("toggled", self._on_broadcast_toggled)
        bar.append(info)
        bar.append(self.broadcast)
        self.append(bar)

        grid = Gtk.Grid(row_homogeneous=True, column_homogeneous=True, row_spacing=4,
                        column_spacing=4, margin_start=4, margin_end=4, margin_bottom=4,
                        vexpand=True, hexpand=True)
        cols = max(1, math.ceil(math.sqrt(len(instances))))
        for idx, inst in enumerate(instances):
            settings = ssh_settings.get(inst.key, {})
            page = SshPage(inst, font_size, **settings)
            page.on_state_changed = self._child_state
            page.terminal.connect("commit", self._on_commit)
            self.pages.append(page)

            frame = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            frame.add_css_class("card")
            label = Gtk.Label(label=f"{inst.name} · {inst.project}", xalign=0,
                              ellipsize=Pango.EllipsizeMode.END, margin_start=8, margin_top=4,
                              margin_bottom=4)
            label.add_css_class("caption-heading")
            frame.append(label)
            frame.append(page)
            frame.set_overflow(Gtk.Overflow.HIDDEN)
            grid.attach(frame, idx % cols, idx // cols, 1, 1)
        self.append(grid)

    def _on_broadcast_toggled(self, btn):
        if btn.get_active():
            btn.add_css_class("destructive-action")
            btn.set_label(f"Escribiendo en todas ({len(self.pages)})")
        else:
            btn.remove_css_class("destructive-action")
            btn.set_label("Escribir en todas")

    def _on_commit(self, term, text, _size):
        # feed_child() vuelve a emitir "commit" en la terminal destino: evitar el bucle.
        if not self.broadcast.get_active() or self._forwarding:
            return
        data = text.encode()
        self._forwarding = True
        try:
            for page in self.pages:
                if page.terminal is not term and page.pid:
                    page.terminal.feed_child(data)
        finally:
            self._forwarding = False

    def _child_state(self, page, connected):
        self._connected[id(page)] = connected
        if self.on_state_changed:
            self.on_state_changed(self, any(self._connected.values()))

    def connect_session(self):
        for page in self.pages:
            page.connect_session()

    def focus(self):
        if self.pages:
            self.pages[0].focus()

    def set_font_size(self, size: int):
        for page in self.pages:
            page.set_font_size(size)

    def close(self):
        self._closed = True
        for page in self.pages:
            page.close()
