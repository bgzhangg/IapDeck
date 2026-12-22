import AppKit
import SwiftUI
import Testing
import IAPDeckCore
@testable import IAPDeckKit

private final class NoOpener: RdpOpener { func open(_ url: URL) -> Bool { false } }

/// Una pestaña no debe hacer crecer el tamaño mínimo de la ventana: si supera la pantalla,
/// macOS deja la ventana entera en blanco (pasaba al abrir una sesión RDP).
@MainActor @Suite struct WindowLayoutTests {
    private func minimumSize(with kind: SessionKind?, authProblem: String? = nil) -> CGSize {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(UUID())/config.json")
        let cfg = Config.load(from: url)
        cfg.addProject("p1")
        let model = AppModel(config: cfg, gcloud: GcloudEnvironment(gcloudPath: "/usr/bin/true", environment: [:]),
                             runner: { _, _ in ProcessResult(status: 0, stdout: "[]", stderr: "") },
                             sessionFactory: { inst, kind in
            let s = Session(instance: inst, kind: kind)
            if kind == .rdp {
                s.rdp = RdpSession(instance: inst, config: cfg, environment: [:], tunnelCommand: { _ in ["/usr/bin/true"] },
                                   keychain: Keychain(service: "io.github.bgzhangg.IapDeck.tests"),
                                   clipboard: PasswordClipboard(pasteboard: NSPasteboard(name: .init("layout-tests")), clearAfter: 30),
                                   opener: NoOpener(),
                                   rdpDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            }
            return s
        })
        model.authProblem = authProblem
        if let kind {
            let inst = Instance(project: "p1", zone: "z", name: "win", status: "RUNNING", os: kind == .rdp ? .windows : .linux)
            let session = model.sessionFactory!(inst, kind)
            model.sessions.append(session)
            model.selectedSessionID = session.id
        }
        let host = NSHostingView(rootView: ContentView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 700)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }

    @Test func testRdpTabKeepsWindowMinimumSize() {
        let empty = minimumSize(with: nil)
        #expect(minimumSize(with: .ssh).height == empty.height)
        let rdp = minimumSize(with: .rdp)
        #expect(rdp.height == empty.height)
        #expect(rdp.width == empty.width)
    }

    /// El aviso de sesión caducada tampoco: si no cabe, la cabecera se mete bajo la barra de título.
    @Test func testAuthProblemKeepsWindowMinimumSize() {
        let empty = minimumSize(with: nil)
        let warned = minimumSize(with: nil, authProblem: "La sesión de gcloud de una_cuenta_bastante_larga@organizacion.example.com ha caducado.")
        #expect(warned == empty)
    }

    @Test func testTreeErrorKeepsWindowMinimumSize() async {
        let cfg = Config.load(from: FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(UUID())/config.json"))
        let long = String(repeating: "No se pudo conectar con el servidor de proyectos. ", count: 6)
        let model = AppModel(config: cfg, gcloud: GcloudEnvironment(gcloudPath: "/usr/bin/true", environment: [:]),
                             runner: { _, _ in ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.projects.list) " + long) })
        await model.reloadTree()
        #expect(model.treeError != nil)
        let host = NSHostingView(rootView: ContentView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 700)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == minimumSize(with: nil))
    }

    /// Ninguna pestaña, aviso ni conexión rápida debe agrandar la ventana.
    @Test func testNewContentKeepsWindowMinimumSize() {
        let vm = Instance(project: "un-proyecto-bastante-largo", zone: "europe-west1-b", name: "maquina-con-nombre-largo", status: "RUNNING", os: .linux)
        let long = String(repeating: "Un mensaje de error largo de gcloud. ", count: 12)
        func size(_ configure: (AppModel) -> Void) -> CGSize {
            let cfg = Config.load(from: FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(UUID())/config.json"))
            cfg.addProject("p1")
            cfg.setLastSessions([vm])
            let model = AppModel(config: cfg, gcloud: GcloudEnvironment(gcloudPath: "/usr/bin/true", environment: [:]),
                                 runner: { _, _ in ProcessResult(status: 1, stdout: "", stderr: long) })
            configure(model)
            let host = NSHostingView(rootView: ContentView(model: model))
            host.frame = NSRect(x: 0, y: 0, width: 1100, height: 700)
            host.layoutSubtreeIfNeeded()
            defer { model.closeAll() }
            return host.fittingSize
        }
        let expected = minimumSize(with: nil)
        #expect(size { _ in } == expected)
        #expect(size { $0.addNotice(long, kind: .error) } == expected)
        #expect(size { $0.addToGroup("Un grupo con un nombre bastante largo", [vm]) } == expected)
        #expect(size { $0.openTunnel(vm, remotePort: 5432, localPort: nil) } == expected)
        #expect(size { $0.openSerial(vm) } == expected)
        #expect(size { $0.openMosaic(title: "x", (1...5).map { Instance(project: "p", zone: "z", name: "v\($0)", status: "RUNNING", os: .linux) }) } == expected)
    }

    @Test func testToolSheetsHaveCompactHeight() {
        let cfg = Config.load(from: FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(UUID())/config.json"))
        let vm = Instance(project: "p", zone: "z", name: "win", status: "RUNNING", os: .windows)
        let model = AppModel(config: cfg, gcloud: nil)
        let sheets: [ToolSheet] = [.tunnel(vm), .rdpOptions(vm), .sshOptions(vm), .resetPassword(vm), .download(vm), .newGroup([vm]),
                                   .upload(vm, [URL(fileURLWithPath: "/a")]),
                                   .newPassword(vm, username: "u", password: "p", saved: true)]
        for sheet in sheets {
            let host = NSHostingController(rootView: ToolSheetView(model: model, sheet: sheet))
            let compact = host.sizeThatFits(in: .zero), roomy = host.sizeThatFits(in: CGSize(width: 2000, height: 2000))
            #expect(compact == roomy, "\(sheet.id)")
            #expect(compact.height < 460, "\(sheet.id)")
        }
    }

    /// La hoja de credenciales debe medir lo mismo aunque macOS le proponga un ancho mínimo.
    @Test func testCredentialsSheetHasCompactHeight() {
        let cfg = Config.load(from: FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(UUID())/config.json"))
        let inst = Instance(project: "p1", zone: "z", name: "win", status: "RUNNING", os: .windows)
        let sheet = NSHostingController(rootView: CredentialsSheet(model: AppModel(config: cfg, gcloud: nil),
                                                                  request: CredentialsRequest(instance: inst, connectAfter: true)))
        let compact = sheet.sizeThatFits(in: .zero)
        let roomy = sheet.sizeThatFits(in: CGSize(width: 2000, height: 2000))
        #expect(compact.height == roomy.height)
        #expect(compact.height < 400)
    }
}
