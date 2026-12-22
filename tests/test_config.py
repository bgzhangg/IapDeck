from iapdeck.config import Config


def test_round_trip(tmp_path):
    path = tmp_path / "c.json"
    cfg = Config.load(path)
    cfg.add_project("p1")
    cfg.add_project("p1")
    cfg.set_rdp_user("p1/z/vm", "admin", "CORP")
    cfg.save()
    again = Config.load(path)
    assert again.projects == ["p1"]
    assert again.rdp_user("p1/z/vm") == {"username": "admin", "domain": "CORP"}


def test_unknown_rdp_user_is_empty(tmp_path):
    assert Config.load(tmp_path / "x.json").rdp_user("a/b/c") == {"username": "", "domain": ""}


def test_corrupt_file_gives_empty(tmp_path):
    path = tmp_path / "c.json"
    path.write_text("{not json")
    assert Config.load(path).projects == []


def test_remove_project(tmp_path):
    cfg = Config.load(tmp_path / "c.json")
    cfg.add_project("a")
    cfg.add_project("b")
    cfg.remove_project("a")
    assert cfg.projects == ["b"]


def test_default_path_uses_xdg(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path))
    cfg = Config.load()
    cfg.add_project("p")
    cfg.save()
    assert (tmp_path / "iapdeck" / "config.json").exists()


def test_favorites(tmp_path):
    cfg = Config.load(tmp_path / "c.json")
    cfg.set_favorite("p/z/a", True)
    cfg.set_favorite("p/z/a", True)
    assert cfg.favorites == ["p/z/a"]
    assert cfg.is_favorite("p/z/a")
    cfg.set_favorite("p/z/a", False)
    assert cfg.favorites == []


def test_groups(tmp_path):
    path = tmp_path / "c.json"
    cfg = Config.load(path)
    cfg.add_to_group("Cliente X", "p/z/a")
    cfg.add_to_group("Cliente X", "p/z/b")
    cfg.add_to_group("Cliente X", "p/z/a")
    cfg.add_to_group("  ", "p/z/a")
    cfg.save()
    cfg = Config.load(path)
    assert cfg.groups == {"Cliente X": ["p/z/a", "p/z/b"]}
    assert cfg.groups_of("p/z/b") == ["Cliente X"]
    cfg.remove_from_group("Cliente X", "p/z/a")
    cfg.remove_from_group("Cliente X", "p/z/b")
    assert cfg.groups == {}


def test_delete_group(tmp_path):
    cfg = Config.load(tmp_path / "c.json")
    cfg.add_to_group("g", "k")
    cfg.delete_group("g")
    assert cfg.groups == {}


def test_rdp_settings_defaults_and_update(tmp_path):
    cfg = Config.load(tmp_path / "c.json")
    s = cfg.rdp_settings("k")
    assert s == {"display": "dynamic", "width": 1920, "height": 1080, "multimon": False,
                 "scale": 100, "drive": "", "sound": True}
    cfg.set_rdp_settings("k", {**s, "display": "fullscreen", "bogus": 1})
    assert cfg.rdp_settings("k")["display"] == "fullscreen"
    assert "bogus" not in cfg.rdp_settings("k")


def test_last_sessions(tmp_path):
    from iapdeck.model import Instance
    cfg = Config.load(tmp_path / "c.json")
    inst = Instance("p", "z", "a", "RUNNING", "windows")
    cfg.set_last_sessions([inst, inst])
    [restored] = cfg.last_sessions()
    assert (restored.project, restored.zone, restored.name, restored.os) == ("p", "z", "a", "windows")


def test_preferences_defaults(tmp_path):
    cfg = Config.load(tmp_path / "c.json")
    assert cfg.pref("restore_sessions") == "ask"
    assert cfg.pref("auto_refresh_minutes") == 2
    assert cfg.pref("terminal_font_size") == 11
    cfg.set_pref("auto_refresh_minutes", 0)
    assert cfg.pref("auto_refresh_minutes") == 0


def test_ssh_settings(tmp_path):
    cfg = Config.load(tmp_path / "c.json")
    assert cfg.ssh_settings("k") == {"user": "", "key_file": ""}
    cfg.set_ssh_settings("k", {"user": "deploy", "key_file": "", "x": 1})
    assert cfg.ssh_settings("k") == {"user": "deploy", "key_file": ""}


def test_rdp_port_is_fixed_per_vm(tmp_path):
    path = tmp_path / "c.json"
    c = Config.load(path)
    assert c.rdp_port("a", lambda p: p != 33890) == 33891
    assert c.rdp_port("b", lambda p: True) == 33890
    assert c.rdp_port("c", lambda p: True) == 33892
    c.save()
    # Guardado: el mismo aunque ahora esté ocupado (lo decide el túnel).
    assert Config.load(path).rdp_port("a", lambda p: False) == 33891


def test_sidebar_state_keeps_mac_settings(tmp_path):
    path = tmp_path / "c.json"
    path.write_text('{"macos": {"collapsed_groups": ["org:9"]}}')
    c = Config.load(path)
    c.set_group_collapsed("org:1", True)
    c.set_group_collapsed("org:1", True)
    c.set_project_collapsed("p", True)
    c.save()
    again = Config.load(path)
    assert again.is_group_collapsed("org:1") and not again.is_group_collapsed("org:9")
    assert again.is_project_collapsed("p")
    again.set_group_collapsed("org:1", False)
    assert not again.is_group_collapsed("org:1")
    assert '"org:9"' in path.read_text()


def test_imports_legacy_config_when_default_is_missing(tmp_path, monkeypatch):
    # En Flatpak XDG_CONFIG_HOME apunta a ~/.var/app/...; la versión distrobox usaba ~/.config.
    home = tmp_path / "home"
    legacy = home / ".config" / "iapdeck" / "config.json"
    legacy.parent.mkdir(parents=True)
    legacy.write_text('{"projects": ["legacy-proj"]}')
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path / "sandbox"))
    cfg = Config.load()
    assert cfg.projects == ["legacy-proj"]
    assert cfg.path == tmp_path / "sandbox" / "iapdeck" / "config.json"


def test_current_config_wins_over_legacy(tmp_path, monkeypatch):
    home = tmp_path / "home"
    legacy = home / ".config" / "iapdeck" / "config.json"
    legacy.parent.mkdir(parents=True)
    legacy.write_text('{"projects": ["legacy-proj"]}')
    current = tmp_path / "sandbox" / "iapdeck" / "config.json"
    current.parent.mkdir(parents=True)
    current.write_text('{"projects": ["new-proj"]}')
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path / "sandbox"))
    assert Config.load().projects == ["new-proj"]
