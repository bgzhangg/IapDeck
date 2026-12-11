import Foundation
import Testing
@testable import IAPDeckCore

private final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}

private func org(_ id: String) -> ResourceRef { ResourceRef(kind: .organization, id: id) }
private func folder(_ id: String) -> ResourceRef { ResourceRef(kind: .folder, id: id) }
private func proj(_ id: String, _ name: String? = nil, _ parent: ResourceRef? = nil) -> CloudProject {
    CloudProject(id: id, name: name ?? id, parent: parent)
}
private func vm(_ project: String, _ name: String, ip: String? = nil, zone: String = "europe-west1-b") -> Instance {
    Instance(project: project, zone: zone, name: name, status: "RUNNING", os: .linux, internalIP: ip)
}

@Suite struct ProjectTreeTests {
    @Test func testFolderChainResolvesToOrganization() async {
        let parents: [String: ResourceRef] = ["f1": folder("f2"), "f2": org("1"), "f3": folder("f2")]
        let calls = Calls()
        let result = await resolveFolderOrganizations(["f1", "f3"]) { id in
            calls.add(id)
            return parents[id]
        }
        #expect(result == ["f1": "1", "f3": "1"])
        #expect(calls.all.sorted() == ["f1", "f2", "f3"])
    }

    @Test func testFolderWithoutAccessIsAbsent() async {
        let result = await resolveFolderOrganizations(["f1", "f9"]) { id in
            id == "f1" ? folder("f2") : nil
        }
        #expect(result.isEmpty)
    }

    @Test func testFolderLoopStops() async {
        let result = await resolveFolderOrganizations(["a"]) { id in
            id == "a" ? folder("b") : folder("a")
        }
        #expect(result.isEmpty)
    }

