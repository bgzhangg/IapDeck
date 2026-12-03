"""Pantalla sin sesiones abiertas: favoritos y sesiones de la última vez a un clic."""

from __future__ import annotations

from typing import Callable

from gi.repository import Adw, Gtk, Pango

from ..config import Config
from ..model import Instance
from .sidebar import STATUS_LABELS
from .widgets import status_dot


class QuickConnect(Gtk.ScrolledWindow):
    def __init__(self, config: Config, current: Callable[[Instance], Instance],
                 open_session: Callable[[Instance], None], restore_all: Callable[[], None],
                 known: Callable[[], dict[str, Instance]]):
        super().__init__(vexpand=True, hscrollbar_policy=Gtk.PolicyType.NEVER)
        self.config = config
        self.current = current
        self.open_session = open_session
        self.restore_all = restore_all
        self.known = known
        self.box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=32,
                           margin_top=48, margin_bottom=32, margin_start=24, margin_end=24)
        self.set_child(Adw.Clamp(maximum_size=880, child=self.box))
        self.rebuild()

    def _clear(self):
        child = self.box.get_first_child()
        while child:
            self.box.remove(child)
            child = self.box.get_first_child()

    def _card(self, inst: Instance) -> Gtk.Button:
        inst = self.current(inst)
        loaded = inst.key in self.known()
        btn = Gtk.Button()
        btn.add_css_class("card")
        btn.add_css_class("quick-card")
        row = Gtk.Box(spacing=12)
        status = STATUS_LABELS.get(inst.status, inst.status.capitalize()) if loaded \
            else "Estado sin cargar"
        row.append(status_dot(inst.state_kind if loaded else "stopped", status))
        icon = Gtk.Image.new_from_icon_name(
            "computer-symbolic" if inst.is_windows else "utilities-terminal-symbolic")
        icon.add_css_class("dim-label")
        row.append(icon)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2, hexpand=True)
        name = Gtk.Label(label=inst.name, xalign=0, ellipsize=Pango.EllipsizeMode.END)
        meta = Gtk.Label(label=" · ".join(p for p in (inst.project, inst.internal_ip) if p),
                         xalign=0, ellipsize=Pango.EllipsizeMode.END)
        meta.add_css_class("dim-label")
        meta.add_css_class("caption")
        texts.append(name)
        texts.append(meta)
        row.append(texts)
        btn.set_child(row)
        btn.set_tooltip_text(f"Conectar a {inst.name} · {status}")
        btn.connect("clicked", lambda _b: self.open_session(inst))
        return btn

    def _section(self, title: str, instances: list[Instance], action: Gtk.Widget | None = None):
        head = Gtk.Box(spacing=12)
        label = Gtk.Label(label=title, xalign=0, hexpand=True)
        label.add_css_class("heading")
        head.append(label)
        if action:
            head.append(action)
        grid = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE, homogeneous=True,
                           min_children_per_line=1, max_children_per_line=3,
                           column_spacing=12, row_spacing=12)
        for inst in instances:
            grid.append(self._card(inst))
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.append(head)
        box.append(grid)
        self.box.append(box)

    def rebuild(self):
        self._clear()
        last = [] if self.config.pref("restore_sessions") == "never" else self.config.last_sessions()
        known = self.known()
        favorites = [known[k] for k in self.config.favorites if k in known]

        title = Gtk.Label(label="Conexión rápida", xalign=0)
        title.add_css_class("title-2")
        hint = Gtk.Label(xalign=0, wrap=True,
                         label="Elige una VM para conectarte, o haz doble clic en la barra lateral")
        hint.add_css_class("dim-label")
        intro = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        intro.append(title)
        intro.append(hint)
        self.box.append(intro)

        if last:
            restore = Gtk.Button(label="Restaurar todas")
            restore.add_css_class("flat")
            restore.connect("clicked", lambda _b: self.restore_all())
            self._section("Sesiones de la última vez", last, restore)
        if favorites:
            self._section("Favoritos", favorites)
        if not last and not favorites:
            empty = Gtk.Label(xalign=0, wrap=True, label=(
                "Aquí aparecerán tus favoritos y las sesiones que tenías abiertas al cerrar. "
                "Marca una VM como favorita desde su menú ⋮ en la barra lateral."))
            empty.add_css_class("dim-label")
            self.box.append(empty)
