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


DEFAULTS = {"display": "dynamic", "width": 1920, "height": 1080, "multimon": False,
            "scale": 100, "drive": "", "sound": True}


def _lines(**opts):
    return c.rdp_args("localhost", 1, "u", "p", "", "t", {**DEFAULTS, **opts}).splitlines()


def test_rdp_default_options():
    lines = _lines()
    assert "+dynamic-resolution" in lines
    assert "/sound" in lines
    assert not any(l.startswith(("/f", "/size", "/drive", "/scale", "/multimon")) for l in lines)


def test_rdp_fullscreen_multimon():
    lines = _lines(display="fullscreen", multimon=True)
    assert "/f" in lines and "/multimon" in lines
    assert "+dynamic-resolution" not in lines


def test_rdp_multimon_ignored_when_not_fullscreen():
    assert "/multimon" not in _lines(multimon=True)


def test_rdp_fixed_size_scale_drive_nosound():
    lines = _lines(display="fixed", width=1600, height=900, scale=140,
                   drive="/home/u/Mis Documentos", sound=False)
    assert "/size:1600x900" in lines
    assert "+dynamic-resolution" not in lines
    assert "/scale:140" in lines and "/scale-desktop:140" in lines
    assert "/drive:Linux,/home/u/Mis Documentos" in lines
    assert "/sound" not in lines


def test_scp_upload_cmd():
    assert c.scp_upload_cmd(INST, ["/home/u/a b.txt", "/home/u/dir"], "~/subidas") == [
        "gcloud", "compute", "scp", "--recurse", "/home/u/a b.txt", "/home/u/dir",
        "vm-1:~/subidas", "--zone", "us-central1-a", "--project", "p1", "--tunnel-through-iap",
    ]


def test_scp_download_cmd():
    assert c.scp_download_cmd(INST, "/var/log/syslog", "/home/u/Descargas") == [
        "gcloud", "compute", "scp", "--recurse", "vm-1:/var/log/syslog", "/home/u/Descargas",
        "--zone", "us-central1-a", "--project", "p1", "--tunnel-through-iap",
    ]


def test_serial_output_cmd():
    assert c.serial_output_cmd(INST, 0) == [
        "gcloud", "compute", "instances", "get-serial-port-output", "vm-1",
        "--zone", "us-central1-a", "--project", "p1", "--start", "0",
    ]


def test_parse_serial_next_start():
    stderr = ("\nSpecify --start=40517 in the next get-serial-port-output invocation "
              "to get only the new output starting from here.\n")
    assert c.parse_serial_next_start(stderr) == 40517
    assert c.parse_serial_next_start("nada") is None


def test_reset_windows_password_cmd():
    assert c.reset_windows_password_cmd(INST, "admin") == [
        "gcloud", "compute", "reset-windows-password", "vm-1", "--user", "admin",
        "--zone", "us-central1-a", "--project", "p1", "--quiet", "--format", "json",
    ]


def test_parse_reset_windows_password():
    out = '{"ip_address": "10.0.0.2", "password": "s3cr#t", "username": "admin"}'
    assert c.parse_reset_windows_password(out) == ("admin", "s3cr#t")


def test_ssh_cmd_with_user_and_key():
    assert c.ssh_cmd(INST, user="deploy", key_file="/home/u/.ssh/id_ed25519") == [
        "gcloud", "compute", "ssh", "deploy@vm-1",
        "--zone", "us-central1-a", "--project", "p1", "--tunnel-through-iap",
        "--ssh-key-file", "/home/u/.ssh/id_ed25519",
    ]


def test_describe_status_cmd():
    assert c.describe_status_cmd(INST) == [
        "gcloud", "compute", "instances", "describe", "vm-1",
        "--zone", "us-central1-a", "--project", "p1", "--format", "value(status)",
    ]


def test_accounts_cmds():
    assert c.list_accounts_cmd() == ["gcloud", "auth", "list", "--format", "json"]
    assert c.set_account_cmd("a@b.c") == ["gcloud", "config", "set", "account", "a@b.c"]


def test_parse_accounts():
    out = '[{"account": "a@x.com", "status": "ACTIVE"}, {"account": "b@y.com", "status": ""}]'
    assert c.parse_accounts(out) == (["a@x.com", "b@y.com"], "a@x.com")
    assert c.parse_accounts("[]") == ([], None)


def test_scp_uses_ssh_options():
    vm = Instance("p", "z", "web", "RUNNING", "linux")
    tail = ["--zone", "z", "--project", "p", "--tunnel-through-iap", "--ssh-key-file", "/k"]
    assert c.scp_upload_cmd(vm, ["/a"], "~/", user="ana", key_file="/k") == [
        "gcloud", "compute", "scp", "--recurse", "/a", "ana@web:~/", *tail]
    assert c.scp_download_cmd(vm, "x", "/tmp", user="ana", key_file="/k") == [
        "gcloud", "compute", "scp", "--recurse", "ana@web:x", "/tmp", *tail]
