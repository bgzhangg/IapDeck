import Foundation
import Testing
@testable import IAPDeckCore

@Suite(.serialized) struct KeychainTests {
    let kc = Keychain(service: "io.github.bgzhangg.IapDeck.tests")
    let key = "p/z/test-\(UUID().uuidString)"

    @Test func testStoreLookupDelete() throws {
        defer { try? kc.delete(key: key) }
        try kc.store(key: key, password: "secreto")
        #expect(kc.lookup(key: key) == "secreto")
        try kc.delete(key: key)
        #expect(kc.lookup(key: key) == nil)
    }

    @Test func testStoreReplaces() throws {
        defer { try? kc.delete(key: key) }
        try kc.store(key: key, password: "uno")
        try kc.store(key: key, password: "dos")
        #expect(kc.lookup(key: key) == "dos")
    }

    @Test func testLookupMissingIsNil() {
        #expect(kc.lookup(key: key) == nil)
    }

    @Test func testDeleteMissingIsNoError() throws {
        try kc.delete(key: key)
    }

    @Test func testRoundTripUnusualPassword() throws {
        defer { try? kc.delete(key: key) }
        let pw = "pä ss\\wörd/€"
        try kc.store(key: key, password: pw)
        #expect(kc.lookup(key: key) == pw)
    }

    @Test func testServicesAreSeparate() throws {
        let other = Keychain(service: "io.github.bgzhangg.IapDeck.tests2")
        defer { try? kc.delete(key: key); try? other.delete(key: key) }
        try kc.store(key: key, password: "a")
        #expect(other.lookup(key: key) == nil)
    }
}
