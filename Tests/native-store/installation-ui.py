"""5.1 app-detail presentation contracts; no claim of on-device rendering."""
from pathlib import Path
import subprocess, tempfile, os, shutil
root = Path(__file__).resolve().parents[2]
b = root / "LiveContainerSwiftUI/Views/BloomBox"
store = (b / "BloomBoxStorefront.swift").read_text()
community = (b / "BloomBoxCommunityView.swift").read_text()
native = (b / "BloomBoxRemoteStores.swift").read_text()
slider = (b / "BloomBoxStoreImport.swift").read_text()
for text in (store, community, native):
    assert "BBInstallationPresentation(title:" in text
    assert "BBStoreOriginCatalog(store:" in text
    assert "originSelection = nil" in text
    assert "offersOriginNavigation: false" in text
focused = community.split("if let focusedEntryID,", 1)[1].split("LazyVStack", 1)[0]
assert "item.catalog.apps.first(where: { $0.id == focusedEntryID })" in focused
assert focused.index("if item.catalog.isROMStore {") < focused.index("romDetail(entry)") < focused.index("} else {") < focused.index("BBCommunityListingSheet(")
assert 'if let appHeader { appDetail(appHeader)' in store and 'else { legacyDetail }' in store
detail = store.split("private func appDetail(_ header:", 1)[1].split("private func appTitle", 1)[0]
for token in ("appCover(header)", "appMetric(header.version", "appMetric(header.status", "appMetric(header.source",
              ".frame(width: 168, height: 168)", ".frame(height: 420)", "BBAppDetailSheetCorners()"):
    assert token in detail, token
assert "reviewActions: radarStore == nil ? nil : AnyView(radarPreviewActions)" in community
assert "BBCommunityDetail(item: row.store, focusedEntryID: row.entry.id" in community
for token in ["frame(width: 100, height: 100)", "frame(height: 190)", "cornerRadius: 26", "cornerRadius: 22",
              "frame(width: 36, height: 5)", "opacity(0.30)", "frame(width: 40, height: 40)",
              "duration: 0.6", "reduceMotion ? nil", "cache.countLimit = 128", "min(0.55, saturation)",
              "min(0.20, brightness)", "saturation < 0.08", "presentationDragIndicator(.hidden)"]:
    assert token in store, token
assert "capsule" not in store.lower().split("native bottom safe-area/home indicator",1)[1].split(".task",1)[0]
assert "BBPublicFetch.transfer" not in store and "installIpaFile" not in store
assert "BBDownloadChoice.completed" in slider # legacy gesture unchanged
assert "BBInstallationSlideProgress.completed" in slider
assert "catalog().opacity(selected ? 0 : 1)" in store
assert ".allowsHitTesting(!selected).accessibilityHidden(selected)" in store
# Execute the actual UI helper as portable Swift, including boundaries and accidental vertical drag.
a=slider.index("enum BBInstallationSlideProgress {")
z=slider.index("// The transfer belongs",a)
source="import Foundation\n"+slider[a:z]+r"""
func accepts(_ x: CGFloat, _ y: CGFloat = 0, _ busy: Bool = false, _ start: CGFloat = 10) -> Bool {
    BBInstallationSlideProgress.completed(start: start, horizontal: x, vertical: y, width: 340, knobWidth: 124, busy: busy)
}
let threshold: CGFloat = (340 - 124 - 8) * 0.85
precondition(!accepts(threshold - 0.01))
precondition(accepts(threshold))
precondition(accepts(threshold + 20))
precondition(!accepts(threshold, 52))
precondition(!accepts(threshold, 0, true))
precondition(!accepts(threshold, 0, false, 200))
precondition(!accepts(-20))
precondition(!BBInstallationSlideProgress.completed(start: 0, horizontal: 100, vertical: 0, width: 100, knobWidth: 124, busy: false))
print("PASS: 85 percent of actual thumb travel; short/backwards/vertical/busy/outside drags rejected")
"""
compiler=Path(os.environ.get("SWIFTC", shutil.which("swiftc") or "swiftc"))
with tempfile.TemporaryDirectory(prefix="bb-install-ui-") as d:
    path=Path(d); (path/"main.swift").write_text(source)
    subprocess.run([str(compiler),str(path/"main.swift"),"-o",str(path/"test")],check=True)
    subprocess.run([str(path/"test")],check=True)
print("PASS: all three app-detail entry points, shared metrics/artwork, source selection and reduce-motion contracts")
