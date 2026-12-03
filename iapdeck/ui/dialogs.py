"""Diálogos: añadir proyecto, credenciales RDP, confirmaciones."""

from __future__ import annotations

from typing import Callable

from gi.repository import Adw, Gtk

from ..model import Instance


def ask_project(parent: Gtk.Widget, on_done: Callable[[str], None]) -> None:
    dialog = Adw.AlertDialog(heading="Añadir proyecto",
                             body="Introduce el ID del proyecto de Google Cloud.")
    entry = Adw.EntryRow(title="ID del proyecto")
    group = Adw.PreferencesGroup()
    group.add(entry)
    dialog.set_extra_child(group)
    dialog.add_response("cancel", "Cancelar")
    dialog.add_response("add", "Añadir")
    dialog.set_response_appearance("add", Adw.ResponseAppearance.SUGGESTED)
    dialog.set_default_response("add")
    dialog.set_close_response("cancel")
    done = {"called": False}

    def finish(response):
        if not done["called"]:
            done["called"] = True
            if response == "add":
                on_done(entry.get_text())

    def activate(_e):
        finish("add")
        dialog.close()

    entry.connect("entry-activated", activate)

    def on_response(_d, response):
        finish(response)

    dialog.connect("response", on_response)
    dialog.present(parent)
    entry.grab_focus()


def ask_rdp_credentials(parent: Gtk.Widget, inst: Instance, username: str, domain: str,
                        on_done: Callable[[tuple | None], None]) -> None:
    """on_done((usuario, contraseña, dominio, recordar)) o on_done(None) si se cancela."""
    dialog = Adw.AlertDialog(heading=f"Conectar a {inst.name}",
                             body="Credenciales de Windows para la sesión RDP.")
    group = Adw.PreferencesGroup()
    user_row = Adw.EntryRow(title="Usuario", text=username)
    pass_row = Adw.PasswordEntryRow(title="Contraseña")
    domain_row = Adw.EntryRow(title="Dominio (opcional)", text=domain)
    remember = Adw.SwitchRow(title="Recordar contraseña",
                             subtitle="Se guarda en el llavero del sistema", active=True)
    for row in (user_row, pass_row, domain_row, remember):
        group.add(row)
    dialog.set_extra_child(group)
    dialog.add_response("cancel", "Cancelar")
    dialog.add_response("connect", "Conectar")
    dialog.set_response_appearance("connect", Adw.ResponseAppearance.SUGGESTED)
    dialog.set_default_response("connect")
    dialog.set_close_response("cancel")

    def validate(*_a):
        dialog.set_response_enabled("connect", bool(user_row.get_text().strip()))

    user_row.connect("changed", validate)
    validate()

    done = {"called": False}

    def finish(response):
        if done["called"]:
            return
        done["called"] = True
        if response == "connect" and user_row.get_text().strip():
            on_done((user_row.get_text().strip(), pass_row.get_text(),
                     domain_row.get_text().strip(), remember.get_active()))
        else:
            on_done(None)

    def activate(_e):
        if user_row.get_text().strip():
            finish("connect")
            dialog.close()

    pass_row.connect("entry-activated", activate)
    dialog.connect("response", lambda _d, r: finish(r))
    dialog.present(parent)
    (pass_row if username else user_row).grab_focus()


def confirm(parent: Gtk.Widget, heading: str, body: str, action_label: str,
            on_yes: Callable[[], None], destructive: bool = False) -> None:
    dialog = Adw.AlertDialog(heading=heading, body=body)
    dialog.add_response("cancel", "Cancelar")
    dialog.add_response("yes", action_label)
    dialog.set_response_appearance(
        "yes", Adw.ResponseAppearance.DESTRUCTIVE if destructive else Adw.ResponseAppearance.SUGGESTED)
    dialog.set_close_response("cancel")
    dialog.connect("response", lambda _d, r: r == "yes" and on_yes())
    dialog.present(parent)
