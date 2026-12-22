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


def test_stop_from_another_thread_cancels_start():
    import threading
    t = IapTunnel(lambda port: [sys.executable, "-c", "import time; time.sleep(30)"])
    errors = []
    th = threading.Thread(target=lambda: errors.append(pytest.raises(TunnelError, t.start, timeout=20)))
    th.start()
    import time
    time.sleep(0.5)
    t.stop()
    th.join(timeout=5)
    assert not th.is_alive()
    assert not t.alive


def test_local_port_in_use_is_rejected():
    import socket as s
    srv = s.socket()
    srv.bind(("127.0.0.1", 0))
    srv.listen()
    busy = srv.getsockname()[1]
    t = IapTunnel(lambda port: [sys.executable, "-c", "import time; time.sleep(30)"])
    with pytest.raises(TunnelError, match="en uso"):
        t.start(timeout=5, local_port=busy)
    srv.close()


def test_start_preferring_falls_back_when_port_is_busy():
    with socket.socket() as busy:
        busy.bind(("127.0.0.1", 0))
        busy.listen()
        taken = busy.getsockname()[1]
        t = IapTunnel(lambda port: [sys.executable, "-m", "http.server", str(port),
                                    "--bind", "127.0.0.1"])
        try:
            port = t.start_preferring(taken, timeout=15)
            assert port != taken
        finally:
            t.stop()


def test_start_preferring_uses_the_port_when_free():
    wanted = free_port()
    t = IapTunnel(lambda port: [sys.executable, "-m", "http.server", str(port),
                                "--bind", "127.0.0.1"])
    try:
        assert t.start_preferring(wanted, timeout=15) == wanted
    finally:
        t.stop()
