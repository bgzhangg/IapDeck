import json

from iapdeck.projects import (CloudProject, CloudTree, build_groups, filter_groups, load_tree,
                              parse_folder_parent, parse_organizations, parse_projects,
                              resolve_folder_organizations)

PROJECTS = json.dumps([
    {"projectId": "web", "name": "Web", "lifecycleState": "ACTIVE",
     "parent": {"type": "organization", "id": "2"}},
    {"projectId": "datos", "name": "Datos", "parent": {"type": "folder", "id": "f1"}},
    {"projectId": "cerrado", "name": "", "parent": {"type": "folder", "id": "f9"}},
    {"projectId": "mio"},
    {"projectId": "viejo", "lifecycleState": "DELETE_REQUESTED"},
])
ORGS = json.dumps([{"name": "organizations/1", "displayName": "zeta.com"},
                   {"name": "organizations/2", "displayName": "Alfa.com"}])


def fake_run(cmd):
    line = " ".join(cmd[1:])
    if line.startswith("projects list"):
        return PROJECTS
    if line.startswith("organizations list"):
        return ORGS
    if "describe f1" in line:
        return json.dumps({"parent": "folders/f0"})
    if "describe f0" in line:
        return json.dumps({"parent": "organizations/1"})
    raise RuntimeError("sin permiso")


def test_parse():
    projects = parse_projects(PROJECTS)
    assert [p.id for p in projects] == ["web", "datos", "cerrado", "mio"]
    assert projects[0].parent == ("organization", "2")
    assert projects[2].name == "cerrado"
    assert projects[3].parent is None
    assert parse_organizations(ORGS) == {"1": "zeta.com", "2": "Alfa.com"}
    assert parse_folder_parent('{"parent": "organizations/7"}') == ("organization", "7")
    assert parse_folder_parent('{"parent": "raro"}') is None


def test_folders_are_described_once_and_cycles_stop():
    calls = []
    tree = {"a": ("folder", "b"), "b": ("folder", "c"), "c": ("organization", "1"),
            "x": ("folder", "y"), "y": ("folder", "x")}

    def parent_of(folder):
        calls.append(folder)
        return tree.get(folder)

    assert resolve_folder_organizations(["a", "b", "x", "nada"], parent_of) == {"a": "1", "b": "1"}
    assert len(calls) == len(set(calls))


def test_load_tree_and_groups():
    tree = load_tree(fake_run)
    assert [(g.id, g.title, [p.id for p in g.projects]) for g in build_groups(tree)] == [
        ("org:2", "Alfa.com", ["web"]), ("org:1", "zeta.com", ["datos"]),
        ("no-org", "Sin organización", ["mio"]), ("no-access", "Carpetas sin acceso", ["cerrado"])]


def test_sidebar_shows_only_added_projects():
    groups = build_groups(load_tree(fake_run), ["otro", "datos", "otro"])
    assert [(g.title, [p.id for p in g.projects]) for g in groups] == [
        ("zeta.com", ["datos"]), ("Otros proyectos", ["otro"])]
    assert [g.id for g in build_groups(CloudTree(), ["a"])] == ["manual"]
    assert build_groups(CloudTree(), []) == []


def test_load_tree_without_organization_access():
    def run(cmd):
        if cmd[1] != "projects":
            raise RuntimeError("sin permiso")
        return PROJECTS

    titles = [g.title for g in build_groups(load_tree(run))]
    assert titles == ["Organización 2", "Sin organización", "Carpetas sin acceso"]


def test_filter_groups():
    groups = build_groups(load_tree(fake_run))
    assert [g.id for g in filter_groups(groups, "  ")] == [g.id for g in groups]
    assert [[p.id for p in g.projects] for g in filter_groups(groups, "ALFA")] == [["web"]]
    assert [[p.id for p in g.projects] for g in filter_groups(groups, "dat")] == [["datos"]]
    assert filter_groups(groups, "nada") == []


def test_sorted_ignoring_case():
    tree = CloudTree([CloudProject("1", "beta"), CloudProject("2", "Alfa")])
    assert [p.name for p in build_groups(tree)[0].projects] == ["Alfa", "beta"]
