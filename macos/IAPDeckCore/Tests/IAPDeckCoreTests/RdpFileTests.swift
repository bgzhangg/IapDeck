import Foundation
import Testing
@testable import IAPDeckCore

@Suite struct RdpFileTests {
    @Test func testContentsWithDomain() {
        let text = RdpFile.contents(port: 33890, username: "admin", domain: "CORP")
        let lines = text.components(separatedBy: "\r\n")
        #expect(lines.contains("full address:s:localhost:33890"))
        #expect(lines.contains(#"username:s:CORP\admin"#))
        for key in ["screen mode id:i:1", "dynamic resolution:i:1", "redirectclipboard:i:1", "audiomode:i:0"] {
            #expect(lines.contains(key))
        }
        #expect(!text.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
        #expect(!text.lowercased().contains("password"))
    }

    @Test func testContentsWithoutDomain() {
        let lines = RdpFile.contents(port: 1, username: "admin", domain: "").components(separatedBy: "\r\n")
        #expect(lines.contains("username:s:admin"))
    }

    @Test func testContentsWithoutUserOmitsUsernameLine() {
        let text = RdpFile.contents(port: 33890, username: "", domain: "CORP")
        #expect(!text.contains("username:"))
        #expect(text.contains("full address:s:localhost:33890"))
    }

    @Test func testWriteUsesVMNameAndPrivatePermissions() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rdp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = try RdpFile.write("x\r\n", vmName: "win-ad", in: tmp)
        #expect(url.lastPathComponent == "win-ad.rdp")
        #expect(url.deletingLastPathComponent().standardizedFileURL == tmp.standardizedFileURL)
        #expect(try String(contentsOf: url, encoding: .utf8) == "x\r\n")
        let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        #expect(perms?.intValue == 0o600)
    }

    @Test func testWriteSanitizesName() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rdp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = try RdpFile.write("x", vmName: "a/b:c", in: tmp)
        #expect(url.lastPathComponent == "a-b-c.rdp")
    }
}
