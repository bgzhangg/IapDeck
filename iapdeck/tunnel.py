"""Túnel IAP local gestionado como subproceso de gcloud."""

from __future__ import annotations

import socket
import subprocess
import tempfile
import time
from typing import Callable


class TunnelError(Exception):
    pass


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _port_open(port: int) -> bool:
    try:
        socket.create_connection(("127.0.0.1", port), timeout=0.3).close()
        return True
    except OSError:
        return False


class IapTunnel:
    """Lanza `cmd_factory(port)` y espera a que localhost:port acepte TCP."""

    def __init__(self, cmd_factory: Callable[[int], list[str]]):
        self._cmd_factory = cmd_factory
        self._proc: subprocess.Popen | None = None
        self._stderr = None
        self.port: int | None = None

    @property
    def alive(self) -> bool:
        return self._proc is not None and self._proc.poll() is None

    def _read_stderr(self) -> str:
        if self._stderr is None:
            return ""
        self._stderr.seek(0)
        return self._stderr.read().decode(errors="replace").strip()

    def start(self, timeout: float = 30, local_port: int | None = None) -> int:
        self.stop()
        self.port = local_port or free_port()
        self._stderr = tempfile.TemporaryFile()
        self._proc = subprocess.Popen(
            self._cmd_factory(self.port),
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=self._stderr,
        )
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self._proc.poll() is not None:
                msg = self._read_stderr() or f"gcloud terminó con código {self._proc.returncode}"
                self._proc = None
                raise TunnelError(msg)
            if _port_open(self.port):
                return self.port
            time.sleep(0.2)
        msg = self._read_stderr()
        self.stop()
        raise TunnelError("El túnel no respondió a tiempo." + (f"\n{msg}" if msg else ""))

    def stop(self) -> None:
        if self._proc is not None:
            if self._proc.poll() is None:
                self._proc.terminate()
                try:
                    self._proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    self._proc.kill()
                    self._proc.wait()
            self._proc = None
