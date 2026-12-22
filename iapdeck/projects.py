"""Organizaciones, carpetas y proyectos de Google Cloud (sin dependencias de GTK)."""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from typing import Callable, Iterable

from .commands import describe_folder_cmd, list_organizations_cmd, list_projects_cmd

MAX_FOLDER_DEPTH = 20

# Padre de un proyecto o carpeta: ("organization" | "folder", id).
Parent = tuple[str, str]


@dataclass(frozen=True)
class CloudProject:
    id: str
    name: str
    parent: Parent | None = None


@dataclass(frozen=True)
class ProjectGroup:
    """Proyectos de una organización, o de «Sin organización», «Otros proyectos»…"""
    id: str
    title: str
    projects: list[CloudProject]


@dataclass(frozen=True)
class CloudTree:
    """Todo lo que ve la cuenta activa."""
    projects: list[CloudProject] = field(default_factory=list)
    organizations: dict[str, str] = field(default_factory=dict)  # id -> nombre
    folder_organizations: dict[str, str] = field(default_factory=dict)  # carpeta -> organización


def _items(stdout: str) -> list[dict]:
    data = json.loads(stdout or "[]")
    if not isinstance(data, list):
        raise ValueError("se esperaba una lista")
    return [d for d in data if isinstance(d, dict)]


def _parse_ref(name: object) -> Parent | None:
    """«organizations/123» o «folders/456»."""
    kind, _, ref = str(name or "").partition("/")
    kinds = {"organizations": "organization", "folders": "folder"}
    return (kinds[kind], ref) if kind in kinds and ref else None


def parse_projects(stdout: str) -> list[CloudProject]:
    """Salida de `gcloud projects list --format json`. Solo proyectos activos."""
    result = []
    for item in _items(stdout):
        pid = item.get("projectId")
        if not pid or item.get("lifecycleState", "ACTIVE") != "ACTIVE":
            continue
        raw = item.get("parent") or {}
        parent = None
        if raw.get("type") in ("organization", "folder") and raw.get("id"):
            parent = (raw["type"], str(raw["id"]))
        result.append(CloudProject(pid, item.get("name") or pid, parent))
    return result


def parse_organizations(stdout: str) -> dict[str, str]:
    result = {}
    for item in _items(stdout):
        ref = _parse_ref(item.get("name"))
        if ref and ref[0] == "organization":
            result[ref[1]] = item.get("displayName") or ref[1]
    return result


def parse_folder_parent(stdout: str) -> Parent | None:
    data = json.loads(stdout or "{}")
    return _parse_ref(data.get("parent")) if isinstance(data, dict) else None


def resolve_folder_organizations(folders: Iterable[str],
                                 parent_of: Callable[[str], Parent | None]) -> dict[str, str]:
    """Sube por las carpetas hasta su organización; cada una se consulta una sola vez.

    Las que no llegan (sin acceso, ciclo o demasiados niveles) no salen en el resultado."""
    parents: dict[str, Parent | None] = {}
    result = {}
    for start in sorted(set(folders)):
        current, seen = start, set()
        while current not in seen and len(seen) <= MAX_FOLDER_DEPTH:
            seen.add(current)
            if current not in parents:
                parents[current] = parent_of(current)
            parent = parents[current]
            if parent is None:
                break
            if parent[0] == "organization":
                result[start] = parent[1]
                break
            current = parent[1]
    return result


def load_tree(run: Callable[[list[str]], str]) -> CloudTree:
    """Consulta gcloud. `run(cmd)` devuelve stdout o lanza una excepción.

    Solo es imprescindible la lista de proyectos: sin permiso para ver organizaciones
    o carpetas se agrupa con lo que haya."""
    projects = parse_projects(run(list_projects_cmd()))
    try:
        organizations = parse_organizations(run(list_organizations_cmd()))
    except Exception:  # noqa: BLE001 - se agrupa por el ID de la organización
        organizations = {}

    def parent_of(folder: str) -> Parent | None:
        try:
            return parse_folder_parent(run(describe_folder_cmd(folder)))
        except Exception:  # noqa: BLE001 - carpeta sin acceso
            return None

    folders = {p.parent[1] for p in projects if p.parent and p.parent[0] == "folder"}
    return CloudTree(projects, organizations, resolve_folder_organizations(folders, parent_of))


def _sorted(projects: list[CloudProject]) -> list[CloudProject]:
    return sorted(projects, key=lambda p: (p.name.casefold(), p.id))


def build_groups(tree: CloudTree, added: list[str] | None = None) -> list[ProjectGroup]:
    """Agrupa por organización. Con `added`, solo esos proyectos (barra lateral); los que
    la cuenta no lista van a «Otros proyectos». Sin él, todos (explorador)."""
    wanted = None if added is None else set(added)
    by_org: dict[str, list[CloudProject]] = {}
    no_org, no_access = [], []
    for project in tree.projects:
        if wanted is not None and project.id not in wanted:
            continue
        if project.parent is None:
            no_org.append(project)
            continue
        kind, ref = project.parent
        org = ref if kind == "organization" else tree.folder_organizations.get(ref)
        if org:
            by_org.setdefault(org, []).append(project)
        else:
            no_access.append(project)

    groups = [ProjectGroup(f"org:{org}", tree.organizations.get(org, f"Organización {org}"),
                           _sorted(projects)) for org, projects in by_org.items()]
    groups.sort(key=lambda g: (g.title.casefold(), g.id))
    if no_org:
        groups.append(ProjectGroup("no-org", "Sin organización", _sorted(no_org)))
    if no_access:
        groups.append(ProjectGroup("no-access", "Carpetas sin acceso", _sorted(no_access)))
    listed = {p.id for p in tree.projects}
    others = [CloudProject(p, p) for p in dict.fromkeys(added or []) if p not in listed]
    if others:
        groups.append(ProjectGroup("manual", "Otros proyectos", others))
    return groups


def filter_groups(groups: list[ProjectGroup], text: str) -> list[ProjectGroup]:
    """Grupos cuyo título coincide (enteros) o con algún proyecto que coincide."""
    text = text.strip().casefold()
    result = []
    for group in groups:
        if not text or text in group.title.casefold():
            result.append(group)
            continue
        shown = [p for p in group.projects if text in p.name.casefold() or text in p.id.casefold()]
        if shown:
            result.append(ProjectGroup(group.id, group.title, shown))
    return result
