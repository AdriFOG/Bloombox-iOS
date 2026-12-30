"""Run with python3.13 -IB Tests/Bari/check.py /path/to/official/commit.zip 1.7.5."""
import json
import os
import plistlib
import shutil
import uuid
import zipfile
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


def sign_and_install(root, external):
    # Fixtures are created by the publisher's test helpers in a separate checkout.
    # No account, real signing identity, device service or live installation.
    sys.path.insert(0, str(external / "tests"))
    with patch.dict(os.environ):
        import test_enterprise as fixtures
    from baristore import app, enterprise
    fixtures.Enterprise.setUpClass()
    signer = enterprise.save(fixtures.Enterprise.p12, "secret",
                             fixtures.profile(fixtures.Enterprise.cert), fixtures.UDID)
    import base64, memory_guard
    from baristore.apple import portal
    from baristore.sign import p12
    with (patch.dict(memory_guard.host, team="TEST"),
          patch.object(app.App, "team", return_value=types.SimpleNamespace(id="TEST")),
          patch.object(app.App, "signed_in", return_value=True),
          patch.object(app.App, "apple", return_value=(None, None)),
          patch.object(portal, "load_key", return_value=fixtures.Enterprise.key),
          patch.object(portal, "Portal") as client):
        client.return_value.certificates.return_value = [{"certContent": fixtures.Enterprise.cert}]
        assert call("jitless")["working"]
        response = result()
        assert response.get("identity"), response.get("error")
        raw = base64.b64decode(response["identity"])
        assert fixtures.Enterprise.cert in p12.open_p12(raw, response["passphrase"])
        assert "identity" not in call("poll")
        client.return_value.certificate.assert_not_called()
        client.return_value.revoke.assert_not_called()
        with patch.dict(memory_guard.host, team="DIFFERENT"):
            assert call("jitless")["working"]
            response = result()
            assert response.get("error") and "identity" not in response
        print("PASS JITLess same-team P12, no creation, revocation or replay")
    inbox = root / "Inbox"
    inbox.mkdir()
    source = fixtures.app_ipa("org.bloom.sample", "BloomTest")

    def choose():
        token = str(uuid.uuid4())
        shutil.copy(source, inbox / (token + ".ipa"))
        old = time.time() - 86400
        os.utime(inbox / (token + ".ipa"), (old, old))
        info = call("inspect", token=token)["package"]
        assert info["identifier"] == "org.bloom.sample" and info["signers"][0]["id"] == signer.serial
        return token

    assert call("inspect", token="../Data")["fallback"]
    with patch.object(app.App, "install_ready", side_effect=AssertionError("unexpected install")) as put:
        token = choose()
        assert call("sign", token=token, signer=signer.serial)["working"]
        signed = result()
        assert signed.get("output") == token, signed
        put.assert_not_called()
        with zipfile.ZipFile(root / "Output" / (token + ".ipa")) as archive:
            assert "Payload/BloomTest.app/_CodeSignature/CodeResources" in archive.namelist()
            assert not any(k.endswith((".p12", "pairing.plist")) for k in archive.namelist())
    with patch.object(app.App, "job", return_value=app.App().enterprise_job(None, signer)), \
         patch.object(app.App, "load_device_apps"), \
         patch.object(app.App, "install_ready", return_value="Installed") as put:
        assert call("install", token=choose(), signer=signer.serial)["working"]
        assert result()["message"] == "Instalada"
        put.assert_called_once()
    from baristore import install
    old = install.installed()
    sample = install.Installed(bundle_id="org.bloom.test", name="Test", ipa_path="/private/hidden", cert_serial="secret")
    install.save_installed([sample])
    saved = call("inventory")["registered"]
    assert saved[0]["id"] == sample.bundle_id and "secret" not in str(saved) and "hidden" not in str(saved)
    assert call("refreshOne", id="unknown").get("error")
    with patch.object(app.App, "refresh_app", return_value="Done.") as renewal:
        assert call("refreshOne", id=sample.bundle_id)["working"]
        assert result().get("message")
        renewal.assert_called_once_with(sample.bundle_id)
    install.save_installed(old)
    print("PASS synthetic identity, signed IPA and simulated device install")
    assert call("sign", token=choose(), signer=signer.serial, memory=True)["working"]
    denied = result()
    assert denied.get("error") and denied["fallback"] and not denied.get("output"), denied
    test_ram(root, fixtures)


