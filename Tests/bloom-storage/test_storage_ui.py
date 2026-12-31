"""Regression coverage for the actual Settings and BloomControl entry paths."""
from pathlib import Path
root = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI"
views = root / "Views"
dashboard = (views / "BloomBox/BloomControlDashboard.swift").read_text()
settings = (views / "Settings/LCSettingsView.swift").read_text()
storage = (views / "Settings/DataManagement/LCStorageManagementView.swift").read_text()
sections = (views / "Settings/DataManagement/LCStorageManagementSections.swift").read_text()
model = (root / "Models/LCStorageManagementModel.swift").read_text()
scan = (root / "Models/BloomStorageScan.swift").read_text()
assert "LCStorageManagementView(model: storage)" in dashboard and 'wideTitle("BloomStorage"' in dashboard
assert "LCStorageManagementView()" in settings.split("private var mainSettings:")[1].split("bloombox.settings.storage.open")[0]
assert "LCStorageSummarySection.displayItems(for: breakdown)" in sections
assert "BloomStorageTotals.Bucket.allCases" in sections
assert "comparison(snapshot)" in storage
for forbidden in ("BloomBoxAppDataReset", "role: .destructive", "removeItem(", "LCDataManagementView("):
    assert forbidden not in sections + storage, forbidden
for item in ["baseline", "refresh", "export", "delta"]:
    assert f'"bloombox.storage.{item}"' in storage
assert "await refresh()" in storage.split('Button(reference == nil')[1].split("savedBaseline = encoded")[0]
assert "ShareLink(item: snapshot.totals.report(since: reference?.totals))" in storage
assert "BloomStorageScan.measure(home:" in model
assert "AT_SYMLINK_NOFOLLOW" in scan and scan.count("O_NOFOLLOW") >= 2
for term in ["containerURL", "securityScoped", "startAccessing", "removeItem", "unlink", "contentsOfDirectory", "resolvingSymlinks", "Data(contentsOf:"]:
    assert term not in model + scan, term
cleanup = (views / "Settings/DataManagement/BloomStorageCleanupView.swift").read_text()
assert "BloomStorageCleanupView(clearIcons:" in storage
assert "BloomStorageCleanupView(trashRoot:" in (views / "BloomBox/BloomBoxFilesView.swift").read_text()
assert '.alert("¿Eliminar la selección?' in cleanup and 'Button("Cancelar", role: .cancel)' in cleanup and "let targets = chosen" in cleanup
assert "await didChange()" in cleanup and "BloomStorageCleanup.remove(" in cleanup
print("PASS storage entry, measurement, baseline, delta and export")
