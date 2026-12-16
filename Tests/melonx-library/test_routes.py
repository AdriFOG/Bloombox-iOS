from pathlib import Path

views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
root = (views / "LCTabView.swift").read_text()
app = (views / "AppList/LCAppListView.swift").read_text()
gamebox = (views / "BloomBox/BloomBoxGameBoxV2Screen.swift").read_text()
assert gamebox.count('openTools("melonx")') == 2
assert gamebox.count('openTools("melocafe")') == 2
assert 'case "melonx", "melocafe":' in app
assert 'pending.source == BloomBoxMeloNXLibrary.callbackProvider(url)' in app and 'pending.source == BloomBoxMeloNXLibrary.callbackProvider(url)' in root
assert 'BloomBoxMeloCafeCatalogV1' in app
assert 'meloRequestData = try JSONEncoder().encode' in app
assert 'host.runApp(containerFolderName: scope.container, urlStr: request.absoluteString)' in app
assert 'let pending = try? JSONDecoder().decode(BloomBoxMeloNXLibrary.Pending.self' in root and 'pending.isCurrent' in root
assert 'pendingMeloReview = .init(scope: pending.scope, games: games)' in app
assert 'BloomBoxMeloNXLibrary.saving(reviewed, into: meloData(provider))' in app
assert 'cached.scope == scope' in app
assert 'app.runApp(containerFolderName: scope.container, urlStr: target.absoluteString' in app
assert 'BloomBoxMeloNXLibrary.acceptsCallback(url, appScheme: LCUtils.appUrlScheme())' in root and 'receiveMeloLibrary(url)' in app
assert 'meloEntries = emulatorGames.map { game in' in app
assert 'launchMeloGame(game, forceJIT: false)' in app and 'launchMeloGame(game, forceJIT: true)' in app
print('PASS: GameBox menu, guarded callback, review, and direct game launch are wired.')
