"""Pestaña de terminal SSH (VTE) vía `gcloud compute ssh --tunnel-through-iap`."""

from __future__ import annotations

import os
import signal

from gi.repository import Adw, Gdk, GLib, Gtk, Pango, Vte

from ..commands import ssh_cmd
from ..model import Instance

URL_REGEX = r"https?://[^\s\"'<>]+"
PCRE2_MULTILINE = 0x00000400


def terminal_font(size: int) -> Pango.FontDescription:
    return Pango.FontDescription.from_string(f"Monospace {int(size)}")


def make_terminal(font_size: int = 11) -> Vte.Terminal:
    term = Vte.Terminal(vexpand=True, hexpand=True)
    term.set_scrollback_lines(10000)
    term.set_font(terminal_font(font_size))
    term.set_mouse_autohide(True)

    # Enlaces clicables (Ctrl+clic), útil p. ej. para `gcloud auth login`.
    try:
        regex = Vte.Regex.new_for_match(URL_REGEX, -1, PCRE2_MULTILINE)
        term.match_add_regex(regex, 0)
        click = Gtk.GestureClick(button=1)

        def on_pressed(gesture, _n, x, y):
            state = gesture.get_current_event_state()
            if not state & Gdk.ModifierType.CONTROL_MASK:
                return
            uri, _tag = term.check_match_at(x, y)
            if uri:
                Gtk.UriLauncher.new(uri).launch(term.get_root(), None, None, None)

        click.connect("pressed", on_pressed)
        term.add_controller(click)
    except GLib.Error:
        pass

    # Copiar / pegar con Ctrl+Shift+C / Ctrl+Shift+V.
    keys = Gtk.EventControllerKey()

    def on_key(_c, keyval, _code, state):
        mods = state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK)
        if mods == Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK:
            if keyval in (Gdk.KEY_C, Gdk.KEY_c):
                term.copy_clipboard_format(Vte.Format.TEXT)
                return True
            if keyval in (Gdk.KEY_V, Gdk.KEY_v):
                term.paste_clipboard()
                return True
        return False

    keys.connect("key-pressed", on_key)
    term.add_controller(keys)
    return term


class TerminalPage(Gtk.Box):
    """Pestaña genérica que ejecuta un comando en una terminal y permite relanzarlo."""

    def __init__(self, argv: list[str], title: str, font_size: int = 11):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.argv = argv
        self.title = title
        self.pid: int | None = None
        self._closed = False
        self.on_state_changed = None  # callback(page, connected: bool)
        self.exit_code: int | None = None
        self.notify_on_exit = True

        self.banner = Adw.Banner(button_label="Reconectar", revealed=False)
        self.banner.connect("button-clicked", lambda _b: self.connect_session())
        self.append(self.banner)

        self.terminal = make_terminal(font_size)
        self.terminal.connect("child-exited", self._on_child_exited)
        self.append(self.terminal)

    def connect_session(self):
        self.banner.set_revealed(False)
        self.exit_code = None
        self.terminal.reset(True, True)
        self.terminal.spawn_async(
            Vte.PtyFlags.DEFAULT, os.path.expanduser("~"), self.argv, None,
            GLib.SpawnFlags.SEARCH_PATH, None, None, -1, None, self._on_spawned)

    def _on_spawned(self, _term, pid, error):
        if error:
            self.banner.set_title(f"No se pudo iniciar: {error.message}")
            self.banner.set_revealed(True)
            self._notify(False)
            return
        self.pid = pid
        self._notify(True)
        GLib.idle_add(lambda: self.terminal.grab_focus() and False)

    def _on_child_exited(self, _term, status):
        self.pid = None
        try:
            code = os.waitstatus_to_exitcode(status)
        except ValueError:
            code = status
        self.exit_code = code
        self.banner.set_title("Sesión terminada" + (f" (código {code})" if code else ""))
        self.banner.set_revealed(True)
        self._notify(False)

    def _notify(self, connected: bool):
        if self.on_state_changed:
            self.on_state_changed(self, connected)

    def focus(self):
        self.terminal.grab_focus()

    def set_font_size(self, size: int):
        self.terminal.set_font(terminal_font(size))

    def close(self):
        self._closed = True
        if self.pid:
            try:
                # VTE crea el hijo en su propia sesión: matar todo el grupo
                # (gcloud, ssh y su ProxyCommand de túnel).
                os.killpg(self.pid, signal.SIGHUP)
            except ProcessLookupError:
                pass
            except PermissionError:
                os.kill(self.pid, signal.SIGHUP)
            self.pid = None


class SshPage(TerminalPage):
    def __init__(self, inst: Instance, font_size: int = 11, user: str = "",
                 key_file: str = ""):
        super().__init__(ssh_cmd(inst, user, key_file), inst.name, font_size)
        self.inst = inst
