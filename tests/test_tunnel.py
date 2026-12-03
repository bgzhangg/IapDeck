import socket
import sys

import pytest

from iapdeck.tunnel import IapTunnel, TunnelError, free_port


def _connectable(port):
    try:
        socket.create_connection(("127.0.0.1", port), timeout=0.5).close()
        return True
    except OSError:
        return False


def test_free_port_is_bindable():
    port = free_port()
    with socket.socket() as s:
        s.bind(("127.0.0.1", port))


def test_start_waits_for_port_and_stop_releases():
    t = IapTunnel(lambda port: [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1"])
    port = t.start(timeout=10)
    assert t.alive
    assert _connectable(port)
    t.stop()
    assert not t.alive
    assert not _connectable(port)


def test_process_failure_raises_with_stderr():
    t = IapTunnel(lambda port: [sys.executable, "-c", "import sys; sys.stderr.write('boom'); sys.exit(1)"])
    with pytest.raises(TunnelError, match="boom"):
        t.start(timeout=10)


def test_timeout_raises():
    t = IapTunnel(lambda port: [sys.executable, "-c", "import time; time.sleep(30)"])
    with pytest.raises(TunnelError):
        t.start(timeout=1)
    assert not t.alive


def test_start_with_preferred_local_port():
    want = free_port()
    t = IapTunnel(lambda port: [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1"])
    assert t.start(timeout=10, local_port=want) == want
    t.stop()
