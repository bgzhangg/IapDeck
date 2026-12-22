"""Configuración persistente en JSON (XDG)."""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Callable

from .model import Instance

RDP_DEFAULTS = {
    "display": "dynamic",  # dynamic | fullscreen | fixed
    "width": 1920,
    "height": 1080,
    "multimon": False,
    "scale": 100,  # 100 | 140 | 180
    "drive": "",  # carpeta local compartida con la VM ("" = ninguna)
    "sound": True,
}

SSH_DEFAULTS = {"user": "", "key_file": ""}

PREF_DEFAULTS = {
    "restore_sessions": "ask",  # ask | always | never
    "auto_refresh_minutes": 2,  # 0 = desactivado
    "terminal_font_size": 11,
}

FIRST_RDP_PORT = 33890


def default_path() -> Path:
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return Path(base) / "iapdeck" / "config.json"


def legacy_path() -> Path:
    """Ruta fuera del sandbox (versión distrobox); en Flatpak XDG_CONFIG_HOME es otra."""
    return Path(os.path.expanduser("~/.config")) / "iapdeck" / "config.json"


def _read(path: Path) -> dict | None:
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else {}


class Config:
    def __init__(self, path: Path, data: dict):
        self.path = path
        self._data = data
        self._data.setdefault("projects", [])
        for key, default in (("rdp", {}), ("favorites", []), ("groups", {}),
                             ("rdp_settings", {}), ("last_sessions", []), ("prefs", {}),
                             ("ssh_settings", {}), ("rdp_ports", {}), ("linux", {})):
            self._data.setdefault(key, default)

    @classmethod
    def load(cls, path: Path | str | None = None) -> "Config":
        if path:
            path = Path(path)
            return cls(path, _read(path) or {})
        path = default_path()
        data = _read(path)
        if data is None and not path.exists() and legacy_path() != path:
            # Primera ejecución en Flatpak: importar la configuración existente.
            data = _read(legacy_path())
        return cls(path, data or {})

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

    # --- favoritos ---------------------------------------------------------
    @property
    def favorites(self) -> list[str]:
        return list(self._data["favorites"])

    def is_favorite(self, key: str) -> bool:
        return key in self._data["favorites"]

    def set_favorite(self, key: str, favorite: bool) -> None:
        favs = self._data["favorites"]
        if favorite and key not in favs:
            favs.append(key)
        elif not favorite and key in favs:
            favs.remove(key)

    # --- grupos ------------------------------------------------------------
    @property
    def groups(self) -> dict[str, list[str]]:
        return {name: list(keys) for name, keys in self._data["groups"].items()}

    def groups_of(self, key: str) -> list[str]:
        return [name for name, keys in self._data["groups"].items() if key in keys]

    def add_to_group(self, group: str, key: str) -> None:
        group = group.strip()
        if not group:
            return
        keys = self._data["groups"].setdefault(group, [])
        if key not in keys:
            keys.append(key)

    def remove_from_group(self, group: str, key: str) -> None:
        keys = self._data["groups"].get(group)
        if keys and key in keys:
            keys.remove(key)
            if not keys:
                del self._data["groups"][group]

    def delete_group(self, group: str) -> None:
        self._data["groups"].pop(group, None)

    # --- opciones de RDP por VM ----------------------------------------------
    def rdp_settings(self, key: str) -> dict:
        stored = self._data["rdp_settings"].get(key, {})
        return {k: stored.get(k, v) for k, v in RDP_DEFAULTS.items()}

    def set_rdp_settings(self, key: str, settings: dict) -> None:
        self._data["rdp_settings"][key] = {k: settings.get(k, v) for k, v in RDP_DEFAULTS.items()}

    # --- puerto local fijo de RDP por VM ---------------------------------------
    def rdp_port(self, key: str, is_free: Callable[[int], bool]) -> int:
        """Puerto guardado de la VM o, la primera vez, el primero libre desde 33890 que no
        use otra VM. Con un puerto fijo, FreeRDP reconoce el certificado de cada VM."""
        ports = self._data["rdp_ports"]
        if isinstance(ports.get(key), int):
            return ports[key]
        port = FIRST_RDP_PORT
        while port < 65535 and (port in ports.values() or not is_free(port)):
            port += 1
        ports[key] = port
        return port

    # --- estado de la barra lateral (propio de Linux) ----------------------------
    def _flagged(self, name: str) -> list[str]:
        return list(self._data["linux"].get(name, []))

    def _set_flag(self, name: str, item: str, on: bool) -> None:
        items = [i for i in self._flagged(name) if i != item]
        self._data["linux"][name] = items + [item] if on else items

    def is_group_collapsed(self, group_id: str) -> bool:
        return group_id in self._flagged("collapsed_groups")

    def set_group_collapsed(self, group_id: str, collapsed: bool) -> None:
        self._set_flag("collapsed_groups", group_id, collapsed)

    def is_project_collapsed(self, project: str) -> bool:
        return project in self._flagged("collapsed_projects")

    def set_project_collapsed(self, project: str, collapsed: bool) -> None:
        self._set_flag("collapsed_projects", project, collapsed)

    # --- sesiones de la última vez -------------------------------------------
    def set_last_sessions(self, instances: list[Instance]) -> None:
        seen, result = set(), []
        for inst in instances:
            if inst.key not in seen:
                seen.add(inst.key)
                result.append({"project": inst.project, "zone": inst.zone,
                               "name": inst.name, "os": inst.os})
        self._data["last_sessions"] = result

    def last_sessions(self) -> list[Instance]:
        result = []
        for item in self._data["last_sessions"]:
            try:
                result.append(Instance(item["project"], item["zone"], item["name"],
                                       "RUNNING", item.get("os", "linux")))
            except (KeyError, TypeError):
                continue
        return result

    # --- preferencias --------------------------------------------------------
    def pref(self, name: str):
        return self._data["prefs"].get(name, PREF_DEFAULTS[name])

    def set_pref(self, name: str, value) -> None:
        if name not in PREF_DEFAULTS:
            raise KeyError(name)
        self._data["prefs"][name] = value

    # --- opciones de SSH por VM ----------------------------------------------
    def ssh_settings(self, key: str) -> dict:
        stored = self._data["ssh_settings"].get(key, {})
        return {k: stored.get(k, v) for k, v in SSH_DEFAULTS.items()}

    def set_ssh_settings(self, key: str, settings: dict) -> None:
        self._data["ssh_settings"][key] = {k: settings.get(k, v) for k, v in SSH_DEFAULTS.items()}
