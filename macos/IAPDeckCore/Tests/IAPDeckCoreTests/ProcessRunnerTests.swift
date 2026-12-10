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
}
