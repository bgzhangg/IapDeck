import AppKit
import IAPDeckCore
import SwiftUI

public struct IAPDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    public init() {}

    public var body: some Scene {
        Window("IAP Deck", id: "main") {
            ContentView(model: appDelegate.model)
                .background(WindowCloseGuard { appDelegate.confirmCloseWindow() })
        }
        .defaultSize(width: 1100, height: 700)
        .commands { AppCommands(model: appDelegate.model) }

        Settings {
            SettingsView(model: appDelegate.model)
        }
    }
}

@MainActor
struct AppCommands: SwiftUI.Commands {
    let model: AppModel

    var body: some SwiftUI.Commands {
        SidebarCommands()
        CommandGroup(replacing: .newItem) {
            Button("Añadir proyectos…") { model.showAddProject = true }
                .keyboardShortcut("n")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Cerrar pestaña") { closeTabOrWindow() }
                .keyboardShortcut("w")
            Button("Cerrar ventana") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        }
        CommandGroup(after: .sidebar) {
            Button("Plegar todas las organizaciones") { model.setAllGroupsCollapsed(true) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .control])
            Button("Desplegar todas las organizaciones") { model.setAllGroupsCollapsed(false) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .control])
        }
        CommandGroup(after: .textEditing) {
            Button("Buscar") { model.searchFocusRequest += 1 }
                .keyboardShortcut("f")
        }
        CommandMenu("Sesiones") {
            Button("Actualizar") { Task { await model.reloadAll() } }
                .keyboardShortcut("r")
            Divider()
            Button("Pestaña siguiente") { model.selectNextSession() }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Pestaña anterior") { model.selectPreviousSession() }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
        }
    }

    /// ⌘W cierra la pestaña activa; sin pestañas (o en otra ventana) cierra la ventana.
    private func closeTabOrWindow() {
        let key = NSApp.keyWindow
        if key != nil, key === WindowCloseGuard.mainWindow, let id = model.selectedSessionID {
            model.closeSession(id)
        } else {
            key?.performClose(nil)
        }
    }
}
