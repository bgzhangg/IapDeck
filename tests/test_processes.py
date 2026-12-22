import subprocess
import sys
import threading
import time

import pytest

from iapdeck import processes
from iapdeck.processes import CommandError, run_command, run_command_full


def _alive(mark):
    """Procesos cuya línea de comandos contiene `mark` (sin contar los ya terminados)."""
    found = []
    import pathlib
    for p in pathlib.Path("/proc").glob("[0-9]*/cmdline"):
        try:
            if mark in p.read_text():
                found.append(p)
        except OSError:
            pass
    return found


PARENT = "import subprocess, sys; subprocess.run([sys.executable, '-c', 'import time; time.sleep(60)', '{0}'])"


def test_output_and_errors():
    assert run_command([sys.executable, "-c", "print('hola')"]) == "hola\n"
    out, err = run_command_full([sys.executable, "-c", "import sys; print(1); print(2, file=sys.stderr)"])
    assert (out, err) == ("1\n", "2\n")
    with pytest.raises(CommandError, match="sin permiso"):
        run_command([sys.executable, "-c", "import sys; sys.exit('ERROR: (gcloud.x) sin permiso')"])
    with pytest.raises(CommandError, match="No se encontró"):
        run_command(["/no/existe"])


@pytest.mark.skipif(sys.platform != "linux", reason="usa /proc")
def test_timeout_and_quit_leave_no_children():
    with pytest.raises(CommandError, match="demasiado"):
        run_command([sys.executable, "-c", PARENT.format("marca-timeout")], timeout=1)
    time.sleep(0.2)
    assert not _alive("marca-timeout")

    errors = []

    def work():
        try:
            run_command([sys.executable, "-c", PARENT.format("marca-salir")], timeout=None)
        except CommandError as exc:
            errors.append(exc)

    thread = threading.Thread(target=work)
    thread.start()
    time.sleep(1)
    assert len(_alive("marca-salir")) == 2
    processes.terminate_all()
    thread.join(timeout=5)
    assert not thread.is_alive() and errors
    time.sleep(0.2)
    assert not _alive("marca-salir")
