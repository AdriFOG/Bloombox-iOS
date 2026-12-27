"""Route and lifecycle checks; execute the live source's motion curves using Swift/Foundation."""
from pathlib import Path
import subprocess
import sys
import tempfile

tests = Path(__file__).resolve().parent
views = tests.parents[1] / "LiveContainerSwiftUI/Views"
bloom = views / "BloomBox"
dashboard = (bloom / "BloomControlDashboard.swift").read_text()
art = (bloom / "BloomControlArtwork.swift").read_text()
panel = (bloom / "BloomBoxModulesAndJIT.swift").read_text()
minimal = (bloom / "BloomBoxMinimalView.swift").read_text()
storage = (views / "Settings/DataManagement/LCStorageManagementView.swift").read_text()
summary = (views / "Settings/DataManagement/LCStorageManagementSections.swift").read_text()
assert "embeddedInMinimal && !classicMinimalModules && initialModule == nil" in panel
assert "classicMinimalModules = false" in panel and "moduleRow(module)" in panel
assert all(f"tile(.{x}" in dashboard for x in ("ram", "jit", "connectivity", "privacy"))
assert "detail(.specialApps)" in dashboard and "Button(action: openSettings)" in dashboard
assert "LCStorageManagementView(model: storage)" in dashboard and "7 herramientas" in dashboard and "detail(.bloomMetal)" in dashboard
assert "LCStorageSummarySection.displayItems(for: breakdown)" in summary and "reuseSnapshot" in storage
assert "activeTab == .modulos && launcherVisualsActive" in minimal
assert "visible && selected && !installing && scene == .active" in dashboard
assert "foreground && !reduceMotion && !lowPower" in dashboard
assert "if active && motion" in art and "Canvas(rendersAsynchronously: true)" in art
assert "BloomFlowView(theme: prefs.homeTheme" in dashboard
dashboard_body = dashboard.split("var body: some View", 1)[1].split("private var header", 1)[0]
assert ".padding(.bottom, bottomInset)" in dashboard_body.split(".background {", 1)[0]
assert "bottomInset: minimalInset" in panel
assert ".padding(.bottom, useBloomControl ? 0 : minimalInset)" in panel
assert dashboard.count("NWPathMonitor()") == 1 and "pathUpdateHandler" in dashboard
adapter = (views / "BloomBoxAdapters/LiveContainerHomeAdapter.swift").read_text()
assert "ramPlus.validation.confirmed" in panel and "LiveContainerHomeAdapter.dashboardProtection(shared)" in dashboard
assert "containers.filter(\\.containerGuardEnabled).count" in adapter
assert "result == 0 &&" in dashboard and "bloomBoxCanDebug" not in dashboard
assert all(token not in dashboard for token in ("setRequested(", "activateJIT", "Toggle(", "Task.sleep"))
assert 'status: jitStatus' in dashboard
assert 'guard mainJITEnabled else' in dashboard
assert 'jitProvider == JITEnablerType.BuiltIn.rawValue' in dashboard
assert 'tile(.jit, art: .jit, active: mainJITEnabled' in dashboard
assert 'tile(.ram, art: .ram, active: ramConfirmed, artworkActive: true' in dashboard
assert 'active: artworkActive ?? active, motion: motion' in dashboard
assert 'status: ramConfirmed ?' in dashboard
with tempfile.TemporaryDirectory() as directory:
    file = Path(directory) / "motion.swift"
    curve = art.split("enum BloomControlMotion {", 1)[1].split("\nstruct BloomControlArtwork", 1)[0]
    file.write_text("import Foundation\nenum BloomControlMotion {\n" + curve + "\n" + (tests / "Scenarios.swift").read_text())
    subprocess.run([sys.argv[1] if len(sys.argv) > 1 else "swift", "-module-cache-path", directory, str(file)], check=True)
