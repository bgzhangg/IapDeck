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
