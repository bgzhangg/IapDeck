"""Barra lateral: favoritos, grupos y proyectos → VMs."""

from __future__ import annotations

import json

from gi.repository import Adw, Gtk, Pango

from ..commands import list_instances_cmd
from ..config import Config
from ..errors import is_auth_error
from ..model import Instance, parse_instances
from ..projects import CloudProject, CloudTree, build_groups
from .async_util import run_command_async
from .dialogs import confirm
from .widgets import menu_button, status_dot

STATUS_LABELS = {
    "RUNNING": "En ejecución",
    "TERMINATED": "Detenida",
    "STOPPED": "Detenida",
    "STOPPING": "Deteniéndose",
    "PROVISIONING": "Aprovisionando",
    "STAGING": "Iniciando",
    "SUSPENDED": "Suspendida",
    "SUSPENDING": "Suspendiéndose",
    "REPAIRING": "Reparando",
}


class InstanceRow(Adw.ActionRow):
    """Fila de una VM. `group` indica que la fila está dentro de ese grupo."""

    def __init__(self, inst: Instance, sidebar: "Sidebar", group: str | None = None,
                 show_project: bool = False, show_star: bool = True):
        super().__init__(activatable=True)
        self.inst = inst
        host, config = sidebar.host, sidebar.config
        status = STATUS_LABELS.get(inst.status, inst.status.capitalize())
        self.set_title(inst.name)
        self.set_title_lines(1)
        where = inst.project if show_project else inst.zone
        self.set_subtitle(" · ".join(p for p in (where, inst.internal_ip) if p))
        self.set_subtitle_lines(1)
        self.set_tooltip_text(f"{inst.name} · {status}\n{inst.project} · {inst.zone} · "
                              f"{'Windows' if inst.is_windows else 'Linux'}")

        prefix = Gtk.Box(spacing=10, valign=Gtk.Align.CENTER)
        prefix.append(status_dot(inst.state_kind, status))
        icon = Gtk.Image.new_from_icon_name(
            "computer-symbolic" if inst.is_windows else "utilities-terminal-symbolic")
        icon.add_css_class("dim-label")
        prefix.append(icon)
        self.add_prefix(prefix)
        if not inst.is_running:
            self.add_css_class("dim-label")

        favorite = config.is_favorite(inst.key)
        if favorite and show_star:
            star = Gtk.Image.new_from_icon_name("starred-symbolic")
            star.set_tooltip_text("Favorito")
            star.add_css_class("dim-label")
            self.add_suffix(star)

        running = {"sensitive": inst.is_running}
        items = [
            ("Conectar", lambda: host.open_session(inst), {}),
            None,
            ("Quitar de favoritos" if favorite else "Añadir a favoritos",
             lambda: sidebar.set_favorite(inst, not favorite), {}),
            ("Añadir a un grupo…", lambda: host.ask_group(inst), {}),
        ]
        if group:
            items.append((f"Quitar del grupo «{group}»",
                          lambda: sidebar.remove_from_group(group, inst), {}))
        items.append(None)
        if inst.is_windows:
            items += [
                ("Opciones de RDP…", lambda: host.edit_rdp_options(inst), {}),
                ("Restablecer contraseña…", lambda: host.reset_windows_password(inst), running),
                ("Olvidar credenciales", lambda: host.forget_credentials(inst), {}),
            ]
        else:
            items += [
                ("Opciones de SSH…", lambda: host.edit_ssh_options(inst), {}),
                ("Subir archivos…", lambda: host.upload_files(inst), running),
                ("Descargar…", lambda: host.download_file(inst), running),
            ]
        items += [
            ("Abrir túnel a un puerto…", lambda: host.open_tunnel(inst), running),
            ("Ver puerto serie", lambda: host.show_serial(inst), {}),
            None,
            ("Encender", lambda: host.instance_action(inst, "start"),
             {"sensitive": not inst.is_running}),
            ("Reiniciar", lambda: host.instance_action(inst, "reset"), running),
            ("Apagar", lambda: host.instance_action(inst, "stop"),
             {"sensitive": inst.is_running, "destructive": True}),
        ]
        self.add_suffix(menu_button(items))
        self.connect("activated", lambda _r: host.open_session(inst))

    def matches(self, text: str) -> bool:
        return not text or text in self.inst.name.lower() or \
            text in (self.inst.internal_ip or "") or text in self.inst.zone


