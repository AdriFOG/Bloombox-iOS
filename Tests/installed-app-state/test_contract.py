#!/usr/bin/env python3
"""Offline source contract tests for the pinned BloomSign app-state overlay."""
from pathlib import Path
import sys

engine = Path(sys.argv[1])
install = (engine / "SideStore/Core/Operations/PipelineOperations/InstallAppOperation.swift").read_text()
model = (engine / "AltStore/Core/Model/InstalledApp.swift").read_text()
ui = (engine / "AltStore/My Apps/MyAppsViewController.swift").read_text()
manager = (engine / "AltStore/Managing Apps/AppManager.swift").read_text()

# The normal path computes eligibility only after the successful installation.
pre = install[:install.index("// Phase 2: App installation")]
assert pre.count("self.updateActiveAppsStatus(") == 1
assert pre.index("if isSelfReinstall {") < pre.index("self.updateActiveAppsStatus(")
post = install[install.index("// Phase 2: App installation"):install.index("private static func isDifferentSideStoreContainer")]
assert post.index("try await installAppBundle") < post.index("self.updateActiveAppsStatus(")
assert "if !isDifferentSideStore && !isSelfReinstall && !isSideBackup" in post
assert "installedApp.refreshedDate = Date()" in post
# Count pending apps once, account for extensions, conservatively count unknowns.
policy = install[install.index("private func updateActiveAppsStatus"):install.index("private func suspendToHomeScreen")]
assert "isFreeProvisioningProfile == true" in policy
assert "includesPendingChanges = true" in policy
assert "$0.objectID != installedApp.objectID" in policy
assert "type == .free || type == .unknown" in policy
assert "installedApp.isActive = installedApp.requiredActiveSlots <= availableSlots" in policy
assert "type == .free || type == .unknown" in manager[manager.index("func appsToDeactivate"):manager.index("func clearAppCache")]
assert "removeProvisioningProfile" not in policy and "removeApp(" not in policy
# Presence detection never writes active state and retains existing manual action.
inactive = ui[ui.index("func makeInactiveAppsDataSource"):ui.index("func updateDataSource")]
assert "UTType(installedApp.installedAppUTI)?.isDeclared ?? false" in inactive
assert "renewal paused" in inactive
assert "installedApp.isActive =" not in inactive
assert "MyAppsViewController.activateApp" in inactive
assert "isActive" in model[model.index("func fetchAppsForRefreshingAll"):model.index("func fetchAppsForBackgroundRefresh")]
assert "isActive" in model[model.index("func fetchAppsForBackgroundRefresh"):]
print("App-state integration contract passed (install order, slot accounting, UI and refresh filters).")
