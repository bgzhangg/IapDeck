from iapdeck.errors import gcloud_error_message


def test_strips_prefix_and_joins_detail():
    err = ("ERROR: (gcloud.compute.instances.list) Some requests did not succeed:\n"
           " - Required 'compute.instances.list' permission for 'projects/x'\n")
    assert gcloud_error_message(err) == "Required 'compute.instances.list' permission for 'projects/x'"


def test_single_error_line():
    assert gcloud_error_message("WARNING: foo\nERROR: (gcloud.auth) You do not currently have an active account selected.") \
        == "You do not currently have an active account selected."


def test_no_error_marker_uses_last_line():
    assert gcloud_error_message("a\nb\n") == "b"


def test_empty():
    assert gcloud_error_message("") == ""


def test_auth_error_detection():
    from iapdeck.errors import is_auth_error
    assert is_auth_error("There was a problem refreshing your current auth tokens: "
                         "Reauthentication failed. cannot prompt during non-interactive "
                         "execution. Please run: $ gcloud auth login to obtain new credentials.")
    assert is_auth_error("You do not currently have an active account selected.")
    assert not is_auth_error("Required 'compute.instances.list' permission for 'projects/x'")
