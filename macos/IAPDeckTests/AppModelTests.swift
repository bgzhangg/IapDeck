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
    /// Respuestas por subcomando («projects list», «resource-manager folders describe f1»…).
    var responses: [String: ProcessResult] = [
        "projects list": ProcessResult(status: 0, stdout: "[]", stderr: ""),
        "organizations list": ProcessResult(status: 0, stdout: "[]", stderr: ""),
        "auth list": ProcessResult(status: 0, stdout: #"[{"account": "ana@a.com", "status": "ACTIVE"}]"#, stderr: ""),
    ]
    var actionResult = ProcessResult(status: 0, stdout: "", stderr: "")

    init(statuses: [String] = ["RUNNING"]) { self.statuses = statuses }

    var calls: [[String]] { lock.lock(); defer { lock.unlock() }; return _calls }
    /// Se ejecuta antes de responder (para simular algo que pasa durante la llamada).
    var hook: (@Sendable ([String]) async -> Void)?

    func calls(_ prefix: String) -> [[String]] {
        calls.filter { $0.dropFirst().joined(separator: " ").hasPrefix(prefix) }
    }

    func run(_ argv: [String], _ env: [String: String]) async -> ProcessResult {
        await hook?(argv)
        return lock.withLock { respond(argv) }
    }

    private func respond(_ argv: [String]) -> ProcessResult {
        _calls.append(argv)
        let line = argv.dropFirst().joined(separator: " ")
        if let match = responses.keys.sorted(by: { $0.count > $1.count }).first(where: { line.hasPrefix($0) }) {
            return responses[match]!
        }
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

final class Box<T> {
    var value: T
    init(_ value: T) { self.value = value }
}

@MainActor
private func makeModel(_ runner: FakeRunner, projects: [String] = ["p1"],
                       expanded: [String] = [], favorites: [String] = []) -> (AppModel, URL) {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("iapdeck-app-\(UUID().uuidString)/config.json")
    let config = Config.load(from: url)
    projects.forEach(config.addProject)
    config.expandedProjects = expanded
    favorites.forEach { config.setFavorite($0, true) }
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
        let state = model.projectStates["p1"]
        #expect(state?.instances.map(\.name) == ["a", "b"])
        #expect(state?.loaded == true)
        #expect(state?.error == nil)
        #expect(state?.isLoading == false)
        #expect(runner.calls.first == ["/fake/gcloud", "compute", "instances", "list", "--project", "p1", "--format", "json"])
    }

    @Test func testReloadErrorIsReadable() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 1, stdout: "",
            stderr: "ERROR: (gcloud.compute.instances.list) Some requests did not succeed:\n - Required 'compute.instances.list' permission for 'projects/x'")
        let (model, _) = makeModel(runner)
        await model.reload(project: "p1")
        #expect(model.projectStates["p1"]?.error == "Required 'compute.instances.list' permission for 'projects/x'")
        #expect(model.projectStates["p1"]?.instances.isEmpty == true)
        #expect(model.authProblem == nil)
    }

    @Test func testAuthErrorSuggestsLogin() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 1, stdout: "",
            stderr: "ERROR: (gcloud.compute.instances.list) There was a problem refreshing your current auth tokens: Reauthentication failed. cannot prompt during non-interactive execution.")
        let (model, _) = makeModel(runner)
        await model.reload(project: "p1")
        #expect(model.projectStates["p1"]?.error?.contains("Iniciar sesión") == true)
        #expect(model.authProblem == "La sesión de gcloud ha caducado.")
    }

    @Test func testReloadWithoutGcloudShowsError() async {
        let (model, _) = makeModel(FakeRunner())
        model.gcloud = nil
        await model.reload(project: "p1")
        #expect(model.projectStates["p1"]?.error != nil)
    }

    @Test func testSearchFiltersLoadedVMs() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 0, stdout: instancesJSON([("web-01", "RUNNING", false), ("db", "RUNNING", false)]), stderr: "")
        let (model, _) = makeModel(runner, projects: ["p1", "p2"])
        await model.reloadTree()
        await model.setExpanded("p1", true)
        func shown() -> [String] {
            model.filteredGroups.flatMap(\.projects).map { "\($0.project.id):\(($0.instances ?? []).map(\.name).joined(separator: ","))" }
        }
        #expect(shown() == ["p1:db,web-01", "p2:"])
        model.searchText = "10.1.2.2"
        #expect(shown() == ["p1:db"])
        model.searchText = "p2"
        #expect(shown() == ["p2:"])
        model.searchText = "nada"
        #expect(model.filteredGroups.isEmpty)
    }

    @Test func testReloadTreeGroupsByOrganization() async {
        let runner = FakeRunner()
        runner.responses["projects list"] = ProcessResult(status: 0, stdout: """
            [{"projectId": "p2", "name": "Beta", "parent": {"type": "folder", "id": "f1"}},
             {"projectId": "p1", "name": "Alfa", "parent": {"type": "organization", "id": "1"}},
             {"projectId": "p3", "name": "Gamma"}]
            """, stderr: "")
        runner.responses["organizations list"] = ProcessResult(status: 0, stdout: #"[{"name": "organizations/1", "displayName": "cliente-a.com"}]"#, stderr: "")
        runner.responses["resource-manager folders describe f1"] = ProcessResult(status: 0, stdout: #"{"parent": "organizations/1"}"#, stderr: "")
        let (model, _) = makeModel(runner, projects: ["p2", "p1"])
        await model.reloadTree()
        // Barra lateral: solo los añadidos. Explorador (⌘N): todo lo que ve la cuenta.
        #expect(model.groups.map(\.title) == ["cliente-a.com"])
        #expect(model.groups[0].projects.map(\.id) == ["p1", "p2"])
        #expect(model.allGroups.map(\.title) == ["cliente-a.com", "Sin organización"])
        #expect(model.allGroups[1].projects.map(\.id) == ["p3"])
        #expect(model.treeError == nil)
        #expect(!model.isLoadingTree)
        #expect(runner.calls("resource-manager folders describe").count == 1)
        #expect(runner.calls("compute instances list").isEmpty)
    }

    @Test func testReloadTreeWithoutOrgPermission() async {
        let runner = FakeRunner()
        runner.responses["projects list"] = ProcessResult(status: 0, stdout: #"[{"projectId": "p1", "parent": {"type": "organization", "id": "77"}}]"#, stderr: "")
        runner.responses["organizations list"] = ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.organizations.list) PERMISSION_DENIED")
        let (model, _) = makeModel(runner, projects: [])
        await model.reloadTree()
        #expect(model.allGroups.map(\.title) == ["Organización 77"])
        #expect(model.groups.isEmpty)
        #expect(model.treeError == nil)
    }

    @Test func testReloadTreeAuthErrorKeepsManualAndSetsBanner() async {
        let runner = FakeRunner()
        runner.responses["projects list"] = ProcessResult(status: 1, stdout: "",
            stderr: "ERROR: (gcloud.projects.list) There was a problem refreshing your current auth tokens: Reauthentication failed.")
        let (model, _) = makeModel(runner)
        await model.reloadTree()
        #expect(model.groups.map(\.id) == ["manual"])
        #expect(model.groups[0].projects.map(\.id) == ["p1"])
        #expect(model.authProblem != nil)
        #expect(model.treeError == nil)
    }

    @Test func testReloadTreeOtherErrorIsShown() async {
        let runner = FakeRunner()
        runner.responses["projects list"] = ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.projects.list) Network is unreachable")
        let (model, _) = makeModel(runner)
        await model.reloadTree()
        #expect(model.treeError == "Network is unreachable")
        #expect(model.authProblem == nil)
        #expect(model.groups.map(\.id) == ["manual"])
    }

    @Test func testOldTreeLoadIsDroppedAfterAccountChange() async {
        let runner = FakeRunner()
        runner.responses["projects list"] = ProcessResult(status: 1, stdout: "", stderr: "ERROR: Reauthentication failed.")
        let (model, _) = makeModel(runner)
        let box = Box<AppModel?>(model)
        runner.hook = { argv in
            if argv.contains("projects") { await MainActor.run { box.value?.invalidateCache() } }
        }
        await model.reloadTree()
        #expect(model.authProblem == nil)
        #expect(model.treeError == nil)
        #expect(!model.isLoadingTree)
    }

    @Test func testSuccessfulTreeLoadClearsExpiredBanner() async {
        let (model, _) = makeModel(FakeRunner())
        model.authProblem = "La sesión de gcloud ha caducado."
        await model.reloadTree()
        #expect(model.authProblem == nil)
        #expect(model.treeLoaded)
    }

    @Test func testNoAccountBannerIsNotReplacedByExpired() async {
        let runner = FakeRunner()
        runner.responses["auth list"] = ProcessResult(status: 0, stdout: "[]", stderr: "")
        runner.responses["projects list"] = ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.projects.list) You do not currently have an active account selected.")
        let (model, _) = makeModel(runner)
        await model.reloadAll()
        #expect(model.authProblem == "No hay ninguna cuenta activa en gcloud.")
        #expect(!model.treeLoaded)
    }

    @Test func testExpandRetriesFailedLoad() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 1, stdout: "", stderr: "ERROR: boom")
        let (model, _) = makeModel(runner)
        await model.setExpanded("p1", true)
        #expect(model.projectStates["p1"]?.error == "boom")
        await model.setExpanded("p1", false)
        runner.listResult = ProcessResult(status: 0, stdout: "[]", stderr: "")
        await model.setExpanded("p1", true)
        #expect(model.projectStates["p1"]?.loaded == true)
        #expect(model.projectStates["p1"]?.error == nil)
    }

    @Test func testToggleFavoritesPersist() async {
        let (model, url) = makeModel(FakeRunner())
        model.setFavorite([linux, windows], true)
        #expect(model.isFavorite(linux.key) && model.isFavorite(windows.key))
        #expect(Config.load(from: url).favorites == [linux.key, windows.key])
        model.setFavorite([linux], false)
        #expect(!model.isFavorite(linux.key))
        #expect(Config.load(from: url).favorites == [windows.key])
    }

    @Test func testFavoriteInstancesInConfigOrderWithMissingAndSearch() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 0, stdout: instancesJSON([("web", "RUNNING", false), ("db", "RUNNING", false)]), stderr: "")
        let (model, _) = makeModel(runner, favorites: ["p1/europe-west1-b/web", "p1/z/gone", "p1/europe-west1-b/db"])
        #expect(model.favoriteInstances.isEmpty)
        await model.reload(project: "p1")
        #expect(model.favoriteInstances.map(\.name) == ["web", "db"])
        model.searchText = "10.1.2.2"
        #expect(model.filteredFavorites.map(\.key) == ["p1/europe-west1-b/db"])
        model.searchText = "gone"
        #expect(model.filteredFavorites.map(\.key) == ["p1/z/gone"])
    }

    @Test func testFavoriteEntriesExplainMissing() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 0, stdout: instancesJSON([("web", "RUNNING", false)]), stderr: "")
        let (model, _) = makeModel(runner, projects: ["p1", "p2"],
                                   favorites: ["p1/europe-west1-b/web", "p1/europe-west1-b/gone", "p9/z/x", "p2/z/y"])
        #expect(model.favoriteEntries.map(\.note) == ["Cargando…", "Cargando…", "Proyecto no añadido", "Cargando…"])
        await model.reload(project: "p1")
        runner.listResult = ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.compute.instances.list) Sin permiso")
        await model.reload(project: "p2")
        let entries = model.favoriteEntries
        #expect(entries.map(\.key) == ["p1/europe-west1-b/web", "p1/europe-west1-b/gone", "p9/z/x", "p2/z/y"])
        #expect(entries.map(\.note) == [nil, "Ya no existe", "Proyecto no añadido", "Sin permiso"])
        #expect(entries[0].instance?.name == "web")
        #expect(entries[2].name == "x")
    }

    @Test func testRemoveFavoriteKeys() async {
        let (model, url) = makeModel(FakeRunner(), favorites: ["p9/z/x", "p1/z/a"])
        model.removeFavorites(keys: ["p9/z/x"])
        #expect(model.favorites == ["p1/z/a"])
        #expect(Config.load(from: url).favorites == ["p1/z/a"])
    }

    @Test func testReloadOfRemovedProjectIsDropped() async {
        let runner = FakeRunner()
        let (model, _) = makeModel(runner)
        let box = Box<AppModel?>(model)
        runner.hook = { argv in
            if argv.contains("instances") { await MainActor.run { box.value?.removeProject("p1") } }
        }
        await model.reload(project: "p1")
        #expect(model.projectStates["p1"] == nil)
    }

    @Test func testReloadAllLoadsFavoriteProjects() async {
        let runner = FakeRunner()
        let (model, _) = makeModel(runner, projects: ["p1", "p2"], favorites: ["p2/z/x"])
        await model.reloadAll()
        #expect(runner.calls("compute instances list").map { $0[5] } == ["p2"])
    }

    @Test func testCollapseGroupsPersist() async {
        let (model, url) = makeModel(FakeRunner())
        await model.reloadTree()
        model.setGroupCollapsed("favorites", true)
        model.setGroupCollapsed("manual", true)
        #expect(model.isGroupCollapsed("manual"))
        #expect(Config.load(from: url).collapsedGroups == ["favorites", "manual"])
        model.setAllGroupsCollapsed(false)
        #expect(Config.load(from: url).collapsedGroups == ["favorites"])
        model.setGroupCollapsed("favorites", false)
        model.setAllGroupsCollapsed(true)
        #expect(Config.load(from: url).collapsedGroups == ["manual"])
    }

    @Test func testExpandLoadsOnceAndPersists() async {
        let runner = FakeRunner()
        let (model, url) = makeModel(runner)
        await model.setExpanded("p1", true)
        #expect(model.expandedProjects == ["p1"])
        #expect(model.projectStates["p1"]?.loaded == true)
        await model.setExpanded("p1", false)
        #expect(Config.load(from: url).expandedProjects == [])
        await model.setExpanded("p1", true)
        #expect(runner.calls("compute instances list").count == 1)
        #expect(Config.load(from: url).expandedProjects == ["p1"])
    }

    @Test func testReloadAllReloadsExpandedOnly() async {
        let runner = FakeRunner()
        let (model, _) = makeModel(runner, projects: ["p1", "p2"], expanded: ["p2", "gone"])
        #expect(model.expandedProjects == ["p2", "gone"])
        await model.reloadAll()
        #expect(runner.calls("projects list").count == 1)
        #expect(runner.calls("compute instances list").map { $0[5] } == ["p2"])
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
        #expect(model.groups.flatMap(\.projects).map(\.id) == ["p9"])
        #expect(model.expandedProjects == ["p9"])
        #expect(model.projectStates["p9"]?.loaded == true)
        #expect(Config.load(from: url).projects == ["p9"])
        model.removeProject("p9")
        #expect(model.groups.isEmpty)
        #expect(model.expandedProjects.isEmpty)
        #expect(Config.load(from: url).projects.isEmpty)
    }

    @Test func testAddProjectsFromExplorer() async throws {
        let runner = FakeRunner()
        let (model, url) = makeModel(runner)
        await model.addProjects(["p2", " p3 ", "p1", ""])
        #expect(Config.load(from: url).projects == ["p1", "p2", "p3"])
        #expect(model.expandedProjects == ["p2", "p3"])
        #expect(Set(runner.calls("compute instances list").map { $0[5] }) == ["p2", "p3"])
        #expect(model.groups.flatMap(\.projects).map(\.id).sorted() == ["p1", "p2", "p3"])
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

    @Test func testRefreshAccounts() async {
        let runner = FakeRunner()
        runner.responses["auth list"] = ProcessResult(status: 0, stdout: #"[{"account": "ana@a.com"}, {"account": "bea@b.com", "status": "ACTIVE"}]"#, stderr: "")
        let (model, _) = makeModel(runner)
        model.authProblem = "No hay ninguna cuenta activa en gcloud."
        await model.refreshAccounts()
        #expect(model.account == "bea@b.com")
        #expect(model.accounts == ["ana@a.com", "bea@b.com"])
        #expect(model.authProblem == nil)
    }

    @Test func testRefreshAccountsKeepsExpiredBanner() async {
        let (model, _) = makeModel(FakeRunner())
        model.authProblem = "La sesión de gcloud ha caducado."
        await model.refreshAccounts()
        #expect(model.authProblem == "La sesión de gcloud ha caducado.")
    }

    @Test func testNoActiveAccountSetsBanner() async {
        let runner = FakeRunner()
        runner.responses["auth list"] = ProcessResult(status: 0, stdout: #"[{"account": "ana@a.com"}]"#, stderr: "")
        let (model, _) = makeModel(runner)
        await model.refreshAccounts()
        #expect(model.account == nil)
        #expect(model.authProblem == "No hay ninguna cuenta activa en gcloud.")
    }

    @Test func testExpiredBannerNamesAccount() async {
        let runner = FakeRunner()
        runner.listResult = ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.compute.instances.list) Reauthentication failed.")
        let (model, _) = makeModel(runner)
        await model.refreshAccounts()
        await model.reload(project: "p1")
        #expect(model.authProblem == "La sesión de gcloud de ana@a.com ha caducado.")
    }

    @Test func testSwitchAccountClearsCacheAndReloads() async {
        let runner = FakeRunner()
        let (model, _) = makeModel(runner, expanded: ["p1"])
        await model.reloadAll()
        model.authProblem = "La sesión de gcloud ha caducado."
        await model.switchAccount("bea@b.com")
        #expect(runner.calls("config set account bea@b.com").count == 1)
        #expect(runner.calls("projects list").count == 2)
        #expect(runner.calls("compute instances list").count == 2)
        #expect(model.projectStates["p1"]?.loaded == true)
        #expect(model.authProblem == nil)
    }

    @Test func testSwitchAccountFailureAlerts() async {
        let runner = FakeRunner()
        runner.responses["config set account"] = ProcessResult(status: 1, stdout: "", stderr: "ERROR: (gcloud.config.set) boom")
        let (model, _) = makeModel(runner)
        await model.switchAccount("bea@b.com")
        #expect(model.alertMessage?.contains("boom") == true)
        #expect(runner.calls("projects list").isEmpty)
    }

    private func loginModel() -> (AppModel, FakeRunner, Box<[String?]>) {
        let runner = FakeRunner()
        let (model, _) = makeModel(runner)
        let asked = Box<[String?]>([])
        model.loginFactory = { account in
            asked.value.append(account)
            return Session(instance: nil, kind: .login, title: "Inicio de sesión")
        }
        return (model, runner, asked)
    }

    @Test func testOpenLoginOnlyOnce() {
        let (model, _, asked) = loginModel()
        model.openLogin(account: "ana@a.com")
        model.openLogin(account: "ana@a.com")
        #expect(model.sessions.count == 1)
        #expect(model.sessions[0].kind == .login)
        #expect(model.sessions[0].title == "Inicio de sesión")
        #expect(model.selectedSessionID == model.sessions[0].id)
        #expect(asked.value == ["ana@a.com"])
    }

    @Test func testOpenLoginForOtherAccountReplacesTab() {
        let (model, _, asked) = loginModel()
        model.openLogin(account: "ana@a.com")
        model.openLogin(account: nil)
        #expect(model.sessions.count == 1)
        #expect(asked.value == ["ana@a.com", nil])
        #expect(model.selectedSessionID == model.sessions[0].id)
    }

    @Test func testLoginSuccessResetsProjectCache() async {
        let (model, _, _) = loginModel()
        await model.reload(project: "p1")
        #expect(model.projectStates["p1"] != nil)
        model.openLogin(account: nil)
        await model.loginEnded(model.sessions[0].id, code: 0)
        #expect(model.projectStates["p1"] == nil)
    }

    @Test func testLoginSuccessClosesTabAndClearsBanner() async {
        let (model, runner, _) = loginModel()
        model.authProblem = "La sesión de gcloud ha caducado."
        model.openLogin(account: nil)
        await model.loginEnded(model.sessions[0].id, code: 0)
        #expect(model.sessions.isEmpty)
        #expect(model.authProblem == nil)
        #expect(runner.calls("projects list").count == 1)
    }

    @Test func testLoginFailureKeepsTab() async {
        let (model, runner, _) = loginModel()
        model.openLogin(account: nil)
        await model.loginEnded(model.sessions[0].id, code: 1)
        #expect(model.sessions.count == 1)
        #expect(runner.calls("projects list").isEmpty)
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
        #expect(model.sessions[0].instance?.isRunning == true)
    }
}
