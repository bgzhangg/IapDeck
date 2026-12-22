"""Ventana principal: barra lateral + pestañas de sesiones."""

from __future__ import annotations

from gi.repository import Adw, Gio, GLib, GObject, Gtk

from .. import secrets
from ..commands import (describe_status_cmd, instance_action_cmd, list_accounts_cmd,
                        parse_accounts, parse_reset_windows_password,
                        reset_windows_password_cmd, scp_download_cmd, scp_upload_cmd,
                        set_account_cmd)
from ..config import Config
from ..errors import is_auth_error
from ..model import Instance
from ..processes import terminate_all
from ..projects import CloudTree, load_tree
from .async_util import run_command, run_command_async, run_in_thread
from . import dialogs
from .dialogs import confirm
from .project_browser import ProjectBrowser
from .rdp_page import RdpPage
from .sidebar import Sidebar
from .mosaic_page import MosaicPage
from .quick_connect import QuickConnect
from .serial_page import SerialPage
from .ssh_page import SshPage, TerminalPage
from .tunnel_page import TunnelPage
from .widgets import dot_icon

ACTION_TEXT = {
    "start": ("Encender", "Encendiendo"),
    "stop": ("Apagar", "Apagando"),
    "reset": ("Reiniciar", "Reiniciando"),
}


def quit_warning(sessions: int, operations: int) -> tuple[str, str]:
    """Título y texto de la confirmación al salir."""
    parts, lines = [], []
    if sessions:
        parts.append("1 sesión abierta" if sessions == 1 else f"{sessions} sesiones abiertas")
        lines.append("Al salir se cerrarán sus túneles y conexiones.")
    if operations:
        parts.append("1 operación en curso" if operations == 1 else f"{operations} operaciones en curso")
        lines.append("Las transferencias y demás operaciones en curso se cortarán a medias.")
    return "Hay " + " y ".join(parts), " ".join(lines)


