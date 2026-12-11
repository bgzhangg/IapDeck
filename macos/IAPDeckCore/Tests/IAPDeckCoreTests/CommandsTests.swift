import Testing
@testable import IAPDeckCore

private let inst = Instance(project: "p", zone: "z", name: "vm", status: "RUNNING", os: .linux)

@Suite struct CommandsTests {
    @Test func testProjectAndAccountCommands() {
        #expect(Commands.listProjects() == ["gcloud", "projects", "list", "--format", "json"])
        #expect(Commands.listOrganizations() == ["gcloud", "organizations", "list", "--format", "json"])
        #expect(Commands.describeFolder("22")
            == ["gcloud", "resource-manager", "folders", "describe", "22", "--format", "json"])
        #expect(Commands.listAccounts() == ["gcloud", "auth", "list", "--format", "json"])
        #expect(Commands.setAccount("a@b.com") == ["gcloud", "config", "set", "account", "a@b.com"])
        #expect(Commands.login(account: nil) == ["gcloud", "auth", "login"])
        #expect(Commands.login(account: "a@b.com") == ["gcloud", "auth", "login", "a@b.com"])
    }

    @Test func testListInstances() {
        #expect(Commands.listInstances(project: "p")
            == ["gcloud", "compute", "instances", "list", "--project", "p", "--format", "json"])
    }

    @Test func testSsh() {
        #expect(Commands.ssh(inst)
            == ["gcloud", "compute", "ssh", "vm", "--zone", "z", "--project", "p", "--tunnel-through-iap"])
    }

    @Test func testTunnel() {
        #expect(Commands.tunnel(inst, remotePort: 3389, localPort: 33890)
            == ["gcloud", "compute", "start-iap-tunnel", "vm", "3389",
                "--local-host-port=localhost:33890", "--zone", "z", "--project", "p"])
    }

    @Test func testInstanceAction() {
        #expect(Commands.instanceAction(inst, .stop)
            == ["gcloud", "compute", "instances", "stop", "vm", "--zone", "z", "--project", "p", "--async"])
        #expect(Commands.instanceAction(inst, .start)[3] == "start")
        #expect(Commands.instanceAction(inst, .reset)[3] == "reset")
    }

    @Test func testDescribeStatus() {
        #expect(Commands.describeStatus(inst)
            == ["gcloud", "compute", "instances", "describe", "vm", "--zone", "z", "--project", "p",
                "--format", "value(status)"])
    }
}
