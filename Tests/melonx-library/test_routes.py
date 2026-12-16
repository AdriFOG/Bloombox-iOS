from pathlib import Path

views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
root = (views / "LCTabView.swift").read_text()
app = (views / "AppList/LCAppListView.swift").read_text()
gamebox = (views / "BloomBox/BloomBoxGameBoxV2Screen.swift").read_text()
assert gamebox.count('openTools("melonx")') == 2
assert 'case "melonx": showMeloLibrary = true' in app
assert 'meloRequestData = try JSONEncoder().encode' in app
assert 'host.runApp(containerFolderName: scope.container, urlStr: request.absoluteString)' in app
assert 'let pending = try? JSONDecoder().decode(BloomBoxMeloNXLibrary.Pending.self' in root and 'pending.isCurrent' in root
assert 'pendingMeloReview = .init(scope: pending.scope, games: games)' in app
assert 'BloomBoxMeloNXLibrary.saving(reviewed, into: meloCatalogData)' in app
assert 'cached.scope == scope' in app
assert 'app.runApp(containerFolderName: scope.container, urlStr: target.absoluteString' in app
assert 'BloomBoxMeloNXLibrary.acceptsCallback(url, appScheme: LCUtils.appUrlScheme())' in root and 'receiveMeloLibrary(url)' in app
assert 'meloGames.map { game in' in app
assert 'launchMeloGame(game, forceJIT: false)' in app and 'launchMeloGame(game, forceJIT: true)' in app
print('PASS: GameBox menu, guarded callback, review, and direct game launch are wired.')
