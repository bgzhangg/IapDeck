"""Túnel IAP local gestionado como subproceso de gcloud."""

from __future__ import annotations

import socket
import subprocess
import tempfile
import threading
import time
from typing import Callable


class TunnelError(Exception):
    pass


class PortInUseError(TunnelError):
    """El puerto local pedido lo está usando otro programa."""


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def port_open(port: int) -> bool:
    try:
        socket.create_connection(("127.0.0.1", port), timeout=0.3).close()
        return True
    except OSError:
        return False


def _terminate(proc: subprocess.Popen) -> None:
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


class IapTunnel:
    """Lanza `cmd_factory(port)` y espera a que localhost:port acepte TCP.

    `start()` puede ejecutarse en un hilo; `stop()` (desde cualquier hilo) cancela
    también un `start()` en curso y nunca deja el proceso huérfano."""

    def __init__(self, cmd_factory: Callable[[int], list[str]]):
        self._cmd_factory = cmd_factory
        self._lock = threading.Lock()
        self._proc: subprocess.Popen | None = None
        self._generation = 0
        self.port: int | None = None

    @property
    def alive(self) -> bool:
        proc = self._proc
        return proc is not None and proc.poll() is None

    @staticmethod
    def _read(stderr) -> str:
        stderr.seek(0)
        return stderr.read().decode(errors="replace").strip()

    def start(self, timeout: float = 30, local_port: int | None = None) -> int:
        self.stop()
        if local_port and port_open(local_port):
            raise PortInUseError(f"El puerto local {local_port} ya está en uso.")
        port = local_port or free_port()
        stderr = tempfile.TemporaryFile()
        with self._lock:
            generation = self._generation
            proc = subprocess.Popen(self._cmd_factory(port), stdin=subprocess.DEVNULL,
                                    stdout=subprocess.DEVNULL, stderr=stderr)
            self._proc = proc
            self.port = port

        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if generation != self._generation:
                _terminate(proc)
                raise TunnelError("Conexión cancelada.")
            if proc.poll() is not None:
                with self._lock:
                    if self._proc is proc:
                        self._proc = None
                if generation != self._generation:
                    raise TunnelError("Conexión cancelada.")
                raise TunnelError(self._read(stderr) or f"gcloud terminó con código {proc.returncode}")
            if port_open(port):
                if proc.poll() is None:
                    return port
                continue  # el puerto lo ocupa otro proceso: lo detecta la siguiente vuelta
            time.sleep(0.2)
        msg = self._read(stderr)
        self.stop()
        raise TunnelError("El túnel no respondió a tiempo." + (f"\n{msg}" if msg else ""))

    def start_preferring(self, local_port: int, timeout: float = 30) -> int:
        """Como `start`, en `local_port` si está libre y, si no, en otro cualquiera."""
        try:
            return self.start(timeout, local_port)
        except PortInUseError:
            return self.start(timeout)

    def stop(self) -> None:
        with self._lock:
            self._generation += 1
            proc, self._proc = self._proc, None
        if proc is not None:
            _terminate(proc)
