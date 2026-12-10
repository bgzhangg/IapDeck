import AppKit
import Foundation
import IAPDeckCore
import Testing
@testable import IAPDeckKit

@MainActor
private final class FakeOpener: RdpOpener {
    var opened: [URL] = []
    var installed = true
    func open(_ url: URL) -> Bool {
        guard installed else { return false }
        opened.append(url)
        return true
    }
}

private let win = Instance(project: "p1", zone: "z", name: "win-ad", status: "RUNNING", os: .windows)

private func server(_ port: Int) -> [String] {
    ["/usr/bin/python3", "-m", "http.server", String(port), "--bind", "127.0.0.1"]
}

@MainActor
private struct Fixture {
    let config: Config
    let keychain = Keychain(service: "io.github.bgzhangg.IapDeck.tests")
    let pasteboard = NSPasteboard(name: .init("IAPDeckTests-\(UUID().uuidString)"))
    let opener = FakeOpener()
    let rdpDir = FileManager.default.temporaryDirectory.appendingPathComponent("rdp-\(UUID().uuidString)")

    init() {
        config = Config.load(from: FileManager.default.temporaryDirectory
            .appendingPathComponent("iapdeck-rdp-\(UUID().uuidString)/config.json"))
        config.setRdpUser(win.key, .init(username: "admin", domain: "CORP"))
    }

    func session(_ command: @escaping (Int) -> [String] = server) -> RdpSession {
        RdpSession(instance: win, config: config, environment: [:], tunnelCommand: command,
                   keychain: keychain, clipboard: PasswordClipboard(pasteboard: pasteboard, clearAfter: 30),
                   opener: opener, rdpDirectory: rdpDir)
    }

    func cleanup() {
        try? keychain.delete(key: win.key)
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: rdpDir)
    }
}

private func waitUntil(_ seconds: Double, _ cond: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if cond() { return true }
        try? await Task.sleep(nanoseconds: 50_000_000)
    }
    return cond()
}

@MainActor
@Suite(.serialized) struct RdpSessionTests {
    @Test func testConnectOpensTunnelWritesRdpAndOpensWindowsApp() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        let s = f.session()
        await s.connect()
        defer { s.close() }
        let port = try #require(s.port)
        #expect(s.state == .open)
        #expect(isPortOpen(port))
        #expect(f.opener.opened.count == 1)
        let url = try #require(f.opener.opened.first)
        #expect(url.lastPathComponent == "win-ad.rdp")
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("full address:s:localhost:\(port)"))
        #expect(text.contains(#"username:s:CORP\admin"#))
        // El puerto queda fijo para la VM y guardado.
        let saved = Config.load(from: f.config.url).rdpPort(for: win.key, isFree: { _ in true })
        #expect(saved == port)
    }

    @Test func testWindowsAppMissingKeepsTunnel() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        f.opener.installed = false
        let s = f.session()
        await s.connect()
        defer { s.close() }
        #expect(s.state == .windowsAppMissing)
        #expect(isPortOpen(try #require(s.port)))
    }

    @Test func testPasswordCopiedWhenStored() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        try f.keychain.store(key: win.key, password: "pä ss\\wörd")
        let s = f.session()
        await s.connect()
        defer { s.close() }
        #expect(f.pasteboard.string(forType: .string) == "pä ss\\wörd")
        #expect(s.notice?.contains("⌘V") == true)
    }

    @Test func testNoPasswordNoClipboard() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        let s = f.session()
        await s.connect()
        defer { s.close() }
        #expect(f.pasteboard.string(forType: .string) == nil)
        s.copyPassword()
        #expect(s.notice?.contains("No hay contraseña") == true)
    }

    @Test func testPortInUseThenOtherPortOnce() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        let blocker = IapTunnel(environment: [:], commandFactory: server)
        defer { blocker.stop() }
        let busy = try await blocker.start(timeout: 15)
        // La VM ya tenía asignado el puerto que ahora ocupa otro proceso.
        let fixed = f.config.rdpPort(for: win.key, isFree: { $0 == busy })
        try #require(fixed == busy)
        let s = f.session()
        await s.connect()
        defer { s.close() }
        #expect(s.state == .portInUse(fixed))
        await s.useOtherPortOnce()
        #expect(s.state == .open)
        #expect(s.port != fixed)
        #expect(f.config.rdpPort(for: win.key, isFree: { _ in true }) == fixed)
    }

    @Test func testTunnelFailureShowsGcloudError() async {
        let f = Fixture()
        defer { f.cleanup() }
        let s = f.session { _ in ["/bin/sh", "-c", "echo 'ERROR: (gcloud.compute.start-iap-tunnel) sin permiso' >&2; exit 1"] }
        await s.connect()
        #expect(s.state == .failed("sin permiso"))
        #expect(f.opener.opened.isEmpty)
    }

    @Test func testUnexpectedTunnelExitShowsFailed() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        let s = f.session()
        await s.connect()
        defer { s.close() }
        let pid = try #require(s.tunnelProcessIdentifier)
        kill(pid, SIGKILL)
        #expect(await waitUntil(3) {
            if case .failed = s.state { return true }
            return false
        })
    }

    @Test func testReconnectWhileOpenKeepsFixedPort() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        let s = f.session()
        await s.connect()
        defer { s.close() }
        let port = try #require(s.port)
        await s.reconnect()
        #expect(s.state == .open)
        #expect(s.port == port)
        #expect(f.opener.opened.count == 2)
    }

    @Test func testDisconnectAndCloseCleanUp() async throws {
        let f = Fixture()
        defer { f.cleanup() }
        let s = f.session()
        await s.connect()
        let port = try #require(s.port)
        s.disconnect()
        #expect(s.state == .disconnected)
        #expect(await waitUntil(5) { !isPortOpen(port) })
        let rdp = try #require(f.opener.opened.first)
        #expect(FileManager.default.fileExists(atPath: rdp.path))
        s.close()
        #expect(!FileManager.default.fileExists(atPath: rdp.path))
    }
}