class SectionRow(Adw.ExpanderRow):
    """Base para filas desplegables con VMs (proyectos, grupos, favoritos)."""

    def __init__(self, title: str, expanded: bool = True):
        # Los títulos son nombres (de proyectos, de grupos), no marcado: pueden llevar «&».
        super().__init__(use_markup=False, expanded=expanded)
        self.set_title(title)
        # Lo que eligió el usuario; la búsqueda despliega filas sin cambiarlo.
        self.user_expanded = expanded
        self.filtering = False
        self.connect("notify::expanded", self._on_expanded)
        self.instance_rows: list[InstanceRow] = []
        self._placeholder: Adw.ActionRow | None = None

    def clear(self):
        for row in self.instance_rows:
            self.remove(row)
        self.instance_rows.clear()
        if self._placeholder:
            self.remove(self._placeholder)
            self._placeholder = None

    def set_placeholder(self, text: str, error: bool = False, action=None):
        """`action` = (etiqueta, callback): añade un botón a la fila."""
        self._placeholder = Adw.ActionRow(use_markup=False, title=text, title_lines=4)
        if error:
            icon = Gtk.Image.new_from_icon_name("dialog-warning-symbolic")
            icon.add_css_class("warning")
            self._placeholder.add_prefix(icon)
        if action:
            label, callback = action
            btn = Gtk.Button(label=label, valign=Gtk.Align.CENTER)
            btn.add_css_class("suggested-action")
            btn.connect("clicked", lambda _b: callback())
            self._placeholder.add_suffix(btn)
        else:
            self._placeholder.add_css_class("dim-label")
        self.add_row(self._placeholder)

    def add_instance_row(self, row: InstanceRow):
        self.instance_rows.append(row)
        self.add_row(row)

    def _on_expanded(self, *_a):
        if not self.filtering:
            self.user_expanded = self.get_expanded()
            self.expansion_changed(self.user_expanded)

    def expansion_changed(self, expanded: bool):
        """El usuario plegó o desplegó la fila."""

    def matches_title(self, text: str) -> bool:
        return text in self.get_title().lower()

    def apply_filter(self, text: str, show_all: bool = False) -> bool:
        """Muestra solo las VMs que coinciden (todas si coincide el título o `show_all`)."""
        self.filtering = bool(text)
        everything = show_all or not text or self.matches_title(text)
        visible = 0
        for row in self.instance_rows:
            show = everything or row.matches(text)
            row.set_visible(show)
            visible += show
        self.set_visible(everything or visible > 0)
        if not text:
            self.set_expanded(self.user_expanded)
        elif visible and not everything:
            self.set_expanded(True)
        return self.get_visible()


