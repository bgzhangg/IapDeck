from iapdeck import commands as c
from iapdeck.model import Instance

INST = Instance("p1", "us-central1-a", "vm-1", "RUNNING", "linux")


def test_list_instances_cmd():
    assert c.list_instances_cmd("p1") == [
        "gcloud", "compute", "instances", "list",
        "--project", "p1", "--format", "json",
    ]


def test_ssh_cmd():
    assert c.ssh_cmd(INST) == [
        "gcloud", "compute", "ssh", "vm-1",
        "--zone", "us-central1-a", "--project", "p1", "--tunnel-through-iap",
    ]


def test_tunnel_cmd():
    assert c.tunnel_cmd(INST, 3389, 40001) == [
        "gcloud", "compute", "start-iap-tunnel", "vm-1", "3389",
        "--local-host-port=localhost:40001",
        "--zone", "us-central1-a", "--project", "p1",
    ]


def test_instance_action_cmd():
    assert c.instance_action_cmd(INST, "start") == [
        "gcloud", "compute", "instances", "start", "vm-1",
        "--zone", "us-central1-a", "--project", "p1", "--async",
    ]


def test_instance_action_rejects_unknown():
    import pytest
    with pytest.raises(ValueError):
        c.instance_action_cmd(INST, "delete")


def test_rdp_args_with_domain():
    lines = c.rdp_args("localhost", 40001, "admin", "a b/c", "CORP", "vm 1").splitlines()
    assert "/v:localhost:40001" in lines
    assert "/u:admin" in lines
    assert "/p:a b/c" in lines
    assert "/d:CORP" in lines
    assert "/title:vm 1" in lines
    assert "+dynamic-resolution" in lines
    assert "/cert:tofu" in lines
    assert "+clipboard" in lines


def test_rdp_args_without_domain():
    lines = c.rdp_args("localhost", 1, "u", "p", "", "t").splitlines()
    assert not any(l.startswith("/d:") for l in lines)


def test_rdp_cmd_has_no_password():
    assert c.rdp_cmd() == ["xfreerdp", "/args-from:stdin"]
