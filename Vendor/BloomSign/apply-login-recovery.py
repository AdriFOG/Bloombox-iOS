"""Apply the recovery UI to the verified SideStore source tree, before compilation."""
import argparse
from pathlib import Path

AUTH = Path("AltStore/Authentication/AuthenticationViewController.swift")
SETTINGS = Path("AltStore/Settings/SettingsViewController.swift")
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

def patch(root):
    auth_path, settings_path, native_path = (root / AUTH, root / SETTINGS, root / NATIVE)
    auth, settings, native = (path.read_text() for path in (auth_path, settings_path, native_path))
    if auth.count(OLD) != 1 or "bloomBoxPresentRecovery" in auth:
        raise ValueError("Unexpected login source")
    if "bloomBoxOpenLoginRecoverySettings" in settings or "case userCustomizations" not in settings:
        raise ValueError("Unexpected settings source")
    if native.count(NATIVE_OLD) != 1:
        raise ValueError("Unexpected native engine source")
    auth_path.write_text(auth.replace(OLD, NEW, 1) + "\n" + (SOURCE / "BloomBoxLoginRecovery.swift").read_text())
    settings_path.write_text(settings + "\n" + (SOURCE / "BloomBoxLoginRecoverySettings.swift").read_text())
    native_path.write_text(native.replace(NATIVE_OLD, NATIVE_NEW, 1))

if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("side_store", type=Path)
    patch(args.parse_args().side_store)
