"""Static entry-point/no-secret contract; native behavior is tested on macOS."""
from pathlib import Path
root = Path(__file__).resolve().parents[2]
policy = (root / 'LiveContainerSwiftUI/Utilities/BloomBoxKeychainReview.swift').read_text()
adapter = (root / 'LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxKeychainReviewAdapter.swift').read_text()
launch = (root / 'LiveContainerSwiftUI/Models/LCAppModel.swift').read_text()
settings = (root / 'LiveContainerSwiftUI/Views/AppList/AppSettings/LCAppSettingsView.swift').read_text()
for forbidden in ['import Security', 'SecItemCopyMatching(', 'SecItemAdd(', 'SecItemUpdate(', 'SecItemDelete(', 'SecKey', 'makeLCContainerInfoPlist(', 'removeItem(']:
    assert forbidden not in policy + adapter, forbidden
for reason in ['global-ownership-unverified', 'item-exportability-unverified', 'invalid-owner-metadata', 'invalid-group', 'group-shared-in-app', 'duplicate-container-metadata']:
    assert reason in policy, reason
assert 'pending-human-review' in policy
assert 'Data(contentsOf: target) == bytes { return target }' in policy
assert '.completeFileProtection' in policy
assert 'try BloomBoxKeychainReviewAdapter.record(app: appInfo, containers: uiContainers)' in launch
assert 'BloomBoxKeychainReviewAdapter.record(app: appInfo, containers: model.uiContainers)' in settings
assert 'bloombox.security.keychainReview' in settings
assert 'guard !(app is BuiltInSideStoreAppInfo)' in adapter
print('PASS: static real launch/settings integration and no credential access/mutation in review mechanism; native execution pending.')
