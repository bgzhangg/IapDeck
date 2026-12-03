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


def ask_group(parent: Gtk.Widget, inst: Instance, existing: list[str],
              on_done: Callable[[str], None]) -> None:
    dialog = Adw.AlertDialog(heading=f"Añadir {inst.name} a un grupo",
                             body="Elige un grupo existente o escribe uno nuevo.")
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
    done = {"called": False}

    def finish(name: str | None):
        if done["called"]:
            return
        done["called"] = True
        if name and name.strip():
            on_done(name.strip())

    if existing:
        groups = Adw.PreferencesGroup(title="Grupos existentes")
        for name in existing:
            row = Adw.ActionRow(title=name, activatable=True)
            row.add_suffix(Gtk.Image.new_from_icon_name("go-next-symbolic"))

            def chosen(_r, n=name):
                finish(n)
                dialog.close()

            row.connect("activated", chosen)
            groups.add(row)
        box.append(groups)

    new_group = Adw.PreferencesGroup(title="Nuevo grupo" if existing else "")
    entry = Adw.EntryRow(title="Nombre del grupo")
    new_group.add(entry)
    box.append(new_group)
    dialog.set_extra_child(box)
    dialog.add_response("cancel", "Cancelar")
    dialog.add_response("add", "Añadir")
    dialog.set_response_appearance("add", Adw.ResponseAppearance.SUGGESTED)
    dialog.set_close_response("cancel")
    dialog.set_default_response("add")

    def activate(_e):
        finish(entry.get_text())
        dialog.close()

    entry.connect("entry-activated", activate)
    dialog.connect("response", lambda _d, r: finish(entry.get_text() if r == "add" else None))
    dialog.present(parent)
    entry.grab_focus()


def _combo(title: str, labels: list[str], selected: int, subtitle: str = "") -> Adw.ComboRow:
    row = Adw.ComboRow(title=title, subtitle=subtitle, model=Gtk.StringList.new(labels))
    row.set_selected(max(selected, 0))
    return row


DISPLAY_MODES = [("dynamic", "Ajustar a la ventana"), ("fullscreen", "Pantalla completa"),
                 ("fixed", "Tamaño fijo")]
SCALES = [100, 140, 180]


def edit_rdp_options(parent: Gtk.Widget, inst: Instance, settings: dict,
                     on_done: Callable[[dict], None]) -> None:
    """Edita las opciones de RDP de una VM; on_done(settings) al cerrar."""
    dialog = Adw.PreferencesDialog(title=f"Opciones de RDP · {inst.name}")
    page = Adw.PreferencesPage()
    dialog.add(page)

    display_group = Adw.PreferencesGroup(
        title="Pantalla", description="Se aplica en la próxima conexión.")
    modes = [m for m, _ in DISPLAY_MODES]
    mode_row = _combo("Modo", [l for _, l in DISPLAY_MODES],
                      modes.index(settings["display"]) if settings["display"] in modes else 0)
    width = Adw.SpinRow.new_with_range(640, 7680, 1)
    width.set_title("Ancho")
    width.set_value(settings["width"])
    height = Adw.SpinRow.new_with_range(480, 4320, 1)
    height.set_title("Alto")
    height.set_value(settings["height"])
    multimon = Adw.SwitchRow(title="Usar todos los monitores", active=settings["multimon"],
                             subtitle="Solo en pantalla completa")
    scale_row = _combo("Escala", [f"{s} %" for s in SCALES],
                       SCALES.index(settings["scale"]) if settings["scale"] in SCALES else 0,
                       subtitle="Útil en pantallas de alta densidad")
    for row in (mode_row, width, height, multimon, scale_row):
        display_group.add(row)
    page.add(display_group)

    def sync(*_a):
        mode = modes[mode_row.get_selected()]
        width.set_sensitive(mode == "fixed")
        height.set_sensitive(mode == "fixed")
        multimon.set_sensitive(mode == "fullscreen")

    mode_row.connect("notify::selected", sync)
    sync()

    res_group = Adw.PreferencesGroup(title="Recursos locales")
    drive = {"path": settings["drive"]}
    drive_row = Adw.ActionRow(title="Carpeta compartida")

    def update_drive_row():
        drive_row.set_subtitle(drive["path"] or "Ninguna — aparece en la VM como «Linux»")
        clear_btn.set_visible(bool(drive["path"]))

    def choose_folder():
        fd = Gtk.FileDialog(title="Carpeta para compartir con la VM")

        def chosen(dlg, result):
            try:
                folder = dlg.select_folder_finish(result)
            except Exception:  # noqa: BLE001 - cancelado
                return
            if folder and folder.get_path():
                drive["path"] = folder.get_path()
                update_drive_row()

        fd.select_folder(parent.get_root() if parent else None, None, chosen)

    choose_btn = Gtk.Button(icon_name="folder-open-symbolic", valign=Gtk.Align.CENTER,
                            tooltip_text="Elegir carpeta")
    choose_btn.add_css_class("flat")
    choose_btn.connect("clicked", lambda _b: choose_folder())
    clear_btn = Gtk.Button(icon_name="edit-clear-symbolic", valign=Gtk.Align.CENTER,
                           tooltip_text="No compartir")
    clear_btn.add_css_class("flat")

    def clear_drive(_b):
        drive["path"] = ""
        update_drive_row()

    clear_btn.connect("clicked", clear_drive)
    drive_row.add_suffix(clear_btn)
    drive_row.add_suffix(choose_btn)
    update_drive_row()
    sound = Adw.SwitchRow(title="Sonido de la VM", active=settings["sound"])
    res_group.add(drive_row)
    res_group.add(sound)
    page.add(res_group)

    def on_closed(_d):
        on_done({
            "display": modes[mode_row.get_selected()],
            "width": int(width.get_value()),
            "height": int(height.get_value()),
            "multimon": multimon.get_active(),
            "scale": SCALES[scale_row.get_selected()],
            "drive": drive["path"],
            "sound": sound.get_active(),
        })

    dialog.connect("closed", on_closed)
    dialog.present(parent)


