#!/usr/bin/env python3
"""Apply narrow source-only prototype to the exact pinned SideStore snapshot.

Inspired by BariStore (MIT, copyright 2026 BariStore contributors). Keep the
existing signer, certificate validation and profile install/verification intact.
"""
from pathlib import Path
import sys

def edit(root: Path, file: str, old: str, new: str) -> None:
    path = root / file
    source = path.read_text()
    if source.count(old) != 1:
        raise SystemExit(f"Unexpected source anchor in {file}; refusing experimental patch")
    path.write_text(source.replace(old, new, 1))

def apply(root: Path) -> None:
    # Only the explicit one-app experimental handler defers the network
    # readiness check to the local phase, after fetching the new profile.
    edit(root, "SideStore/Core/Operations/PipelineRunner.swift",
         "            try await ensureMinimuxerReady()",
         """            if let experimental = handler as? BloomSignInstallHandler, experimental.cellularProfileOnly {
                guard operations.count == 1, case .refresh = operations[0] else {
                    throw OperationError.invalidParameters("Cellular prototype is profile-renewal only.")
                }
                try await experimental.validateCellularPreparation()
            } else {
                try await ensureMinimuxerReady()
            }""")
    edit(root, "SideStore/Core/Operations/PipelineOperations/RefreshAppOperation.swift",
         """        do {
            await CellularRefreshManager.shared.turnOffDataIfNeeded()
            for p in profiles {
                try await installProvisioningProfiles(p.value.data)
            }
            await CellularRefreshManager.shared.turnOnDataIfNeeded()
        } catch {
            await CellularRefreshManager.shared.turnOnDataIfNeeded()
            throw error
        }""",
         """        if let experimental = self.context.handler as? BloomSignInstallHandler, experimental.cellularProfileOnly {
            guard !self.context.isCellularRefreshGroup, profiles.count == 1,
                  appBundle.appExtensions.isEmpty, let installed = self.context.installedApp,
                  let mainProfile = profiles[self.context.targetBundleIdentifier] else {
                throw OperationError.invalidParameters("Cellular prototype requires one app and one main profile.")
            }
            let laterDate = try await self.context.dbBackgroundContext.perform {
                guard let record = self.context.dbBackgroundContext.object(with: installed.objectID) as? InstalledApp,
                      record.isActive, record.appExtensions.isEmpty else {
                    throw OperationError.invalidParameters("Installed record has changed.")
                }
                return mainProfile.expirationDate > record.expirationDate
            }
            guard laterDate else { throw OperationError.invalidParameters("No newer profile was obtained.") }
            try await experimental.confirmCellularLocalPhase()
            try Task.checkCancellation()
            // Uses the original authenticated paired-device install, not a new transport.
            try await installProvisioningProfiles(mainProfile.data)
        } else {
            do {
                await CellularRefreshManager.shared.turnOffDataIfNeeded()
                for p in profiles {
                    try await installProvisioningProfiles(p.value.data)
                }
                await CellularRefreshManager.shared.turnOnDataIfNeeded()
            } catch {
                await CellularRefreshManager.shared.turnOnDataIfNeeded()
                throw error
            }
        }""")

if __name__ == "__main__":
    apply(Path(sys.argv[1]))
