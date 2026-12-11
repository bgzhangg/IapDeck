import Foundation
import Testing
@testable import IAPDeckCore

@Suite struct AccountsTests {
    @Test func testParseAccounts() throws {
        let json = """
        [{"account": "ana@a.com", "status": ""}, {"account": "bea@b.com", "status": "ACTIVE"}]
        """
        #expect(try parseAccounts(json: Data(json.utf8))
            == GcloudAccounts(accounts: ["ana@a.com", "bea@b.com"], active: "bea@b.com"))
    }

    @Test func testParseAccountsNoneActive() throws {
        #expect(try parseAccounts(json: Data(#"[{"account": "ana@a.com"}]"#.utf8))
            == GcloudAccounts(accounts: ["ana@a.com"], active: nil))
        #expect(try parseAccounts(json: Data("[]".utf8)) == GcloudAccounts(accounts: [], active: nil))
    }
}
