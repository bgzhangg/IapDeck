"""Ejecución de comandos en segundo plano con resultado en el hilo de GTK."""

from __future__ import annotations

import subprocess
import threading
from typing import Callable

from gi.repository import GLib

from ..errors import gcloud_error_message


def run_in_thread(func: Callable, on_done: Callable[[object, Exception | None], None]) -> None:
    def worker():
        try:
            result, error = func(), None
        except Exception as exc:  # noqa: BLE001 - se muestra al usuario
            result, error = None, exc
        GLib.idle_add(lambda: on_done(result, error) and False)

    threading.Thread(target=worker, daemon=True).start()


class CommandError(Exception):
    pass




def run_command(cmd: list[str], timeout: float = 120) -> str:
    """Ejecuta y devuelve stdout; si falla, CommandError con el stderr legible."""
    return run_command_full(cmd, timeout)[0]


def run_command_full(cmd: list[str], timeout: float = 120) -> tuple[str, str]:
    """Como run_command, pero devuelve (stdout, stderr)."""
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                              stdin=subprocess.DEVNULL)
    except FileNotFoundError as exc:
        raise CommandError(f"No se encontró «{cmd[0]}». ¿Está instalado?") from exc
    except subprocess.TimeoutExpired as exc:
        raise CommandError("El comando tardó demasiado.") from exc
    if proc.returncode != 0:
        raise CommandError(gcloud_error_message(proc.stderr) or f"Código de salida {proc.returncode}")
    return proc.stdout, proc.stderr


def run_command_async(cmd: list[str], on_done: Callable[[str | None, Exception | None], None]) -> None:
    run_in_thread(lambda: run_command(cmd), on_done)
