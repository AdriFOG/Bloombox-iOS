"""Source contracts for the download sheet and its existing transfer boundaries."""
from pathlib import Path
from math import pow

views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
bloom = views / "BloomBox"
ui = bloom / "DownloadUI"
overlay = (bloom / "BloomDownloadOverlay.swift").read_text()
queue = (bloom / "BloomDownload.swift").read_text()
sheet = (ui / "DownloadSheet.swift").read_text()
card = (ui / "DownloadCard.swift").read_text()
icon = (ui / "StoreIconView.swift").read_text()
progress = (ui / "ProgressBarShine.swift").read_text()
launcher = (views / "AppList/LCAppListView.swift").read_text()

assert "BloomDownloadSheet(jobs: jobs" in overlay and ".opacity(0.32)" in overlay
assert "min(610," in overlay and "BloomBoxFilesView(roms: true)" in overlay
assert "openROM: openLocalROM" in launcher and "guard playable(game) else { return }" in overlay
assert "await center.review(job, using: importer)" in overlay
assert "center.jobs.filter { $0.profile == profile }" in overlay
assert "where opening != job.id" in sheet and "case .app, .rom: self = .completed" in sheet
assert "minimumDistance: 12" in sheet and ".presentationDetents" not in sheet
assert "case .choose: self = .current" in sheet
assert "Publishers.MergeMany" in sheet and "notificationOccurred(.success)" in sheet
assert "BloomDownloadCenter.shared.cancel(job)" in card and "BloomDownloadCenter.shared.choose(job" in card
assert "pauseOrResume:" not in card.split("struct LiveBloomDownloadCard:", 1)[1]
assert "case paused" not in queue and "func pause(" not in queue
assert "BBStoreImages.shared.thumbnail" in icon and "BBStoreImages.shared.communityIcon" in icon
assert "UIImage(contentsOfFile" not in icon
assert "moving && !reduceMotion && scene == .active" in progress
assert "por ciento" in progress and ".frame(height: 8)" in progress
assert "cornerRadii: CGSize(width: 32, height: 32)" in sheet

assert "job.profile == profile" in overlay and "case .rom(_, .some(_)) = job.phase" in overlay
assert "shouldOfferRetroArch()" in overlay and "visibleRetroArchGuests.isEmpty" in launcher
assert "No volver a recordar" in overlay and "hideRetroArchSuggestion = true" in overlay
assert 'Button(downloadText("Usar otro emulador", "Use another emulator")) { reveal = true }' in overlay
assert "2026-12-16_RetroArch.ipa" in overlay and "openURL(url)" in overlay
rom_launch = launcher.split("private func testRPGLegacyLaunch", 1)[1].split("private func openRetroArchGuest", 1)[0]
rom_probe = launcher.split("private func canPlayDownload", 1)[1].split("private func testRPGLegacyLaunch", 1)[0]
for route in (rom_launch, rom_probe):
    assert "let hosts = visibleRetroArchGuests" in route
    assert "testedNightly" not in route and ".version()" not in route
    assert "container.containerGuardEnabled" in route and "BloomBoxRPGLegacyLaunch.request(" in route
assert "host.uiContainers.filter { $0.appIdentifier == bundleID }" in launcher
assert "return owned.count == 1 ? owned.first?.folderName : nil" in launcher
assert "retroArchScope($0) == pending.scope" in launcher
assert "launchRetroArchInBloomBox(container: folder, gameURL: request)" in launcher
assert "container.containerGuardEnabled else" in launcher

# Worst case: pure white behind both tint layers and a white 9% card.
def luminance(rgb):
    linear = [c / 12.92 if c <= .04045 else pow((c + .055) / 1.055, 2.4)
              for c in (x / 255 for x in rgb)]
    return sum(c * w for c, w in zip(linear, (.2126, .7152, .0722)))

card_bg = [(.78 * hue + .22 * .55 * 255) * .91 + .09 * 255 for hue in (28, 20, 46)]
for foreground in ((255, 255, 255), (185, 174, 208), (134, 239, 172), (255, 194, 161)):
    assert (luminance(foreground) + .05) / (luminance(card_bg) + .05) >= 4.5
assert (luminance((192, 132, 252)) + .05) / (luminance((26, 15, 43)) + .05) >= 4.5
print("PASS: download sheet routes, state filtering, animation gates and tint contrast")
