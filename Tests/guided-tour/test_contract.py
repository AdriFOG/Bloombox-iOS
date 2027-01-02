"""Check stable learning-topic IDs and integration wiring without an iOS device."""
from pathlib import Path
import re
root = Path(__file__).resolve().parents[2]
views = root / "LiveContainerSwiftUI/Views"
bloom = views / "BloomBox"
tour = (bloom / "BloomBoxGuidedTour.swift").read_text()
host = (bloom / "BloomBoxLauncherRoot.swift").read_text()
home = (bloom / "BloomBoxHomeScreen.swift").read_text()
nova = (bloom / "BloomBoxNovaV2View.swift").read_text()
minimal = (bloom / "BloomBoxMinimalView.swift").read_text()
settings = (views / "Settings/LCSettingsView.swift").read_text()
topics = re.findall(r'\.init\("([a-z]+)",', tour)
assert len(topics) >= 22 and len(set(topics)) == len(topics), topics
assert topics[0] == "welcome"
destinations = set(re.findall(r'destination: "([a-z]+)"', tour))
handlers = set(re.findall(r'case "([a-z]+)":', host + home + nova + minimal)) | {"controller", "learn"}
assert destinations <= handlers, destinations - handlers
for key in ["library", "news", "dock"]:
    assert f'bloomBoxTourAnchor("{key}")' in nova
assert 'bloomBoxTourAnchor(key)' in home and 'bloomBoxTourAnchor(key)' in nova
assert 'onDismiss:' in host and 'tourAfterWizard' in host
assert 'BloomBoxTourEvents.center' in settings
assert 'BloomBoxTourSeenTopicsV1' in host
assert 'launchLibraryKey(' not in tour and 'requestLaunch(' not in tour
print(f"PASS: {len(topics)} bilingual topics, {len(destinations)} wired destinations")

# The first-launch guide keeps persisted progress, can be skipped, and restores
# normal touches. The highlighted control stays interactive through the hole.
assert 'basicIDs = ["library", "install", "context", "modules", "jit", "settings"]' in tour
assert 'Self("basicfinish"' in tour
assert 'BloomBoxBasicGuideStateV2' in host and 'BloomBoxBasicGuideStepV2' in host
assert 'basicGuideState = 1' in host and 'basicGuideState = 2' in host
assert 'startBasicGuideIfNeeded()' in host
assert '.allowsHitTesting(!tourBlocksInput)' not in host
assert '.accessibilityHidden(tourBlocksInput)' not in host
assert '.allowsHitTesting(tourBlocksInput)' in host
assert 'Rectangle().fill(Color.clear).contentShape(Rectangle())' not in tour
assert 'closeTour(skipped: true)' in host
assert 'Saltar paso' in tour and 'Skip step' in tour
assert 'Saltar tutorial' in tour and 'Skip tutorial' in tour
assert 'BloomBoxTourEvents.center' in settings
print("PASS: skippable quick start, persistent progress and touch-safe dismissal")

assert 'path.addEllipse(in: hole)' in tour and 'tourPulse(hole)' in tour
assert 'accessibilityReduceMotion' in tour
assert 'scaleEffect(pulse ? 1.34 : 1)' in tour
assert 'onDisappear { pulse = false }' in tour
assert 'contentShape(BloomBoxTourShade(hole: hole), eoFill: true)' in tour
assert 'BloomBoxTourEvents.activated' in tour and 'BloomBoxTourEvents.activated' in host
assert 'LongPressGesture(minimumDuration: 0.55)' in tour
assert 'BloomBoxTourEvents.focus' in home and 'BloomBoxTourEvents.focus' in nova
assert 'BloomBoxTourEvents.focus' in minimal and 'BloomBoxTourEvents.explore' in minimal
assert 'finishBasicVisit' in host and 'BloomBoxTourEvents.returned' in host
assert 'basicVisit = destination' in host
assert 'store: UserDefaults.standard' in host
print("PASS: animated circular highlight, interactive control and return handling")

lab = (bloom / "BloomBoxLab.swift").read_text()
app = (root / "LiveContainerSwiftUI/App/LiveContainerSwiftUIApp.swift").read_text()
assert "labTaps >= 5" in settings
assert "labTaps >= 7" not in settings
assert 'confirmation != "RESET"' in lab
assert "BloomBoxLabReset.prepareForHostStart()" in app
assert app.index("BloomBoxLabReset.prepareForHostStart()") < app.index("let fm = FileManager()")
assert '["Applications", "Data", "Tweaks", "BloomBox Files", "Manzana Files"]' in lab
assert 'resolved.path == target.standardizedFileURL.path' in lab
adapter = (views / "BloomBoxAdapters/LiveContainerPreferencesAdapter.swift").read_text()
assert 'guard !hasSharedStorage, LCSharedUtils.appGroupID() == "Unknown"' in adapter
assert 'LiveContainerPreferencesAdapter.privateFallbackDefaults' in lab
assert "LCUtils" not in lab and "LCSharedUtils" not in lab and "LCPath" not in lab
assert "removePersistentDomain" not in lab and "SecItemDelete" not in lab
assert "defaults.removeObject(forKey: pendingKey)" in lab
print("PASS: secret Lab, private reset, explicit confirmation and shared storage protection")

