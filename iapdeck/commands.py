"""Construcción de líneas de comando para gcloud y FreeRDP."""

from __future__ import annotations

import json
import re

from .model import Instance

_ACTIONS = {"start", "stop", "reset"}


def _location(inst: Instance) -> list[str]:
    return ["--zone", inst.zone, "--project", inst.project]


def list_instances_cmd(project: str) -> list[str]:
    return ["gcloud", "compute", "instances", "list",
            "--project", project, "--format", "json"]


def ssh_cmd(inst: Instance, user: str = "", key_file: str = "") -> list[str]:
    return ["gcloud", "compute", "ssh", _target(inst, user), *_iap(inst, key_file)]


def tunnel_cmd(inst: Instance, remote_port: int, local_port: int) -> list[str]:
    return ["gcloud", "compute", "start-iap-tunnel", inst.name, str(remote_port),
            f"--local-host-port=localhost:{local_port}", *_location(inst)]


def instance_action_cmd(inst: Instance, action: str) -> list[str]:
    if action not in _ACTIONS:
        raise ValueError(f"Acción no soportada: {action}")
    return ["gcloud", "compute", "instances", action, inst.name,
            *_location(inst), "--async"]


def rdp_args(host: str, port: int, username: str, password: str,
             domain: str, title: str, options: dict | None = None) -> str:
    """Argumentos de FreeRDP, uno por línea, para /args-from:stdin.

    Así la contraseña nunca aparece en argv (visible con `ps`).
    `options` sigue el formato de config.RDP_DEFAULTS."""
    opts = options or {}
    args = [f"/v:{host}:{port}", f"/u:{username}", f"/p:{password}"]
    if domain:
        args.append(f"/d:{domain}")
    args += [f"/title:{title}", "/cert:tofu", "+clipboard"]

    display = opts.get("display", "dynamic")
    if display == "fullscreen":
        args.append("/f")
        if opts.get("multimon"):
            args.append("/multimon")
    elif display == "fixed":
        args.append(f"/size:{int(opts.get('width', 1920))}x{int(opts.get('height', 1080))}")
    else:
        args.append("+dynamic-resolution")

    scale = int(opts.get("scale", 100))
    if scale in (140, 180):
        args += [f"/scale:{scale}", f"/scale-desktop:{scale}"]
    if opts.get("drive"):
        args.append(f"/drive:Linux,{opts['drive']}")
    if opts.get("sound", True):
        args.append("/sound")
    return "\n".join(args) + "\n"


def rdp_cmd() -> list[str]:
    return ["xfreerdp", "/args-from:stdin"]


def _target(inst: Instance, user: str) -> str:
    return f"{user}@{inst.name}" if user else inst.name


def _iap(inst: Instance, key_file: str = "") -> list[str]:
    key = ["--ssh-key-file", key_file] if key_file else []
    return [*_location(inst), "--tunnel-through-iap", *key]


def scp_upload_cmd(inst: Instance, local_paths: list[str], remote_dir: str,
                   user: str = "", key_file: str = "") -> list[str]:
    return ["gcloud", "compute", "scp", "--recurse", *local_paths,
            f"{_target(inst, user)}:{remote_dir}", *_iap(inst, key_file)]


def scp_download_cmd(inst: Instance, remote_path: str, local_dir: str,
                     user: str = "", key_file: str = "") -> list[str]:
    return ["gcloud", "compute", "scp", "--recurse", f"{_target(inst, user)}:{remote_path}",
            local_dir, *_iap(inst, key_file)]


def serial_output_cmd(inst: Instance, start: int) -> list[str]:
    return ["gcloud", "compute", "instances", "get-serial-port-output", inst.name,
            *_location(inst), "--start", str(start)]


def parse_serial_next_start(stderr: str) -> int | None:
    match = re.search(r"--start=(\d+)", stderr)
    return int(match.group(1)) if match else None


def reset_windows_password_cmd(inst: Instance, username: str) -> list[str]:
    return ["gcloud", "compute", "reset-windows-password", inst.name, "--user", username,
            *_location(inst), "--quiet", "--format", "json"]


def parse_reset_windows_password(stdout: str) -> tuple[str, str]:
    data = json.loads(stdout)
    return data["username"], data["password"]


def describe_status_cmd(inst: Instance) -> list[str]:
    return ["gcloud", "compute", "instances", "describe", inst.name,
            *_location(inst), "--format", "value(status)"]


def list_projects_cmd() -> list[str]:
    return ["gcloud", "projects", "list", "--format", "json"]


def list_organizations_cmd() -> list[str]:
    return ["gcloud", "organizations", "list", "--format", "json"]


def describe_folder_cmd(folder: str) -> list[str]:
    return ["gcloud", "resource-manager", "folders", "describe", folder, "--format", "json"]


def list_accounts_cmd() -> list[str]:
    return ["gcloud", "auth", "list", "--format", "json"]


def set_account_cmd(account: str) -> list[str]:
    return ["gcloud", "config", "set", "account", account]


def parse_accounts(stdout: str) -> tuple[list[str], str | None]:
    data = json.loads(stdout or "[]")
    accounts = [d["account"] for d in data if d.get("account")]
    active = next((d["account"] for d in data if d.get("status") == "ACTIVE"), None)
    return accounts, active
