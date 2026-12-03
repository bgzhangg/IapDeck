"""Barra lateral: proyectos → VMs."""

from __future__ import annotations

import json
from typing import Callable

from gi.repository import Adw, Gtk

from ..commands import list_instances_cmd
from ..config import Config
from ..model import Instance, parse_instances
from .async_util import run_command_async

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
    def __init__(self, inst: Instance, sidebar: "Sidebar"):
        super().__init__(activatable=True)
        self.inst = inst
        self.set_title(inst.name)
        self.set_title_lines(1)
        parts = [STATUS_LABELS.get(inst.status, inst.status.capitalize()), inst.zone]
        if inst.internal_ip:
            parts.append(inst.internal_ip)
        self.set_subtitle(" · ".join(parts))
        self.set_subtitle_lines(1)
        self.set_tooltip_text(f"{inst.name} ({'Windows' if inst.is_windows else 'Linux'})")

        icon = Gtk.Image.new_from_icon_name(
            "computer-symbolic" if inst.is_windows else "utilities-terminal-symbolic")
        if not inst.is_running:
            icon.add_css_class("dim-label")
            self.add_css_class("dim-label")
        self.add_prefix(icon)

        menu = Gtk.MenuButton(icon_name="view-more-symbolic", valign=Gtk.Align.CENTER,
                              tooltip_text="Acciones")
        menu.add_css_class("flat")
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        pop = Gtk.Popover(child=box)
        menu.set_popover(pop)

        def item(label, cb, *, destructive=False, sensitive=True):
            btn = Gtk.Button(label=label, sensitive=sensitive)
            btn.add_css_class("flat")
            if destructive:
                btn.add_css_class("error")
            btn.get_child().set_xalign(0)

            def on_click(_b):
                pop.popdown()
                cb(inst)

            btn.connect("clicked", on_click)
            box.append(btn)

        item("Conectar", sidebar.on_connect)
        item("Encender", lambda i: sidebar.on_action(i, "start"), sensitive=not inst.is_running)
        item("Reiniciar", lambda i: sidebar.on_action(i, "reset"), sensitive=inst.is_running)
        item("Apagar", lambda i: sidebar.on_action(i, "stop"),
             destructive=True, sensitive=inst.is_running)
        if inst.is_windows:
            item("Olvidar credenciales", sidebar.on_forget_credentials)
        self.add_suffix(menu)

        self.connect("activated", lambda _r: sidebar.on_connect(inst))

    def matches(self, text: str) -> bool:
        return not text or text in self.inst.name.lower() or \
            text in (self.inst.internal_ip or "") or text in self.inst.zone


class ProjectRow(Adw.ExpanderRow):
    def __init__(self, project: str, sidebar: "Sidebar"):
        super().__init__(title=project, expanded=True)
        self.project = project
        self.sidebar = sidebar
        self.instance_rows: list[InstanceRow] = []
        self._placeholder: Adw.ActionRow | None = None

        self.spinner = Adw.Spinner(visible=False)
        self.add_suffix(self.spinner)

        refresh = Gtk.Button(icon_name="view-refresh-symbolic", valign=Gtk.Align.CENTER,
                             tooltip_text="Actualizar")
        refresh.add_css_class("flat")
        refresh.connect("clicked", lambda _b: self.load())
        self.add_suffix(refresh)

        remove = Gtk.Button(icon_name="user-trash-symbolic", valign=Gtk.Align.CENTER,
                            tooltip_text="Quitar proyecto")
        remove.add_css_class("flat")
        remove.connect("clicked", lambda _b: sidebar.remove_project(project))
        self.add_suffix(remove)

    def _clear(self):
        for row in self.instance_rows:
            self.remove(row)
        self.instance_rows.clear()
        if self._placeholder:
            self.remove(self._placeholder)
            self._placeholder = None

    def _set_placeholder(self, text: str, error: bool = False):
        self._placeholder = Adw.ActionRow(title=text, title_lines=3)
        if error:
            self._placeholder.add_css_class("error")
            self._placeholder.add_prefix(Gtk.Image.new_from_icon_name("dialog-warning-symbolic"))
        else:
            self._placeholder.add_css_class("dim-label")
        self.add_row(self._placeholder)

    def load(self):
        self.spinner.set_visible(True)
        self.set_subtitle("Cargando…")
        run_command_async(list_instances_cmd(self.project), self._on_loaded)

    def _on_loaded(self, stdout, error):
        self.spinner.set_visible(False)
        self._clear()
        if error:
            self.set_subtitle("Error")
            self._set_placeholder(str(error), error=True)
            return
        try:
            instances = parse_instances(self.project, json.loads(stdout or "[]"))
        except ValueError as exc:
            self.set_subtitle("Error")
            self._set_placeholder(f"Respuesta inválida de gcloud: {exc}", error=True)
            return
        running = sum(i.is_running for i in instances)
        self.set_subtitle(f"{len(instances)} VMs · {running} en ejecución")
        if not instances:
            self._set_placeholder("No hay VMs en este proyecto")
        for inst in instances:
            row = InstanceRow(inst, self.sidebar)
            self.instance_rows.append(row)
            self.add_row(row)
        self.apply_filter(self.sidebar.filter_text)

    def apply_filter(self, text: str):
        visible = 0
        for row in self.instance_rows:
            show = row.matches(text)
            row.set_visible(show)
            visible += show
        self.set_visible(not text or visible > 0 or text in self.project.lower())
        if text and visible:
            self.set_expanded(True)


