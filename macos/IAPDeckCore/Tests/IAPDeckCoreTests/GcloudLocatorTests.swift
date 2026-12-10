import Foundation
import Testing
@testable import IAPDeckCore

@Suite struct GcloudLocatorTests {
    @Test func testLocatePrefersSavedPath() {
        let found = GcloudLocator.locate(preferredPath: "/custom/gcloud", home: "/Users/u",
                                         isExecutable: { _ in true }, loginShellLookup: { "/shell/gcloud" })
        #expect(found == "/custom/gcloud")
    }

    @Test func testLocateSkipsSavedPathThatIsNotExecutable() {
        let found = GcloudLocator.locate(preferredPath: "/custom/gcloud", home: "/Users/u",
                                         isExecutable: { $0 == "/opt/homebrew/bin/gcloud" },
                                         loginShellLookup: { nil })
        #expect(found == "/opt/homebrew/bin/gcloud")
    }

    @Test func testLocateFallsBackInOrder() {
        var asked: [String] = []
        let found = GcloudLocator.locate(preferredPath: nil, home: "/Users/u",
                                         isExecutable: { asked.append($0); return $0 == "/usr/local/bin/gcloud" },
                                         loginShellLookup: { "/shell/gcloud" })
        #expect(found == "/usr/local/bin/gcloud")
        #expect(asked == ["/opt/homebrew/bin/gcloud", "/usr/local/bin/gcloud"])
        let home = GcloudLocator.locate(preferredPath: nil, home: "/Users/u",
                                        isExecutable: { $0 == "/Users/u/google-cloud-sdk/bin/gcloud" },
                                        loginShellLookup: { nil })
        #expect(home == "/Users/u/google-cloud-sdk/bin/gcloud")
    }

    @Test func testLocateUsesLoginShellLast() {
        var shellCalled = false
        let found = GcloudLocator.locate(preferredPath: nil, home: "/Users/u",
                                         isExecutable: { _ in false },
                                         loginShellLookup: { shellCalled = true; return "/weird/bin/gcloud" })
        #expect(found == "/weird/bin/gcloud")
        #expect(shellCalled)
    }

    @Test func testLocateReturnsNilWhenNothing() {
        #expect(GcloudLocator.locate(preferredPath: nil, home: "/Users/u",
                                     isExecutable: { _ in false }, loginShellLookup: { nil }) == nil)
    }

    @Test func testChildEnvironmentPathOrder() {
        let env = GcloudLocator.childEnvironment(base: ["PATH": "/foo:/usr/bin", "HOME": "/Users/u", "X": "1"],
                                                 gcloudPath: "/opt/homebrew/bin/gcloud")
        #expect(env["PATH"] == "/opt/homebrew/bin:/usr/bin:/bin:/foo")
        #expect(env["HOME"] == "/Users/u")
        #expect(env["X"] == "1")
        let noPath = GcloudLocator.childEnvironment(base: [:], gcloudPath: "/g/bin/gcloud")
        #expect(noPath["PATH"] == "/g/bin:/usr/bin:/bin")
    }

    @Test func testArgvReplacesGcloud() {
        let env = GcloudEnvironment(gcloudPath: "/opt/homebrew/bin/gcloud", environment: [:])
        #expect(env.argv(["gcloud", "compute", "ssh"]) == ["/opt/homebrew/bin/gcloud", "compute", "ssh"])
        #expect(env.argv(["other", "x"]) == ["other", "x"])
        #expect(env.argv([]) == [])
    }

    @Test func testLoginEnvIgnoresNoiseBeforeMarker() {
        let data = Data("Bienvenido\n__IAPDECK_ENV__\0A=1\0B=x=y\0".utf8)
        #expect(GcloudLocator.parseLoginEnv(data) == ["A": "1", "B": "x=y"])
    }

    @Test func testLoginEnvWithoutMarkerIsNil() {
        #expect(GcloudLocator.parseLoginEnv(Data("A=1\0B=2\0".utf8)) == nil)
    }

    @Test func testLoginEnvCapturesRealShell() {
        let env = GcloudLocator.captureLoginEnvironment(shell: "/bin/sh", timeout: 5)
        #expect(env?["HOME"] != nil)
    }

    private func fakeShell(_ body: String) throws -> (URL, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shell-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("fakeshell")
        try ("#!/bin/sh\n" + body).write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return (dir, script)
    }

    /// Lo de ~/.zshrc (PATH de gcloud, proxy…) solo se lee en un shell interactivo.
    @Test func testLoginEnvUsesInteractiveShell() throws {
        let (dir, script) = try fakeShell(#"""
        if [ "$1" = "-i" ]; then printf '__IAPDECK_ENV__\000FROM=interactive\000'
        else printf '__IAPDECK_ENV__\000FROM=login\000'; fi
        """#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(GcloudLocator.captureLoginEnvironment(shell: script.path, timeout: 5)?["FROM"] == "interactive")
    }

    @Test func testLoginEnvFallsBackToNonInteractive() throws {
        let (dir, script) = try fakeShell(#"""
        if [ "$1" = "-i" ]; then exit 1; fi
        printf '__IAPDECK_ENV__\000FROM=login\000'
        """#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(GcloudLocator.captureLoginEnvironment(shell: script.path, timeout: 5)?["FROM"] == "login")
    }

    @Test func testFindInPath() {
        #expect(GcloudLocator.findInPath("/a::/b:/c", isExecutable: { $0 == "/b/gcloud" || $0 == "/c/gcloud" }) == "/b/gcloud")
        #expect(GcloudLocator.findInPath("/a", isExecutable: { _ in false }) == nil)
        #expect(GcloudLocator.findInPath("", isExecutable: { _ in true }) == nil)
    }

    @Test func testLoginEnvTimeoutReturnsNil() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shell-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("slowshell")
        try "#!/bin/sh\nsleep 30\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let start = Date()
        #expect(GcloudLocator.captureLoginEnvironment(shell: script.path, timeout: 1) == nil)
        #expect(Date().timeIntervalSince(start) < 3)
    }
}
