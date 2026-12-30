from pathlib import Path
import re

# Inventory of legitimate senders. This does not enforce receiver authorization.
sender = Path("SideStoreSupport/SideStore.swift").read_text()
assert set(re.findall(r'performIntentRefresh\(identifier: "([^"]+)", mangledTypeName: "([^"]+)"', sender)) == {
    ("RefreshAllAppsWidgetIntent", "9SideStore26RefreshAllAppsWidgetIntentV"),
    ("RefreshAllIntent", "9SideStore20RefreshAllAppsIntentV"),
}
assert "requestBloomSignAuthentication" not in Path("SideStoreSupport/XPCServer.h").read_text()
print("Intent inventory and removal of host authentication bridge passed")
