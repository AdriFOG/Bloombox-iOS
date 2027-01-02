"""Offline checks. Optional argument is a disposable engine tree after integrate.py."""
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
root = here.parents[1]
vendor = root / "Vendor/BloomSign/Login"
with tempfile.TemporaryDirectory() as tmp:
    target = Path(tmp) / "login"
    subprocess.run(["swiftc", "-swift-version", "6", "-typecheck", vendor / "Transport.swift"], check=True)
    joined = Path(tmp) / "Interactive.swift"
    bridge = (vendor.parent / "BloomSignAuthHandler.swift").read_text().replace("import SideSign", "")
    joined.write_text((here / "Stubs.swift").read_text() + "\n" + bridge + "\n" + (vendor / "Interactive.swift").read_text()
                      + "\n" + (here / "Tests.swift").read_text() + "\n" + (here / "PreflightTests.swift").read_text()
                      + "\n" + (here / "SelectTests.swift").read_text()
                      + "\n" + (here / "VerificationTests.swift").read_text())
    subprocess.run(["swiftc", "-swift-version", "5", "-parse-as-library", vendor / "Transport.swift",
                    vendor / "Policy.swift", vendor / "Preflight.swift", vendor / "Sync.swift",
                    vendor / "Select.swift", joined, "-o", target], check=True)
    subprocess.run([target, Path(tmp) / "config.json"], check=True)
    subprocess.run([sys.executable, here / "test_wizard_controls.py"], check=True)
    subprocess.run([sys.executable, here / "test_verification_method.py"], check=True)

for name in ["build", "fast-fixes"]:
    workflow = (root / f".github/workflows/{name}.yml").read_text()
    assert workflow.count("python3 Vendor/BloomSign/Login/integrate.py bloomsign-source") == 1
    assert "044bd72ad4eb270c3900bd04dc6f508d0ac474db" in workflow
integrate = (vendor / "integrate.py").read_text()
assert integrate.count("BBClientInfo.appleClientInfo(anisetteData.clientInfo)") == 1
assert integrate.count("BBClientInfo.appleClientInfo(a.clientInfo)") == 3
assert "BBClientInfo.normalize(anisetteData.clientInfo)" not in integrate
assert "BBClientInfo.appleClientInfo(headers" not in integrate
hooks = (root / "SideStoreSupport/SideStoreHooks.m").read_text()
assert "BBLoginManualSync" in hooks and "startSync:NO" not in hooks and "BBAnisetteShouldAutoSync" not in hooks
sync = (vendor / "Sync.swift").read_text()
for forbidden in ("anisetteAdiBlob", "anisetteIdentifier", "resolveDeviceIdentifier", "resetToDefaults",
                  "saveServerHeaders", "signOut(", "setValue(", "print(", "Keychain", "password"):
    assert forbidden not in sync
if len(sys.argv) > 1:
    tree = Path(sys.argv[1])
    op = (tree / "SideStore/Core/Operations/StandaloneOperations/SignInOperation.swift").read_text()
    assert "AuthManager.shared.signOut()" not in op
    assert "self.bbAuthenticate(" in op and "BBLoginAttempt.current?.enter(.verification)" in op
    assert op.count("try await self.provision(") == 1
    src = tree / "Dependencies/SideSign/Sources"
    auth = (src / "DeveloperPortal/Authentication.swift").read_text()
    assert 'codeAlreadySent: pushedCode' in auth and 'PushedCodeState.handled' in auth
    assert 'try BBLoginAttempt.current?.rejection' in auth
    assert auth.count('BBLoginClientIdentity.apply(to: &request, operation: requestParameters["o"] as? String,') == 1
    assert 'bundleIdentifier: Bundle.main.bundleIdentifier' in auth
    assert auth.count('BBClientInfo.appleClientInfo(anisetteData.clientInfo)') == 1
    assert auth.count('BBClientInfo.appleClientInfo(a.clientInfo)') == 1
    assert 'X-MMe-Client-Info": anisetteData.clientInfo' not in auth
    assert 'X-MMe-Client-Info": a.clientInfo' not in auth
    portal_api = (src / "DeveloperPortal/DeveloperPortalAPI.swift").read_text()
    assert portal_api.count("BBClientInfo.appleClientInfo(a.clientInfo)") == 2
    assert '"X-MMe-Client-Info": a.clientInfo' not in portal_api
    manager = (src / "Anisette/AnisetteDataManager.swift").read_text()
    assert "BBClientInfo.normalize(headers?.clientInfo ?? Constants.Anisette.defaultClientInfo)" in manager
    assert "BBClientInfo.normalize(dictionary[Constants.Anisette.Headers.clientInfo]!)" in manager
    config = (tree / "SideStore/Core/Anisette/AnisetteConfigManager.swift").read_text()
    assert "BBClientInfo.normalize(config.clientInfo.isEmpty ? AppConstants.Anisette.defaultClientInfo : config.clientInfo)" in config
    remote_src = (src / "Anisette/RemoteAnisetteDataProvider.swift").read_text()
    assert "AnisetteDataResponse(from: json)" in remote_src
    assert remote_src.count("anisette get_headers") == 2
    assert "bbEnrollmentStillValid(enrollment, selected: recovery.selected)" in op
    assert op.index("bbCommitEnrollment(enrollment, selected: recovery.selected)") < op.index("AuthManager.shared.adsid = session.dsid")
    provider = (tree / "SideStore/Core/Anisette/AnisetteProvider.swift").read_text()
    assert "recovery.stageRecovery(blob: newAdiBlob" in provider
    assert "else if let freshBlob = newAdiBlob" in provider
    assert "BBLoginSync.unlinkedAccount" in provider
    assert "recovery?.recoveryIdentifier == nil" in provider
    assert "BBLoginSerial.setUpSerial" in provider and "usedSetUpSerial" in provider
    assert "recovery?.noteSavedIdentity(existingBlob != nil)" in provider
    assert "anisetteData.serialNumber = signInSerial" not in provider
    assert "BBLoginSerial.appleSerial(" in provider
    assert "BBLoginSerial.rememberProvisioned(identifier)" in provider
    assert "BBLoginSerial.wasProvisionedWithSetUpSerial(identifier)" in provider
    assert "BBLoginIdentity.rememberServer(UserDefaults.standard.menuAnisetteURL)" in provider
    constants = (src / "Constants.swift").read_text()
    assert "<MacBookPro18,3> <Mac OS X;26.6;25F84>" in constants
    assert "BBLoginClientIdentity.grandSlamUserAgent(" in auth
    assert '"User-Agent": h.grandSlam.userAgent,' not in auth
    assert "HTTPStatusCodes.serviceUnavailable" in auth
    assert "serial: anisetteData.serialNumber" in auth and "userAgent: request.value(forHTTPHeaderField:" in auth

    assert 'guard BBLoginAttempt.current == nil' in (src / "Logging.swift").read_text()
    remote = (src / "Anisette/RemoteAnisetteDataProvider.swift").read_text()
    assert "metadata: true" in remote and remote.count("BBLoginNoRedirect()") == 2
    screen = (tree / "AltStore/Authentication/AuthenticationViewController.swift").read_text()
    assert "forceRemote: true" not in screen and "bbStopCheck()" in screen
    assert screen.index("BBLoginPreflight.prepare") < screen.index("                bbSubmit()")
    assert bridge.index("BBLoginPreflight.prepare") < bridge.index('ask("credentials")')
    assert "try permit.validate()" in op and "data: verifyData" in auth
    print("PASS: two login entry points share one guarded engine; existing pushed-code path intact")
