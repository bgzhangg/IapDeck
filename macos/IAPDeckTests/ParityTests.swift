import AppKit
import Foundation
import SwiftUI
import Testing
import IAPDeckCore
@testable import IAPDeckKit

private let web = Instance(project: "p1", zone: "z", name: "web", status: "RUNNING", os: .linux)
private let api = Instance(project: "p1", zone: "z", name: "api", status: "RUNNING", os: .linux)
private let off = Instance(project: "p1", zone: "z", name: "off", status: "TERMINATED", os: .linux)
private let win = Instance(project: "p1", zone: "z", name: "win", status: "RUNNING", os: .windows)
private let win2 = Instance(project: "p1", zone: "z", name: "win2", status: "RUNNING", os: .windows)

private func ok(_ out: String = "", _ err: String = "") -> ProcessResult { ProcessResult(status: 0, stdout: out, stderr: err) }
private func fail(_ err: String) -> ProcessResult { ProcessResult(status: 1, stdout: "", stderr: err) }

/// Espera a que se cumpla una condición, como mucho `seconds`. El margen es amplio porque los
/// tests comparten el hilo principal: en una máquina lenta, otro puede ocuparlo varios segundos.
@MainActor private func eventually(_ seconds: Double = 30, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 30_000_000)
    }
    return condition()
}

@MainActor private func makeModel(_ runner: FakeRunner = FakeRunner(), loaded: [Instance] = [web, api, off, win, win2],
                                  gcloud: String = "/fake/gcloud", setup: (Config) -> Void = { _ in }) -> AppModel {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("iapdeck-parity-\(UUID().uuidString)/config.json")
    let config = Config.load(from: url)
    config.addProject("p1")
    setup(config)
    let model = AppModel(config: config, gcloud: GcloudEnvironment(gcloudPath: gcloud, environment: ["PATH": "/usr/bin:/bin"]),
                         keychain: Keychain(service: "io.github.bgzhangg.IapDeck.tests"),
                         runner: { await runner.run($0, $1) },
                         sessionFactory: { inst, kind in Session(instance: inst, kind: kind) })
    var state = ProjectState(id: "p1")
    state.instances = loaded
    state.loaded = true
    model.projectStates["p1"] = state
    model.pollInterval = 0.01
    model.terminateProcesses = {}
    return model
}

@MainActor @Suite struct ParityTests {
    // MARK: Grupos

    @Test func testGroupsPersistAndExplainMissing() {
        let model = makeModel()
        model.addToGroup("Prod", [web, win])
        model.addToGroup("Prod", [Instance(project: "p9", zone: "z", name: "x", status: "RUNNING", os: .linux)])
        #expect(model.vmGroups.map(\.name) == ["Prod"])
        #expect(model.filteredVMGroups[0].entries.map(\.note) == [nil, nil, "Proyecto no añadido"])
        #expect(Config.load(from: model.config.url).groups["Prod"] == ["p1/z/web", "p1/z/win", "p9/z/x"])
        model.searchText = "WEB"
        #expect(model.filteredVMGroups.map { $0.entries.map(\.name) } == [["web"]])
        model.searchText = "prod"
        #expect(model.filteredVMGroups[0].entries.count == 3)
        model.searchText = "nada"
        #expect(model.filteredVMGroups.isEmpty)
        model.removeFromGroup("Prod", keys: ["p1/z/web", "p1/z/win", "p9/z/x"])
        #expect(model.vmGroups.isEmpty)
    }

    @Test func testConnectGroupSkipsStoppedAndSaysSo() async {
        let model = makeModel { $0.setRdpUser(win.key, .init(username: "a", domain: "")) }
        model.addToGroup("G", [web, off, win])
        await model.connectGroup(model.vmGroups[0])
        #expect(model.sessions.map(\.title) == ["web", "win"])
        #expect(model.pendingStart == nil)
        #expect(model.notices.map(\.text) == ["1 VM del grupo «G» no está en ejecución o no se ha cargado."])
    }

    @Test func testCredentialsAreAskedOneAfterAnother() async {
        let model = makeModel()
        model.addToGroup("G", [win, win2])
        await model.connectGroup(model.vmGroups[0])
        #expect(model.pendingCredentials?.instance == win)
        model.pendingCredentials = nil
        #expect(await eventually { model.pendingCredentials?.instance == win2 })
        model.pendingCredentials = nil
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(model.pendingCredentials == nil)
    }

