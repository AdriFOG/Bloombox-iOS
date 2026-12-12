from pathlib import Path
import re

# Inventory of legitimate senders. This does not enforce receiver authorization.
sender = Path("SideStoreSupport/SideStore.swift").read_text()
assert set(re.findall(r'performIntentRefresh\(identifier: "([^"]+)", mangledTypeName: "([^"]+)"', sender)) == {
    ("RefreshAllAppsWidgetIntent", "9SideStore26RefreshAllAppsWidgetIntentV"),
    ("RefreshAllIntent", "9SideStore20RefreshAllAppsIntentV"),
}
views = Path("LiveContainerSwiftUI/Views")
for path in ["AppList/LCAppListView.swift", "BloomBox/BloomBoxAppleAccountView.swift"]:
    source = (views / path).read_text()
    assert "promptWindow?.observe(" in source and "promptWindow = nil" in source
    assert source.index("promptWindow?.allows(") < source.index("BloomSignSourceAdapter.answer(")
print("Intent inventory and prompt routes passed")
