import Foundation
import Testing
@testable import IAPDeckCore

private let zoneURL = "https://www.googleapis.com/compute/v1/projects/p1/zones/us-central1-a"

private func raw(_ name: String, status: String = "RUNNING", licenses: [String] = [],
                 features: [String] = [], ip: String = "10.0.0.2") -> [String: Any] {
    var disk: [String: Any] = ["boot": true, "licenses": licenses]
    if !features.isEmpty { disk["guestOsFeatures"] = features.map { ["type": $0] } }
    return ["name": name, "zone": zoneURL, "status": status, "disks": [disk],
            "networkInterfaces": [["networkIP": ip]]]
}

private func parse(_ items: [[String: Any]]) throws -> [Instance] {
    try parseInstances(project: "p1", json: JSONSerialization.data(withJSONObject: items))
}

@Suite struct InstanceTests {
    @Test func testWindowsByLicense() throws {
        let lic = "https://www.googleapis.com/compute/v1/projects/windows-cloud/global/licenses/windows-server-2022-dc"
        let insts = try parse([raw("w", licenses: [lic])])
        #expect(insts.count == 1)
        #expect(insts[0].os == .windows)
        #expect(insts[0].isWindows)
    }

    @Test func testWindowsByGuestFeature() throws {
        let insts = try parse([raw("w", features: ["WINDOWS", "UEFI_COMPATIBLE"])])
        #expect(insts[0].os == .windows)
    }

    @Test func testLinuxDefault() throws {
        let insts = try parse([raw("l")])
        #expect(insts[0].os == .linux)
        #expect(insts[0].internalIP == "10.0.0.2")
    }

    @Test func testZoneFromURLAndKey() throws {
        let inst = try parse([raw("l")])[0]
        #expect(inst.zone == "us-central1-a")
        #expect(inst.project == "p1")
        #expect(inst.key == "p1/us-central1-a/l")
        #expect(inst.id == inst.key)
    }

    @Test func testTerminatedNotRunning() throws {
        #expect(try parse([raw("l", status: "TERMINATED")])[0].isRunning == false)
        #expect(try parse([raw("l")])[0].isRunning == true)
    }

    @Test func testSortedByName() throws {
        #expect(try parse([raw("b"), raw("a")]).map(\.name) == ["a", "b"])
    }

    @Test func testMissingFieldsTolerated() throws {
        let inst = try parse([["name": "x", "zone": zoneURL]])[0]
        #expect(inst.os == .linux)
        #expect(inst.internalIP == nil)
        #expect(inst.status == "UNKNOWN")
    }

    @Test func testStateKind() throws {
        func kind(_ s: String) throws -> StateKind { try parse([raw("x", status: s)])[0].stateKind }
        #expect(try kind("RUNNING") == .running)
        for s in ["PROVISIONING", "STAGING", "STOPPING", "SUSPENDING", "REPAIRING"] {
            #expect(try kind(s) == .transition)
        }
        for s in ["TERMINATED", "STOPPED", "SUSPENDED", "UNKNOWN"] {
            #expect(try kind(s) == .stopped)
        }
    }

    @Test func testItemWithoutNameIsSkipped() throws {
        #expect(try parse([["zone": zoneURL], raw("a")]).map(\.name) == ["a"])
    }

    @Test func testInvalidJSONThrows() {
        #expect(throws: (any Error).self) {
            try parseInstances(project: "p", json: Data("no json".utf8))
        }
    }
}