    @Test func testRefreshLoadsGroupProjects() async {
        let runner = FakeRunner()
        let model = makeModel(runner, loaded: [])
        await model.refreshInstances()
        #expect(runner.calls("compute instances list").isEmpty)
        model.addToGroup("G", [web])
        await model.refreshInstances()
        #expect(runner.calls("compute instances list").count == 1)
    }

    // MARK: Mosaico

    @Test func testMosaicOnlyRunningLinux() {
        let model = makeModel(gcloud: "/usr/bin/true")
        model.openMosaic(title: "x", [off, win])
        #expect(model.sessions.isEmpty)
        #expect(model.notices.count == 1)
        model.openMosaic(title: "x", [web, off, win, api])
        #expect(model.sessions.first?.mosaic?.panes.map(\.instance.name) == ["web", "api"])
        model.closeAll()
    }

    @Test func testMosaicColumns() {
        #expect([1, 2, 3, 4, 5, 9, 10].map(MosaicSession.columns(for:)) == [1, 2, 2, 2, 3, 3, 4])
    }

    @Test func testBroadcastReachesOtherTerminalsOnlyWhenOn() async {
        let gcloud = GcloudEnvironment(gcloudPath: "/bin/cat", environment: ["PATH": "/bin"])
        let panes = [web, api].map { MosaicSession.Pane(instance: $0, ssh: SshSession(command: ["/bin/cat"], gcloud: gcloud, fontSize: 12, reportsInput: true)) }
        let mosaic = MosaicSession(panes: panes)
        mosaic.start()
        defer { mosaic.close() }
        func text(_ i: Int) -> String {
            String(decoding: panes[i].ssh.terminalView.getBufferAsData(), as: UTF8.self)
        }
        panes[0].ssh.terminalView.send(txt: "solo\n")
        #expect(await eventually { text(0).contains("solo") })
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(!text(1).contains("solo"))
        mosaic.isBroadcasting = true
        panes[0].ssh.terminalView.send(txt: "todas\n")
        #expect(await eventually { text(0).contains("todas") && text(1).contains("todas") })
        // La respuesta automática de una terminal (posición del cursor) no se repite en las demás.
        var typed = 0
        panes[1].ssh.onInput = { _ in typed += 1 }
        panes[1].ssh.terminalView.feed(text: "\u{1b}[6n")
        #expect(await eventually { text(1).contains(";1R") }, "la respuesta sí llega a su proceso")
        #expect(typed == 0)
        #expect(!text(0).contains(";1R"))
    }

    // MARK: Túnel a un puerto

    @Test func testTunnelOpensDropsAndReopens() async {
        let tunnel = TunnelSession(instance: web, remotePort: 5432, localPort: nil, environment: ["PATH": "/usr/bin:/bin"]) {
            ["/usr/bin/python3", "-m", "http.server", String($0), "--bind", "127.0.0.1"]
        }
        await tunnel.start()
        guard case .open(let port) = tunnel.state else { Issue.record("estado \(tunnel.state)"); return }
        #expect(isPortOpen(port))
        #expect(tunnel.address == "localhost:\(port)")
        tunnel.stop()
        #expect(tunnel.state == .closed)
        #expect(await eventually { !isPortOpen(port) })
        await tunnel.start()
        #expect(tunnel.address != nil)
        tunnel.close()
    }

    @Test func testTunnelCommandAndFailure() async {
        let model = makeModel(gcloud: "/usr/bin/false")
        model.openTunnel(web, remotePort: 5432, localPort: nil)
        #expect(model.sessions.first?.title == "web:5432")
        #expect(await eventually { if case .failed? = model.sessions.first?.tunnel?.state { return true } else { return false } })
        model.closeAll()
    }

    // MARK: Puerto serie

    @Test func testSerialReadsOnlyNewOutput() async {
        var starts: [Int] = []
        var results = [ok("uno\n", "Specify --start=4 in the next call"), ok("dos\n", "--start=8"), fail("ERROR: (gcloud.x) sin permiso"), ok("", "--start=8")]
        let serial = SerialSession(instance: web, interval: 100, describeError: { _ in "sin permiso" }) { start in
            starts.append(start)
            return results.removeFirst()
        }
        await serial.fetch()
        await serial.fetch()
        #expect(serial.text == "uno\ndos\n")
        await serial.fetch()
        #expect(serial.error == "sin permiso")
        #expect(serial.text == "uno\ndos\n", "un error no borra lo leído")
        await serial.fetch()
        #expect(serial.error == nil)
        #expect(starts == [0, 4, 8, 8])
        serial.close()
    }

