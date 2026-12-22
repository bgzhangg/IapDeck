"""Piezas visuales compartidas: punto de estado, menú ⋮ y estilos."""

from __future__ import annotations

from pathlib import Path
from typing import Callable

from gi.repository import Gdk, Gio, GLib, Gtk

APP_ID = "io.github.bgzhangg.IapDeck"
ICONS = Path(__file__).resolve().parents[2] / "data" / "icons"

# Punto de estado: el detalle propio de IAP Deck, igual en barra lateral,
# tarjetas, pestañas y páginas de sesión.
DOT_COLORS = {
    "running": "#2ec27e",
    "transition": "#e5a50a",
    "stopped": "#8a8990",
    "error": "#e01b24",
}

CSS = """
.status-dot { min-width: 8px; min-height: 8px; border-radius: 4px; }
.status-dot.running { background-color: #2ec27e; }
.status-dot.transition { background-color: #e5a50a; }
.status-dot.stopped { background-color: alpha(currentColor, 0.35); }
.status-dot.error { background-color: #e01b24; }
.quick-card { padding: 12px 16px; }
.org-header { padding: 4px 6px; font-weight: 600; }
.session-title { font-size: 1.25em; font-weight: 500; }
"""


def install_css() -> None:
    provider = Gtk.CssProvider()
    provider.load_from_string(CSS)
    Gtk.StyleContext.add_provider_for_display(
        Gdk.Display.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)


def install_icon() -> None:
    """El icono de la app va en el repositorio, no instalado en el sistema."""
    Gtk.IconTheme.get_for_display(Gdk.Display.get_default()).add_search_path(str(ICONS))
    Gtk.Window.set_default_icon_name(APP_ID)


def status_dot(kind: str, tooltip: str | None = None) -> Gtk.Widget:
    dot = Gtk.Box(valign=Gtk.Align.CENTER, halign=Gtk.Align.CENTER)
    dot.add_css_class("status-dot")
    dot.add_css_class(kind)
    if tooltip:
        dot.set_tooltip_text(tooltip)
    return dot


def set_dot_kind(dot: Gtk.Widget, kind: str) -> None:
    for k in DOT_COLORS:
        dot.remove_css_class(k)
    dot.add_css_class(kind)


_icon_cache: dict[str, Gio.Icon] = {}


def dot_icon(kind: str) -> Gio.Icon:
    """El mismo punto como GIcon, para el indicador de las pestañas."""
    if kind not in _icon_cache:
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">'
               f'<circle cx="8" cy="8" r="4" fill="{DOT_COLORS[kind]}"/></svg>')
        _icon_cache[kind] = Gio.BytesIcon.new(GLib.Bytes.new(svg.encode()))
    return _icon_cache[kind]


# Elemento de menú: (texto, callback, opciones) o None para un separador.
MenuItem = tuple[str, Callable[[], None], dict] | None


def menu_button(items: list[MenuItem], tooltip: str = "Acciones") -> Gtk.MenuButton:
    button = Gtk.MenuButton(icon_name="view-more-symbolic", valign=Gtk.Align.CENTER,
                            tooltip_text=tooltip)
    button.add_css_class("flat")
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
    pop = Gtk.Popover(child=box)
    button.set_popover(pop)
    for entry in items:
        if entry is None:
            box.append(Gtk.Separator(margin_top=2, margin_bottom=2))
            continue
        label, callback, opts = entry
        btn = Gtk.Button(label=label, sensitive=opts.get("sensitive", True))
        btn.add_css_class("flat")
        if opts.get("destructive"):
            btn.add_css_class("error")
        btn.get_child().set_xalign(0)

        def on_click(_b, cb=callback):
            pop.popdown()
            cb()

        btn.connect("clicked", on_click)
        box.append(btn)
    return button
