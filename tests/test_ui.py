"""Prueba de la interfaz con un gcloud falso. Necesita GTK y una pantalla (p. ej. Xvfb)."""

import json
import os
import stat
import sys
import time

import pytest

pytest.importorskip("gi")
if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
    pytest.skip("sin pantalla", allow_module_level=True)

from gi.repository import GLib  # noqa: E402

FAKE_GCLOUD = f'''#!{sys.executable}
import json, os, sys
args = sys.argv[1:]
line = " ".join(args)
def vm(name, status, ip):
    return {{"name": name, "status": status, "zone": "x/zones/ew1", "networkInterfaces": [{{"networkIP": ip}}]}}
if os.path.exists(os.environ["FAKE_DIR"] + "/caducada") and not line.startswith("auth"):
    sys.exit("ERROR: (gcloud) Reauthentication failed. Please run: gcloud auth login")
if line.startswith("auth list --filter"):
    print("ana@a.com")
elif line.startswith("projects list"):
    print(json.dumps([
        {{"projectId": "web-1", "name": "Web & más", "parent": {{"type": "organization", "id": "1"}}}},
        {{"projectId": "datos-1", "name": "Datos", "parent": {{"type": "folder", "id": "f1"}}}},
        {{"projectId": "otro-1", "name": "Otro", "parent": {{"type": "organization", "id": "2"}}}}]))
elif line.startswith("organizations list"):
    print(json.dumps([{{"name": "organizations/1", "displayName": "a.com"}},
                      {{"name": "organizations/2", "displayName": "b.com"}}]))
elif "folders describe" in line:
    print(json.dumps({{"parent": "organizations/1"}}))
elif "instances list" in line:
    print(json.dumps([vm("vm-" + args[4], "RUNNING", "10.0.0.1"), vm("apagada", "TERMINATED", "10.0.0.2")]))
elif line.startswith("compute ssh"):
    import time
    time.sleep(60)
'''


def pump(until=lambda: False, timeout=8.0):
    """Atiende la interfaz hasta que `until()` se cumple."""
    ctx = GLib.MainContext.default()
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        while ctx.pending():
            ctx.iteration(False)
        if until():
            return True
        time.sleep(0.01)
    return until()


@pytest.fixture(scope="module")
def app():
    from iapdeck.main import Application
    app = Application()
    app.set_application_id("io.github.bgzhangg.IapDeck.Tests")
    app.register()
    return app


@pytest.fixture
def window(app, tmp_path, monkeypatch):
    from iapdeck.config import Config
    from iapdeck.ui.window import Window
    gcloud = tmp_path / "gcloud"
    gcloud.write_text(FAKE_GCLOUD)
    gcloud.chmod(gcloud.stat().st_mode | stat.S_IXUSR)
    monkeypatch.setenv("PATH", f"{tmp_path}:{os.environ['PATH']}")
    monkeypatch.setenv("FAKE_DIR", str(tmp_path))
    path = tmp_path / "config.json"
    path.write_text(json.dumps({"projects": ["web-1", "datos-1", "a-mano"],
                                "prefs": {"auto_refresh_minutes": 0}}))
    win = Window(app, Config.load(path))
    win.present()
    assert pump(lambda: win.cloud_tree.projects and all(
        r.instances for r in win.sidebar.project_rows.values()))
    yield win
    win.shutdown_sessions()
    win.destroy()
    pump(timeout=0.1)


def layout(win):
    return [(s.title, [r.project for r in s.rows]) for s in win.sidebar.organizations]


def test_sidebar_groups_added_projects_by_organization(window):
    assert layout(window) == [("a.com", ["datos-1", "web-1"]), ("Otros proyectos", ["a-mano"])]
    row = window.sidebar.project_rows["web-1"]
    assert row.get_title() == "Web & más"
    assert row.get_subtitle() == "web-1 · 2 VMs · 1 en ejecución"


def test_collapse_is_remembered_and_search_opens_everything(window):
    section = window.sidebar.organizations[0]
    section.button.emit("clicked")
    assert not section.revealer.get_reveal_child()
    assert '"org:1"' in window.config.path.read_text()
    row = window.sidebar.project_rows["web-1"]
    row.set_expanded(False)
    assert window.config.is_project_collapsed("web-1")

    window.sidebar.search.set_text("vm-web")
    assert pump(lambda: window.sidebar.filter_text == "vm-web")
    assert section.revealer.get_reveal_child() and row.get_expanded()
    assert [r.project for r in section.rows if r.get_visible()] == ["web-1"]
    assert not window.sidebar.organizations[1].get_visible()

    window.sidebar.search.set_text("")
    assert pump(lambda: window.sidebar.filter_text == "")
    assert not section.revealer.get_reveal_child()
    assert not row.get_expanded(), "buscar no cambia lo que estaba plegado"
    assert window.config.is_project_collapsed("web-1")

    window.sidebar.set_all_collapsed(False)
    assert section.revealer.get_reveal_child()