class Sidebar(Gtk.Box):
    def __init__(self, config: Config,
                 on_connect: Callable[[Instance], None],
                 on_action: Callable[[Instance, str], None],
                 on_forget_credentials: Callable[[Instance], None],
                 on_add_project: Callable[[], None]):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.config = config
        self.on_connect = on_connect
        self.on_action = on_action
        self.on_forget_credentials = on_forget_credentials
        self.filter_text = ""
        self.project_rows: dict[str, ProjectRow] = {}

        self.search = Gtk.SearchEntry(placeholder_text="Buscar VMs…",
                                      margin_start=12, margin_end=12, margin_top=6,
                                      margin_bottom=6)
        self.search.connect("search-changed", self._on_search)
        self.append(self.search)

        self.list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE,
                                margin_start=12, margin_end=12, margin_bottom=12,
                                valign=Gtk.Align.START)
        self.list.add_css_class("boxed-list")

        self.empty = Adw.StatusPage(
            icon_name="folder-remote-symbolic", title="Sin proyectos",
            description="Añade un proyecto de Google Cloud para ver sus VMs.",
            vexpand=True)
        self.empty.add_css_class("compact")
        add = Gtk.Button(label="Añadir proyecto", halign=Gtk.Align.CENTER)
        add.add_css_class("pill")
        add.add_css_class("suggested-action")
        add.connect("clicked", lambda _b: on_add_project())
        self.empty.set_child(add)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.append(self.list)
        box.append(self.empty)
        self.append(Gtk.ScrolledWindow(child=box, vexpand=True,
                                       hscrollbar_policy=Gtk.PolicyType.NEVER))

        for project in config.projects:
            self._add_row(project)
        self._update_empty()

    def _update_empty(self):
        has = bool(self.project_rows)
        self.empty.set_visible(not has)
        self.list.set_visible(has)

    def _add_row(self, project: str):
        row = ProjectRow(project, self)
        self.project_rows[project] = row
        self.list.append(row)
        row.load()

    def add_project(self, project: str):
        project = project.strip()
        if not project or project in self.project_rows:
            return
        self.config.add_project(project)
        self.config.save()
        self._add_row(project)
        self._update_empty()

    def remove_project(self, project: str):
        row = self.project_rows.pop(project, None)
        if row:
            self.list.remove(row)
        self.config.remove_project(project)
        self.config.save()
        self._update_empty()

    def refresh(self, project: str | None = None):
        for name, row in self.project_rows.items():
            if project is None or name == project:
                row.load()

    def focus_search(self):
        self.search.grab_focus()

    def _on_search(self, entry):
        self.filter_text = entry.get_text().strip().lower()
        for row in self.project_rows.values():
            row.apply_filter(self.filter_text)
