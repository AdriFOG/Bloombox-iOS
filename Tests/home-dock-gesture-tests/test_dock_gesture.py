#!/usr/bin/env python3
"""Regression checks for the iOS Home Dock and user-controlled system gesture deferral."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
ui = root / "LiveContainerSwiftUI/Views/BloomBox"
home = (ui / "BloomBoxHomeScreen.swift").read_text()
visuals = (ui / "BloomBoxLauncherVisuals.swift").read_text()
launcher = (ui / "BloomBoxLauncherRoot.swift").read_text()

assert "private func dock(width: CGFloat, homePageIndex: Int," in home
assert "layout.dock.indices.contains(slot)" in home
assert "ForEach(0..<4, id:" in home
assert "layout.moveToDock(key, at: slot, fallbackPage: homePageIndex)" in home
composition = (ui / "BloomBoxHomeComposition.swift").read_text()
assert "BloomBoxHomeDockSurface(style: style" in home
assert "bloomBoxHomeDockGlass(radius: 33)" in composition and "if style.dockStyle == .glass" in composition
assert "if style.usesDockStrip" in composition
assert "if style.dockStyle == .gaussian" in composition
assert "wallpaper.staticLayer.blur(radius: CGFloat(radius) * scale, opaque: true)" in composition
assert composition.count("BloomBoxAnimatedWallpaper(") == 1
assert "Rectangle().fill(motionMaterial(radius))" in composition
assert ".anchorPreference(key: BloomBoxDockStripBounds.self, value: .bounds)" in composition
assert "style.stripHeight(large: largeIcons) + dockInsets.bottom" in composition
assert 'BloomBoxDockStrip(style: style, wallpaper: wallpaper, scale: scale)' in composition
assert 'Color.bloomBoxDockTint(tintRGB, scheme: scheme)' in composition
assert 'home.weather.movePinnedToGrid' in composition
conversion = home.split("private func movePinnedWeatherToGrid", 1)[1].split("private func addPlacedWidget", 1)[0]
assert 'addPlacedWidget("weather")' in conversion
assert conversion.index('addPlacedWidget("weather")') < conversion.index('iosHomeStyles = updatedAppearance')
assert 'selectedWidgetID = added.id' in conversion
strip = composition.split("struct BloomBoxDockStrip:", 1)[1].split("struct BloomBoxHomeDrawerGrid", 1)[0]
assert "LinearGradient" not in strip and ".fill(.regularMaterial)" in strip
assert "if reduceTransparency" in strip and ".opacity(strength)" in strip
surface = home.split("private func standardDesktop", 1)[1].split("private func desktopPages", 1)[0]
assert "max(safe.bottom, full.size.height - size.height)" in surface
viewport = home.split("private func desktopViewport", 1)[1].split("private func desktopInteraction", 1)[0]
backdrop = composition.split("struct BloomBoxDockBackdrop:", 1)[1].split("struct BloomBoxDockStrip:", 1)[0]
assert viewport.index(".frame(width: size.width, height: size.height)") < viewport.index(".backgroundPreferenceValue(BloomBoxDockStripBounds.self)")
assert "BloomBoxDockBackdrop(" in viewport and ".ignoresSafeArea()" in viewport
assert "canvas[bound], canvas: canvas.size" in backdrop and "path.addRect(visible)" in backdrop
assert backdrop.index("if !regions.isEmpty") < backdrop.index("BloomBoxDockStrip(")
assert ".allowsHitTesting(false)" in backdrop and ".accessibilityHidden(true)" in backdrop
assert "Button { page = homeNavigation.firstVisiblePage }" in home
assert "page = homeNavigation.firstVisiblePage" in home.split("private func applyImportedTheme", 1)[1].split("private func aliveEligibleIconKeys", 1)[0]
assert "TabView(selection: $page)" in home and ".tag(libraryPageIndex)" in home
assert "visiblePageIndices.contains(page - 1)" not in surface
assert 'rows(.top)\n            dock()\n            rows(.bottom)' in composition
assert 'full.size.height - size.height' in home and 'edges: [.horizontal, .bottom]' in home
settings = (root / "LiveContainerSwiftUI/Views/Settings/BloomBoxIPhoneAppearanceView.swift").read_text()
assert 'Slider(value: binding(\\.dockOpacity), in: 0...1, step: 0.01)' in settings
assert "BloomBoxDockBackdrop(" in settings and ".backgroundPreferenceValue(BloomBoxDockStripBounds.self)" in settings
assert 'Slider(value: binding(\\.dockBlur), in: 0...40, step: 1)' in settings
assert "Selector de páginas" in settings and "Minimalista" in settings and ".pickerStyle(.segmented)" in settings
assert "if !simple {" in home.split("private func pageControl(style:",1)[1].split("private func folderIcon",1)[0]
assert 'selection: dockTintSelection, supportsOpacity: false' in settings
themes = (root / "LiveContainerSwiftUI/Views/BloomBoxThemeStore.swift").read_text()
assert 'dockTintRGB: style.dockTintRGB' in themes and 'validatedDockTint(home.dockTintRGB)' in themes
assert 'dockOpacity: style.dockOpacity' in themes and 'clampedDockOpacity(opacity)' in themes
assert 'safe: geometry.safeAreaInsets' in home and 'dockInsets: edges' in home
assert 'pageAppearance(profileStyle, index: page - 1)' in home
assert 'if space < Style.shortGridHeight' in composition
assert 'style.scrollsGrid(height: size.height' in home and 'value.startLocation.y >= style.topHeight' in home
assert 'padding(.bottom, -22)' not in home, "Negative Dock padding makes its glass appear truncated"
assert "let panelWidth = max(240, width - 24)" in home
assert "let cellWidth = (panelWidth - 16) / 4" in home
assert "if style.navigationStyle != .hidden" in composition
assert ".frame(height: style.navigationHeight, alignment: .top)" in composition
assert ".bloomBoxHomeNavigationSurface(style.navigationStyle)" in composition
assert 'selection: binding(\\.navigationStyle)' in settings
assert "navigationStyle: style.navigationStyle.rawValue" in themes
assert "style.navigationStyle = home?.navigationStyle.flatMap" in themes
assert 'if iosHomeAppearance.novaDrawer { novaStyleLibrary(width: size.width) }' in home
assert 'else { appLibrary(width: size.width) }' in home
assert "private struct BloomBoxHomeDockGlassSurface: ViewModifier" in visuals
assert ".glassEffect(.clear.interactive(false), in: shape)" in visuals
assert ".background(Color.black.opacity(0.16), in: shape)" not in visuals, "Dock must not be darker than other glass surfaces"

assert '"BloomBoxDeferBottomSystemGestures"' in launcher
assert "private var protectBottomGestures = true" in launcher
assert ".defersSystemGestures(on: protectBottomGestures ? .bottom : [])" in launcher
assert "if #available(iOS 16.0, *)" in launcher, "Defer modifier must be gated for the iOS 15 deployment target"
assert "private var launcherContent: some View" in launcher
assert "Toggle(isOn: $protectBottomGestures)" in launcher
assert "second swipe" in launcher
print("BloomBox Dock geometry and switchable bottom-edge iOS gesture deferral are preserved.")