def test_search_by_organization_shows_all_its_projects(window):
    window.sidebar.search.set_text("A.com")
    assert pump(lambda: window.sidebar.filter_text == "a.com")
    assert all(r.get_visible() for r in window.sidebar.organizations[0].rows)
    assert not window.sidebar.organizations[1].get_visible()


def test_browser_adds_projects(window):
    window.add_project()
    browser = window.browser
    assert browser.stack.get_visible_child_name() == "list"
    browser._toggle("otro-1", True)
    browser.manual.set_text("nuevo-1")
    assert browser.selection() == ["nuevo-1", "otro-1"]
    browser.manual.set_text("web-1")
    assert browser.selection() == ["otro-1"], "ya estaba añadido"
    browser._add()
    assert pump(lambda: window.browser is None)
    assert layout(window)[1] == ("b.com", ["otro-1"])
    assert window.config.projects[-1] == "otro-1"
    window.sidebar.remove_project("otro-1")
    assert [t for t, _ in layout(window)] == ["a.com", "Otros proyectos"]


def test_expired_session_is_explained_in_browser(window, tmp_path):
    (tmp_path / "caducada").touch()
    window.add_project()
    window.refresh_all()
    assert pump(lambda: window.browser.stack.get_visible_child_name() == "message")
    assert window.browser.login_btn.get_visible()
    assert window.banner.get_revealed()
    assert layout(window)[0][0] == "a.com", "los proyectos siguen en su sitio"
    (tmp_path / "caducada").unlink()
    window.browser.retry_btn.emit("clicked")
    assert pump(lambda: window.browser.stack.get_visible_child_name() == "list")
    window.browser.close()
    assert pump(lambda: window.browser is None)


def test_windows_vm_reuses_its_tab(window, monkeypatch):
    from iapdeck.model import Instance
    from iapdeck.ui.rdp_page import RdpPage
    monkeypatch.setattr(RdpPage, "connect_session", lambda self, force_prompt=False: None)
    a, b = (Instance("web-1", "ew1", n, "RUNNING", "windows") for n in ("win-a", "win-b"))
    window.open_session(a)
    window.open_session(b)
    window.open_session(a)
    assert window.tab_view.get_n_pages() == 2
    assert window.tab_view.get_selected_page().get_child().inst == a


def test_account_change_drops_the_previous_account_answer(window):
    row = window.sidebar.project_rows["web-1"]
    old = row._generation
    row.loading = True  # carga en curso con la cuenta anterior
    window.account_changed()
    row._on_loaded(old, '[{"name": "de-la-otra-cuenta", "zone": "z"}]', None)
    assert row.loading, "la respuesta antigua no cuenta como la nueva"
    assert pump(lambda: not row.loading)
    assert [i.name for i in row.instances] == ["apagada", "vm-web-1"]


def test_quit_warning_counts_operations(window):
    from iapdeck.ui.window import quit_warning
    assert quit_warning(2, 1)[0] == "Hay 2 sesiones abiertas y 1 operación en curso"
    assert "túneles" not in quit_warning(0, 1)[1]
    window._operations = 1
    assert window._on_close_request(window) is True
    assert window.get_visible_dialog().get_heading() == "Hay 1 operación en curso"
    window._operations = 0


def test_closing_with_sessions_asks_first(window):
    vm = next(i for i in window.sidebar.instances.values() if i.is_running)
    window.open_session(vm)
    assert window._on_close_request(window) is True
    dialog = window.get_visible_dialog()
    assert dialog.get_heading() == "Hay 1 sesión abierta"
    dialog.set_close_response("cancel")
    dialog.close()
    assert pump(lambda: not window._close_dialog_open)
    assert window.tab_view.get_n_pages() == 1 and not window._shut_down

    window._on_close_request(window)
    window.get_visible_dialog().emit("response", "quit")
    assert window._shut_down
    assert [i.key for i in window.config.last_sessions()] == [vm.key]


def test_app_icon_is_found_without_installing_it(window):
    from gi.repository import Gdk, Gtk
    from iapdeck.ui.widgets import APP_ID, ICONS
    theme = Gtk.IconTheme.get_for_display(Gdk.Display.get_default())
    assert theme.has_icon(APP_ID)
    icon = theme.lookup_icon(APP_ID, None, 64, 1, Gtk.TextDirection.NONE, 0)
    assert icon.get_file().get_path().startswith(str(ICONS))
