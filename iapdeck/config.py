"""Configuración persistente en JSON (XDG)."""

from __future__ import annotations

import json
import os
from pathlib import Path


def default_path() -> Path:
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return Path(base) / "iapdeck" / "config.json"


class Config:
    def __init__(self, path: Path, data: dict):
        self.path = path
        self._data = data
        self._data.setdefault("projects", [])
        self._data.setdefault("rdp", {})

    @classmethod
    def load(cls, path: Path | str | None = None) -> "Config":
        path = Path(path) if path else default_path()
        try:
            data = json.loads(path.read_text())
            if not isinstance(data, dict):
                data = {}
        except (OSError, ValueError):
            data = {}
        return cls(path, data)

    def save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self._data, indent=2))
        tmp.replace(self.path)

    @property
    def projects(self) -> list[str]:
        return list(self._data["projects"])

    def add_project(self, project: str) -> None:
        project = project.strip()
        if project and project not in self._data["projects"]:
            self._data["projects"].append(project)

    def remove_project(self, project: str) -> None:
        if project in self._data["projects"]:
            self._data["projects"].remove(project)

    def rdp_user(self, key: str) -> dict:
        entry = self._data["rdp"].get(key, {})
        return {"username": entry.get("username", ""), "domain": entry.get("domain", "")}

    def set_rdp_user(self, key: str, username: str, domain: str) -> None:
        self._data["rdp"][key] = {"username": username, "domain": domain}
