import Testing
@testable import IAPDeckCore

@Suite struct GcloudErrorsTests {
    @Test func testStripsPrefixAndJoinsDetail() {
        let err = "ERROR: (gcloud.compute.instances.list) Some requests did not succeed:\n"
            + " - Required 'compute.instances.list' permission for 'projects/x'\n"
        #expect(GcloudErrors.message(fromStderr: err)
            == "Required 'compute.instances.list' permission for 'projects/x'")
    }

    @Test func testSingleErrorLine() {
        #expect(GcloudErrors.message(fromStderr: "WARNING: foo\nERROR: (gcloud.auth) You do not currently have an active account selected.")
            == "You do not currently have an active account selected.")
    }

    @Test func testNoErrorMarkerUsesLastLine() {
        #expect(GcloudErrors.message(fromStderr: "a\nb\n") == "b")
    }

    @Test func testEmpty() {
        #expect(GcloudErrors.message(fromStderr: "") == "")
    }

    @Test func testAuthErrorDetection() {
        #expect(GcloudErrors.isAuthError("There was a problem refreshing your current auth tokens: "
            + "Reauthentication failed. cannot prompt during non-interactive "
            + "execution. Please run: $ gcloud auth login to obtain new credentials."))
        #expect(GcloudErrors.isAuthError("You do not currently have an active account selected."))
        #expect(!GcloudErrors.isAuthError("Required 'compute.instances.list' permission for 'projects/x'"))
    }
}
