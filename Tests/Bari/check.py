"""Run with python3.13 -IB Tests/Bari/check.py /path/to/official/commit.zip 1.7.5."""
import json
from pathlib import Path
import sys
import tempfile
import time
import types
from unittest.mock import patch
import urllib.request

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Bari/Runtime"))
sys.modules["_bloom_ios"] = types.SimpleNamespace(foreground=lambda: True, interfaces=lambda: [
    ("en2", 0, "192.0.2.6", "255.255.255.0", ""), ("en2", 1, "fe80::3", "", "")])
import bloom_bari as adapter
import versions


def call(op, **args):
    return json.loads(adapter.dispatch(json.dumps(dict(op=op, **args))))


def result():
    end = time.monotonic() + 10
    while time.monotonic() < end:
        reply = call("poll")
        if not reply.get("working"):
            return reply
        time.sleep(.05)
    raise AssertionError("Task timed out")


def check(root, archive, version):
    assert version in call("initialize", root=str(root), ios="27.0", languages=["es"])["versions"]
    assert call("refresh").get("error")
    versions.activate(root, version, archive)
    adapter.connect()
    from baristore import app, main, install
    from baristore.pairing import netinfo
    assert netinfo.parse_ifconfig(adapter.interfaces()[0])[0]["inet6"] == ["fe80::3"]
    assert not install.alt_certificate() and not install.reads_pairing_file("sidestore")
    with patch.object(main, "local_network_first"), patch.object(app.App, "refresh_catalog"):
        url = call("page")["page"]
        assert url.startswith("http://127.0.0.1:")
        assert urllib.request.urlopen(url).status == 200
        assert json.load(urllib.request.urlopen(url + "api/state"))["version"] == version
        for action in ("update", "place_pairing", "export_pairing", "export_certificate", "lc_certificate"):
            body = json.dumps({"action":action}).encode()
            assert not json.load(urllib.request.urlopen(url + "api/action", body))["ok"]
        assert call("refresh").get("error")
        assert call("close")["closed"]
    with patch.object(main, "main", wraps=main.main) as cli:
        assert call("refresh")["working"]
        assert call("refresh").get("error")
        assert result()["message"] == "No hay apps para renovar."
        cli.assert_called_once_with(["refresh"])
        assert adapter.server is None
    with patch.object(app.App, "refresh_all", side_effect=app.TaskError("Test failure")):
        assert call("refresh")["working"]
        assert "Test failure" in result()["error"]
    folder = root / versions.PINS[version][0] / "baristore"
    (folder / "untrusted.py").write_text("raise AssertionError()")
    try:
        versions.verify(folder, version)
    except versions.Failure:
        pass
    else:
        raise AssertionError("Unexpected file accepted")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp), Path(sys.argv[1]), sys.argv[2])
        print("PASS", sys.argv[2], "verified download, private page, headless CLI and failure paths")
