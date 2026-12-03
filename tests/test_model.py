from iapdeck.model import Instance, parse_instances

ZONE_URL = "https://www.googleapis.com/compute/v1/projects/p1/zones/us-central1-a"


def raw(name, status="RUNNING", licenses=None, features=None, ip="10.0.0.2"):
    disk = {"boot": True, "licenses": licenses or []}
    if features:
        disk["guestOsFeatures"] = [{"type": f} for f in features]
    return {
        "name": name,
        "zone": ZONE_URL,
        "status": status,
        "disks": [disk],
        "networkInterfaces": [{"networkIP": ip}],
    }


def test_windows_by_license():
    lic = "https://www.googleapis.com/compute/v1/projects/windows-cloud/global/licenses/windows-server-2022-dc"
    [inst] = parse_instances("p1", [raw("w", licenses=[lic])])
    assert inst.os == "windows"


def test_windows_by_guest_feature():
    [inst] = parse_instances("p1", [raw("w", features=["WINDOWS", "UEFI_COMPATIBLE"])])
    assert inst.os == "windows"


def test_linux_default():
    [inst] = parse_instances("p1", [raw("l")])
    assert inst.os == "linux"
    assert inst.internal_ip == "10.0.0.2"


def test_zone_from_url_and_project():
    [inst] = parse_instances("p1", [raw("l")])
    assert inst.zone == "us-central1-a"
    assert inst.project == "p1"
    assert inst.key == "p1/us-central1-a/l"


def test_terminated_not_running():
    [inst] = parse_instances("p1", [raw("l", status="TERMINATED")])
    assert inst.is_running is False


def test_sorted_by_name():
    names = [i.name for i in parse_instances("p1", [raw("b"), raw("a")])]
    assert names == ["a", "b"]


def test_missing_fields_tolerated():
    [inst] = parse_instances("p1", [{"name": "x", "zone": ZONE_URL}])
    assert inst.os == "linux"
    assert inst.internal_ip is None
    assert inst.status == "UNKNOWN"


def test_state_kind():
    def kind(status):
        [i] = parse_instances("p1", [raw("x", status=status)])
        return i.state_kind
    assert kind("RUNNING") == "running"
    for s in ("PROVISIONING", "STAGING", "STOPPING", "SUSPENDING", "REPAIRING"):
        assert kind(s) == "transition"
    for s in ("TERMINATED", "STOPPED", "SUSPENDED", "UNKNOWN"):
        assert kind(s) == "stopped"
