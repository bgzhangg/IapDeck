"""Ejecución de comandos en segundo plano con resultado en el hilo de GTK."""

from __future__ import annotations

import threading
from typing import Callable

from gi.repository import GLib

from ..processes import CommandError, run_command, run_command_full  # noqa: F401


def run_in_thread(func: Callable, on_done: Callable[[object, Exception | None], None]) -> None:
    def worker():
        try:
            result, error = func(), None
        except Exception as exc:  # noqa: BLE001 - se muestra al usuario
            result, error = None, exc
        GLib.idle_add(lambda: on_done(result, error) and False)

    threading.Thread(target=worker, daemon=True).start()


def run_command_async(cmd: list[str], on_done: Callable[[str | None, Exception | None], None]) -> None:
    run_in_thread(lambda: run_command(cmd), on_done)