assert '.task(id: shouldActivateBasicGuide)' in host
assert 'basicVisit == nil && !tourVisible' in host
inspector = (bloom / "BloomBoxInspector.swift").read_text()
native = (root / "LiveContainer/LCBootstrap.m").read_text()
model = (root / "LiveContainerSwiftUI/Models/LCAppModel.swift").read_text()
assert 'BloomBoxInspectorView' in settings and 'BloomBoxInspectorStore.begin' in model
assert 'BBInspectorMark("native.main.enter")' in native and 'native.memory.sample' in native
assert 'O_NOFOLLOW' in native and 'prefix(40)' in inspector
assert 'ShareLink(item: exportURL)' in inspector and 'try report(id).write' in inspector
print("PASS: isolated inspector, bounded native logging and persistent guide activation")

# Each route owns its mandatory guide, and the saved choice is not overwritten.
game = (bloom / "BloomBoxGameBoxV2Screen.swift").read_text()
app_list = (views / "AppList/LCAppListView.swift").read_text()
start = host.split("private func startBasicGuideIfNeeded()", 1)[1].split("private func openLearningCenter()", 1)[0]
assert 'mode = "ios"' not in start
wizard = host.split("BloomBoxWizardFlowView(isPreview: false)", 1)[1].split(".preferredColorScheme", 1)[0]
assert 'mode = "ios"' not in wizard and 'runtimeMode(for: selected)' in wizard
assert 'BloomBoxTourTopic.basic(for: guideExperience)' in host
assert 'BloomBoxBasicGuideExperienceV3' in host and 'BloomBoxBasicGuideExperienceV3' in lab
for mode in ("gamebox", "nova", "minimal"):
    assert f'case "{mode}":' in tour
assert 'preferredExperience == "minimal"' in host
assert 'return "minimal"' in host
assert 'case "hybrid":' not in tour
assert 'if basicGuideExperience == "hybrid" { basicGuideExperience = "ios" }' in host
assert 'novaDrawer' in host
for key in ("library", "install", "controller", "menu"):
    assert f'bloomBoxTourAnchor("gamebox:{key}")' in game
assert 'bloomBoxTourAnchor("manzana:install")' in home
assert 'openGameBoxTool' in app_list and 'gameBoxModules' in app_list and 'gameBoxJIT' in app_list
assert 'object: "controller"' in game and 'object: "library"' in app_list
print("PASS: launcher-specific onboarding, console controls and persistent route")

# Short bilingual instructions for every launcher variant.
for text in (
    "Toca Biblioteca para ver tus apps.",
    "Tap Library to see your apps.",
    "Toca Instalar app para elegir un archivo.",
    "Tap Install app to choose a file.",
    "Mantén presionado un icono para ver sus opciones.",
    "Press and hold an icon to see its options.",
    "Desliza hacia arriba o toca el cajón para ver tus apps.",
    "Swipe up or tap the drawer to see your apps.",
    "Toca Instalar app en el cajón para elegir un archivo.",
    "Tap Install app in the drawer to choose a file.",
    "Mantén presionado un icono del cajón para ver sus opciones.",
    "Press and hold a drawer icon to see its options.",
    "Toca Biblioteca para ver tus juegos.",
    "Tap Library to see your games.",
    "Toca Instalar para elegir un juego.",
    "Tap Install to choose a game.",
    "Toca el icono del mando para ver sus ajustes.",
    "Tap the controller icon to see its settings.",
    "Toca el menú y entra en Módulos.",
    "Tap the menu and open Modules.",
    "Abre el cajón de Minimal para ver tus apps.",
    "Open the Minimal drawer to see your apps.",
    "Toca Más e Instalar app para elegir un archivo.",
    "Tap More and Install app to choose a file.",
    "Toca Módulos en la barra inferior.",
    "Tap Modules in the bottom bar.",
    "Toca Ajustes en la parte superior.",
    "Tap Settings at the top.",
):
    assert text in tour, text
print("PASS: short bilingual step texts for iOS Home, Nova, GameBox and Minimal")

assert 'finishShortcuts(for: experience)' in tour
assert 'Centro de aprendizaje' in tour and 'Learning center' in tour
assert 'Instalar juego' in tour and 'Install a game' in tour
assert 'Abrir cajón' in tour and 'Open drawer' in tour
assert 'experience == "nova" || experience == "minimal"' in tour
assert 'Finalizar' in tour and 'Finish' in tour
assert 'finishTourShortcut' in host
assert 'openLearningCenter()' in host
shortcut = host.split("private func finishTourShortcut", 1)[1].split("private func exploreTour()", 1)[0]
assert 'requestLaunch(' not in shortcut and 'choosingIPA = true' not in shortcut
assert 'launchLibraryKey(' not in shortcut
print("PASS: finish shortcuts navigate only and keep the Finish button")

for key in ("minimal:library", "minimal:settings", "minimal:plus", "minimal:install",
            "minimal:modules", "minimal:app"):
    assert key in minimal, key
assert 'if !tourCollect { app.launch() }' in minimal
assert 'key == "minimal:plus" { return }' in host
assert 'experience == "minimal" ? "minimal:app"' in tour
assert 'BloomBoxTourEvents.returned, object: "modules"' in minimal
print("PASS: Minimal anchors, install menu handoff and safe icon practice")