class ProjectRow(SectionRow):
    def __init__(self, project: str, sidebar: "Sidebar"):
        self.sidebar = sidebar
        self.project = project
        self.display_name = project
        self.status_text = ""
        super().__init__(project, expanded=not sidebar.config.is_project_collapsed(project))
        self.instances: list[Instance] = []
        self.loading = False
        self._generation = 0  # las respuestas de una cuenta anterior se descartan

        self.spinner = Adw.Spinner(visible=False)
        self.add_suffix(self.spinner)
        self.add_suffix(menu_button([
            ("Actualizar", self.load, {}),
            None,
            ("Quitar proyecto…", lambda: confirm(
                self.get_root(), f"¿Quitar {project}?",
                "Deja de aparecer en la barra lateral. No se toca nada en Google Cloud.",
                "Quitar", lambda: sidebar.remove_project(project), destructive=True),
             {"destructive": True}),
        ], tooltip="Acciones del proyecto"))

    def set_cloud_project(self, project: CloudProject):
        """Nombre visible del proyecto, cuando se conoce."""
        self.display_name = project.name
        self.set_title(project.name)
        self.set_status(self.status_text)

    def set_status(self, text: str):
        self.status_text = text
        named = self.display_name != self.project
        self.set_subtitle(" · ".join(p for p in (self.project if named else "", text) if p))

    def expansion_changed(self, expanded: bool):
        self.sidebar.config.set_project_collapsed(self.project, not expanded)
        self.sidebar.config.save()

    def matches_title(self, text: str) -> bool:
        return text in self.display_name.lower() or text in self.project.lower()

    def load(self):
        if self.loading:
            return
        self.loading = True
        self.spinner.set_visible(True)
        if not self.instances:
            self.set_status("Cargando…")
        generation = self._generation
        run_command_async(list_instances_cmd(self.project),
                          lambda out, err: self._on_loaded(generation, out, err))

    def reload_for_new_account(self):
        """Carga de nuevo aunque haya otra carga en curso, que era de la cuenta anterior."""
        self._generation += 1
        self.loading = False
        self.load()

    def _on_loaded(self, generation, stdout, error):
        if generation != self._generation:
            return
        self.loading = False
        if self.sidebar.project_rows.get(self.project) is not self:
            return  # el proyecto se quitó mientras cargaba
        self.spinner.set_visible(False)
        if error:
            self.instances = []
            self.clear()
            if is_auth_error(str(error)):
                self.set_status("Sesión de gcloud caducada")
                self.set_placeholder("Hay que volver a iniciar sesión en gcloud", error=True,
                                     action=("Iniciar sesión", self.sidebar.host.reauthenticate))
                self.sidebar.host.auth_expired(str(error))
            else:
                self.set_status("Error")
                self.set_placeholder(str(error), error=True)
            self.sidebar.instances_changed(self.project, [])
            return
        try:
            self.instances = parse_instances(self.project, json.loads(stdout or "[]"))
        except ValueError as exc:
            self.instances = []
            self.clear()
            self.set_status("Error")
            self.set_placeholder(f"Respuesta inválida de gcloud: {exc}", error=True)
            return
        self.populate()
        self.sidebar.instances_changed(self.project, self.instances)

    def populate(self):
        self.clear()
        running = sum(i.is_running for i in self.instances)
        self.set_status(f"{len(self.instances)} VMs · {running} en ejecución")
        if not self.instances:
            self.set_placeholder("No hay VMs en este proyecto")
        for inst in self.instances:
            self.add_instance_row(InstanceRow(inst, self.sidebar))
        self.sidebar.filter_projects()


class OrganizationSection(Gtk.Box):
    """Una organización: cabecera que se pliega con un clic y sus proyectos."""

    def __init__(self, group_id: str, title: str, count: int, sidebar: "Sidebar"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.group_id = group_id
        self.title = title
        self.sidebar = sidebar
        self.rows: list[ProjectRow] = []

        self.arrow = Gtk.Image()
        label = Gtk.Label(label=title, xalign=0, hexpand=True, ellipsize=Pango.EllipsizeMode.MIDDLE)
        number = Gtk.Label(label=str(count))
        number.add_css_class("dim-label")
        head = Gtk.Box(spacing=8)
        for widget in (self.arrow, label, number):
            head.append(widget)
        self.button = Gtk.Button(child=head, margin_start=12, margin_end=12)
        self.button.add_css_class("flat")
        self.button.add_css_class("org-header")
        self.button.connect("clicked", lambda _b: self._toggle())
        self.append(self.button)

        self.list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE, margin_start=12,
                                margin_end=12, margin_bottom=12, valign=Gtk.Align.START)
        self.list.add_css_class("boxed-list")
        self.revealer = Gtk.Revealer(child=self.list)
        self.append(self.revealer)
        self.update()

    def add_row(self, row: ProjectRow):
        self.rows.append(row)
        self.list.append(row)

    def release_rows(self):
        for row in self.rows:
            self.list.remove(row)
        self.rows.clear()

    def _toggle(self):
        if self.sidebar.filter_text:
            return  # mientras se busca, todo está desplegado
        config = self.sidebar.config
        config.set_group_collapsed(self.group_id, not config.is_group_collapsed(self.group_id))
        config.save()
        self.update()

    def update(self):
        opened = bool(self.sidebar.filter_text) or \
            not self.sidebar.config.is_group_collapsed(self.group_id)
        self.revealer.set_reveal_child(opened)
        self.arrow.set_from_icon_name("pan-down-symbolic" if opened else "pan-end-symbolic")
        self.button.set_tooltip_text("Plegar" if opened else "Desplegar")

    def apply_filter(self, text: str):
        whole = not text or text in self.title.lower()
        shown = [row.apply_filter(text, show_all=whole) for row in self.rows]
        self.set_visible(any(shown))
        self.update()