RESTORE_MODES = [("ask", "Preguntar"), ("always", "Siempre"), ("never", "Nunca")]
REFRESH_MINUTES = [0, 1, 2, 5, 10]


def edit_preferences(parent: Gtk.Widget, config, on_changed: Callable[[], None]) -> None:
    dialog = Adw.PreferencesDialog(title="Preferencias")
    page = Adw.PreferencesPage()
    dialog.add(page)

    sessions = Adw.PreferencesGroup(title="Sesiones")
    restore_keys = [k for k, _ in RESTORE_MODES]
    current = config.pref("restore_sessions")
    restore = _combo("Restaurar sesiones al abrir", [l for _, l in RESTORE_MODES],
                     restore_keys.index(current) if current in restore_keys else 0,
                     subtitle="Vuelve a abrir las pestañas de la última vez")
    sessions.add(restore)
    page.add(sessions)

    vms = Adw.PreferencesGroup(title="Lista de VMs")
    minutes = config.pref("auto_refresh_minutes")
    refresh = _combo("Actualizar automáticamente",
                     ["Desactivado" if m == 0 else f"Cada {m} min" for m in REFRESH_MINUTES],
                     REFRESH_MINUTES.index(minutes) if minutes in REFRESH_MINUTES else 0)
    vms.add(refresh)
    page.add(vms)

    term = Adw.PreferencesGroup(title="Terminal")
    font = Adw.SpinRow.new_with_range(8, 28, 1)
    font.set_title("Tamaño de letra")
    font.set_value(config.pref("terminal_font_size"))
    term.add(font)
    page.add(term)

    def save(*_a):
        config.set_pref("restore_sessions", restore_keys[restore.get_selected()])
        config.set_pref("auto_refresh_minutes", REFRESH_MINUTES[refresh.get_selected()])
        config.set_pref("terminal_font_size", int(font.get_value()))
        config.save()
        on_changed()

    for row, signal in ((restore, "notify::selected"), (refresh, "notify::selected"),
                        (font, "notify::value")):
        row.connect(signal, save)
    dialog.present(parent)


def ask_text(parent: Gtk.Widget, heading: str, body: str, label: str, default: str,
             action_label: str, on_done: Callable[[str], None]) -> None:
    """Pide un texto (p. ej. una ruta remota)."""
    dialog = Adw.AlertDialog(heading=heading, body=body)
    entry = Adw.EntryRow(title=label, text=default)
    group = Adw.PreferencesGroup()
    group.add(entry)
    dialog.set_extra_child(group)
    dialog.add_response("cancel", "Cancelar")
    dialog.add_response("ok", action_label)
    dialog.set_response_appearance("ok", Adw.ResponseAppearance.SUGGESTED)
    dialog.set_default_response("ok")
    dialog.set_close_response("cancel")
    done = {"called": False}

    def finish(ok: bool):
        if not done["called"]:
            done["called"] = True
            if ok and entry.get_text().strip():
                on_done(entry.get_text().strip())

    def activate(_e):
        finish(True)
        dialog.close()

    entry.connect("entry-activated", activate)
    dialog.connect("response", lambda _d, r: finish(r == "ok"))
    dialog.present(parent)
    entry.grab_focus()


COMMON_PORTS = [(22, "SSH"), (80, "HTTP"), (443, "HTTPS"), (3306, "MySQL"),
                (5432, "PostgreSQL"), (6379, "Redis"), (8080, "HTTP alternativo"),
                (3389, "RDP"), (5985, "WinRM")]