    @Test func testGroupsOrderAndTitles() {
        let groups = buildProjectGroups(
            projects: [proj("z", "Zeta", org("2")), proj("a", "Alfa", org("2")),
                       proj("b", "Beta", org("1")), proj("x", "Equis", org("42")),
                       proj("s", "Suelto"), proj("f", "En carpeta", folder("f1")),
                       proj("g", "Carpeta cerrada", folder("f9"))],
            organizations: [Organization(id: "2", displayName: "beta.com"),
                            Organization(id: "1", displayName: "alfa.com")],
            folderOrganizations: ["f1": "1"],
            manual: ["solo-mano", "a"])
        #expect(groups.map(\.title)
            == ["alfa.com", "beta.com", "Organización 42", "Sin organización", "Carpetas sin acceso", "Otros proyectos"])
        #expect(groups.map(\.id) == ["org:1", "org:2", "org:42", "no-org", "no-access", "manual"])
        #expect(groups[0].projects.map(\.id) == ["b", "f"])
        #expect(groups[1].projects.map(\.id) == ["a", "z"])
        #expect(groups[3].projects.map(\.id) == ["s"])
        #expect(groups[4].projects.map(\.id) == ["g"])
        #expect(groups[5].projects.map(\.id) == ["solo-mano"])
        #expect(groups[5].kind == .manual && groups[0].kind == .organization)
    }

    @Test func testManualProjectListedByAccountAppearsOnce() {
        let groups = buildProjectGroups(projects: [proj("p", "P", org("1"))], organizations: [],
                                        folderOrganizations: [:], manual: ["p"])
        #expect(groups.map(\.id) == ["org:1"])
        #expect(groups.flatMap(\.projects).map(\.id) == ["p"])
    }

    /// Barra lateral: solo los proyectos añadidos, en su organización.
    @Test func testSidebarGroupsOnlyAddedProjects() {
        let cloud = [proj("a", "Alfa", org("1")), proj("b", "Beta", org("2")), proj("c", "Gamma", folder("f1"))]
        let groups = buildSidebarGroups(projects: cloud,
                                        organizations: [Organization(id: "1", displayName: "uno.com")],
                                        folderOrganizations: ["f1": "1"], added: ["c", "x", "a"])
        #expect(groups.map(\.id) == ["org:1", "manual"])
        #expect(groups[0].projects.map(\.id) == ["a", "c"])
        #expect(groups[1].projects.map(\.id) == ["x"])
        #expect(buildSidebarGroups(projects: cloud, organizations: [], folderOrganizations: [:], added: []).isEmpty)
    }

    private var sample: [ProjectGroup] {
        buildProjectGroups(
            projects: [proj("web-prod", "Web", org("1")), proj("datos", "Datos", org("1")),
                       proj("otro", "Otro", org("2"))],
            organizations: [Organization(id: "1", displayName: "cliente-a.com"),
                            Organization(id: "2", displayName: "cliente-b.com")],
            folderOrganizations: [:], manual: [])
    }

    private let loaded = ["datos": [vm("datos", "db-01", ip: "10.0.0.5"), vm("datos", "etl")]]

    @Test func testEmptyQueryShowsAll() {
        let f = filterGroups(sample, instances: loaded, query: "  ")
        #expect(f.map(\.group.id) == ["org:1", "org:2"])
        #expect(f[0].projects.map(\.project.id) == ["datos", "web-prod"])
        #expect(f[0].projects[0].instances?.count == 2)
        #expect(f[0].projects[1].instances == nil)
        #expect(f.flatMap(\.projects).allSatisfy { !$0.vmMatch })
    }

    @Test func testFilterByOrganization() {
        let f = filterGroups(sample, instances: loaded, query: "CLIENTE-A")
        #expect(f.map(\.group.id) == ["org:1"])
        #expect(f[0].projects.count == 2)
        #expect(f[0].projects[0].instances?.count == 2)
    }

    @Test func testFilterByProjectNameOrId() {
        #expect(filterGroups(sample, instances: loaded, query: "web").flatMap(\.projects).map(\.project.id) == ["web-prod"])
        #expect(filterGroups(sample, instances: loaded, query: "prod").flatMap(\.projects).map(\.project.id) == ["web-prod"])
        let byName = filterGroups(sample, instances: loaded, query: "datos").flatMap(\.projects)
        #expect(byName.first?.instances?.count == 2)
        #expect(byName.first?.vmMatch == false)
    }

    @Test func testFilterByVMKeepsOnlyMatches() {
        let byIP = filterGroups(sample, instances: loaded, query: "10.0.0.5")
        #expect(byIP.map(\.group.id) == ["org:1"])
        #expect(byIP[0].projects.map(\.project.id) == ["datos"])
        #expect(byIP[0].projects[0].instances?.map(\.name) == ["db-01"])
        #expect(byIP[0].projects[0].vmMatch)
        #expect(filterGroups(sample, instances: loaded, query: "etl").first?.projects.first?.instances?.map(\.name) == ["etl"])
    }

    @Test func testFilterIgnoresAccents() {
        let groups = buildProjectGroups(projects: [proj("p", "Facturación", org("9"))], organizations: [],
                                        folderOrganizations: [:], manual: [])
        #expect(filterGroups(groups, instances: [:], query: "organizacion").map(\.group.id) == ["org:9"])
        #expect(filterGroups(groups, instances: [:], query: "FACTURACION").flatMap(\.projects).map(\.project.id) == ["p"])
    }

    @Test func testFilterInstances() {
        let vms = [vm("datos", "db-01", ip: "10.0.0.5"), vm("web-prod", "Caché", zone: "us-east1-b")]
        #expect(filterInstances(vms, query: "").count == 2)
        #expect(filterInstances(vms, query: "10.0.0.5").map(\.name) == ["db-01"])
        #expect(filterInstances(vms, query: "us-east").map(\.name) == ["Caché"])
        #expect(filterInstances(vms, query: "cache").map(\.name) == ["Caché"])
        #expect(filterInstances(vms, query: "WEB-PROD").map(\.name) == ["Caché"])
        #expect(filterInstances(vms, query: "nada").isEmpty)
    }

    @Test func testFilterIgnoresUnloadedProjectsForVMs() {
        #expect(filterGroups(sample, instances: [:], query: "db-01").isEmpty)
    }
}
