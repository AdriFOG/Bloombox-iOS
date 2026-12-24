"""Exercise the same Swift directory decoder compiled into the app."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "LiveContainerSwiftUI/Views/LCAltStoreSourcesView.swift").read_text()
directory = source.split("private enum BBRemoteSourceDirectory {", 1)[1].split(
    "@MainActor\nfinal class AltStoreSourcesViewModel", 1)[0]
fixture = r'''
import Foundation
enum BBExternalCatalog {
    static let manifestURL = URL(string: "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/ios-sources.json")!
    static let feedURL = URL(string: "https://getaccretion.app/source.json")!
}
'''
tests = r'''
func record(_ id: String, _ url: String, enabled: Bool = true,
            trust: String = "third-party-unreviewed", confirmation: Bool = true) -> [String: Any] {
    ["id": id, "name": id, "sourceURL": url, "format": "altstore",
     "enabled": enabled, "sourceTrust": trust, "requiresUserConfirmation": confirmation]
}
func data(_ sources: [[String: Any]], schema: Int = 1) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["schemaVersion": schema, "sources": sources])
}
private let entries = try BBRemoteSourceDirectory.decode(data([
    record("accretion", "https://getaccretion.app/source.json"),
    record("valid", "https://example.com"),
    record("duplicateURL", "https://example.com/"),
    record("valid", "https://different.example/source.json"),
    record("disabled", "https://disabled.example/source.json", enabled: false),
    record("wrongTrust", "https://wrong.example/source.json", trust: "verified"),
    record("noConsent", "https://no.example/source.json", confirmation: false),
    record("insecure", "http://example.org/source.json"),
    record("credentials", "https://someone:password@example.org/source.json"),
    record("fragment", "https://example.org/source.json#foo"),
    record("accretionAlias", "https://getaccretion.app/source.json"),
    record("second", "https://another.example/source.json")
]))
precondition(entries.map(\.id) == ["valid", "second"])
precondition(entries[0].url.absoluteString == "https://example.com/")
do {
    _ = try BBRemoteSourceDirectory.decode(data([], schema: 2))
    fatalError("accepted unsupported schema")
} catch {}
do {
    _ = try BBRemoteSourceDirectory.decode(Data(repeating: 32, count: 128 * 1024 + 1))
    fatalError("accepted oversize directory")
} catch {}
print("PASS: source directory validation, opt-in fields, duplicate identities, HTTPS and size bounds")
'''
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "main.swift"
    binary = Path(tmp) / "directory-tests"
    path.write_text(fixture + "\nprivate enum BBRemoteSourceDirectory {" + directory + "\n" + tests)
    subprocess.run(["swiftc", str(path), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

# Ensure UI confirmation is explicit and no directory row invokes onAdd.
assert "pendingDirectorySource = entry" in source
assert "await onAdd(entry.url.absoluteString)" in source
assert ".task { await refreshDirectory() }" in source
assert "directorySection" in source
print("PASS: explicit directory selection and confirmation wiring")

# The host owns tab navigation; the portable storefront only emits the action.
front = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxStorefront.swift").read_text()
adapter = (root / "LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxLauncherStoreAdapter.swift").read_text()
assert "DataManager" not in front
assert "init(openSources: @escaping () -> Void)" in front
assert "dismiss()\n                openSources()" in front
assert "extension BBStoreManagement {" in adapter
assert "DataManager.shared.model.selectedTab = .sources" in adapter
print("PASS: source management navigation stays behind the host adapter")

# There is also a clear route from the community sheet and the saved sources list.
community = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxCommunityView.swift").read_text()
assert 'store.community.externalSources' in community
assert 'Button(action: openExternalSources)' in community
assert 'onDismiss: finishCommunityRoute' in front
assert 'openSourcesAfterCommunity = true' in front
assert 'guard shouldOpen, externalAccepted else { return }' in front
assert 'sources.directory.browse' in source
print("PASS: available iOS catalogs are reachable from community and saved sources")

assert 'if let externalDirectory { externalDirectory() }' in community
assert 'BBCommunityIOSSourceSection()' in adapter
assert 'ForEach(entries)' in source
assert 'let fresh = try await BBRemoteSourceDirectory.load()' in source
assert 'guard fresh.contains(entry)' in source
assert 'await model.addConfirmedDirectorySource(entry)' in source
assert 'builtinGate.allows(.bloomBox)' in community
assert 'builtinGate.allows(.accretion)' in community
print("PASS: live directory in community, revalidation before confirmed addition, integrated catalogs remain gated")
