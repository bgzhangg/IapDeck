import AppKit
import Testing
@testable import IAPDeckKit

private func board() -> NSPasteboard { NSPasteboard(name: .init("IAPDeckTests-\(UUID().uuidString)")) }

@MainActor
@Suite struct PasswordClipboardTests {
    @Test func testCopyWritesStringAndConcealedType() {
        let pb = board()
        defer { pb.releaseGlobally() }
        PasswordClipboard(pasteboard: pb, clearAfter: 30).copy("pä ss\\w")
        #expect(pb.string(forType: .string) == "pä ss\\w")
        #expect(pb.types?.contains(.init("org.nspasteboard.ConcealedType")) == true)
    }

    @Test func testClearsAfterDelay() async throws {
        let pb = board()
        defer { pb.releaseGlobally() }
        let clip = PasswordClipboard(pasteboard: pb, clearAfter: 0.3)
        clip.copy("secreto")
        try await Task.sleep(nanoseconds: 700_000_000)
        #expect(pb.string(forType: .string) == nil)
    }

    @Test func testDoesNotClearIfUserCopiedSomethingElse() async throws {
        let pb = board()
        defer { pb.releaseGlobally() }
        let clip = PasswordClipboard(pasteboard: pb, clearAfter: 0.3)
        clip.copy("secreto")
        pb.clearContents()
        pb.setString("otra cosa", forType: .string)
        try await Task.sleep(nanoseconds: 700_000_000)
        #expect(pb.string(forType: .string) == "otra cosa")
    }

    @Test func testClearNowClearsOwnPassword() {
        let pb = board()
        defer { pb.releaseGlobally() }
        let clip = PasswordClipboard(pasteboard: pb, clearAfter: 30)
        clip.copy("secreto")
        clip.clearNow()
        #expect(pb.string(forType: .string) == nil)
    }

    @Test func testClearNowKeepsOtherContent() {
        let pb = board()
        defer { pb.releaseGlobally() }
        let clip = PasswordClipboard(pasteboard: pb, clearAfter: 30)
        clip.copy("secreto")
        pb.clearContents()
        pb.setString("otra cosa", forType: .string)
        clip.clearNow()
        #expect(pb.string(forType: .string) == "otra cosa")
    }
}
