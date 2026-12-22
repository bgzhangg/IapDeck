"""Explorador para añadir proyectos: todo lo que ve la cuenta, por organización."""

from __future__ import annotations

from typing import Callable

from gi.repository import Adw, GLib, Gtk, Pango

from ..projects import CloudTree, build_groups, filter_groups


class ProjectBrowser(Adw.Dialog):
    """`on_add(ids)` recibe los proyectos elegidos. La ventana llama a `show_loading`,
    `show_error` o `set_tree` según va la carga."""

    def __init__(self, added: list[str], on_add: Callable[[list[str]], None],
                 on_retry: Callable[[], None], on_login: Callable[[], None]):
        super().__init__(title="Añadir proyectos", content_width=520, content_height=600)
        self.added = set(added)
        self.on_add = on_add
        self.chosen: set[str] = set()
        self.tree = CloudTree()

        self.add_btn = Gtk.Button(label="Añadir", sensitive=False)
        self.add_btn.add_css_class("suggested-action")
        self.add_btn.connect("clicked", lambda _b: self._add())
        header = Adw.HeaderBar()
        header.pack_end(self.add_btn)

        self.search = Gtk.SearchEntry(placeholder_text="Buscar organización o proyecto…",
                                      margin_start=12, margin_end=12, margin_bottom=6)
        self.search.connect("search-changed", lambda _e: self._rebuild())

        self.list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18, margin_start=12,
                            margin_end=12, margin_top=6, margin_bottom=12)
        self.loading = Adw.StatusPage(title="Cargando proyectos…", child=Adw.Spinner())
        self.loading.add_css_class("compact")
        self.message = Adw.StatusPage()
        self.message.add_css_class("compact")
        buttons = Gtk.Box(spacing=12, halign=Gtk.Align.CENTER)
        self.retry_btn = Gtk.Button(label="Reintentar")
        self.retry_btn.connect("clicked", lambda _b: on_retry())
        self.login_btn = Gtk.Button(label="Iniciar sesión")
        self.login_btn.add_css_class("suggested-action")
        self.login_btn.connect("clicked", lambda _b: (self.close(), on_login()))
        buttons.append(self.retry_btn)
        buttons.append(self.login_btn)
        self.message.set_child(buttons)

        self.stack = Gtk.Stack(vexpand=True)
        self.stack.add_named(self.loading, "loading")
        self.stack.add_named(self.message, "message")
        self.stack.add_named(Gtk.ScrolledWindow(child=self.list,
                                                hscrollbar_policy=Gtk.PolicyType.NEVER), "list")

        self.manual = Adw.EntryRow(title="Otro proyecto, por su ID")
        self.manual.set_tooltip_text("Para proyectos que tu cuenta no lista, por ejemplo si solo "
                                     "tienes permisos de Compute Engine")
        self.manual.connect("changed", lambda _e: self._update_button())
        self.manual.connect("entry-activated", lambda _e: self._add())
        manual_group = Adw.PreferencesGroup(margin_start=12, margin_end=12, margin_top=6,
                                            margin_bottom=12)
        manual_group.add(self.manual)

        view = Adw.ToolbarView(content=self.stack)
        view.add_top_bar(header)
        view.add_top_bar(self.search)
        view.add_bottom_bar(manual_group)
        self.set_child(view)

    # --- estados ---------------------------------------------------------------
    def show_loading(self):
        self.stack.set_visible_child_name("loading")

    def _show_message(self, icon: str, title: str, text: str = "", retry=False, login=False):
        self.message.set_icon_name(icon)
        self.message.set_title(title)
        self.message.set_description(GLib.markup_escape_text(text))
        self.retry_btn.set_visible(retry)
        self.login_btn.set_visible(login)
        self.stack.set_visible_child_name("message")

    def show_error(self, text: str, auth: bool):
        self._show_message("dialog-warning-symbolic", "No se pudieron cargar los proyectos", text,
                           retry=True, login=auth)

    def set_tree(self, tree: CloudTree):
        self.tree = tree
        self._rebuild()

    # --- lista -------------------------------------------------------------------
    def _rebuild(self):
        while child := self.list.get_first_child():
            self.list.remove(child)
        groups = build_groups(self.tree)
        shown = filter_groups(groups, self.search.get_text())
        for group in shown:
            box = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
            box.add_css_class("boxed-list")
            for project in group.projects:
                box.append(self._row(project))
            section = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            title = Gtk.Label(label=group.title, xalign=0,
                              ellipsize=Pango.EllipsizeMode.END)
            title.add_css_class("heading")
            section.append(title)
            section.append(box)
            self.list.append(section)
        if shown:
            self.stack.set_visible_child_name("list")
        elif groups:
            self._show_message("system-search-symbolic", "Sin resultados")
        else:
            self._show_message("folder-remote-symbolic", "Sin proyectos",
                               "Tu cuenta no ve ningún proyecto. Puedes escribir su ID abajo.",
                               retry=True)

    def _row(self, project) -> Adw.ActionRow:
        added = project.id in self.added
        row = Adw.ActionRow(use_markup=False, title_lines=1, subtitle_lines=1)
        row.set_title(project.name)
        if project.name != project.id:
            row.set_subtitle(project.id)
        check = Gtk.CheckButton(active=added or project.id in self.chosen,
                                valign=Gtk.Align.CENTER)
        check.connect("toggled", lambda c: self._toggle(project.id, c.get_active()))
        row.add_prefix(check)
        row.set_activatable_widget(check)
        if added:
            row.set_sensitive(False)
            label = Gtk.Label(label="Añadido")
            label.add_css_class("dim-label")
            row.add_suffix(label)
        return row

    def _toggle(self, project: str, on: bool):
        (self.chosen.add if on else self.chosen.discard)(project)
        self._update_button()

    def selection(self) -> list[str]:
        manual = self.manual.get_text().strip()
        extra = {manual} if manual and manual not in self.added else set()
        return sorted(self.chosen | extra)

    def _update_button(self):
        count = len(self.selection())
        self.add_btn.set_sensitive(count > 0)
        self.add_btn.set_label(f"Añadir ({count})" if count > 1 else "Añadir")

    def _add(self):
        ids = self.selection()
        if ids:
            self.on_add(ids)
            self.close()