    @Test func testOpenSerialReusesTab() async {
        let runner = FakeRunner()
        runner.responses["compute instances get-serial-port-output"] = ok("arranque", "--start=8")
        let model = makeModel(runner)
        model.openSerial(web)
        #expect(await eventually { model.sessions.first?.serial?.text == "arranque" })
        model.openSerial(web)
        #expect(model.sessions.count == 1)
        model.closeAll()
    }

    // MARK: Archivos

    @Test func testTransfers() async {
        let runner = FakeRunner()
        let model = makeModel(runner)
        await model.upload([URL(fileURLWithPath: "/a b/x.txt")], to: web, remoteDir: "~/")
        #expect(runner.calls("compute scp").last?.contains("/a b/x.txt") == true)
        #expect(model.notices.map(\.kind) == [.info])
        runner.responses["compute scp"] = fail("ERROR: (gcloud.compute.scp) No such file")
        model.notices = []
        await model.download("/nada", from: web, to: URL(fileURLWithPath: "/tmp"))
        #expect(model.notices.map(\.kind) == [.error])
        #expect(model.notices[0].text.contains("No such file"))
    }

    // MARK: Contraseña de Windows

    @Test func testResetPasswordSavesAndShows() async {
        let runner = FakeRunner()
        runner.responses["compute reset-windows-password"] = ok(#"{"username": "ana", "password": "S3cr3ta!"}"#)
        let vm = Instance(project: "p1", zone: "z", name: "reset-\(UUID().uuidString)", status: "RUNNING", os: .windows)
        let model = makeModel(runner)
        defer { model.forgetPassword(for: vm) }
        await model.resetWindowsPassword(vm, username: "ana")
        #expect(model.toolSheet == .newPassword(vm, username: "ana", password: "S3cr3ta!", saved: true))
        #expect(model.keychain.lookup(key: vm.key) == "S3cr3ta!")
        #expect(model.config.rdpUser(vm.key).username == "ana")
        let saved = try? String(contentsOf: model.config.url, encoding: .utf8)
        #expect(saved?.contains("S3cr3ta") == false, "la contraseña nunca va a la configuración")
        #expect(model.notices.isEmpty)
    }

    // MARK: Avisos y notificaciones

    @Test func testReadyNotificationOnlyInBackground() async {
        let runner = FakeRunner(statuses: ["STAGING", "RUNNING"])
        let model = makeModel(runner)
        var sent: [String] = []
        model.systemNotifier = { title, _, inst in sent.append("\(title) \(inst?.name ?? "-")") }
        await model.powerAction(.start, on: off)
        #expect(sent.isEmpty)
        #expect(model.notices.count == 1)
        model.isAppActive = { false }
        await model.powerAction(.start, on: off)
        #expect(sent == ["VM lista off"])
        await model.powerAction(.reset, on: web)
        #expect(sent.count == 1, "solo al encender")
    }

    @Test func testDroppedSessionNotice() {
        let model = makeModel()
        let a = Session(instance: web, kind: .ssh), b = Session(instance: api, kind: .ssh)
        model.show(a)
        model.show(b)
        model.sessionDropped(b.id)
        #expect(model.notices.isEmpty, "ya se ve en la pestaña")
        model.sessionDropped(a.id)
        #expect(model.notices.map(\.text) == ["Se cerró la sesión con web."])
    }

    @Test func testInfoNoticesExpire() async {
        let model = makeModel()
        model.noticeDuration = 0.05
        model.addNotice("a")
        model.addNotice("b", kind: .error)
        #expect(await eventually { model.notices.map(\.text) == ["b"] })
    }

    // MARK: Restaurar y actualizar

    @Test func testShutdownRemembersSessionsOnce() async {
        let model = makeModel()
        model.show(Session(instance: web, kind: .ssh))
        model.show(Session(instance: win, kind: .rdp))
        model.show(Session(instance: api, kind: .serial))
        model.shutdown()
        model.shutdown()
        #expect(model.sessions.isEmpty)
        let config = Config.load(from: model.config.url)
        #expect(config.lastSessions.map(\.name) == ["web", "win"])
    }

    @Test func testRestore() async {
        let model = makeModel { $0.setLastSessions([web, off.withStatus("RUNNING"), api]) }
        #expect(model.restorableSessions.count == 3)
        await model.connect(web)
        await model.restoreSessions()
        #expect(model.sessions.map(\.title) == ["web", "api"], "ni repite las abiertas ni abre las apagadas")
        #expect(model.notices.count == 1)
        model.setRestoreSessions(.never)
        #expect(model.restorableSessions.isEmpty)
    }

    @Test func testClosingTwiceStillClosesLaterSessions() {
        let model = makeModel()
        var terminated = 0
        model.terminateProcesses = { terminated += 1 }
        model.show(Session(instance: web, kind: .ssh))
        model.shutdown()
        // Se cerró la ventana con los Ajustes abiertos y luego se volvió a abrir.
        model.show(Session(instance: api, kind: .ssh))
        model.shutdown()
        #expect(model.sessions.isEmpty)
        #expect(Config.load(from: model.config.url).lastSessions.map(\.name) == ["api"])
        #expect(terminated == 2)
    }

    @Test func testAutoRestoreWaitsForGcloudAndIsNotLost() async {
        let model = makeModel { $0.restoreSessions = .always; $0.setLastSessions([web]) }
        model.gcloud = nil
        model.locator = { _ in nil }
        await model.locateGcloud()
        #expect(model.sessions.isEmpty)
        model.shutdown()
        #expect(Config.load(from: model.config.url).lastSessions.map(\.name) == ["web"], "sin restaurar no se pierden")
        model.locator = { _ in GcloudEnvironment(gcloudPath: "/fake/gcloud", environment: [:]) }
        await model.locateGcloud()
        #expect(model.sessions.map(\.title) == ["web"])
        await model.locateGcloud()
        #expect(model.sessions.count == 1)
    }

    @Test func testStartAndConnectDuringAnotherReload() async {
        let runner = FakeRunner()
        let model = makeModel(runner)
        model.projectStates["p1"]?.isLoading = true // actualización automática en curso
        await model.startAndConnect(off)
        #expect(model.alertMessage == nil)
        #expect(model.sessions.map(\.title) == ["off"])
    }

    @Test func testNewPasswordDoesNotReplaceOpenSheet() async {
        let runner = FakeRunner()
        runner.responses["compute reset-windows-password"] = ok(#"{"username": "ana", "password": "x"}"#)
        let vm = Instance(project: "p1", zone: "z", name: "reset-\(UUID().uuidString)", status: "RUNNING", os: .windows)
        let model = makeModel(runner)
        model.noticeDuration = 0.01
        defer { model.forgetPassword(for: vm) }
        model.toolSheet = .tunnel(web)
        await model.resetWindowsPassword(vm, username: "ana")
        #expect(model.toolSheet == .tunnel(web))
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(model.notices.map(\.action) == [.show(.newPassword(vm, username: "ana", password: "x", saved: true))], "no caduca")
    }

    @Test func testRecreatedGroupStartsOpen() {
        let model = makeModel()
        model.addToGroup("G", [web])
        model.setGroupCollapsed("vmgroup:G", true)
        model.removeFromGroup("G", keys: [web.key])
        model.addToGroup("G", [web])
        #expect(!model.isGroupCollapsed("vmgroup:G"))
        #expect(model.config.collapsedGroups.isEmpty)
    }

    @Test func testTransferUsesSshOptionsAndCountsAsOperation() async {
        let runner = FakeRunner()
        let model = makeModel(runner) { $0.setSshSettings(web.key, SshSettings(user: "deploy", keyFile: "/k")) }
        let during = Box(0)
        runner.hook = { _ in await MainActor.run { during.value = model.runningOperations } }
        await model.upload([URL(fileURLWithPath: "/x")], to: web, remoteDir: "~/")
        #expect(runner.calls("compute scp").last?.contains("deploy@web:~/") == true)
        #expect(during.value == 1)
        #expect(model.runningOperations == 0)
    }

    @Test func testQuitWarning() {
        #expect(QuitWarning(sessions: 0, operations: 0) == nil)
        #expect(QuitWarning(sessions: 1, operations: 0)?.title == "Hay 1 sesión abierta")
        #expect(QuitWarning(sessions: 2, operations: 1)?.title == "Hay 2 sesiones abiertas y 1 operación en curso")
        #expect(QuitWarning(sessions: 0, operations: 2)?.detail.contains("túneles") == false)
    }

    @Test func testAutoRefresh() async {
        let runner = FakeRunner()
        let model = makeModel(runner) { $0.expandedProjects = ["p1"] }
        model.autoRefreshUnit = 0.02
        model.setAutoRefresh(minutes: 1)
        #expect(await eventually { runner.calls("compute instances list").count >= 2 })
        model.setAutoRefresh(minutes: 0)
        try? await Task.sleep(nanoseconds: 60_000_000)
        let count = runner.calls("compute instances list").count
        try? await Task.sleep(nanoseconds: 120_000_000)
        #expect(runner.calls("compute instances list").count == count)
    }
}
