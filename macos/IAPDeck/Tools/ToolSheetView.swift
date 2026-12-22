import AppKit
import IAPDeckCore
import SwiftUI

/// Contenido de `AppModel.toolSheet`. Todas las hojas tienen ancho fijo (ver WindowLayoutTests).
struct ToolSheetView: View {
    let model: AppModel
    let sheet: ToolSheet

    var body: some View {
        content
            .padding(20)
            .frame(width: 440, alignment: .leading)
            // Con el ancho ya fijado, esto solo evita que los textos se corten.
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var content: some View {
        switch sheet {
        case .tunnel(let inst): TunnelSheet(model: model, instance: inst)
        case .rdpOptions(let inst): RdpOptionsSheet(model: model, instance: inst)
        case .sshOptions(let inst): SshOptionsSheet(model: model, instance: inst)
        case .resetPassword(let inst):
            TextSheet(title: "Restablecer contraseña en \(inst.name)",
                      message: "Se genera una contraseña nueva para el usuario de Windows que indiques. Si no existe, se crea como administrador.\n\nSi ya existe y cifró archivos con EFS, perderá el acceso a ellos.",
                      label: "Usuario", initial: model.config.rdpUser(inst.key).username, action: "Restablecer") { user in
                Task { await model.resetWindowsPassword(inst, username: user) }
            }
        case .newPassword(let inst, let username, let password, let saved):
            NewPasswordSheet(model: model, instance: inst, username: username, password: password, saved: saved)
        case .upload(let inst, let urls):
            TextSheet(title: "Subir a \(inst.name)",
                      message: urls.count == 1 ? "«\(urls[0].lastPathComponent)». ¿En qué carpeta de la VM?"
                                               : "\(urls.count) elementos. ¿En qué carpeta de la VM?",
                      label: "Carpeta remota", initial: "~/", action: "Subir") { dir in
                Task { await model.upload(urls, to: inst, remoteDir: dir) }
            }
        case .download(let inst):
            TextSheet(title: "Descargar de \(inst.name)", message: "Ruta del archivo o carpeta en la VM.",
                      label: "Ruta remota", initial: "~/", action: "Elegir destino…") { path in
                FilePanels.chooseFolder(prompt: "Descargar aquí") { folder in
                    Task { await model.download(path, from: inst, to: folder) }
                }
            }
        case .newGroup(let instances):
            TextSheet(title: "Grupo nuevo",
                      message: instances.count == 1 ? "Se añadirá \(instances[0].name)." : "Se añadirán \(instances.count) VMs.",
                      label: "Nombre", initial: "", action: "Crear") { name in
                model.addToGroup(name, instances)
            }
        }
    }
}

/// Botones Cancelar y aceptar de una hoja.
private struct SheetButtons: View {
    let action: String
    var disabled = false
    let perform: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Spacer()
            Button("Cancelar", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(action) {
                dismiss()
                perform()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(disabled)
        }
    }
}

/// Pide un texto (una ruta, un usuario, un nombre).
private struct TextSheet: View {
    let title: String
    let message: String
    let label: String
    let initial: String
    let action: String
    let perform: (String) -> Void
    @ViewState private var text = ""

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary)
            LabeledContent(label) {
                TextField(label, text: $text).labelsHidden()
            }
            SheetButtons(action: action, disabled: trimmed.isEmpty) { perform(trimmed) }
        }
        .onAppear { text = initial }
    }
}

private struct TunnelSheet: View {
    private static let services: [(name: String, port: Int)] = [
        ("SSH", 22), ("HTTP", 80), ("HTTPS", 443), ("MySQL", 3306), ("PostgreSQL", 5432), ("Redis", 6379),
        ("HTTP alternativo", 8080), ("RDP", 3389), ("WinRM", 5985),
    ]

    let model: AppModel
    let instance: Instance
    @ViewState private var remote = "5432"
    @ViewState private var local = ""

    private var remotePort: Int? { Self.port(remote) }
    private var localValid: Bool { local.trimmingCharacters(in: .whitespaces).isEmpty || Self.port(local) != nil }

    private static func port(_ s: String) -> Int? {
        Int(s.trimmingCharacters(in: .whitespaces)).flatMap { (1...65535).contains($0) ? $0 : nil }
    }

    private var service: Binding<Int> {
        Binding(get: { Self.services.first { $0.port == remotePort }?.port ?? 0 },
                set: { if $0 != 0 { remote = String($0) } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Túnel a \(instance.name)").font(.headline)
            Text("Reenvía un puerto de este Mac a un puerto de la VM a través de IAP, para usarlo con tus herramientas.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Form {
                Picker("Servicio", selection: service) {
                    ForEach(Self.services, id: \.port) { Text("\($0.name) (\(String($0.port)))").tag($0.port) }
                    Divider()
                    Text("Otro").tag(0)
                }
                TextField("Puerto en la VM", text: $remote)
                TextField("Puerto local", text: $local, prompt: Text("Uno libre"))
            }
            if remotePort == nil || !localValid {
                Text("Los puertos van de 1 a 65535.").font(.caption).foregroundStyle(.red)
            }
            SheetButtons(action: "Abrir túnel", disabled: remotePort == nil || !localValid) {
                if let remotePort { model.openTunnel(instance, remotePort: remotePort, localPort: Self.port(local)) }
            }
        }
    }
}

private struct RdpOptionsSheet: View {
    let model: AppModel
    let instance: Instance
    @ViewState private var settings = RdpSettings()
    @ViewState private var width = ""
    @ViewState private var height = ""
    @ViewState private var share = false

