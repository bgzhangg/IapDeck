"""Mensajes de error legibles a partir de la salida de gcloud."""

from __future__ import annotations

import re

_PREFIX = re.compile(r"^ERROR:\s*(\([\w.-]+\)\s*)?")


def gcloud_error_message(stderr: str) -> str:
    lines = [l.rstrip() for l in stderr.strip().splitlines() if l.strip()]
    if not lines:
        return ""
    start = next((i for i, l in enumerate(lines) if l.startswith("ERROR")), None)
    if start is None:
        return lines[-1]
    detail = [_PREFIX.sub("", lines[start])] + [l.strip(" -") for l in lines[start + 1:]]
    detail = [d for d in detail if d and d != "Some requests did not succeed:"]
    return " ".join(detail)


_AUTH_MARKERS = (
    "reauthentication failed",
    "gcloud auth login",
    "refreshing your current auth tokens",
    "invalid_grant",
    "you do not currently have an active account",
    "reauthentication required",
)


def is_auth_error(message: str) -> bool:
    """True si el error se arregla volviendo a iniciar sesión en gcloud."""
    text = message.lower()
    return any(m in text for m in _AUTH_MARKERS)