def ask_tunnel(parent: Gtk.Widget, inst: Instance,
               on_done: Callable[[int, int | None], None]) -> None:
    """on_done(puerto_remoto, puerto_local o None para automático)."""
    dialog = Adw.AlertDialog(heading=f"Túnel a {inst.name}",
                             body="Reenvía un puerto local a un puerto de la VM a través de IAP.")
    group = Adw.PreferencesGroup()
    preset = Adw.ComboRow(title="Servicio",
                          model=Gtk.StringList.new([f"{n} ({p})" for p, n in COMMON_PORTS]
                                                   + ["Otro"]))
    remote = Adw.SpinRow.new_with_range(1, 65535, 1)
    remote.set_title("Puerto en la VM")
    remote.set_value(COMMON_PORTS[0][0])
    local = Adw.SpinRow.new_with_range(0, 65535, 1)
    local.set_title("Puerto local")
    local.set_subtitle("0 = elegir uno libre automáticamente")
    for row in (preset, remote, local):
        group.add(row)
    dialog.set_extra_child(group)

    def on_preset(*_a):
        idx = preset.get_selected()
        if idx < len(COMMON_PORTS):
            remote.set_value(COMMON_PORTS[idx][0])

    preset.connect("notify::selected", on_preset)
    dialog.add_response("cancel", "Cancelar")
    dialog.add_response("open", "Abrir túnel")
    dialog.set_response_appearance("open", Adw.ResponseAppearance.SUGGESTED)
    dialog.set_default_response("open")
    dialog.set_close_response("cancel")

    def on_response(_d, r):
        if r == "open":
            on_done(int(remote.get_value()), int(local.get_value()) or None)

    dialog.connect("response", on_response)
    dialog.present(parent)


def ask_reset_password(parent: Gtk.Widget, inst: Instance, username: str,
                       on_done: Callable[[str], None]) -> None:
    ask_text(parent, f"Restablecer contraseña en {inst.name}",
             "Se generará una contraseña nueva para el usuario de Windows indicado. "
             "Si el usuario no existe, se creará como administrador.\n\n"
             "Si el usuario ya existe y cifró archivos con EFS, perderá el acceso a ellos.",
             "Usuario de Windows", username, "Restablecer", on_done)


def show_password(parent: Gtk.Widget, inst: Instance, username: str, password: str,
                  saved: bool) -> None:
    dialog = Adw.AlertDialog(
        heading="Contraseña restablecida",
        body=f"Credenciales nuevas para {inst.name}."
             + (" Se guardaron en el llavero y se usarán al conectar." if saved else ""))
    group = Adw.PreferencesGroup()
    user_row = Adw.ActionRow(title="Usuario", subtitle=username, subtitle_selectable=True)
    pass_row = Adw.ActionRow(title="Contraseña", subtitle=password, subtitle_selectable=True)
    copy = Gtk.Button(icon_name="edit-copy-symbolic", valign=Gtk.Align.CENTER,
                      tooltip_text="Copiar contraseña")
    copy.add_css_class("flat")

    def do_copy(_b):
        from gi.repository import Gdk
        Gdk.Display.get_default().get_clipboard().set(password)

    copy.connect("clicked", do_copy)
    pass_row.add_suffix(copy)
    group.add(user_row)
    group.add(pass_row)
    dialog.set_extra_child(group)
    dialog.add_response("close", "Cerrar")
    dialog.present(parent)


def edit_ssh_options(parent: Gtk.Widget, inst: Instance, settings: dict,
                     on_done: Callable[[dict], None]) -> None:
    dialog = Adw.PreferencesDialog(title=f"Opciones de SSH · {inst.name}")
    page = Adw.PreferencesPage()
    dialog.add(page)
    group = Adw.PreferencesGroup(
        description="Vacío = lo que decida gcloud (tu usuario local u OS Login). "
                    "Se aplica en la próxima conexión.")
    user = Adw.EntryRow(title="Usuario remoto", text=settings["user"])
    key = {"path": settings["key_file"]}
    key_row = Adw.ActionRow(title="Clave privada")

    def update_key():
        key_row.set_subtitle(key["path"] or "La de gcloud (~/.ssh/google_compute_engine)")
        clear.set_visible(bool(key["path"]))

    def choose():
        fd = Gtk.FileDialog(title="Clave privada SSH")

        def chosen(dlg, result):
            try:
                f = dlg.open_finish(result)
            except Exception:  # noqa: BLE001 - cancelado
                return
            if f and f.get_path():
                key["path"] = f.get_path()
                update_key()

        fd.open(parent.get_root() if parent else None, None, chosen)

    pick = Gtk.Button(icon_name="document-open-symbolic", valign=Gtk.Align.CENTER,
                      tooltip_text="Elegir clave")
    pick.add_css_class("flat")
    pick.connect("clicked", lambda _b: choose())
    clear = Gtk.Button(icon_name="edit-clear-symbolic", valign=Gtk.Align.CENTER,
                       tooltip_text="Usar la de gcloud")
    clear.add_css_class("flat")

    def do_clear(_b):
        key["path"] = ""
        update_key()

    clear.connect("clicked", do_clear)
    key_row.add_suffix(clear)
    key_row.add_suffix(pick)
    update_key()
    group.add(user)
    group.add(key_row)
    page.add(group)
    dialog.connect("closed", lambda _d: on_done({"user": user.get_text().strip(),
                                                 "key_file": key["path"]}))
    dialog.present(parent)
