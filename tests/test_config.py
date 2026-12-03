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
