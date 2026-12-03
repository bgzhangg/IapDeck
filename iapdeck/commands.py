"""Construcción de líneas de comando para gcloud y FreeRDP."""

from __future__ import annotations

from .model import Instance

_ACTIONS = {"start", "stop", "reset"}


def _location(inst: Instance) -> list[str]:
    return ["--zone", inst.zone, "--project", inst.project]


def list_instances_cmd(project: str) -> list[str]:
    return ["gcloud", "compute", "instances", "list",
            "--project", project, "--format", "json"]


def ssh_cmd(inst: Instance) -> list[str]:
    return ["gcloud", "compute", "ssh", inst.name,
            *_location(inst), "--tunnel-through-iap"]


def tunnel_cmd(inst: Instance, remote_port: int, local_port: int) -> list[str]:
    return ["gcloud", "compute", "start-iap-tunnel", inst.name, str(remote_port),
            f"--local-host-port=localhost:{local_port}", *_location(inst)]


def instance_action_cmd(inst: Instance, action: str) -> list[str]:
    if action not in _ACTIONS:
        raise ValueError(f"Acción no soportada: {action}")
    return ["gcloud", "compute", "instances", action, inst.name,
            *_location(inst), "--async"]


def rdp_args(host: str, port: int, username: str, password: str,
             domain: str, title: str) -> str:
    """Argumentos de FreeRDP, uno por línea, para /args-from:stdin.

    Así la contraseña nunca aparece en argv (visible con `ps`)."""
    args = [f"/v:{host}:{port}", f"/u:{username}", f"/p:{password}"]
    if domain:
        args.append(f"/d:{domain}")
    args += [f"/title:{title}", "+dynamic-resolution", "/cert:tofu", "+clipboard"]
    return "\n".join(args) + "\n"


def rdp_cmd() -> list[str]:
    return ["xfreerdp", "/args-from:stdin"]
