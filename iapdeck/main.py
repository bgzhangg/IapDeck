"""Punto de entrada de IAP Deck."""

import sys

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Vte", "3.91")
gi.require_version("Secret", "1")

from gi.repository import Adw, Gio  # noqa: E402

from .config import Config  # noqa: E402
from .ui.widgets import APP_ID, install_css, install_icon  # noqa: E402
from .ui.window import Window  # noqa: E402


class Application(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.DEFAULT_FLAGS)
        self.config = Config.load()

    def do_shutdown(self):
        # Cubre salidas que no pasan por cerrar la ventana (p. ej. app.quit()).
        for win in self.get_windows():
            if hasattr(win, "shutdown_sessions"):
                win.shutdown_sessions()
        Adw.Application.do_shutdown(self)

    def do_startup(self):
        Adw.Application.do_startup(self)
        install_css()
        install_icon()

    def do_activate(self):
        win = self.props.active_window or Window(self, self.config)
        win.present()


def main() -> int:
    return Application().run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
