import Foundation
import Testing
@testable import IAPDeckCore

private func tempConfigURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("iapdeck-cfg-\(UUID().uuidString)")
        .appendingPathComponent("sub/config.json")
}

private func readJSON(_ url: URL) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
}

@Suite struct ConfigTests {
    @Test func testDefaultURL() {
        #expect(Config.defaultURL().path.hasSuffix("Library/Application Support/IAP Deck/config.json"))
    }

    @Test func testExpandedProjectsRoundTripKeepsLinuxKeys() throws {
        let url = tempConfigURL()
        let c = Config.load(from: url)
        #expect(c.expandedProjects == [])
        c.addProject("manual")
        c.expandedProjects = ["b", "a"]
        try c.save()
        let c2 = Config.load(from: url)
        #expect(c2.expandedProjects == ["b", "a"])
        #expect(c2.projects == ["manual"])
        let json = try readJSON(url)
        #expect((json["macos"] as? [String: Any])?["expanded_projects"] as? [String] == ["b", "a"])
    }

    @Test func testFavoritesUseLinuxFormat() throws {
        let url = tempConfigURL()
        let c = Config.load(from: url)
        c.setFavorite("p/z/a", true)
        c.setFavorite("p/z/b", true)
        c.setFavorite("p/z/a", true)
        #expect(c.favorites == ["p/z/a", "p/z/b"])
        #expect(c.isFavorite("p/z/b"))
        c.setFavorite("p/z/a", false)
        try c.save()
        let json = try readJSON(url)
        #expect(json["favorites"] as? [String] == ["p/z/b"])
        #expect(Config.load(from: url).favorites == ["p/z/b"])
    }

    @Test func testCollapsedGroups() throws {
        let url = tempConfigURL()
        let c = Config.load(from: url)
        #expect(c.collapsedGroups == [])
        c.collapsedGroups = ["org:1", "favorites"]
        try c.save()
        #expect(Config.load(from: url).collapsedGroups == ["org:1", "favorites"])
        #expect((try readJSON(url)["macos"] as? [String: Any])?["collapsed_groups"] as? [String] == ["org:1", "favorites"])
    }

    @Test func testRoundTrip() throws {
        let url = tempConfigURL()
        let c = Config.load(from: url)
        c.addProject("p1")
        c.addProject("p2")
        c.setRdpUser("p1/z/w", .init(username: "admin", domain: "CORP"))
        try c.save()
        let c2 = Config.load(from: url)
        #expect(c2.projects == ["p1", "p2"])
        #expect(c2.rdpUser("p1/z/w") == .init(username: "admin", domain: "CORP"))
        let json = try readJSON(url)
        let rdp = json["rdp"] as? [String: [String: String]]
        #expect(rdp?["p1/z/w"] == ["username": "admin", "domain": "CORP"])
    }

    @Test func testHasRdpUser() throws {
        let url = tempConfigURL()
        let c = Config.load(from: url)
        #expect(!c.hasRdpUser("k"))
        c.setRdpUser("k", .init(username: "", domain: ""))
        #expect(c.hasRdpUser("k"))
        try c.save()
        #expect(Config.load(from: url).hasRdpUser("k"))
    }

    @Test func testUnknownRdpUserIsEmpty() {
        #expect(Config.load(from: tempConfigURL()).rdpUser("x") == .init(username: "", domain: ""))
    }

    @Test func testCorruptFileGivesEmpty() throws {
        let url = tempConfigURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: url)
        let c = Config.load(from: url)
        #expect(c.projects.isEmpty)
        try Data("[1,2]".utf8).write(to: url)
        #expect(Config.load(from: url).projects.isEmpty)
    }

    @Test func testSaveCreatesDirectory() throws {
        let url = tempConfigURL()
        #expect(!FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
        let c = Config.load(from: url)
        c.addProject("p")
        try c.save()
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func testAddProjectTrimsAndDedups() {
        let c = Config.load(from: tempConfigURL())
        c.addProject(" p1 ")
        c.addProject("p1")
        c.addProject("")
        c.addProject("   ")
        #expect(c.projects == ["p1"])
    }

    @Test func testRemoveProject() {
        let c = Config.load(from: tempConfigURL())
        c.addProject("a")
        c.addProject("b")
        c.removeProject("a")
        c.removeProject("nope")
        #expect(c.projects == ["b"])
    }

    @Test func testPreservesUnknownKeys() throws {
        let url = tempConfigURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let linux: [String: Any] = [
            "projects": ["p1"],
            "favorites": ["p1/z/a"],
            "groups": ["G": ["p1/z/a"]],
            "prefs": ["terminal_font_size": 11, "restore_sessions": "ask"],
            "rdp": ["p1/z/w": ["username": "u", "domain": ""]],
        ]
        try JSONSerialization.data(withJSONObject: linux).write(to: url)
        let c = Config.load(from: url)
        c.addProject("p2")
        try c.save()
        let json = try readJSON(url)
        #expect(json["projects"] as? [String] == ["p1", "p2"])
        #expect(json["favorites"] as? [String] == ["p1/z/a"])
        #expect(json["groups"] as? [String: [String]] == ["G": ["p1/z/a"]])
        let prefs = json["prefs"] as? [String: Any]
        #expect(prefs?["terminal_font_size"] as? Int == 11)
        #expect(prefs?["restore_sessions"] as? String == "ask")
    }

    @Test func testRdpPortAssignsAndPersists() throws {
        let url = tempConfigURL()
        let c = Config.load(from: url)
        #expect(c.rdpPort(for: "p/z/a", isFree: { _ in true }) == 33890)
        #expect(c.rdpPort(for: "p/z/b", isFree: { _ in true }) == 33891)
        #expect(c.rdpPort(for: "p/z/a", isFree: { _ in false }) == 33890)
        try c.save()
        let c2 = Config.load(from: url)
        #expect(c2.rdpPort(for: "p/z/a", isFree: { _ in true }) == 33890)
        #expect(c2.rdpPort(for: "p/z/b", isFree: { _ in true }) == 33891)
        let ports = try readJSON(url)["rdp_ports"] as? [String: Int]
        #expect(ports == ["p/z/a": 33890, "p/z/b": 33891])
    }

    @Test func testRdpPortSkipsBusyPorts() {
        let c = Config.load(from: tempConfigURL())
        #expect(c.rdpPort(for: "p/z/a", isFree: { $0 != 33890 }) == 33891)
    }

    @Test func testMacSettingsUnderMacosKey() throws {
        let url = tempConfigURL()
        let c = Config.load(from: url)
        #expect(c.terminalFontSize == 13)
        #expect(c.gcloudPath == nil)
        c.gcloudPath = "/opt/x/gcloud"
        c.terminalFontSize = 15
        try c.save()
        let mac = try readJSON(url)["macos"] as? [String: Any]
        #expect(mac?["gcloud_path"] as? String == "/opt/x/gcloud")
        #expect(mac?["terminal_font_size"] as? Int == 15)
        let c2 = Config.load(from: url)
        #expect(c2.gcloudPath == "/opt/x/gcloud")
        #expect(c2.terminalFontSize == 15)
        c2.gcloudPath = nil
        try c2.save()
        #expect(Config.load(from: url).gcloudPath == nil)
    }
}
