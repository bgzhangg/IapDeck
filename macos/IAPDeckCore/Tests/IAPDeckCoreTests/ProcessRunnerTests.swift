import Foundation
import Testing
@testable import IAPDeckCore

@Suite struct ProcessRunnerTests {
    @Test func testRunProcessCapturesOutput() async {
        let r = await runProcess(["/bin/sh", "-c", "echo out; echo err >&2; exit 3"], environment: [:])
        #expect(r.status == 3)
        #expect(r.stdout == "out\n")
        #expect(r.stderr == "err\n")
    }

    @Test func testRunProcessPassesEnvironment() async {
        let r = await runProcess(["/bin/sh", "-c", "printf %s \"$FOO\""], environment: ["FOO": "bar"])
        #expect(r.stdout == "bar")
    }

    @Test func testRunProcessLargeOutputDoesNotBlock() async {
        let r = await runProcess(["/bin/sh", "-c", "head -c 300000 /dev/zero | tr '\\0' a; head -c 300000 /dev/zero | tr '\\0' b >&2"],
                                 environment: [:])
        #expect(r.status == 0)
        #expect(r.stdout.count == 300000)
        #expect(r.stderr.count == 300000)
    }

    @Test func testRunProcessMissingExecutable() async {
        let r = await runProcess(["/nonexistent/gcloud", "x"], environment: [:])
        #expect(r.status == -1)
        #expect(!r.stderr.isEmpty)
    }

    /// Con las colas globales, unas 90 llamadas a la vez se bloqueaban para siempre.
    @Test func testManyCallsAtOnceDoNotDeadlock() async {
        let done = await withTaskGroup(of: Int32.self) { group in
            for _ in 0..<150 { group.addTask { await runProcess(["/bin/sleep", "0.3"], environment: [:]).status } }
            return await group.reduce(into: 0) { if $1 == 0 { $0 += 1 } }
        }
        #expect(done == 150)
    }

    @Test func testTimeoutEndsProcessAndItsChildren() async {
        let mark = "31\(Int.random(in: 1000...9999))"
        let start = Date()
        let r = await runProcess(["/bin/sh", "-c", "/bin/sleep \(mark); true"], environment: [:], timeout: 0.5)
        #expect(Date().timeIntervalSince(start) < 5)
        #expect(r.status != 0)
        #expect(r.stderr.contains("tardó demasiado"))
        let left = await runProcess(["/usr/bin/pgrep", "-f", "sleep \(mark)"], environment: [:])
        #expect(left.stdout.isEmpty, "queda un proceso huérfano")
    }
}