def test_ram(root, fixtures):
    from baristore import install, enterprise, app
    import memory_guard
    team, ident = "ENTTEAM123", "org.bloom.sample"
    def profile(bundle_id, grant):
        values = {"application-identifier": team + "." + bundle_id, "com.apple.developer.team-identifier": team,
                  install.INCREASED_MEMORY: grant}
        return fixtures.profile(fixtures.Enterprise.cert, Entitlements=values)
    certificate = enterprise.save(fixtures.Enterprise.p12, "secret", profile(ident, True), fixtures.UDID)
    plug_ids = {name + ".appex": ident + "." + name for name in ("LiveProcess", "BloomBari")}
    for key, value in plug_ids.items():
        enterprise.add_extension_profile(certificate.serial, profile(value, key == "LiveProcess.appex"), fixtures.UDID)
    installed = dict(team=team, id=ident, extensions=plug_ids, groups=set())
    def build():
        token = str(uuid.uuid4())
        path = root / "Inbox" / (token + ".ipa")
        with zipfile.ZipFile(fixtures.app_ipa(ident, "TestHost")) as src, zipfile.ZipFile(path, "w") as dest:
            for file in src.infolist():
                data = src.read(file)
                if file.filename.endswith("Info.plist"):
                    data = plistlib.dumps(dict(plistlib.loads(data), CFBundleVersion="53002", BloomBoxBuildCommit="test"))
                dest.writestr(file, data)
        with zipfile.ZipFile(path, "a") as archive:
            for name, value in plug_ids.items():
                base = "Payload/TestHost.app/PlugIns/" + name + "/"
                exe = Path(name).stem
                archive.writestr(base + "Info.plist", plistlib.dumps(dict(CFBundleExecutable=exe,
                    CFBundleIdentifier=value, CFBundleName=exe, CFBundleShortVersionString="1.0")))
                archive.writestr(base + exe, fixtures.helpers.macho(0x8000))
        assert call("inspect", token=token)["package"]["host"]
        return token
    with patch.dict(memory_guard.host, installed), patch.object(app.App, "install_ready") as install_ready:
        memory_guard.report(root)
        job = app.App().enterprise_job(None, enterprise.load(certificate.serial))
        with (patch.object(app.App, "job", return_value=job), patch.object(app.App, "load_device_apps"),
              patch.object(app.App.__base__, "_put", return_value="Installed") as send,
              patch.object(app.App, "install_ready", app.App.__base__.install_ready),
              patch.object(app.App, "ask", side_effect=["Cancelar", "Actualizar BloomBox"]) as prompt):
            for approved in (False, True):
                assert call("install", token=build(), signer=certificate.serial)["working"]
                answer = result()
                assert bool(answer.get("message")) == approved, answer
                assert send.call_count == int(approved)
            assert prompt.call_count == 2
            assert "sin confirmar" in memory_guard.report(root)["message"]
            with patch.dict(memory_guard.host, revision="test", build="53002"):
                assert "confirmada" in memory_guard.report(root)["message"]
        original = build()
        assert call("sign", token=original, signer=certificate.serial, hostOnly=True)["working"]
        ready = result()
        assert ready.get("output") == original, ready
        with patch.dict(memory_guard.host, team="OTHER"):
            assert call("sign", token=build(), signer=certificate.serial, hostOnly=True)["working"]
            assert result().get("error")
        enterprise.add_extension_profile(certificate.serial, profile(ident + ".LiveProcess", False), fixtures.UDID)
        assert call("sign", token=build(), signer=certificate.serial, hostOnly=True)["working"]
        missing = result()
        assert missing.get("error") and not missing.get("output"), missing
        install_ready.assert_not_called()
    print("PASS RAM+ signed host and LiveProcess, refused partial grant, team change and self-replacement")


def test_questions(app):
    def ask(store):
        store.progress("Signing", 47)
        if store.ask("choice", "Certificate", "Which?", ["A", "B"]) != "B":
            raise app.Cancelled()
        if store.ask("code", "Verification code", "Test", ["sms\tSMS"]) != "sms":
            raise app.Cancelled()
        if store.ask("code", "Verification code", "Test") != "123456":
            raise app.Cancelled()
        return "Done."

    def wait_question(progress=True):
        end = time.monotonic() + 10
        while time.monotonic() < end:
            response = call("poll")
            assert response.get("working")
            if response.get("question"):
                if progress:
                    assert response["percent"] == 47
                return response["question"]
            time.sleep(.05)
        raise AssertionError("No question")

    with patch.object(app.App, "login", return_value="Done.") as login:
        assert call("login")["working"]
        for kind, value in [("text", "test@example.invalid"), ("password", "synthetic-password")]:
            prompt = wait_question(False)
            assert prompt["kind"] == kind
            assert call("answer", id=prompt["id"], value=value)["working"]
        login_result = result()
        assert login_result.get("message") and "synthetic-password" not in str(login_result)
        login.assert_called_once_with("test@example.invalid", "synthetic-password")
        assert call("login")["working"]
        wait_question(False)
        call("cancel")
        assert not result().get("fallback")
        login.assert_called_once()
    with patch.object(app.App, "refresh_all", ask):
        assert call("refresh")["working"]
        first = wait_question()
        assert call("answer", id="stale", choice=1)["error"]
        assert call("answer", id=first["id"], choice=1)["working"]
        code = wait_question()
        assert code["options"] == ["SMS"]
        assert call("answer", id=first["id"], choice=1)["error"]
        assert call("answer", id=code["id"], choice=0)["working"]
        again = wait_question()
        assert call("answer", id=again["id"], value="abc")["error"]
        assert call("answer", id=again["id"], value="123456")["working"]
        response = result()
        assert "message" in response and "123456" not in str(response)
        assert call("refresh")["working"]
        wait_question()
        call("cancel")
        assert result()["error"]
    print("PASS progress, certificate choice, second factor, stale answer and cancellation")


def check(root, archive, version):
    assert call("initialize", root=str(root), ios="27.0", languages=["es"])["versions"] == ["1.7.5"]
    assert call("refresh").get("error")
    versions.activate(root, version, archive)
    assert adapter.status()["versions"] == ([] if version == "1.7.5" else ["1.7.5"])
    assert call("approve", version="1.7.4").get("error")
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
    test_questions(app)
    if len(sys.argv) > 3:
        sign_and_install(root, Path(sys.argv[3]).resolve())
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
