import Foundation
import Testing
@testable import IAPDeckCore

/// Funciones que ya tenía la versión Linux: mismo formato de config y mismos comandos.
@Suite struct ParityTests {
    private func temp() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("iapdeck-par-\(UUID().uuidString)/config.json")
    }

    private func write(_ json: String) throws -> URL {
        let url = temp()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
        return url
    }

    private let vm = Instance(project: "p", zone: "z", name: "web", status: "RUNNING", os: .linux)

    @Test func testGroups() throws {
        let url = temp()
        let c = Config.load(from: url)
        c.addToGroup("  Producción ", "p/z/a")
        c.addToGroup("Producción", "p/z/a")
        c.addToGroup("Producción", "p/z/b")
        c.addToGroup("  ", "p/z/b")
        c.addToGroup("alfa", "p/z/b")
        #expect(c.groups == ["Producción": ["p/z/a", "p/z/b"], "alfa": ["p/z/b"]])
        #expect(c.groupNames == ["alfa", "Producción"])
        #expect(c.groups(of: "p/z/b") == ["alfa", "Producción"])
        c.removeFromGroup("alfa", "p/z/b")
        #expect(c.groupNames == ["Producción"], "un grupo vacío desaparece")
        try c.save()
        let again = Config.load(from: url)
        #expect(again.groups == ["Producción": ["p/z/a", "p/z/b"]])
        c.deleteGroup("Producción")
        #expect(c.groups.isEmpty)
    }

    @Test func testRdpSettingsReadLinuxFormat() throws {
        let url = try write(#"{"rdp_settings": {"p/z/win": {"display": "fixed", "width": 1280, "height": 720, "multimon": true, "scale": 140, "drive": "/home/ana", "sound": false}, "p/z/raro": {"display": "otro", "scale": 999}}}"#)
        let c = Config.load(from: url)
        var s = c.rdpSettings("p/z/win")
        #expect(s == RdpSettings(display: .fixed, width: 1280, height: 720, multimon: true, scale: 140, drive: "/home/ana", sound: false))
        #expect(c.rdpSettings("p/z/raro") == RdpSettings(), "valores desconocidos: los de fábrica")
        #expect(c.rdpSettings("p/z/nada") == RdpSettings())
        s.display = .fullscreen
        c.setRdpSettings("p/z/win", s)
        try c.save()
        let again = Config.load(from: url)
        #expect(again.rdpSettings("p/z/win").display == .fullscreen)
        #expect(again.rdpSettings("p/z/win").drive == "/home/ana", "la carpeta de Linux no se pierde")
    }

    @Test func testShareFolderIsMacOnly() throws {
        let url = temp()
        let c = Config.load(from: url)
        #expect(!c.sharesFolder("k"))
        c.setSharesFolder("k", true)
        c.setSharesFolder("k", true)
        try c.save()
        let again = Config.load(from: url)
        #expect(again.sharesFolder("k"))
        c.setSharesFolder("k", false)
        #expect(!c.sharesFolder("k"))
    }

    @Test func testSshSettingsAndPrefs() throws {
        let url = temp()
        let c = Config.load(from: url)
        #expect(c.sshSettings("k") == SshSettings())
        #expect(c.restoreSessions == .ask)
        #expect(c.autoRefreshMinutes == 2)
        c.setSshSettings("k", SshSettings(user: "ana", keyFile: "/k/id"))
        c.restoreSessions = .always
        c.autoRefreshMinutes = 0
        try c.save()
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect((json["ssh_settings"] as? [String: [String: String]]) == ["k": ["user": "ana", "key_file": "/k/id"]])
        #expect((json["prefs"] as? [String: Any])?["restore_sessions"] as? String == "always")
        let again = Config.load(from: url)
        #expect(again.sshSettings("k") == SshSettings(user: "ana", keyFile: "/k/id"))
        #expect(again.restoreSessions == .always)
        #expect(again.autoRefreshMinutes == 0)
    }

    @Test func testLastSessions() throws {
        let url = temp()
        let c = Config.load(from: url)
        let win = Instance(project: "p", zone: "z", name: "win", status: "RUNNING", os: .windows)
        c.setLastSessions([vm, win, vm])
        try c.save()
        let last = Config.load(from: url).lastSessions
        #expect(last.map(\.key) == ["p/z/web", "p/z/win"])
        #expect(last.map(\.os) == [.linux, .windows])
        #expect(last.map(\.isRunning) == [true, true])
        let bad = Config.load(from: try write(#"{"last_sessions": [{"project": "p"}, {"project": "p", "zone": "z", "name": "x"}]}"#))
        #expect(bad.lastSessions.map(\.name) == ["x"])
    }

    @Test func testCommands() {
        let loc = ["--zone", "z", "--project", "p"]
        #expect(Commands.ssh(vm, SshSettings()) == ["gcloud", "compute", "ssh", "web"] + loc + ["--tunnel-through-iap"])
        #expect(Commands.ssh(vm, SshSettings(user: "ana", keyFile: "/k"))
            == ["gcloud", "compute", "ssh", "ana@web"] + loc + ["--tunnel-through-iap", "--ssh-key-file", "/k"])
        #expect(Commands.scpUpload(vm, localPaths: ["/a b", "/c"], remoteDir: "~/")
            == ["gcloud", "compute", "scp", "--recurse", "/a b", "/c", "web:~/"] + loc + ["--tunnel-through-iap"])
        #expect(Commands.scpDownload(vm, remotePath: "/var/log", localDir: "/tmp")
            == ["gcloud", "compute", "scp", "--recurse", "web:/var/log", "/tmp"] + loc + ["--tunnel-through-iap"])
        let own = SshSettings(user: "ana", keyFile: "/k")
        #expect(Commands.scpUpload(vm, localPaths: ["/a"], remoteDir: "~/", own)
            == ["gcloud", "compute", "scp", "--recurse", "/a", "ana@web:~/"] + loc + ["--tunnel-through-iap", "--ssh-key-file", "/k"])
        #expect(Commands.scpDownload(vm, remotePath: "x", localDir: "/tmp", own).contains("ana@web:x"))
        #expect(Commands.serialOutput(vm, start: 12)
            == ["gcloud", "compute", "instances", "get-serial-port-output", "web"] + loc + ["--start", "12"])
        #expect(Commands.resetWindowsPassword(vm, username: "adm")
            == ["gcloud", "compute", "reset-windows-password", "web", "--user", "adm"] + loc + ["--quiet", "--format", "json"])
    }

    @Test func testParsers() throws {
        #expect(parseSerialNextStart("Specify --start=4567 in the next get-serial-port-output") == 4567)
        #expect(parseSerialNextStart("nada") == nil)
        let creds = try parseResetWindowsPassword(json: Data(#"{"ip_address": "1", "password": "s3cr", "username": "adm"}"#.utf8))
        #expect(creds.username == "adm")
        #expect(creds.password == "s3cr")
        #expect(throws: (any Error).self) { _ = try parseResetWindowsPassword(json: Data("{}".utf8)) }
    }

    @Test func testRdpFileOptions() {
        func lines(_ s: RdpSettings, share: Bool = false) -> [String] {
            RdpFile.contents(port: 1, username: "", domain: "", settings: s, shareFolder: share).components(separatedBy: "\r\n")
        }
        let base = lines(RdpSettings())
        #expect(base.contains("screen mode id:i:1"))
        #expect(base.contains("use multimon:i:0"))
        #expect(base.contains("dynamic resolution:i:1"))
        #expect(base.contains("audiomode:i:0"))
        #expect(base.contains("drivestoredirect:s:"))
        #expect(!base.contains { $0.hasPrefix("desktopwidth") || $0.hasPrefix("desktopscalefactor") })

        let full = lines(RdpSettings(display: .fullscreen, multimon: true, scale: 180, sound: false), share: true)
        #expect(full.contains("screen mode id:i:2"))
        #expect(full.contains("use multimon:i:1"))
        #expect(full.contains("desktopscalefactor:i:175"))
        #expect(full.contains("audiomode:i:2"))
        #expect(full.contains("drivestoredirect:s:*"))

        let fixed = lines(RdpSettings(display: .fixed, width: 1280, height: 720, multimon: true, scale: 140))
        #expect(fixed.contains("desktopwidth:i:1280"))
        #expect(fixed.contains("desktopheight:i:720"))
        #expect(fixed.contains("dynamic resolution:i:0"))
        #expect(fixed.contains("use multimon:i:0"), "varios monitores solo en pantalla completa")
        #expect(fixed.contains("desktopscalefactor:i:150"))
    }
}
