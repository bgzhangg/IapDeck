"""Vista de estado para sesiones sin terminal (RDP, túneles): datos a la vista."""

from __future__ import annotations

from gi.repository import Adw, Gtk

from .widgets import set_dot_kind, status_dot

STATE_DOT = {"busy": "transition", "connected": "running", "idle": "stopped", "error": "error"}


class SessionView(Gtk.ScrolledWindow):
    def __init__(self, icon_name: str, name: str, rows: list[tuple[str, str]]):
        super().__init__(vexpand=True, hscrollbar_policy=Gtk.PolicyType.NEVER)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=24,
                      margin_top=48, margin_bottom=32, margin_start=16, margin_end=16)
        self.set_child(Adw.Clamp(maximum_size=560, child=box))

        head = Gtk.Box(spacing=16)
        icon = Gtk.Image.new_from_icon_name(icon_name)
        icon.set_pixel_size(32)
        icon.add_css_class("dim-label")
        head.append(icon)
        titles = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4, hexpand=True,
                         valign=Gtk.Align.CENTER)
        name_label = Gtk.Label(label=name, xalign=0, selectable=True)
        name_label.add_css_class("session-title")
        state_line = Gtk.Box(spacing=8)
        self.dot = status_dot("transition")
        self.state = Gtk.Label(xalign=0)
        self.state.add_css_class("dim-label")
        state_line.append(self.dot)
        state_line.append(self.state)
        titles.append(name_label)
        titles.append(state_line)
        head.append(titles)
        box.append(head)

        self.detail = Gtk.Label(xalign=0, wrap=True, selectable=True, visible=False)
        box.append(self.detail)

        group = Adw.PreferencesGroup()
        self._rows: dict[str, Adw.ActionRow] = {}
        for key, label in rows:
            row = Adw.ActionRow(title=label, subtitle="—", subtitle_selectable=True)
            row.add_css_class("property")
            group.add(row)
            self._rows[key] = row
        box.append(group)

        self.buttons = Gtk.Box(spacing=12, halign=Gtk.Align.START)
        box.append(self.buttons)

    def add_button(self, label: str, style: str | None = None) -> Gtk.Button:
        btn = Gtk.Button(label=label)
        if style:
            btn.add_css_class(style)
        self.buttons.append(btn)
        return btn

    def set_row(self, key: str, value: str | None) -> None:
        self._rows[key].set_subtitle(value or "—")

    def set_state(self, state: str, text: str, detail: str = "") -> None:
        """state: busy | connected | idle | error"""
        set_dot_kind(self.dot, STATE_DOT[state])
        self.state.set_text(text)
        self.detail.set_text(detail)
        self.detail.set_visible(bool(detail))
        if state == "error":
            self.detail.remove_css_class("dim-label")
        else:
            self.detail.add_css_class("dim-label")
