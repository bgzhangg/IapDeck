import Foundation
import Testing
import IAPDeckCore
@testable import IAPDeckKit

/// Runner falso: responde según el subcomando de gcloud y guarda las llamadas.
final class FakeRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [[String]] = []
    private var statuses: [String]
    var listResult = ProcessResult(status: 0, stdout: "[]", stderr: "")
    var actionResult = ProcessResult(status: 0, stdout: "", stderr: "")

    init(statuses: [String] = ["RUNNING"]) { self.statuses = statuses }

    var calls: [[String]] { lock.lock(); defer { lock.unlock() }; return _calls }

    func run(_ argv: [String], _ env: [String: String]) async -> ProcessResult {
        lock.withLock { respond(argv) }
    }

    private func respond(_ argv: [String]) -> ProcessResult {
        _calls.append(argv)
        if argv.contains("list") { return listResult }
        if argv.contains("describe") {
            let s = statuses.count > 1 ? statuses.removeFirst() : (statuses.first ?? "RUNNING")
            return ProcessResult(status: 0, stdout: s + "\n", stderr: "")
        }
        return actionResult
    }
}

private func instancesJSON(_ items: [(String, String, Bool)]) -> String {
    let arr: [[String: Any]] = items.map { name, status, windows in
        var disk: [String: Any] = ["boot": true]
        if windows { disk["guestOsFeatures"] = [["type": "WINDOWS"]] }
        return ["name": name, "status": status,
                "zone": "https://www.googleapis.com/compute/v1/projects/p1/zones/europe-west1-b",
                "disks": [disk], "networkInterfaces": [["networkIP": "10.1.2.\(name.count)"]]]
    }
    return String(decoding: try! JSONSerialization.data(withJSONObject: arr), as: UTF8.self)
}

@MainActor
private func makeModel(_ runner: FakeRunner, projects: [String] = ["p1"]) -> (AppModel, URL) {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("iapdeck-app-\(UUID().uuidString)/config.json")
    let config = Config.load(from: url)
    projects.forEach(config.addProject)
    let model = AppModel(config: config,
                         gcloud: GcloudEnvironment(gcloudPath: "/fake/gcloud", environment: ["A": "1"]),
                         runner: { await runner.run($0, $1) },
                         sessionFactory: { inst, kind in Session(instance: inst, kind: kind) })
    model.pollInterval = 0.01
    return (model, url)
}

private let linux = Instance(project: "p1", zone: "z", name: "web", status: "RUNNING", os: .linux)
private let windows = Instance(project: "p1", zone: "z", name: "win", status: "RUNNING", os: .windows)

