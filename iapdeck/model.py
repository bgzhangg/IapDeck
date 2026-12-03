"""Modelo de instancias de Compute Engine (sin dependencias de GTK)."""

from __future__ import annotations

from dataclasses import dataclass

TRANSITION_STATES = {"PROVISIONING", "STAGING", "STOPPING", "SUSPENDING", "REPAIRING"}


@dataclass(frozen=True)
class Instance:
    project: str
    zone: str
    name: str
    status: str
    os: str  # "windows" | "linux"
    internal_ip: str | None = None

    @property
    def is_running(self) -> bool:
        return self.status == "RUNNING"

    @property
    def state_kind(self) -> str:
        """"running" | "transition" | "stopped" — para el punto de estado."""
        if self.status == "RUNNING":
            return "running"
        return "transition" if self.status in TRANSITION_STATES else "stopped"

    @property
    def is_windows(self) -> bool:
        return self.os == "windows"

    @property
    def key(self) -> str:
        return f"{self.project}/{self.zone}/{self.name}"


def _detect_os(data: dict) -> str:
    for disk in data.get("disks", []) or []:
        for lic in disk.get("licenses", []) or []:
            if "windows" in lic.lower():
                return "windows"
        for feature in disk.get("guestOsFeatures", []) or []:
            if str(feature.get("type", "")).upper() == "WINDOWS":
                return "windows"
    return "linux"


def _internal_ip(data: dict) -> str | None:
    for nic in data.get("networkInterfaces", []) or []:
        if nic.get("networkIP"):
            return nic["networkIP"]
    return None


def parse_instances(project: str, data: list[dict]) -> list[Instance]:
    result = [
        Instance(
            project=project,
            zone=str(item.get("zone", "")).rsplit("/", 1)[-1],
            name=item["name"],
            status=item.get("status", "UNKNOWN"),
            os=_detect_os(item),
            internal_ip=_internal_ip(item),
        )
        for item in data
        if "name" in item
    ]
    return sorted(result, key=lambda i: i.name)