class Window(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application, config: Config):
        super().__init__(application=app, title="IAP Deck", default_width=1280,
                         default_height=800)
        self.config = config
        self._shut_down = False
        self._operations = 0  # transferencias y demás operaciones que se cortarían al salir
        self._tree_load = 0
        self._tree_loading = False
        self._tree_error: str | None = None
        self.cloud_tree = CloudTree()
        self.browser: ProjectBrowser | None = None
        self._close_dialog_open = False
        self.set_size_request(360, 300)

        # --- barra lateral ---
        self.sidebar = Sidebar(config, self)
        side_header = Adw.HeaderBar()
        side_header.set_title_widget(Adw.WindowTitle(title="IAP Deck"))
        add_btn = Gtk.Button(icon_name="list-add-symbolic", tooltip_text="Añadir proyectos (Ctrl+N)")
        add_btn.connect("clicked", lambda _b: self.add_project())
        side_header.pack_start(add_btn)
        refresh_btn = Gtk.Button(icon_name="view-refresh-symbolic",
                                 tooltip_text="Actualizar todo (F5)")
        refresh_btn.connect("clicked", lambda _b: self.refresh_all())
        main_menu = Gio.Menu()
        main_menu.append("Plegar todas las organizaciones", "win.collapse-all")
        main_menu.append("Desplegar todas las organizaciones", "win.expand-all")
        main_menu.append("Preferencias", "win.preferences")
        main_menu.append("Atajos de teclado", "win.shortcuts")
        main_menu.append("Acerca de IAP Deck", "win.about")
        side_header.pack_end(Gtk.MenuButton(icon_name="open-menu-symbolic",
                                            menu_model=main_menu, tooltip_text="Menú principal",
                                            primary=True))
        side_header.pack_end(refresh_btn)
        side_view = Adw.ToolbarView(content=self.sidebar)
        side_view.add_top_bar(side_header)

        # --- pestañas ---
        self.tab_view = Adw.TabView()
        self.tab_view.connect("close-page", self._on_close_page)
        self.tab_view.connect("notify::n-pages", self._update_empty)
        tab_bar = Adw.TabBar(view=self.tab_view, autohide=False)

        self.empty = QuickConnect(config, self.sidebar.current, self.open_session,
                                  self.restore_sessions, lambda: self.sidebar.instances)
        self.stack = Gtk.Stack()
        self.stack.add_named(self.empty, "empty")
        self.stack.add_named(self.tab_view, "tabs")

        self.account_title = Adw.WindowTitle(title="IAP Deck")
        self.account_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        self.account_button = Gtk.MenuButton(child=self.account_title,
                                             popover=Gtk.Popover(child=self.account_box),
                                             tooltip_text="Cuenta de gcloud")
        self.account_button.add_css_class("flat")
        self.account_button.get_popover().connect("show", lambda _p: self._load_accounts())
        content_header = Adw.HeaderBar()
        content_header.set_title_widget(self.account_button)
        self.split = Adw.OverlaySplitView(sidebar=side_view, min_sidebar_width=280,
                                          max_sidebar_width=420, sidebar_width_fraction=0.28)
        toggle = Gtk.ToggleButton(icon_name="sidebar-show-symbolic",
                                  tooltip_text="Mostrar barra lateral (F9)", active=True)
        toggle.bind_property("active", self.split, "show-sidebar",
                             GObject.BindingFlags.BIDIRECTIONAL | GObject.BindingFlags.SYNC_CREATE)
        content_header.pack_start(toggle)

        self.banner = Adw.Banner(button_label="Iniciar sesión", revealed=False,
                                 title="No hay una cuenta activa en gcloud")
        self.banner.connect("button-clicked", lambda _b: self.reauthenticate())
        self.active_account: str | None = None
        self._login_page = None

        content_view = Adw.ToolbarView(content=self.stack)
        content_view.add_top_bar(content_header)
        content_view.add_top_bar(self.banner)
        content_view.add_top_bar(tab_bar)
        self.split.set_content(content_view)

        self.toasts = Adw.ToastOverlay(child=self.split)
        self.set_content(self.toasts)

        # Barra lateral plegable en ventanas estrechas.
        bp = Adw.Breakpoint.new(Adw.BreakpointCondition.parse("max-width: 720sp"))
        bp.add_setter(self.split, "collapsed", True)
        self.add_breakpoint(bp)

        self._install_shortcuts()
        self._update_empty()
        self.connect("close-request", self._on_close_request)
        self.check_account()
        self.reload_tree()
        self._refresh_timer = 0
        self.schedule_auto_refresh()
        self._offer_restore()

    # --- utilidades -----------------------------------------------------------
    def toast(self, text: str, button: str | None = None, on_button=None):
        toast = Adw.Toast(title=GLib.markup_escape_text(text), timeout=5)
        if button and on_button:
            toast.set_button_label(button)
            toast.connect("button-clicked", lambda _t: on_button())
        self.toasts.add_toast(toast)

    def notify(self, title: str, body: str):
        """Notificación del sistema si la ventana no tiene el foco; si no, un aviso."""
        if self.is_active():
            self.toast(body)
            return
        note = Gio.Notification.new(title)
        note.set_body(body)
        self.get_application().send_notification(None, note)

    def _wait_until_running(self, inst: Instance, tries: int = 36):
        """Consulta el estado cada 5 s hasta que la VM esté en ejecución."""
        def check():
            def done(out, err):
                status = (out or "").strip()
                if not err and status == "RUNNING":
                    self.sidebar.refresh(inst.project)
                    self.notify("VM lista", f"{inst.name} ya está en ejecución")
                    self.toast(f"{inst.name} está lista", "Conectar",
                               lambda: self.open_session(Instance(
                                   inst.project, inst.zone, inst.name, "RUNNING", inst.os,
                                   inst.internal_ip)))
                elif tries > 1:
                    self._wait_until_running(inst, tries - 1)

            run_command_async(describe_status_cmd(inst), done)
            return False

        GLib.timeout_add_seconds(5, check)

    def _install_shortcuts(self):
        app = self.get_application()
        actions = {
            "close-tab": (self._close_current_tab, ["<Control>w"]),
            "search": (self.sidebar.focus_search, ["<Control>f"]),
            "refresh": (self.refresh_all, ["F5"]),
            "toggle-sidebar": (lambda: self.split.set_show_sidebar(
                not self.split.get_show_sidebar()), ["F9"]),
            "add-project": (self.add_project, ["<Control>n"]),
            "collapse-all": (lambda: self.sidebar.set_all_collapsed(True), []),
            "expand-all": (lambda: self.sidebar.set_all_collapsed(False), []),
            "preferences": (self.show_preferences, ["<Control>comma"]),
            "shortcuts": (self.show_shortcuts, ["<Control>question"]),
            "about": (self.show_about, []),
        }
        for name, (cb, accels) in actions.items():
            action = Gio.SimpleAction.new(name, None)
            action.connect("activate", lambda _a, _p, cb=cb: cb())
            self.add_action(action)
            app.set_accels_for_action(f"win.{name}", accels)

    def _update_empty(self, *_a):
        self.stack.set_visible_child_name("tabs" if self.tab_view.get_n_pages() else "empty")

    # --- cuenta de gcloud -----------------------------------------------------
    def check_account(self):
        cmd = ["gcloud", "auth", "list", "--filter=status:ACTIVE", "--format=value(account)"]

        def done(out, err):
            if err:
                self.banner.set_title(str(err))
                self.banner.set_revealed(True)
                return
            account = (out or "").strip().splitlines()
            if account:
                self.active_account = account[0]
                self.account_title.set_title(account[0])
                self.banner.set_revealed(False)
            else:
                self.active_account = None
                self.account_title.set_title("Sin cuenta activa")
                self.banner.set_title("No hay una cuenta activa en gcloud")
                self.banner.set_revealed(True)

        run_command_async(cmd, done)

    def _load_accounts(self):
        child = self.account_box.get_first_child()
        while child:
            self.account_box.remove(child)
            child = self.account_box.get_first_child()
        self.account_box.append(Gtk.Label(label="Cargando cuentas…", margin_top=6,
                                          margin_bottom=6))

        def done(out, err):
            child = self.account_box.get_first_child()
            while child:
                self.account_box.remove(child)
                child = self.account_box.get_first_child()
            try:
                accounts, active = ([], None) if err else parse_accounts(out)
            except (ValueError, KeyError, TypeError):
                accounts, active = [], None
            pop = self.account_button.get_popover()
            for account in accounts:
                btn = Gtk.Button()
                btn.add_css_class("flat")
                row = Gtk.Box(spacing=8)
                row.append(Gtk.Image.new_from_icon_name(
                    "object-select-symbolic" if account == active else "avatar-default-symbolic"))
                row.append(Gtk.Label(label=account, xalign=0))
                btn.set_child(row)

                def pick(_b, a=account):
                    pop.popdown()
                    if a != active:
                        self.switch_account(a)

                btn.connect("clicked", pick)
                self.account_box.append(btn)
            self.account_box.append(Gtk.Separator())
            add = Gtk.Button(label="Añadir otra cuenta…")
            add.add_css_class("flat")
            add.connect("clicked", lambda _b: (pop.popdown(), self.open_gcloud_login()))
            self.account_box.append(add)

        run_command_async(list_accounts_cmd(), done)

    def switch_account(self, account: str):
        def done(_out, err):
            if err:
                self.toast(f"No se pudo cambiar de cuenta: {err}")
                return
            self.toast(f"Usando la cuenta {account}")
            self.cloud_tree = CloudTree()  # lo que veía la cuenta anterior ya no vale
            self.check_account()
            self.account_changed()

        run_command_async(set_account_cmd(account), done)

    def open_gcloud_login(self, account: str | None = None):
        # Una sola pestaña de inicio de sesión a la vez.
        if self._login_page and self._login_page.get_parent():
            tab = self.tab_view.get_page(self._login_page)
            if tab:
                self.tab_view.set_selected_page(tab)
                return
        argv = ["gcloud", "auth", "login"] + ([account] if account else [])
        page = TerminalPage(argv, "Inicio de sesión de gcloud")
        page.notify_on_exit = False
        self._login_page = page

        def on_state(p, connected):
            if connected:
                return
            self.check_account()
            self.account_changed()
            if p.exit_code == 0:
                # Inicio de sesión correcto: no hace falta dejar la pestaña abierta.
                tab = self.tab_view.get_page(p)
                if tab:
                    self.tab_view.close_page(tab)
                self.toast("Sesión de gcloud renovada")

        page.on_state_changed = on_state
        self._add_tab(page, "Inicio de sesión", "dialog-password-symbolic")

    def reauthenticate(self):
        """Renueva las credenciales de la cuenta activa (tokens caducados)."""
        self.open_gcloud_login(self.active_account)

    def auth_expired(self, _detail: str = ""):
        who = f" de {self.active_account}" if self.active_account else ""
        self.banner.set_title(f"La sesión de gcloud{who} ha caducado")
        self.banner.set_revealed(True)

    # --- proyectos y VMs ----------------------------------------------------------
    def account_changed(self):
        self.sidebar.account_changed()
        self.reload_tree()

    def refresh_all(self):
        self.sidebar.refresh()
        self.reload_tree()

    def reload_tree(self):
        """Pide a gcloud los proyectos y organizaciones de la cuenta activa."""
        self._tree_load += 1
        load = self._tree_load
        self._tree_loading = True
        self._update_browser()

        def done(tree, error):
            if load != self._tree_load:
                return  # se cambió de cuenta o se volvió a pedir entretanto
            self._tree_loading = False
            self._tree_error = str(error) if error else None
            if error:
                if is_auth_error(str(error)):
                    self.auth_expired(str(error))
            else:
                self.cloud_tree = tree
                self.sidebar.set_tree(tree)
            self._update_browser()

        run_in_thread(lambda: load_tree(run_command), done)

    def _update_browser(self):
        if not self.browser:
            return
        if self._tree_loading and not self.cloud_tree.projects:
            self.browser.show_loading()
        elif self._tree_error:
            self.browser.show_error(self._tree_error, is_auth_error(self._tree_error))
        else:
            self.browser.set_tree(self.cloud_tree)

    def add_project(self):
        if self.browser:
            return
        self.browser = ProjectBrowser(self.config.projects, self.sidebar.add_projects,
                                      self.reload_tree, self.reauthenticate)

        def closed(_d):
            self.browser = None

        self.browser.connect("closed", closed)
        self._update_browser()
        self.browser.present(self)

    def ask_group(self, inst: Instance):
        dialogs.ask_group(self, inst, sorted(self.config.groups, key=str.lower),
                          lambda name: self.sidebar.add_to_group(name, inst))

    def edit_rdp_options(self, inst: Instance):
        def save(settings):
            self.config.set_rdp_settings(inst.key, settings)
            self.config.save()

        dialogs.edit_rdp_options(self, inst, self.config.rdp_settings(inst.key), save)

    # --- herramientas por VM --------------------------------------------------
    def upload_files(self, inst: Instance):
        fd = Gtk.FileDialog(title=f"Subir archivos a {inst.name}")

        def chosen(dlg, result):
            try:
                files = dlg.open_multiple_finish(result)
            except GLib.Error:
                return
            paths = [f.get_path() for f in files if f.get_path()]
            if not paths:
                return
            dialogs.ask_text(self, f"Subir a {inst.name}",
                             f"{len(paths)} elemento(s). ¿En qué carpeta de la VM?",
                             "Carpeta remota", "~/", "Subir",
                             lambda remote: self._transfer(
                                 scp_upload_cmd(inst, paths, remote,
                                                **self.config.ssh_settings(inst.key)),
                                 f"Subiendo {len(paths)} elemento(s) a {inst.name}…",
                                 f"Subida a {inst.name}:{remote} completada"))

        fd.open_multiple(self, None, chosen)

    def download_file(self, inst: Instance):
        def got_remote(remote):
            fd = Gtk.FileDialog(title="Carpeta local de destino")

            def chosen(dlg, result):
                try:
                    folder = dlg.select_folder_finish(result)
                except GLib.Error:
                    return
                if folder and folder.get_path():
                    self._transfer(scp_download_cmd(inst, remote, folder.get_path(),
                                                    **self.config.ssh_settings(inst.key)),
                                   f"Descargando {remote} de {inst.name}…",
                                   f"Descargado en {folder.get_path()}")

            fd.select_folder(self, None, chosen)

        dialogs.ask_text(self, f"Descargar de {inst.name}",
                         "Ruta del archivo o carpeta en la VM.", "Ruta remota", "~/",
                         "Elegir destino…", got_remote)

    def _transfer(self, cmd: list[str], progress: str, done_text: str):
        self.toast(progress)
        self._operations += 1

        def done(_out, err):
            self._operations -= 1
            if err:
                self.toast(f"Error en la transferencia: {err}")
            else:
                self.toast(done_text)

        run_in_thread(lambda: run_command(cmd, timeout=None), done)

    def show_serial(self, inst: Instance):
        self._add_tab(SerialPage(inst), f"{inst.name} (serie)", "text-x-generic-symbolic",
                      tooltip=f"Puerto serie de {inst.name} · {inst.project}")

    def open_tunnel(self, inst: Instance):
        inst = self.sidebar.current(inst)

        def chosen(remote, local):
            self._add_tab(TunnelPage(inst, remote, local), f"{inst.name}:{remote}",
                          "network-transmit-receive-symbolic",
                          tooltip=f"Túnel IAP a {inst.name}:{remote}")

        dialogs.ask_tunnel(self, inst, chosen)

    def reset_windows_password(self, inst: Instance):
        username = self.config.rdp_user(inst.key)["username"]

        def chosen(user):
            self.toast(f"Restableciendo la contraseña de {user} en {inst.name}…")
            self._operations += 1

            def done(out, err):
                self._operations -= 1
                if err:
                    self.toast(f"No se pudo restablecer la contraseña: {err}")
                    return
                try:
                    new_user, password = parse_reset_windows_password(out)
                except (ValueError, KeyError) as exc:
                    self.toast(f"Respuesta inesperada de gcloud: {exc}")
                    return
                self.config.set_rdp_user(inst.key, new_user, "")
                self.config.save()
                saved = True
                try:
                    secrets.store(inst.key, password)
                except Exception:  # noqa: BLE001
                    saved = False
                dialogs.show_password(self, inst, new_user, password, saved)

            run_command_async(reset_windows_password_cmd(inst, user), done)

        dialogs.ask_reset_password(self, inst, username, chosen)

    def edit_ssh_options(self, inst: Instance):
        def save(settings):
            self.config.set_ssh_settings(inst.key, settings)
            self.config.save()

        dialogs.edit_ssh_options(self, inst, self.config.ssh_settings(inst.key), save)

    def open_mosaic(self, title: str, instances: list[Instance]):
        if not instances:
            self.toast("No hay VMs Linux en ejecución para el mosaico")
            return
        page = MosaicPage(title, instances, self.config.pref("terminal_font_size"),
                          {i.key: self.config.ssh_settings(i.key) for i in instances})
        self._add_tab(page, title, "view-grid-symbolic",
                      tooltip=", ".join(i.name for i in instances))

    def forget_credentials(self, inst: Instance):
        secrets.clear(inst.key)
        self.toast(f"Credenciales de {inst.name} olvidadas")

    def instance_action(self, inst: Instance, action: str, then=None):
        label, progress = ACTION_TEXT[action]

        def run():
            self.toast(f"{progress} {inst.name}…")

            def done(_out, err):
                if err:
                    self.toast(f"No se pudo {label.lower()} {inst.name}: {err}")
                    return
                if then:
                    then()
                if action == "start":
                    self._wait_until_running(inst)
                GLib.timeout_add_seconds(5, lambda: self.sidebar.refresh(inst.project) and False)

            run_command_async(instance_action_cmd(inst, action), done)

        if action == "start":
            run()
        else:
            confirm(self, f"¿{label} {inst.name}?",
                    "Las sesiones abiertas con esta VM se cortarán.", label, run,
                    destructive=True)

    # --- sesiones -------------------------------------------------------------
    def open_session(self, inst: Instance):
        inst = self.sidebar.current(inst)
        if not inst.is_running:
            confirm(self, f"{inst.name} no está en ejecución",
                    "¿Quieres encenderla? Podrás conectarte cuando termine de arrancar.",
                    "Encender", lambda: self.instance_action(inst, "start"))
            return
        if inst.is_windows:
            # Una sola pestaña por VM: comparten el puerto local fijo.
            for open_page in self._pages():
                if isinstance(open_page, RdpPage) and open_page.inst.key == inst.key:
                    self.tab_view.set_selected_page(self.tab_view.get_page(open_page))
                    return
            page = RdpPage(inst, self.config)
            icon = "computer-symbolic"
        else:
            page = SshPage(inst, self.config.pref("terminal_font_size"),
                           **self.config.ssh_settings(inst.key))
            icon = "utilities-terminal-symbolic"
        self._add_tab(page, inst.name, icon, tooltip=f"{inst.name} · {inst.project}")

    def _add_tab(self, page, title: str, icon: str, tooltip: str | None = None):
        tab = self.tab_view.append(page)
        tab.set_title(title)
        tab.set_tooltip(GLib.markup_escape_text(tooltip or title))
        tab.set_icon(Gio.ThemedIcon.new(icon))
        tab.set_indicator_activatable(False)

        state = {"was_connected": False}

        def on_state(p, connected, prev=page.on_state_changed):
            really = getattr(p, "is_connected", connected)
            if state["was_connected"] and not really and not getattr(p, "_closed", False) \
                    and getattr(p, "notify_on_exit", True):
                self.notify("Sesión terminada", f"Se cerró la sesión con {title}")
            state["was_connected"] = really
            tab.set_loading(False)
            kind = "running" if really else "transition" if connected else "stopped"
            tab.set_indicator_icon(dot_icon(kind))
            tab.set_indicator_tooltip({"running": "Conectado", "transition": "Conectando",
                                       "stopped": "Desconectado"}[kind])
            if prev:
                prev(p, connected)

        page.on_state_changed = on_state
        tab.set_loading(True)
        self.tab_view.set_selected_page(tab)
        page.connect_session()

    def _close_current_tab(self):
        page = self.tab_view.get_selected_page()
        if page:
            self.tab_view.close_page(page)

    def _on_close_page(self, view, tab):
        tab.get_child().close()
        view.close_page_finish(tab, True)
        return True

    def _pages(self):
        return [self.tab_view.get_nth_page(i).get_child()
                for i in range(self.tab_view.get_n_pages())]

    def _on_close_request(self, _win):
        count = self.tab_view.get_n_pages()
        if self._shut_down or not (count or self._operations):
            self.shutdown_sessions()
            return False
        if self._close_dialog_open:
            return True
        self._close_dialog_open = True
        heading, body = quit_warning(count, self._operations)
        dialog = Adw.AlertDialog(heading=heading, body=body)
        dialog.add_response("cancel", "Cancelar")
        dialog.add_response("quit", "Salir")
        dialog.set_response_appearance("quit", Adw.ResponseAppearance.DESTRUCTIVE)
        dialog.set_default_response("quit")
        dialog.set_close_response("cancel")

        def on_response(_d, response):
            self._close_dialog_open = False
            if response == "quit":
                self.shutdown_sessions()
                self.close()

        dialog.connect("response", on_response)
        dialog.present(self)
        return True

    def shutdown_sessions(self):
        """Cierra todas las sesiones y guarda cuáles había. Idempotente."""
        if self._shut_down:
            return
        self._shut_down = True
        if self._refresh_timer:
            GLib.source_remove(self._refresh_timer)
            self._refresh_timer = 0
        pages = self._pages()
        sessions = [p.inst for p in pages if isinstance(p, (SshPage, RdpPage))]
        for page in pages:  # primero cerrar: que nada sobreviva a la app
            try:
                page.close()
            except Exception:  # noqa: BLE001
                pass
        terminate_all()
        try:
            self.config.set_last_sessions(sessions)
            self.config.save()
        except OSError:
            pass

    def inventory_changed(self):
        """La barra lateral cargó VMs o cambió favoritos/grupos."""
        if hasattr(self, "empty"):
            self.empty.rebuild()

    # --- restaurar sesiones ---------------------------------------------------
    def _offer_restore(self):
        sessions = self.config.last_sessions()
        mode = self.config.pref("restore_sessions")
        if not sessions or mode == "never":
            return
        if mode == "always":
            GLib.idle_add(lambda: self.restore_sessions() and False)
        # En «Preguntar», Conexión rápida ya las muestra con «Restaurar todas».

    def restore_sessions(self):
        open_keys = {p.inst.key for p in self._pages() if isinstance(p, (SshPage, RdpPage))}
        for inst in self.config.last_sessions():
            if inst.key not in open_keys:
                self.open_session(inst)

    # --- actualización automática -----------------------------------------------
    def schedule_auto_refresh(self):
        if self._refresh_timer:
            GLib.source_remove(self._refresh_timer)
            self._refresh_timer = 0
        minutes = self.config.pref("auto_refresh_minutes")
        if minutes:
            def tick():
                self.sidebar.refresh()
                return True

            self._refresh_timer = GLib.timeout_add_seconds(int(minutes * 60), tick)

    # --- preferencias y ayuda ---------------------------------------------------
    def show_preferences(self):
        def changed():
            self.schedule_auto_refresh()
            size = self.config.pref("terminal_font_size")
            for page in self._pages():
                if hasattr(page, "set_font_size"):
                    page.set_font_size(size)

        dialogs.edit_preferences(self, self.config, changed)

    def show_shortcuts(self):
        dialog = Adw.AlertDialog(heading="Atajos de teclado")
        group = Adw.PreferencesGroup()
        for keys, text in (("Ctrl+N", "Añadir proyectos"), ("Ctrl+F", "Buscar"),
                           ("F5", "Actualizar la lista"), ("Ctrl+W", "Cerrar pestaña"),
                           ("F9", "Mostrar u ocultar la barra lateral"),
                           ("Ctrl+,", "Preferencias"),
                           ("Ctrl+Shift+C / V", "Copiar / pegar en la terminal"),
                           ("Ctrl+clic", "Abrir enlace en la terminal")):
            row = Adw.ActionRow(title=text)
            label = Gtk.Label(label=keys)
            label.add_css_class("dim-label")
            row.add_suffix(label)
            group.add(row)
        dialog.set_extra_child(group)
        dialog.add_response("close", "Cerrar")
        dialog.present(self)

    def show_about(self):
        Adw.AboutDialog(
            application_name="IAP Deck", application_icon="network-wired-symbolic",
            version="0.3.0", license_type=Gtk.License.APACHE_2_0,
            comments="Conexiones SSH y RDP a VMs de Google Cloud mediante IAP.",
            website="https://github.com/bgzhangg/iap-desktop-fedora",
        ).present(self)