@MainActor
@Suite struct AppModelTests {
    @Test func testReloadParsesInstances() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 0, stdout: instancesJSON([("b", "RUNNING", false), ("a", "TERMINATED", true)]), stderr: "")
        let (model, _) = makeModel(runner)
        await model.reload(project: "p1")
        #expect(model.projects.map(\.id) == ["p1"])
        #expect(model.projects[0].instances.map(\.name) == ["a", "b"])
        #expect(model.projects[0].error == nil)
        #expect(model.projects[0].isLoading == false)
        #expect(runner.calls.first == ["/fake/gcloud", "compute", "instances", "list", "--project", "p1", "--format", "json"])
    }

    @Test func testReloadErrorIsReadable() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 1, stdout: "",
            stderr: "ERROR: (gcloud.compute.instances.list) Some requests did not succeed:\n - Required 'compute.instances.list' permission for 'projects/x'")
        let (model, _) = makeModel(runner)
        await model.reload(project: "p1")
        #expect(model.projects[0].error == "Required 'compute.instances.list' permission for 'projects/x'")
        #expect(model.projects[0].instances.isEmpty)
    }

    @Test func testAuthErrorSuggestsLogin() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 1, stdout: "",
            stderr: "ERROR: (gcloud.compute.instances.list) There was a problem refreshing your current auth tokens: Reauthentication failed. cannot prompt during non-interactive execution.")
        let (model, _) = makeModel(runner)
        await model.reload(project: "p1")
        #expect(model.projects[0].error?.contains("gcloud auth login") == true)
    }

    @Test func testReloadWithoutGcloudShowsError() async {
        let (model, _) = makeModel(FakeRunner())
        model.gcloud = nil
        await model.reload(project: "p1")
        #expect(model.projects[0].error != nil)
    }

    @Test func testFilterByNameIPZone() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 0, stdout: instancesJSON([("web-01", "RUNNING", false), ("db", "RUNNING", false)]), stderr: "")
        let (model, _) = makeModel(runner)
        await model.reload(project: "p1")
        let p = model.projects[0]
        model.searchText = "WEB"
        #expect(model.filtered(p).map(\.name) == ["web-01"])
        model.searchText = "10.1.2.2"
        #expect(model.filtered(p).map(\.name) == ["db"])
        model.searchText = "europe-west1"
        #expect(model.filtered(p).count == 2)
        model.searchText = "  "
        #expect(model.filtered(p).count == 2)
        model.searchText = "nada"
        #expect(model.filtered(p).isEmpty)
    }

    @Test func testConnectStoppedVMAsksToStart() async {
        let (model, _) = makeModel(FakeRunner())
        let stopped = Instance(project: "p1", zone: "z", name: "x", status: "TERMINATED", os: .linux)
        await model.connect(stopped)
        #expect(model.pendingStart == stopped)
        #expect(model.sessions.isEmpty)
    }

    @Test func testConnectLinuxOpensSSHSession() async {
        let (model, _) = makeModel(FakeRunner())
        await model.connect(linux)
        await model.connect(linux)
        #expect(model.sessions.count == 2)
        #expect(model.sessions.allSatisfy { $0.kind == .ssh })
        #expect(model.selectedSessionID == model.sessions[1].id)
    }

    @Test func testConnectWindowsWithoutUserAsksForCredentials() async {
        let (model, _) = makeModel(FakeRunner())
        await model.connect(windows)
        #expect(model.pendingCredentials?.instance == windows)
        #expect(model.pendingCredentials?.connectAfter == true)
        #expect(model.sessions.isEmpty)
    }

    @Test func testConnectTwiceToSameWindowsVMReusesSession() async {
        let (model, _) = makeModel(FakeRunner())
        model.config.setRdpUser(windows.key, .init(username: "admin", domain: ""))
        await model.connect(windows)
        await model.connect(linux)
        await model.connect(windows)
        #expect(model.sessions.filter { $0.kind == .rdp }.count == 1)
        #expect(model.selectedSessionID == model.sessions.first { $0.kind == .rdp }?.id)
    }

    @Test func testCloseSessionSelectsNeighbour() async {
        let (model, _) = makeModel(FakeRunner())
        await model.connect(linux)
        await model.connect(linux)
        await model.connect(linux)
        let ids = model.sessions.map(\.id)
        model.selectedSessionID = ids[1]
        model.closeSession(ids[1])
        #expect(model.sessions.map(\.id) == [ids[0], ids[2]])
        #expect(model.selectedSessionID == ids[2])
        model.closeAll()
        #expect(model.sessions.isEmpty)
        #expect(model.selectedSessionID == nil)
    }

    @Test func testSelectNextPreviousWraps() async {
        let (model, _) = makeModel(FakeRunner())
        await model.connect(linux)
        await model.connect(linux)
        let ids = model.sessions.map(\.id)
        model.selectNextSession()
        #expect(model.selectedSessionID == ids[0])
        model.selectPreviousSession()
        #expect(model.selectedSessionID == ids[1])
    }

    @Test func testAddProjectPersists() async throws {
        let (model, url) = makeModel(FakeRunner(), projects: [])
        await model.addProject("  p9 ")
        #expect(model.projects.map(\.id) == ["p9"])
        #expect(Config.load(from: url).projects == ["p9"])
        model.removeProject("p9")
        #expect(model.projects.isEmpty)
        #expect(Config.load(from: url).projects.isEmpty)
    }

    @Test func testPowerActionPollsUntilTargetAndReloads() async {
        let runner = FakeRunner(statuses: ["TERMINATED", "STAGING", "RUNNING"])
        let (model, _) = makeModel(runner)
        let stopped = Instance(project: "p1", zone: "z", name: "x", status: "TERMINATED", os: .linux)
        let ok = await model.powerAction(.start, on: stopped)
        #expect(ok)
        let kinds = runner.calls.map { $0[3] }
        #expect(kinds == ["start", "describe", "describe", "describe", "list"])
        #expect(runner.calls[0].last == "--async")
    }

    @Test func testPowerActionFailureSetsAlert() async {
        let runner = FakeRunner()
        runner.actionResult = ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.compute.instances.stop) boom")
        let (model, _) = makeModel(runner)
        let ok = await model.powerAction(.stop, on: linux)
        #expect(!ok)
        #expect(model.alertMessage?.contains("boom") == true)
    }

    @Test func testRelocateFailureKeepsCurrentGcloud() async {
        let (model, _) = makeModel(FakeRunner())
        model.locator = { _ in nil }
        await model.locateGcloud()
        #expect(model.gcloud?.gcloudPath == "/fake/gcloud")
        #expect(model.alertMessage != nil)
        #expect(!model.isLocatingGcloud)
    }

    @Test func testLocateAtStartupWithoutGcloudStaysNil() async {
        let (model, _) = makeModel(FakeRunner())
        model.gcloud = nil
        model.locator = { _ in nil }
        await model.locateGcloud()
        #expect(model.gcloud == nil)
        #expect(model.alertMessage == nil)
    }

    @Test func testStartAndConnect() async {
        let runner = FakeRunner(statuses: ["RUNNING"])
        runner.listResult = ProcessResult(status: 0, stdout: instancesJSON([("x", "RUNNING", false)]), stderr: "")
        let (model, _) = makeModel(runner)
        let stopped = Instance(project: "p1", zone: "europe-west1-b", name: "x", status: "TERMINATED", os: .linux)
        model.pendingStart = stopped
        await model.startAndConnect(stopped)
        #expect(model.pendingStart == nil)
        #expect(model.sessions.count == 1)
        #expect(model.sessions[0].instance.isRunning)
    }
}
