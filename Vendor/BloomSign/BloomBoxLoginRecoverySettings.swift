extension SettingsViewController {
    @MainActor
    func bloomBoxOpenLoginRecoverySettings() {
        guard isViewLoaded, view.window != nil, presentedViewController == nil,
              let navigationController, navigationController.topViewController === self,
              navigationController.presentedViewController == nil,
              let row = AdvancedSettingsRow.allCases.firstIndex(of: .userCustomizations) else { return }
        let section = Section.advancedSettings.rawValue
        guard tableView.numberOfSections > section, tableView.numberOfRows(inSection: section) > row else { return }
        // Execute only the original, non-destructive navigation row.
        let index = IndexPath(row: row, section: section)
        self.tableView(tableView, didSelectRowAt: index)
    }
}