class Sidebar(Gtk.Box):
    """`host` es la ventana: open_session, instance_action, forget_credentials,
    edit_rdp_options, ask_group, add_project, toast."""

    def __init__(self, config: Config, host):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.config = config
        self.host = host
        self.filter_text = ""
        self.instances: dict[str, Instance] = {}
        self.project_rows: dict[str, ProjectRow] = {}
        self.section_rows: list[SectionRow] = []
        self._section_expanded: dict[str, bool] = {}
        self.tree = CloudTree()
        self.organizations: list[OrganizationSection] = []

        self.search = Gtk.SearchEntry(placeholder_text="Buscar organización, proyecto o VM…",
                                      margin_start=12, margin_end=12, margin_top=6,
                                      margin_bottom=6)
        self.search.connect("search-changed", self._on_search)
        self.append(self.search)

        def boxed_list():
            lb = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE, margin_start=12,
                             margin_end=12, margin_bottom=12, valign=Gtk.Align.START)
            lb.add_css_class("boxed-list")
            return lb

        self.sections = boxed_list()
        self.list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

        self.empty = Adw.StatusPage(
            icon_name="folder-remote-symbolic", title="Sin proyectos",
            description="Elige los proyectos de tus organizaciones que quieres tener a mano.",
            vexpand=True)
        self.empty.add_css_class("compact")
        add = Gtk.Button(label="Añadir proyectos", halign=Gtk.Align.CENTER)
        add.add_css_class("pill")
        add.add_css_class("suggested-action")
        add.connect("clicked", lambda _b: host.add_project())
        self.empty.set_child(add)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.append(self.sections)
        box.append(self.list)
        box.append(self.empty)
        self.append(Gtk.ScrolledWindow(child=box, vexpand=True,
                                       hscrollbar_policy=Gtk.PolicyType.NEVER))

        for project in config.projects:
            self._add_row(project)
        self._arrange()
        self.rebuild_sections(repopulate_projects=False)

    # --- proyectos ------------------------------------------------------------
    def _update_empty(self):
        has = bool(self.project_rows)
        self.empty.set_visible(not has)
        self.list.set_visible(has)

    def _add_row(self, project: str):
        row = ProjectRow(project, self)
        self.project_rows[project] = row
        row.load()

    def _arrange(self):
        """Coloca cada proyecto en su organización."""
        for section in self.organizations:
            section.release_rows()
            self.list.remove(section)
        self.organizations.clear()
        for group in build_groups(self.tree, list(self.project_rows)):
            section = OrganizationSection(group.id, group.title, len(group.projects), self)
            for project in group.projects:
                row = self.project_rows[project.id]
                row.set_cloud_project(project)
                section.add_row(row)
            self.organizations.append(section)
            self.list.append(section)
        self._update_empty()
        self.filter_projects()

    def set_tree(self, tree: CloudTree):
        self.tree = tree
        self._arrange()

    def set_all_collapsed(self, collapsed: bool):
        for section in self.organizations:
            self.config.set_group_collapsed(section.group_id, collapsed)
            section.update()
        self.config.save()

    def add_projects(self, projects: list[str]):
        new = [p.strip() for p in projects]
        new = [p for p in dict.fromkeys(new) if p and p not in self.project_rows]
        if not new:
            return
        for project in new:
            self.config.add_project(project)
            self._add_row(project)
        self.config.save()
        self._arrange()

    def remove_project(self, project: str):
        self.project_rows.pop(project, None)
        self.config.remove_project(project)
        self.config.set_project_collapsed(project, False)
        self.config.save()
        self._arrange()
        self.instances_changed(project, [])

    def refresh(self, project: str | None = None):
        for name, row in self.project_rows.items():
            if project is None or name == project:
                row.load()

    def account_changed(self):
        for row in self.project_rows.values():
            row.reload_for_new_account()

    def instances_changed(self, project: str, instances: list[Instance]):
        self.instances = {k: v for k, v in self.instances.items() if v.project != project}
        self.instances.update({i.key: i for i in instances})
        self.rebuild_sections(repopulate_projects=False)

    def current(self, inst: Instance) -> Instance:
        """Versión más reciente conocida de la VM (estado actualizado)."""
        return self.instances.get(inst.key, inst)

    # --- favoritos y grupos -------------------------------------------------------
    def _remember_expanded(self):
        for row in self.section_rows:
            self._section_expanded[row.get_title()] = row.user_expanded

    def rebuild_sections(self, repopulate_projects: bool = True):
        self._remember_expanded()
        for row in self.section_rows:
            self.sections.remove(row)
        self.section_rows.clear()

        favorites = [self.instances[k] for k in self.config.favorites if k in self.instances]
        if favorites:
            row = SectionRow("Favoritos", self._section_expanded.get("Favoritos", True))
            row.add_prefix(Gtk.Image.new_from_icon_name("starred-symbolic"))
            for inst in favorites:
                row.add_instance_row(InstanceRow(inst, self, show_project=True, show_star=False))
            self._add_section(row)

        for name, keys in sorted(self.config.groups.items(), key=lambda g: g[0].lower()):
            row = SectionRow(name, self._section_expanded.get(name, True))
            row.add_prefix(Gtk.Image.new_from_icon_name("folder-symbolic"))
            known = [self.instances[k] for k in keys if k in self.instances]
            row.set_subtitle(f"{len(keys)} VMs")
            row.add_suffix(menu_button([
                ("Conectar a todas", lambda n=name: self.connect_group(n), {}),
                ("Abrir en mosaico", lambda n=name: self.mosaic_group(n), {}),
                None,
                ("Eliminar grupo…", lambda n=name: confirm(
                    self.get_root(), f"¿Eliminar el grupo «{n}»?",
                    "Las VMs no se tocan; solo se quita la agrupación.", "Eliminar",
                    lambda: self.delete_group(n), destructive=True),
                 {"destructive": True}),
            ], tooltip="Acciones del grupo"))
            for inst in known:
                row.add_instance_row(InstanceRow(inst, self, group=name, show_project=True))
            if len(known) < len(keys):
                row.set_placeholder(f"{len(keys) - len(known)} VMs aún no cargadas "
                                    "o de proyectos no añadidos")
            self._add_section(row)

        self.sections.set_visible(bool(self.section_rows))
        if hasattr(self.host, "inventory_changed"):
            self.host.inventory_changed()
        if not repopulate_projects:
            return
        # Las filas de proyecto también muestran la estrella de favorito.
        for prow in self.project_rows.values():
            if prow.instances and not prow.loading:
                prow.populate()

    def _add_section(self, row: SectionRow):
        self.section_rows.append(row)
        self.sections.append(row)
        row.apply_filter(self.filter_text)

    def set_favorite(self, inst: Instance, favorite: bool):
        self.config.set_favorite(inst.key, favorite)
        self.config.save()
        self.rebuild_sections()

    def add_to_group(self, group: str, inst: Instance):
        self.config.add_to_group(group, inst.key)
        self.config.save()
        self.rebuild_sections()

    def remove_from_group(self, group: str, inst: Instance):
        self.config.remove_from_group(group, inst.key)
        self.config.save()
        self.rebuild_sections()

    def delete_group(self, group: str):
        self.config.delete_group(group)
        self.config.save()
        self.rebuild_sections()

    def connect_group(self, group: str):
        keys = self.config.groups.get(group, [])
        targets = [self.instances[k] for k in keys if k in self.instances]
        running = [i for i in targets if i.is_running]
        for inst in running:
            self.host.open_session(inst)
        skipped = len(keys) - len(running)
        if skipped:
            self.host.toast(f"{skipped} VMs del grupo «{group}» no están en ejecución o no se han cargado")

    def mosaic_group(self, group: str):
        keys = self.config.groups.get(group, [])
        targets = [self.instances[k] for k in keys
                   if k in self.instances and self.instances[k].is_running
                   and not self.instances[k].is_windows]
        self.host.open_mosaic(f"Mosaico · {group}", targets)

    # --- búsqueda -------------------------------------------------------------
    def focus_search(self):
        self.search.grab_focus()

    def _on_search(self, entry):
        self.filter_text = entry.get_text().strip().lower()
        for row in self.section_rows:
            row.apply_filter(self.filter_text)
        self.filter_projects()

    def filter_projects(self):
        for section in self.organizations:
            section.apply_filter(self.filter_text)
