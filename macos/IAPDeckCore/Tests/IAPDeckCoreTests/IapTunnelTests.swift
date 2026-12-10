import Foundation
import Testing
@testable import IAPDeckCore

private func server(_ port: Int) -> [String] {
    ["/usr/bin/python3", "-m", "http.server", String(port), "--bind", "127.0.0.1"]
}

private func processExists(_ pid: Int32) -> Bool {
    kill(pid, 0) == 0
}

private func waitUntil(_ seconds: Double, _ cond: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if cond() { return true }
        try? await Task.sleep(nanoseconds: 50_000_000)
    }
    return cond()
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0
    private var _last = ""
    func hit(_ msg: String) { lock.lock(); _count += 1; _last = msg; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return _count }
}

private final class TunnelBox: @unchecked Sendable {
    var tunnel: IapTunnel?
}

@Suite(.serialized) struct IapTunnelTests {
    @Test func testStopDuringStartSetupIsNotLost() async {
        let box = TunnelBox()
        // stop() llega mientras start() prepara el proceso (aquí, dentro de commandFactory).
        let tunnel = IapTunnel(environment: [:]) { _ in
            box.tunnel?.stop()
            return ["/bin/sleep", "60"]
        }
        box.tunnel = tunnel
        await #expect(throws: TunnelError.cancelled) { try await tunnel.start(timeout: 5) }
        #expect(!tunnel.isAlive)
        if let pid = tunnel.lastProcessIdentifier {
            #expect(await waitUntil(2) { !processExists(pid) })
        }
    }

    @Test func testStopAndWaitReleasesPort() async throws {
        let tunnel = IapTunnel(environment: [:], commandFactory: server)
        let port = try await tunnel.start(timeout: 15)
        await tunnel.stopAndWait()
        #expect(!isPortOpen(port))
        #expect(!tunnel.isAlive)
    }

    @Test func testFreePortIsBindable() {
        let port = freePort()
        #expect(port > 1024)
        #expect(!isPortOpen(port))
    }

    @Test func testStartWaitsForPortAndStopReleases() async throws {
        let tunnel = IapTunnel(environment: ProcessInfo.processInfo.environment, commandFactory: server)
        let port = try await tunnel.start(timeout: 15)
        #expect(tunnel.port == port)
        #expect(isPortOpen(port))
        #expect(tunnel.isAlive)
        tunnel.stop()
        #expect(await waitUntil(5) { !isPortOpen(port) })
        #expect(!tunnel.isAlive)
    }

    @Test func testProcessFailureCarriesStderr() async {
        let tunnel = IapTunnel(environment: [:]) { _ in
            ["/bin/sh", "-c", "echo 'ERROR: (gcloud.x) boom' >&2; exit 1"]
        }
        await #expect(throws: TunnelError.processFailed("boom")) {
            try await tunnel.start(timeout: 10)
        }
    }

    @Test func testProcessFailureWithoutStderrGivesExitCode() async {
        let tunnel = IapTunnel(environment: [:]) { _ in ["/bin/sh", "-c", "exit 4"] }
        await #expect(throws: TunnelError.processFailed("gcloud terminó con código 4")) {
            try await tunnel.start(timeout: 10)
        }
    }

    @Test func testTimeout() async {
        let tunnel = IapTunnel(environment: [:]) { _ in ["/bin/sleep", "60"] }
        var pid: Int32?
        do {
            _ = try await tunnel.start(timeout: 1)
            Issue.record("debía fallar")
        } catch let e as TunnelError {
            if case .timeout = e {} else { Issue.record("esperaba .timeout, llegó \(e)") }
        } catch { Issue.record("error inesperado \(error)") }
        pid = tunnel.lastProcessIdentifier
        #expect(pid != nil)
        if let pid { #expect(await waitUntil(2) { !processExists(pid) }) }
        #expect(!tunnel.isAlive)
    }

    @Test func testPreferredLocalPort() async throws {
        let want = freePort()
        let tunnel = IapTunnel(environment: [:], commandFactory: server)
        defer { tunnel.stop() }
        #expect(try await tunnel.start(timeout: 15, localPort: want) == want)
    }

    @Test func testLocalPortInUseIsRejected() async throws {
        let first = IapTunnel(environment: [:], commandFactory: server)
        defer { first.stop() }
        let port = try await first.start(timeout: 15)
        let second = IapTunnel(environment: [:], commandFactory: server)
        await #expect(throws: TunnelError.portInUse(port)) {
            try await second.start(timeout: 5, localPort: port)
        }
    }

    @Test func testStopCancelsStartInProgress() async {
        let tunnel = IapTunnel(environment: [:]) { _ in ["/bin/sleep", "60"] }
        let starting = Task { try await tunnel.start(timeout: 30) }
        try? await Task.sleep(nanoseconds: 500_000_000)
        let pid = tunnel.lastProcessIdentifier
        tunnel.stop()
        await #expect(throws: TunnelError.cancelled) { try await starting.value }
        if let pid { #expect(await waitUntil(2) { !processExists(pid) }) } else { Issue.record("sin pid") }
    }

    @Test func testUnexpectedExitIsReported() async throws {
        let tunnel = IapTunnel(environment: [:], commandFactory: server)
        let counter = Counter()
        tunnel.onUnexpectedExit = { counter.hit($0) }
        _ = try await tunnel.start(timeout: 15)
        let pid = try #require(tunnel.lastProcessIdentifier)
        kill(pid, SIGKILL)
        #expect(await waitUntil(3) { counter.count == 1 })
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(counter.count == 1)
        #expect(!tunnel.isAlive)
    }

    @Test func testStopDoesNotReportUnexpectedExit() async throws {
        let tunnel = IapTunnel(environment: [:], commandFactory: server)
        let counter = Counter()
        tunnel.onUnexpectedExit = { counter.hit($0) }
        _ = try await tunnel.start(timeout: 15)
        tunnel.stop()
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(counter.count == 0)
    }
}
