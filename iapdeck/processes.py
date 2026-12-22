"""Ejecución de comandos sin dejar procesos sueltos al salir (sin dependencias de GTK)."""

from __future__ import annotations

import os
import signal
import subprocess
import threading

from .errors import gcloud_error_message


class CommandError(Exception):
    pass


_running: set[subprocess.Popen] = set()
_lock = threading.Lock()


def _signal_group(proc: subprocess.Popen, sig: int) -> None:
    """Al proceso y a los que haya lanzado: gcloud lanza scp y este, otro gcloud."""
    try:
        os.killpg(proc.pid, sig)
    except (ProcessLookupError, PermissionError):
        pass


def terminate_all() -> None:
    """Termina los comandos en marcha (al salir de la app)."""
    with _lock:
        procs = list(_running)
    for proc in procs:
        _signal_group(proc, signal.SIGTERM)


def run_command_full(cmd: list[str], timeout: float | None = 120) -> tuple[str, str]:
    """Ejecuta y devuelve (stdout, stderr); si falla, CommandError con el error legible."""
    try:
        proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, text=True, start_new_session=True)
    except FileNotFoundError as exc:
        raise CommandError(f"No se encontró «{cmd[0]}». ¿Está instalado?") from exc
    with _lock:
        _running.add(proc)
    try:
        stdout, stderr = proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        _signal_group(proc, signal.SIGKILL)
        proc.communicate()
        raise CommandError("El comando tardó demasiado") from exc
    finally:
        with _lock:
            _running.discard(proc)
    if proc.returncode != 0:
        raise CommandError(gcloud_error_message(stderr) or f"Código de salida {proc.returncode}")
    return stdout, stderr


def run_command(cmd: list[str], timeout: float | None = 120) -> str:
    """Como `run_command_full`, pero solo stdout."""
    return run_command_full(cmd, timeout)[0]