    /// Límites de Windows App para el tamaño del escritorio.
    private static func size(_ s: String) -> Int? {
        Int(s.trimmingCharacters(in: .whitespaces)).flatMap { (200...8192).contains($0) ? $0 : nil }
    }

    private var sizeValid: Bool {
        settings.display != .fixed || (Self.size(width) != nil && Self.size(height) != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Opciones de RDP de \(instance.name)").font(.headline)
            Text("Se aplican la próxima vez que se abra en Windows App.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Form {
                Picker("Pantalla", selection: $settings.display) {
                    Text("Ajustar a la ventana").tag(RdpSettings.Display.dynamic)
                    Text("Pantalla completa").tag(RdpSettings.Display.fullscreen)
                    Text("Tamaño fijo").tag(RdpSettings.Display.fixed)
                }
                if settings.display == .fixed {
                    TextField("Ancho", text: $width)
                    TextField("Alto", text: $height)
                }
                if settings.display == .fullscreen {
                    Toggle("Usar todos los monitores", isOn: $settings.multimon)
                }
                Picker("Escala", selection: $settings.scale) {
                    ForEach(RdpSettings.scales, id: \.self) { scale in
                        Text("\(RdpSettings(scale: scale).windowsAppScale) %").tag(scale)
                    }
                }
                Toggle("Sonido de la VM", isOn: $settings.sound)
                Toggle("Compartir una carpeta de este Mac", isOn: $share)
            }
            if !sizeValid {
                Text("El ancho y el alto van de 200 a 8192.").font(.caption).foregroundStyle(.red)
            }
            if share {
                Text("La carpeta se elige una sola vez en Windows App: Ajustes → General → «Si la redirección de carpetas está habilitada para archivos RDP…» → Elegir carpeta.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            SheetButtons(action: "Guardar", disabled: !sizeValid) {
                var new = settings
                new.width = Self.size(width) ?? settings.width
                new.height = Self.size(height) ?? settings.height
                model.saveRdpOptions(instance, new, shareFolder: share)
            }
        }
        .onAppear {
            settings = model.config.rdpSettings(instance.key)
            width = String(settings.width)
            height = String(settings.height)
            share = model.config.sharesFolder(instance.key)
        }
    }
}

private struct SshOptionsSheet: View {
    let model: AppModel
    let instance: Instance
    @ViewState private var user = ""
    @ViewState private var keyFile = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Opciones de SSH de \(instance.name)").font(.headline)
            Text("Vacío = lo que decida gcloud (tu usuario local u OS Login). Se aplican en la próxima conexión.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Form {
                TextField("Usuario remoto", text: $user, prompt: Text("El de gcloud"))
                LabeledContent("Clave privada") {
                    HStack {
                        Text(keyFile.isEmpty ? "La de gcloud" : (keyFile as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Elegir…") {
                            FilePanels.chooseFile(prompt: "Usar esta clave", directory: "~/.ssh") { keyFile = $0.path }
                        }
                        if !keyFile.isEmpty {
                            Button("Quitar") { keyFile = "" }
                        }
                    }
                }
            }
            SheetButtons(action: "Guardar") {
                model.saveSshOptions(instance, SshSettings(user: user.trimmingCharacters(in: .whitespacesAndNewlines),
                                                           keyFile: keyFile))
            }
        }
        .onAppear {
            let s = model.config.sshSettings(instance.key)
            user = s.user
            keyFile = s.keyFile
        }
    }
}

private struct NewPasswordSheet: View {
    let model: AppModel
    let instance: Instance
    let username: String
    let password: String
    let saved: Bool
    @Environment(\.dismiss) private var dismiss
    @ViewState private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Contraseña restablecida").font(.headline)
            Text(saved ? "Credenciales nuevas para \(instance.name). Están guardadas en el Llavero y se usarán al conectar."
                       : "Credenciales nuevas para \(instance.name). No se pudieron guardar en el Llavero: cópialas ahora.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Form {
                LabeledContent("Usuario") { Text(username).textSelection(.enabled) }
                LabeledContent("Contraseña") { Text(password).font(.body.monospaced()).textSelection(.enabled) }
            }
            HStack {
                Button(copied ? "Copiada (30 s)" : "Copiar contraseña") {
                    model.clipboard.copy(password)
                    copied = true
                }
                Spacer()
                Button("Cerrar") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// Paneles de macOS para elegir archivos.
@MainActor
enum FilePanels {
    static func chooseItems(prompt: String, then: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.prompt = prompt
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        run(panel) { if !$0.isEmpty { then($0) } }
    }

    static func chooseFolder(prompt: String, then: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.prompt = prompt
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        run(panel) { if let url = $0.first { then(url) } }
    }

    static func chooseFile(prompt: String, directory: String, then: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.prompt = prompt
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: (directory as NSString).expandingTildeInPath)
        run(panel) { if let url = $0.first { then(url) } }
    }

    private static func run(_ panel: NSOpenPanel, then: @escaping ([URL]) -> Void) {
        panel.begin { response in
            let urls = response == .OK ? panel.urls : []
            DispatchQueue.main.async { then(urls) }
        }
    }
}
