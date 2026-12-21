"""Apply the recovery UI to the verified SideStore source tree, before compilation."""
import argparse
from pathlib import Path

AUTH = Path("AltStore/Authentication/AuthenticationViewController.swift")
SETTINGS = Path("AltStore/Settings/SettingsViewController.swift")
SERVER_LIST = Path("AltStore/Settings/AnisetteServerList.swift")
NATIVE = Path("AltStore/Intents/App Intents/RefreshAllAppsIntent.swift")
SOURCE = Path(__file__).resolve().parent
NATIVE_OLD = '} catch { completion("login-not-confirmed") }'
NATIVE_NEW = '''} catch {
                completion(BloomBoxLoginRecovery.classify(error as NSError)?.engineCode ?? "login-not-confirmed")
            }'''
OLD = '                    let error = error.withLocalizedTitle(NSLocalizedString("Failed to Sign In", comment: ""))'
NEW = '''                    if self.bloomBoxPresentRecovery(for: error) {
                        self.signInButton.isIndicatingActivity = false
                        return
                    }
''' + OLD

SERVER_OLD = "            // Section 1: Server Selection"
SERVER_NEW = """            BloomBoxServerAvailabilityPanel(candidates: BloomBoxServerAvailability.candidates(
                selected: selectedServerURL,
                entries: viewModel.items.filter { !$0.isHidden }.map { (name: $0.name, address: $0.address) }))
""" + SERVER_OLD

def patch(root):
    auth_path, settings_path, native_path = (root / AUTH, root / SETTINGS, root / NATIVE)
    auth, settings, native = (path.read_text() for path in (auth_path, settings_path, native_path))
    if auth.count(OLD) != 1 or "bloomBoxPresentRecovery" in auth:
        raise ValueError("Unexpected login source")
    if "bloomBoxOpenLoginRecoverySettings" in settings or "case userCustomizations" not in settings:
        raise ValueError("Unexpected settings source")
    if native.count(NATIVE_OLD) != 1:
        raise ValueError("Unexpected native engine source")
    server_path = root / SERVER_LIST
    servers = server_path.read_text()
    if servers.count(SERVER_OLD) != 1 or "BloomBoxServerAvailability" in servers:
        raise ValueError("Unexpected server list source")
    server_path.write_text(servers.replace(SERVER_OLD, SERVER_NEW, 1) + "\n" +
                           (SOURCE / "BloomBoxServerAvailability.swift").read_text())
    auth_path.write_text(auth.replace(OLD, NEW, 1) + "\n" + (SOURCE / "BloomBoxLoginRecovery.swift").read_text())
    settings_path.write_text(settings + "\n" + (SOURCE / "BloomBoxLoginRecoverySettings.swift").read_text())
    native_path.write_text(native.replace(NATIVE_OLD, NATIVE_NEW, 1))

if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("side_store", type=Path)
    patch(args.parse_args().side_store)
