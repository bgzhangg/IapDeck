"""Credenciales RDP en el llavero del sistema (Secret Service / KWallet)."""

from __future__ import annotations

from gi.repository import Gio, GLib, Secret

# En KDE, KWallet expone org.freedesktop.secrets solo cuando está en marcha;
# estos nombres son activables por D-Bus y lo arrancan.
_ACTIVATORS = ("org.freedesktop.secrets", "org.kde.secretservicecompat", "org.kde.kwalletd6")
_activated = False


def _ensure_service() -> None:
    global _activated
    if _activated:
        return
    _activated = True
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    except GLib.Error:
        return
    for name in _ACTIVATORS:
        try:
            bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus",
                          "org.freedesktop.DBus", "StartServiceByName",
                          GLib.Variant("(su)", (name, 0)), None,
                          Gio.DBusCallFlags.NONE, 5000, None)
            return
        except GLib.Error:
            continue

_SCHEMA = Secret.Schema.new(
    "io.github.bgzhangg.IapDeck.Rdp",
    Secret.SchemaFlags.NONE,
    {"key": Secret.SchemaAttributeType.STRING},
)


def store(key: str, password: str) -> None:
    _ensure_service()
    Secret.password_store_sync(_SCHEMA, {"key": key}, Secret.COLLECTION_DEFAULT,
                               f"IAP Deck RDP: {key}", password, None)


def lookup(key: str) -> str | None:
    _ensure_service()
    try:
        return Secret.password_lookup_sync(_SCHEMA, {"key": key}, None)
    except Exception:  # noqa: BLE001 - sin llavero disponible
        return None


def clear(key: str) -> None:
    _ensure_service()
    try:
        Secret.password_clear_sync(_SCHEMA, {"key": key}, None)
    except Exception:  # noqa: BLE001
        pass
