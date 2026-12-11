import Foundation
import Testing
@testable import IAPDeckCore

private func data(_ s: String) -> Data { Data(s.utf8) }

@Suite struct CloudProjectsTests {
    @Test func testParseProjectsActiveOnlyWithParents() throws {
        let json = """
        [
          {"projectId": "web", "name": "Web", "lifecycleState": "ACTIVE",
           "parent": {"type": "organization", "id": "111"}},
          {"projectId": "datos", "name": "Datos", "lifecycleState": "ACTIVE",
           "parent": {"type": "folder", "id": "222"}},
          {"projectId": "suelto", "lifecycleState": "ACTIVE"},
          {"projectId": "borrado", "name": "Borrado", "lifecycleState": "DELETE_REQUESTED"}
        ]
        """
        let projects = try parseProjects(json: data(json))
        #expect(projects == [
            CloudProject(id: "web", name: "Web", parent: ResourceRef(kind: .organization, id: "111")),
            CloudProject(id: "datos", name: "Datos", parent: ResourceRef(kind: .folder, id: "222")),
            CloudProject(id: "suelto", name: "suelto", parent: nil),
        ])
    }

    @Test func testParseProjectsRejectsNonList() {
        #expect(throws: (any Error).self) { try parseProjects(json: data("{}")) }
        #expect(throws: (any Error).self) { try parseProjects(json: data("no json")) }
    }

    @Test func testParseOrganizations() throws {
        let json = """
        [{"name": "organizations/111", "displayName": "cliente-a.com"},
         {"name": "organizations/333"}]
        """
        #expect(try parseOrganizations(json: data(json)) == [
            Organization(id: "111", displayName: "cliente-a.com"),
            Organization(id: "333", displayName: "333"),
        ])
    }

    @Test func testParseFolderParent() throws {
        #expect(try parseFolderParent(json: data(#"{"name": "folders/2", "parent": "organizations/1"}"#))
            == ResourceRef(kind: .organization, id: "1"))
        #expect(try parseFolderParent(json: data(#"{"name": "folders/2", "parent": "folders/9"}"#))
            == ResourceRef(kind: .folder, id: "9"))
        #expect(try parseFolderParent(json: data(#"{"name": "folders/2"}"#)) == nil)
    }

    @Test func testResourceRefParse() {
        #expect(ResourceRef.parse("organizations/12") == ResourceRef(kind: .organization, id: "12"))
        #expect(ResourceRef.parse("folders/34") == ResourceRef(kind: .folder, id: "34"))
        #expect(ResourceRef.parse("projects/5") == nil)
        #expect(ResourceRef.parse("folders/") == nil)
        #expect(ResourceRef.parse("") == nil)
    }
}
