"""Route contracts only. Device rendering and touch are outside this check."""
from pathlib import Path
root = Path(__file__).resolve().parents[2]
views = root / "LiveContainerSwiftUI/Views"
b = views / "BloomBox"
launcher = (views / "AppList/LCAppListView.swift").read_text()
home = (b / "BloomBoxMinimalView.swift").read_text()
store = (b / "BloomBoxStorefront.swift").read_text()
native = (b / "BloomBoxRemoteStores.swift").read_text()
index = (b / "BloomBoxStoreIndex.swift").read_text()
transport = (b / "BloomBoxStoreTransport.swift").read_text()
assert 'LiveBoardHomeScreen(apps: launcherApps' in launcher
assert 'BloomBoxMinimalView(apps: apps' in (b / 'BloomBoxHomeScreen.swift').read_text()
assert 'tab(.tiendas)' in home and 'tab(.inicio)' in home and 'activeTab = section' in home
adapter = (b.parent / 'BloomBoxAdapters/BloomBoxLauncherStoreAdapter.swift').read_text()
assert 'BloomBoxAppStore(apps: apps, embedded: true' in adapter and 'storefront(layout.dock + 15)' in home and 'dock(layout: layout)' in home
assert 'minimalInset: inset' in adapter
storefront = store.split("private struct BBStoreFront:", 1)[1]
store_scroll = storefront.split("private var store: some View", 1)[1].split("private var header", 1)[0]
assert store_scroll.index(".padding(.vertical, 18)") < store_scroll.index(".padding(.bottom, minimalInset)") < store_scroll.index(".clipped()")
assert ".padding(.bottom, minimalInset)" not in store_scroll.split(".clipped()", 1)[1]
assert 'BloomBoxAppStore(apps: launcherApps' in launcher
assert 'BloomBoxAppStore(apps: currentGuests' in (b / 'BloomBoxHomeScreen.swift').read_text()
for phrase in ['BBStoreFront(curated:', 'BBStoreRepository.shared.refresh()', 'BloomBoxAppCatalog.shared',
               '.sheet(item: $selection)', 'BBExternalDetails(item: item)', 'curated(.init(focusedListingID:',
               'LazyVGrid', 'rows.prefix(limit)', 'limit += 48', 'BBStoreFavorites.toggle',
               'confirmationDialog', 'matchesCurrentSource(target)', 'if next.state == .disabled']:
    assert phrase in store, phrase
for phrase in ['decoded.apps.count <= 120', 'data.count < 300_000', 'decoded.schemaVersion == 1',
               'sourceVerified == true', 'selected.verifiedGuestIPA', 'selected.sha256',
               'openCuratedDownload(item)', 'BloomBoxIOSPortsSection(search: query)']:
    assert phrase in native, phrase
for forbidden in ['InstallAppNotification', 'sourceVerified', 'LCAltStoreSourcesView', 'installFromUrl', 'WKWebView']:
    assert forbidden not in store + transport + index
assert 'listing.verifiedGuestIPA' in store and 'matchesApprovedPackage' in store
assert 'Instalar bajo mi responsabilidad' in store and 'item.installReason(englishUI)' in native
assert 'completionHandler(nil)' in transport and 'limit - data.count' in transport
assert 'catalog/ios-sources.json' in index and 'entry.requiresUserConfirmation == true' in index
print("PASS: Minimal + Home -> native storefront, separate details, confirmation and curated install contract.")

review = (b / "BloomBoxPackageReview.swift").read_text()
inspection = (b / "BloomBoxPackageInspection.swift").read_text()
fetch = (b / "BloomBoxPublicFetch.swift").read_text()
assert "BBPackageReview(target:" in store and "BBPackageReview(target:" in native
assert "BloomBoxArchive.inspectGuestIPA" in inspection and "BBPublicFetch.staged" in review
assert "InstallAppNotification" not in review + inspection and "installIpaFile" not in review
assert "NWConnection(host: .ipv4(ip)" in fetch and "SecPolicyCreateSSL(true, host as CFString)" in fetch
assert "try? fm.removeItem(at: directory)" in fetch and "count < 3" in fetch

community = (b / "BloomBoxCommunityView.swift").read_text()
catalog = (b / "BloomBoxCommunityCatalog.swift").read_text()
assert "BBCommunityView(openExternalSources:" in store and "store.community" in store
assert "externalDirectory: externalDirectory" in store
assert "Abrir enlace de la ROM" in community and ".fileImporter" in community
assert "BBSubscription.localCopy(file, existing: local)" in community
assert "let item = try Self(source: nil, data: BBCommunityCatalog.read(file))" in catalog
assert 'allowedContentTypes: [.json, .bloomStoreCatalog]' in community
for name in ["BBPackageReview", "InstallAppNotification", "requestGuestInstall", "installFromUrl", "WKWebView"]:
    assert name not in community + catalog, name
# Manual imports do not hard-code a third-party store. Only the signed directory
# may make requests to the fixed publisher and GitHub identity endpoints.
manual_community, radar_views = community.split("private struct BBVerifiedDirectorySection:", 1)
catalog, verified = catalog.split("actor BBVerifiedDirectory", 1)
verified, built_in_policy = verified.split("enum BBBuiltInStoreID:", 1)
assert "https://" not in manual_community + catalog
assert "BBStoreRepository" not in manual_community + catalog + verified + built_in_policy
assert radar_views.count("BBStoreRepository.shared.") == 1 and "BBStoreRepository.shared.offline()" in radar_views
import re
from collections import Counter
assert Counter(re.findall(r'"(https://[^"]+)"', verified)) == Counter([
    "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/community-stores.signed.json",
    r"https://raw.githubusercontent.com/\(repository)/\(commit)/\(filename)",
    "https://api.github.com/repos/",
    r"https://api.github.com/repositories/\(repoID)/contents/\(filename)",
    "https://github.com/",
])
for check in ["loadedKey()", "isValidSignature", "incoming.revision > revisionFloor",
              "identity.id == store.repoID", "identity.owner.id == store.ownerID", "completionHandler(nil)"]:
    assert check in verified, check
assert "BBVerifiedHomeHighlights(hiddenCatalogs: hiddenRadarHomeKeys, openBloom: openBloomHighlight)" in home
assert "if externalAccepted { BBVerifiedHomeHighlights(" not in home
assert "current.count <= 8" in verified and "homePicksV2 ?? legacy" in verified
assert 'approvedIDs.contains(String(repoID) + ":" + pick.filename)' in verified
assert "ForEach(visible.prefix(8))" in radar_views and "catalogForHomeTarget(target)" in radar_views
assert "BBVerifiedHomeHighlights(hiddenCatalogs: hiddenRadarHighlightKeys) { id in" in storefront
assert "if externalAccepted && !addedStoreShelfItems.isEmpty" in storefront
assert "openBloom(listing.id)" in radar_views and "BBExternalDetails(item: row)" in radar_views
assert "bloomPreference && builtInGate.allows(.bloomBox)" in radar_views
assert "externalAllowed && accretionPreference && builtInGate.allows(.accretion)" in radar_views
assert '"Apps de tus tiendas"' not in storefront and "private func romListings" not in storefront
assert "ScrollView(.horizontal" in radar_views and "BBVerifiedDirectoryHome(stores:" not in home
assert radar_views.count("BBVerifiedDirectoryLink(store: store)") == 1 and "BBVerifiedDirectoryLink(store: target.store)" in radar_views
assert 'file.path == store.filename' in verified and "data.count == file.size" in verified
assert "group.count <= 6" in verified and "storesV2 ?? stores" in verified
assert "$0.catalogKey == store.catalogKey && $0.verified == true" in verified
assert "BBCommunityCatalog.maxBytes" in verified and "stillApproved(store)" in verified
assert "BBCommunityDetail(item: item, closeSheet:" in radar_views
assert "previewDesign?.coverJPEG" in radar_views and "BBCommunityStoreIcon(design: previewDesign" in radar_views
assert "openURL(" not in radar_views
assert 'if let radarStore {' in manual_community and 'Button { target = radarStore.repoURL }' in manual_community
assert radar_views.count(r'ForEach(stores, id: \.catalogKey)') == 1
assert '.task(id: checking)' in radar_views and 'guard !Task.isCancelled, allowed else' in radar_views
assert 'let requestKey = store.catalogKey' in verified and 'let approvedKeys = Set(' in verified
assert 'BBCommunityDetail(item: item, closeSheet: { selected = nil }, radarStore: store)' in radar_views
assert 'BBRomDownloadButton(subscription: item, radarStore: radarStore,' in manual_community
assert 'url: download, console: console, title: entry.name' in manual_community
rom_button = manual_community.split('private struct BBRomDownloadButton:', 1)[1]
assert '.confirmationDialog(' in rom_button and 'action: start' in rom_button
before_download = rom_button.split('@MainActor private func start()', 1)[1].split('BBPublicFetch.downloadROM(', 1)[0]
radar_check, local_check = before_download.split('if let radarStore = radarStore ?? subscription.radarOrigin {', 1)[1].split('} else {', 1)
assert 'BBVerifiedDirectory.shared.catalog(radarStore, preview: false)' in radar_check
assert 'current.source == subscription.source, current.data == subscription.data' in radar_check
assert 'throw BBPublicFetch.Failure.origin' in radar_check and 'BBCommunityCache' not in radar_check
assert 'BBCommunityCache.shared.list()' in local_check
assert '$0.id == subscription.id && $0.data == subscription.data' in local_check
assert 'try Task.checkCancellation()' in local_check and 'guard Self.consent, BloomBoxProfileStore.active.id == job.profile else { throw BBPublicFetch.Failure.origin }' in local_check
assert 'BBCommunityCache.shared.save' not in radar_views
print("PASS: native Radar ROMs revalidate their signed catalog; manual stores keep the saved-subscription check")

assert "BBCommunityCatalog" not in native and "BBCommunityCatalog" not in home
print("PASS: native external stores entry, importer, original pages and scope separation")
assert "BBCommunityListing.matching(enabledCommunityStores, query: query" in store
assert "results.filter { $0.external ? accretionEnabled : bloomEnabled }" in storefront
assert "BBStoreVisibility.onHome" in storefront and "BBStoreVisibility.onHome" in community
assert "if discovery && (bloomEnabled || accretionEnabled)" in storefront
assert "Activa un catálogo en Mis catálogos" in storefront
assert "BBStoreVisibility.activeInListings" in home and "BBStoreVisibility.settingHome" in store
assert "NavigationLink { BBCommunityDetail(item: item) }" in community
assert "BloomBox.Store.ExternalSuggestions" in catalog and "BBStoreVisibility.accretionHomeKey" in store and "BBStoreVisibility.accretionHomeKey" in native
assert "(showExternal ? external : []).map(AppPick.accretion)" in native and "guard bloomEnabled else { return [] }" in native
assert "reduceMotion ? nil : .spring" in store and ".accessibilityRepresentation" in store
print("PASS: persisted catalog switches filter Home and storefront search without deleting subscriptions.")

panel = (b / "BloomBoxStoreImport.swift").read_text()
assert "BBStoreImporter(run: importReviewedGuest)" in launcher
route = launcher.split("private func importReviewedGuest",1)[1].split("func installIpaFile",1)[0]
assert route.count("try await installIpaFile(file)") == 1
assert route.index("installationChecksum(file)") < route.index("installIpaFile(file)")
assert "links.contains(url)" in panel and "transfer?.cancel()" in panel
assert "pageRequest ? .page : .selection" in panel and "final.absoluteString == url.absoluteString" in panel
assert panel.index("BBPackageInspection.check") < panel.index("try await complete(importer")
assert "BBStoreImportPanel(item: item" not in store and "BBInstallSlide(domain: host, installationStyle: focusedListingID != nil" in native
assert "requestGuestInstall" not in store + native
mini = (b / "BloomBoxMiniDownload.swift").read_text()
assert "else if pageAllowed, let directKind" in mini and "candidate = .init(url: page, kind: directKind)" in mini
queue = (b / "BloomDownload.swift").read_text()
overlay = (b / "BloomDownloadOverlay.swift").read_text()
assert "guard let total, total > 0 else { return nil }" in queue
assert "ByteCountFormatter" in overlay and "ProgressView(value: fraction)" in overlay and "else { ProgressView() }" in overlay
assert "BloomDownloadCenter.shared.enqueue(" in mini and "BloomDownloadCenter.shared.enqueue(" in community
assert ".onDisappear" not in mini and "transfer?.cancel()" not in rom_button
assert "BloomDownloadOverlay(profile: activeLauncherProfileID" in launcher
assert "BloomBoxRPGLegacyLaunch.request(" in launcher.split("func canPlayDownload", 1)[1].split("private func testRPGLegacyLaunch", 1)[0]
assert "Ya puedes instalar " in overlay and "Ya puedes jugar " in overlay and "Archivo listo" in overlay
assert "UNUserNotificationCenter" not in queue + overlay
begin = mini.split("private func begin(_ choice:", 1)[1].split("switch file {", 1)[0]
assert begin.count("guard await stillAllowed()") == 2 and "BBPackageInspection.check" in mini
archive_review = mini.split("case .select(let pending):", 1)[1].split("private func transfer(", 1)[0]
assert archive_review.index("guard await stillAllowed()") < archive_review.index("try await Self.verify(")
assert archive_review.index("try await Self.verify(") < archive_review.rindex("guard await stillAllowed()") < archive_review.index("return .app(file, stillAllowed)")
assert "BBDownloadArchive.publishROM(" in community and "BBDownloadArchive.stageApps(" in mini
assert "case .ipa, .tipa:" in mini and "case .apk where bundle == nil && digest == nil:" in mini
assert "digest: current.sha256" in native and "latest.sha256 == current.sha256" in native
assert "item.publisherDigest" in store and "stillAllowed: { await matchesCurrentSource(target) }" in store
assert "await matchesCurrentSource(target)" in store
assert "showMiniDownloadInstaller" in launcher and "importer.open(file, job.profile)" in queue and "importer.open(" not in mini
for view in ["struct BBCommunityListingSheet", "struct BBCommunityDetail"]:
    assert ".bbMiniDownload($miniRequest)" in (b / "BloomBoxCommunityView.swift").read_text().split(view, 1)[1].split("\nstruct ", 1)[0]
print("PASS: official, Accretion and community store downloads share the same download center and preserve verification.")
print("PASS: external selection, cancellation, inspection and single importer route contracts")

assert "maximumLength: 65536" in fetch and "file.write(contentsOf: bytes)" in fetch
assert "try checkDisk(output, stored: 0" in fetch and "try checkDisk(output, stored: self.staged" in fetch
assert "try self.reader.endOfStream()" in fetch and "256 * 1024 * 1024" not in fetch
assert "BBPublicFetch.releaseHop(url, final)" in panel and "expected == nil && bytes > 0" in panel
assert "try await installationChecksum(destinationURL)" in launcher and "actual == expectedSHA256" in launcher
print("PASS: streaming, disk checks, selected redirect, indeterminate size and curated hash wiring")

# A focused BloomBox listing uses the current detail style, not the legacy collections card.
focused = native.split("if let focusedListingID {", 1)[1].split(".background {", 1)[0]
assert "curatedDetail(listing)" in focused and "listingCard(listing)" not in focused
detail = native.split("private func curatedDetail(", 1)[1].split("private func listingCard", 1)[0]
assert "BBInstallationPresentation(title: item.name" in detail and "close: closeDetail" in detail
assert "appHeader: BBAppDetailHeader(category: item.categoryTitle, version:" in detail
assert "status: installed(item)" in detail and 'source: "BloomBox"' in detail
assert "curatedActions(item, detailStyle: true)" in detail and 'favoriteID: "bloom:" + item.id' in detail
app_detail = store.split("private func appDetail(_ header:", 1)[1].split("private func appTitle", 1)[0]
assert app_detail.count("appMetric(header.") == 3
for field in ("version", "status", "source"):
    assert f"appMetric(header.{field}," in app_detail
assert "BBStoreSave(id: id, installationStyle: true, coverStyle: true)" in app_detail
assert 'private func appMetric(' in store
print("PASS: curated details share store metrics and keep publisher integrity checks.")

# Both community entry points carry the selected app, never just its parent store.
assert "recommendations(communityPicks)" in home and "private var communityRecommendations" not in home
shelf = native.split("struct BloomBoxMinimalRecommendations:", 1)[1]
assert "let picks = mixedAppPicks" in shelf and "ForEach(picks) { pick in" in shelf
assert "community.prefix(6).map(AppPick.community)" in shelf and "case .community(let row):" in shelf
assert "_ = community" not in shelf and "selectedCommunity = row" in shelf
assert "BBCommunityListingSheet(row: row)" in shelf
assert "communitySelection = row" in storefront and "BBCommunityListingLabel(row: row)" in storefront
assert "if externalAccepted { BBCommunityListingSheet(row: $0)" in storefront
assert "BBSearchPrefix(limit: request.pageSize" in storefront and "for hit in try prefix.ordered()" in storefront
for kind in ["builtIn", "community", "rom", "preview"]:
    assert "rows.append(." + kind + "(" in storefront
assert "BBPreviewLease(item)" in storefront and "clearSearchPreviews()" in storefront
assert "try await beforePublish()" in (b / "BloomBoxFileStore.swift").read_text()
assert "guard await allowed() else" in (b / "BloomBoxDownloadArchive.swift").read_text()
assert 'case .preview(let hit): return "preview:" + hit.id' in storefront
assert 'source.catalogKey + ":" + row.entry.id' in storefront
assert 'seen.insert($0.id).inserted' in index and 'seen.insert($0.bundle).inserted' not in index
assert 'Set(communityStores.compactMap' in storefront and 'approvedCommunityKeys.contains(hit.source.catalogKey)' in storefront
cards = community.split("private struct BBCommunityAppIcon:", 1)[1].split("struct BBROMSearchResult:", 1)[0]
assert "BBRecommendationLabel(title: row.entry.name, source: sourceOverride ?? row.sourceLine" in cards
assert "BBRecommendationLabel(title: app.name" in native
assert "Text(verbatim: summary).font(.subheadline).lineLimit(2)" in native
assert "await BBStoreImages.shared.communityIcon(bytes)" in cards and "UIImage(data:" not in cards
assert "row.designApp" in cards and "Sin descripción" in cards and "cube.fill" in cards
assert 'action: showOrigin' in cards and 'store.community.app.openOrigin' in cards
assert 'stores.first(where: { $0.id == row.store.id })' in cards and 'BBStoreOriginCatalog(store:' in cards
assert 'available.contains(where: { $0.catalogKey == radar.catalogKey })' in cards
assert 'creatorLinks' not in cards and 'row.store.source' not in cards
assert 'if externalAccepted && !addedStoreShelfItems.isEmpty { addedStoresShelf }' in storefront
assert 'addedStoreSelection = store' in storefront and 'BBCommunityDetail(item: store, closeSheet:' in storefront
assert "Tienda externa sin revisar" in cards and "BBAppDetailWarning(message: detailWarning)" in cards
assert "openDownload: browserAction" in cards and "return { requestDownload() }" in cards
assert "isPresented: $confirm, titleVisibility: .visible, presenting: row.downloadPage" in cards
assert "guard row.downloadPage?.host != nil" in cards and "BBCommunityCatalog.link(entry.page.absoluteString, feed: false)" in catalog
assert cards.index(".confirmationDialog(") < cards.index("pending = page")
assert cards.index("guard externalAccepted, let page = pending") < cards.index("BBPublicFetch.address(") < cards.index("miniRequest = .init(page: page")
assert "openURL(" not in cards and "Link(destination:" not in cards
print("PASS: full community cards and app-specific, confirmed browser action in both entry points")

wizard = (b / "BloomBoxProfileScreens.swift").read_text()
studio = (b / "BloomBoxStoreStudio.swift").read_text()
assert "BBUnavailableStoreRow(id: id)" in community and "BBUnavailableStoreRow(id: id)" in store
assert "BBStoreWork.run(priority:" in studio and "importTask?.cancel()" in studio and "exportTask?.cancel()" in studio
assert "BBWizardStoreChoice(" in wizard and "case 7:" in wizard and "forward(to: 8)" in wizard
assert 'Text("08 / 09")' in store and 'Text("09 / 09")' in wizard
assert "BBExternalStoreConsent.finishWizard(" in wizard
assert "if !externalAccepted { BBExternalStoreNotice { externalNotice = true } }" in storefront
assert "BBExternalStoreOptInSheet(savedAccretion: accretionPreference)" in storefront
assert "if externalAccepted {\n                    BBCommunityView(openExternalSources:" in storefront
assert ".sheet(isPresented: $community, onDismiss: finishCommunityRoute)" in storefront
assert "guard externalAccepted else { return [] }" in storefront and "guard externalAccepted else { return [] }" in home
assert ".task(id: externalAccepted)" in home and "guard externalAccepted else { return }" in home
assert "BBExternalStoreConsent.permits(suggestions, version: externalVersion)" in native
assert "guard accretionEnabled else { loading = false; return }" in storefront
assert "guard BBExternalStoreConsent.permits(accretionHome, version: externalVersion)" in store
assert "guard !isPreview, accretion, acknowledged, builtInGate.allows(.accretion) else { return }" in store
assert '.sheet(isPresented: $creatingStore) { BBStoreStudio()' in storefront
assert 'record.content.useROMTemplate()' in studio and "roms: record.content.isROMStore" in studio
assert 'store.community.rom.console' in community and "item.catalog.entries(in: group)" in community
assert "stores.filter { !$0.catalog.isROMStore }" in catalog
print("PASS: shared persistent external opt-in, wizard route, upgrade prompt, and isolated ROM catalog route")

files = (b / "BloomBoxFilesView.swift").read_text()
paths = (b / "BloomBoxFileStore.swift").read_text()
assert "store.community.rom.download" in community and "BBPublicFetch.downloadROM(url, console: console)" in community
assert "BBRomFile.link(file, console: console)" in catalog
assert "BBPublicFetch.staged" in review and "InstallAppNotification" not in community
assert "case catalog, package, selection, page, rom" in fetch and "romReleaseHop" in fetch
assert "romFolder(console: console)" in paths and "try fm.moveItem(at: partial, to: checkedTarget)" in paths
assert "bloombox.files.choose.roms" in files and "BloomBoxFilesView(roms: true)" in files
print("PASS: confirmed ROM transfer to personal Files without installer actions")

mini = (b / "BloomBoxMiniDownload.swift").read_text()
assert "WKWebView" in mini and "websiteDataStore = .nonPersistent()" in mini
assert "WKScriptMessageHandler" not in mini and "userContentController.add" not in mini
assert "BBPublicFetch.transfer(" in mini and "BBPackageInspection.check(" in mini
assert "BloomBoxArchive.validateAPK(local)" in mini and "try Task.checkCancellation()" in mini
assert "Button(t(\"Descargar \"" in mini and "candidate = nil\n                begin(choice)" in mini
assert "InstallAppNotification" not in mini and "installIpaFile" not in mini
assert ".bbMiniDownload($miniRequest)" in store and ".bbMiniDownload($miniRequest)" in community
assert "BBMiniImportAction(open: showMiniDownloadInstaller)" in launcher
assert "BloomBoxReceivedIPA(url: file.url, miniDownload: file)" in launcher
print("PASS: untrusted mini-browser proposals require native consent, pinned transfer, review and existing file chooser.")

source_controls = store.split("@ViewBuilder private var sourceControls", 1)[1].split("private var chips", 1)[0]
assert 'Image(systemName: "info.circle")' in source_controls
assert 'Image(systemName: "arrow.clockwise")' in source_controls and "refreshID += 1" in source_controls
assert 'Label(storeLocalized("Tienda", "Store"), systemImage: "plus")' in source_controls
assert '.sheet(isPresented: $storeActions, onDismiss: openStoreAction)' in store
assert '.sheet(isPresented: $creatingStore) { BBStoreStudio()' in store
assert 'BBStoreStudio(newROMStore: true)' not in store
assert 'storeActionRow(.addExternal' in store and 'storeActionRow(.create' in store
assert 'if shouldResume && externalAccepted { community = true }' in store
assert "community = true" not in store_scroll and "creatingStore = true" not in store_scroll
print("PASS: compact store menu replaces inline buttons and preserves studio and consented external routes.")

crop_picker = (b / "BloomBoxStoreArtworkPicker.swift").read_text()
crop_encoder = (b / "BloomBoxStoreArtwork.swift").read_text()
assert "BBStoreArtworkPicker(cover: target == .cover" in studio
for target in ["record.content.coverJPEG = bytes", "record.content.iconJPEG = bytes", "record.content.apps[index].iconJPEG = bytes"]:
    assert target in studio
assert "BloomBoxMediaPhotosPicker" in crop_picker and "MagnificationGesture" in crop_picker and "DragGesture" in crop_picker
assert "BBCommunityArtworkEncoder.crop(photo" in crop_picker
assert "BBStoreCropGeometry(image: photo.size" in crop_picker and "BBStoreCropGeometry(image: photo.size" in crop_encoder
assert "BBStoreDraft.validImage(result, cover: cover)" in crop_encoder
print("PASS: all four store artwork targets share confirm-only crop and the existing manifest limits.")

editor_toolbar = studio.split("private var storeHeader: some View", 1)[1].split("private func picker", 1)[0]
assert 'headerButton(communityText("Exportar tienda", "Export store")' in editor_toolbar
assert "prepare(share: false)" in editor_toolbar and "close(toShelf: true)" in editor_toolbar
assert "close(toShelf: false)" not in editor_toolbar
assert ".fileExporter(isPresented: $exporting" in studio and "finishExport(completed: true)" in studio
assert 'Button("JSON Legacy (.json)")' in editor_toolbar and 'Button("BloomStore (.bstore)")' in editor_toolbar
assert 'snapshot.prepareExport(archive: archive)' in studio and 'BBStoredDraft.editableFile(url)' in studio
assert 'contentType: asArchive ? .bloomStoreCatalog : .json' in studio
assert 'case .bstore: allowed' in fetch and 'guard kind != .bstore' in fetch
assert 'BBArchiveRows(catalog: item.catalog' in community and 'snapshot.page(offset: offset' in community
assert community.count('await store.permitsTransfer(preview: preview)') == 2
assert 'await subscription.permitsTransfer(preview: radarStore)' in community
print("PASS: store toolbar exports through Files without closing the editor.")

assert "case .summary(let n):" in studio and "repairListing = item.id" in studio
assert 'record.content.isROMStore ? "ROM" : "App"' in studio
assert '"Ir a la ficha"' in studio and "expanded = id" in studio and "proxy.scrollTo(id, anchor: .center)" in studio
assert '"Descripción de la ROM"' in studio and "Self.descriptionLimit : 1200, multiline: true" in catalog
print("PASS: summary errors jump to the specific listing while preserving validation.")

assert 'case .page(let n):' in studio and 'case .romDownload(let n):' in studio
assert 'Con un enlace válido basta.' in studio
assert 'url.query == nil' in catalog and 'url.pathExtension.lowercased() == "json"' in catalog
assert 'func directROM(_ app: App, console: Category)' in catalog
assert 'isROMStore && page.isEmpty ? file : page' in catalog
assert 'var limit: Int? = nil' in studio and 'multiline: true' in studio
assert 'design?.romDownloadSource(app, console: $0)' in community
assert 'if let direct = directROM(app, console: console)' in catalog and 'BBDriveROMSource(original) != nil' in catalog
assert 'mediaFireHandoff(from: owner.page, to: url)' in mini and 'action.sourceFrame.isMainFrame' in mini
assert '(direct || afterTap || url == owner.page || providerHandoff)' in mini
assert 'guard isMainTarget else { decisionHandler(.cancel); return }' in mini
assert 'BBPublicFetch.valid(downloadURL)' in mini and 'BBPackageInspection.check' in mini
print("PASS: page and ROM file errors identify their own field without weakening URL validation.")

management = store.split("struct BBStoreManagement: View", 1)[1].split("private struct BBStoreHomeSwitchStyle:", 1)[0]
removal = community.split("@MainActor enum BBCommunityRemoval", 1)[1].split("struct BBCommunityView", 1)[0]
assert 'store.manage.remove.' in management and 'store.community.remove.' in community
assert "presenting: removeCandidate" in management and "presenting: removing" in community
assert "try await BBCommunityRemoval.remove(item.id)" in management and "try await BBCommunityRemoval.remove(item.id)" in community
assert "try await BBCommunityCache.shared.remove(id)" in removal and ".bloomBoxCommunitySubscriptionsChanged" in removal
assert "BBStoreDraftLibrary" not in removal and "BloomBoxFileStore" not in removal
print("PASS: both external-store lists show confirmed catalog-only removal.")

studio = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxStoreStudio.swift").read_text()
assert ".interactiveDismissDisabled(editing != nil)" in studio
assert 'ToolbarItem(placement: .principal)' not in studio
assert studio.count("closeSwipeArea") == 2
assert '.presentationDragIndicator(editing != nil ? .hidden : .automatic)' in studio
assert '.safeAreaInset(edge: .top, spacing: 0) { storeHeader }' in studio
assert '.toolbar(.hidden, for: .navigationBar)' in studio
header = studio.split("private var storeHeader: some View", 1)[1].split("private var editor: some View", 1)[0]
for specification in ['.frame(width: 36, height: 5)', '.frame(height: 21)',
                      'Color.white.opacity(0.30)', 'Color.white.opacity(0.08)',
                      'icon: "tray.full"', 'icon: "square.and.arrow.up"',
                      'red: 10.0 / 255, green: 132.0 / 255, blue: 1',
                      '.padding(.horizontal, 16)', '.padding(.bottom, 16)',
                      'HStack(spacing: 6)', 'size: 17, weight: .medium',
                      'size: 14, weight: .medium', '.padding(.vertical, 9)',
                      '.padding(.horizontal, 14)', '.background(background, in: Capsule())',
                      '.accessibilityRepresentation', '.allowsHitTesting(false)']:
    assert specification in header, specification
assert '.gesture' not in header and '.shadow' not in header
assert header.index('closeSwipeArea') < header.index('HStack(spacing: 8)')
form = studio.split('private var form: some View', 1)[1].split('private var closeSwipeArea', 1)[0]
assert 'closeSwipeArea' not in form
assert 'form.contentMargins(.top, 0, for: .scrollContent)' in studio
assert "movement.height >= 50" in studio and "abs(movement.width) * 1.5" in studio
gesture_close = studio.split("private func requestClose()", 1)[1].split("@ViewBuilder", 1)[0]
assert "!closing, !exporting, !sharing, photo == nil" in gesture_close
assert "close(toShelf: false)" in gesture_close and "dismiss()" not in gesture_close
editor_close = studio.split("private func close(toShelf:", 1)[1].split("private var design", 1)[0]
assert "try await BBStoreDraftLibrary.shared.save(snapshot)" in editor_close and "finish(toShelf)" in editor_close
print("PASS: Store Studio header swipe uses the save-before-dismiss path without hijacking editing controls.")

rom_search = community.split("struct BBROMSearchResult:", 1)[1].split("struct BBCommunityDetail:", 1)[0]
assert "item.catalog.isROMStore" in rom_search and "console.name" in rom_search and "pathExtension" in rom_search
assert "terms.allSatisfy" in rom_search and ".caseInsensitive" in rom_search
assert "BBROMSearchResult.matching(query, activeStores: enabledCommunityStores, visit: add)" in storefront
assert "recommendedROMStores" not in storefront and "for item in activeStores" in rom_search
assert "BBStoreVisibility.activeInListings" in storefront
assert "approved.contains($0.catalogKey)" in catalog
assert "externalAccepted && filter == .all" in storefront
assert "focusedEntryID: result.entry.id" in storefront
assert "enabledCommunityStores.contains(where: { $0.id == result.item.id })" in storefront
assert "ForEach(item.catalog.entries(in: group))" in community
print("PASS: storefront searches enabled ROMs by title, source and console, opening native details.")

linked_refresh = catalog.split("func refreshLinked(ids:", 1)[1].split("func fetch(", 1)[0]
assert "prior.source" in linked_refresh and "fetch(source, previous: prior)" in linked_refresh
assert "current.saved == prior.saved" in linked_refresh and "current.source == source" in linked_refresh
assert "try save(updated)" in linked_refresh and "BBExternalStoreConsent.accepted" in linked_refresh
assert "BBCommunityCache.shared.refreshLinked(ids: ids)" in storefront
startup_refresh_code = community.split("struct BBStoreStartupRefresh:", 1)[1].split("private struct BBVerifiedDirectorySection:", 1)[0]
assert "catalog(store, preview: true)" in startup_refresh_code and "if !reloadPreview, let entry = catalogCache" in verified
print("PASS: refresh uses each linked source or signed Radar repository and retains the last saved catalog on failure.")

app_root = (root / "LiveContainerSwiftUI/App/LiveContainerSwiftUIApp.swift").read_text()
main_window = app_root.split('WindowGroup(id: "Main")', 1)[1].split('WindowGroup(id: "appView"', 1)[0]
assert ".modifier(BBStoreStartupRefresh())" in main_window
startup_refresh = community.split("struct BBStoreStartupRefresh:", 1)[1].split("private struct BBVerifiedDirectorySection:", 1)[0]
assert "scenePhase == .active" in startup_refresh and "BBExternalStoreConsent.accepted" in startup_refresh
assert "timeIntervalSince($0) >= 300" in startup_refresh and "BBStoreVisibility.onHome" in startup_refresh
assert "refreshLinked(ids: ids)" in startup_refresh and "stores.prefix(8)" in startup_refresh
assert "bloomBoxCommunitySubscriptionsChanged" in startup_refresh
print("PASS: opening the main window starts a consented, rate-limited store refresh off the launch path.")

radar_read = verified.split("private func read(_ url:", 1)[1]
request_at = radar_read.index("session.bytes(for: request)")
assert radar_read.index("try Task.checkCancellation()") < request_at
assert radar_read.index("BBExternalStoreConsent.accepted(consent)") < request_at
assert "request.cachePolicy = .reloadIgnoringLocalCacheData" in radar_read
assert 'request.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")' in radar_read
assert "read(Self.freshEndpoint(), limit: Self.limit, fresh: true, firstPartyDirectory: true)" in verified
assert "incoming.revision > revisionFloor" in verified and "key.isValidSignature" in verified
assert "recommendedStores = await BBVerifiedDirectory.shared.refresh(force: true)" in manual_community
assert "let stores = await BBVerifiedDirectory.shared.refresh(force: true)" in startup_refresh
assert "bloomBoxVerifiedDirectoryUpdated" in storefront and "approvedCommunityKeys = keys" in storefront
print("PASS: active listings exclude unadded, disabled or retired stores; approved previews are separate search routes.")

radar_detail = manual_community.split("struct BBCommunityDetail:", 1)[1].split("private struct BBRomDownloadButton:", 1)[0]
assert 'Button { confirmRadarSave = true }' in radar_detail
assert 'Button(communityText("Guardar y activar", "Save and enable", portuguese: "Salvar e ativar")) { savingRadar = true }' in radar_detail
reviewed_save = radar_detail.split("private func addRadarStore(", 1)[1].split("private func romListings(", 1)[0]
assert reviewed_save.index("preview: false") < reviewed_save.index("current.data == item.data") < reviewed_save.index("addReviewedRadar(")
assert "bloomBoxCommunitySubscriptionsChanged" in reviewed_save
radar_cache_save = catalog.split("func addReviewedRadar(", 1)[1].split("func remove(", 1)[0]
assert "BBExternalStoreConsent.accepted" in radar_cache_save and "item.source == store.catalogURL" in radar_cache_save
assert "saved.radarOrigin?.catalogKey == store.catalogKey" in radar_cache_save
assert "radarOrigin: record.radarOrigin" in catalog and "defaultVisibleOnHome: prior?.defaultVisibleOnHome ?? activateNew" in catalog
assert "activateNew: Bool = false" in catalog
assert "activateNew: true" in radar_cache_save
manual_save = manual_community.split("if let draft {", 1)[1].split("} header:", 1)[0]
assert "let isNew = !items.contains" in manual_save
assert manual_save.index("guard externalAccepted") < manual_save.index("cache.save(draft, activateNew: isNew)")
assert "Guardar y activar" in manual_save
assert "catalog(origin, preview: false)" in catalog and "radarOrigin: origin" in catalog
print("PASS: confirmed additions start enabled; existing preferences and signed origin gates are preserved.")

assert "built-in-store-policy.signed.json" in built_in_policy
assert "completionHandler(nil)" in built_in_policy and "key.isValidSignature" in built_in_policy
assert "policy.revision > revision" in built_in_policy and "if let pending { await pending.value; return }" in built_in_policy
assert "scenePhase == .active" in startup_refresh and "BBBuiltInStoreGate.shared.refresh(force: true)" in startup_refresh
assert "await builtInGate.permitsDownload(.bloomBox)" in native
assert "await builtInGate.permitsDownload(.accretion)" in store
assert "await BBBuiltInStoreGate.shared.permitsDownload(builtInSource)" in review
assert store.count("BBApprovedStoreSwitches(") == 2
switches = store.split("private struct BBApprovedStoreSwitches:", 1)[1]
assert "directory.filter(\\.featured)" in switches and "directory.filter { !$0.featured }" in switches
assert "BBExternalStoreConsent.accepted(consent)" in switches and "try await BBCommunityCache.shared.addReviewedRadar(" in switches
assert "prefix(3).map(\\.id)" in verified and 'url.path == Self.endpoint.path' in radar_read
assert "private var accretionPreference = true" in store and "private var suggestions = true" in native
print("PASS: signed independent emergency policy, both download gates, three recommendations and opt-in switches")

assert "BBExternalCatalog.listingLink(raw)" in (b / "BloomBoxCommunityCatalog.swift").read_text()
assert "guard BBPublicFetch.validWebPage(url)" in community
assert "openURL(url)" in community
assert "BBPublicFetch.validWebPage(url)" in mini
assert "url.fragment == nil" in fetch and "origin.fragment = nil" in fetch
print("PASS: listing URLs are preserved; page and native file checks remain separate")

assert "func resolveDriveURL(_ url: URL) -> URL" in index
assert "if BBDriveROMSource(url) != nil { propose(" in mini
assert "BBPublicFetch.downloadDriveApp(choice.url" in mini and "BBDriveROMSource.browserPage(for:)" in mini
assert "transferWithDisposition(resolveDriveURL(original), kind: .driveApp" in fetch
assert "transferWithDisposition(resolveDriveURL(source), kind: drive == nil ? .rom : .driveROM" in fetch
assert "if kind.isDrive, [\"text/html\"" in fetch
assert ".onChange(of: value) { if downloadLink { recognizeDrive($0) } }" in studio
assert "BBDriveROMSource(direct) != nil" in native and "BBDriveROMSource(target) != nil" in store
print("PASS: Drive entries use the restricted native transfer, retain the original and validate app downloads.")

rom_detail = radar_detail.split("private func romDetail(_ entry:", 1)[1].split("private func appCard", 1)[0]
assert "if item.catalog.isROMStore {\n                    romDetail(entry)" in radar_detail
assert "Button { selectedROM = entry }" in radar_detail
assert "focusedEntryID: entry.id" in radar_detail and "returnToROMCatalog: { selectedROM = nil }" in radar_detail
assert "BBInstallationPresentation(title: entry.name" in rom_detail
assert "BBInstallationOrigin(name: item.catalog.name" in rom_detail and "showROMOrigin = true" in rom_detail
assert "BBExpandableDescription(value: entry.description)" in rom_detail
assert "BBRomDownloadButton" in rom_detail and "BBDriveROMSource.browserPage(for: fallback)" in rom_detail
assert "return [highlighted]" not in radar_detail and "setInitialConsole" not in radar_detail
print("PASS: tapping a ROM opens only that game; the origin card separately opens its catalog.")

rom_download = community.split("private struct BBRomDownloadButton: View", 1)[1]
rom_cta = rom_download.split("Button { confirmation = true } label:", 1)[1].split("if let completed", 1)[0]
assert ".foregroundStyle(Color.black)" in rom_cta
assert ".background(Color.white, in: Capsule())" in rom_cta
assert ".buttonStyle(.plain)" in rom_cta and ".borderedProminent" not in rom_cta
assert ".disabled(!allowed)" in rom_cta and 'store.community.rom.download' in rom_cta
assert 'Button(communityText("Descargar", "Download"), action: start)' in rom_download
print("PASS: ROM CTA applies explicit contrast, preserving confirmation and consent.")

badge = (b / "BloomBoxStoreArtwork.swift").read_text().split("struct BBStoreVerificationBadge:", 1)[1].split("struct BBCommunityBanner:", 1)[0]
assert 'communityText("Verificado por BloomBox", "Verified by BloomBox")' in badge
assert 'communityText("Sin verificar", "Unverified")' in badge
assert "verified ? Color.green : Color.red" in badge
assert "radar" not in badge.lower()
for public_guide in ("BloomBox-4.2.6-Release-Notes.md", "BloomBox-Community-Stores.md", "COMMUNITY-DIRECTORY.md"):
    guide = (root / "docs" / public_guide).read_text().lower()
    assert "radar" not in guide and "store admin" not in guide
print("PASS: public verification badge and storefront docs use BloomBox branding.")

assert "artwork: app?.iconJPEG ?? design?.iconJPEG" in rom_detail
rom_finish = community.split("static func finish(_ saved:", 1)[1].split("var failureDescription:", 1)[0]
assert "downloadedGame(at: saved, documents: documents, listingTitle: title)" in rom_finish
assert "BloomBoxROMStoreArtwork.recordDownload(for: game, documents: documents, icon: artwork)" in rom_finish
assert rom_finish.index("downloadedGame(at: saved") < rom_finish.index("recordDownload(for: game")
assert rom_finish.index("recordDownload(for: game") < rom_finish.index("post(name: .bloomBoxROMFilesChanged")
assert "publisher(for: .bloomBoxROMFilesChanged)" in launcher
assert "BloomBoxROMStoreArtwork.downloadedIcons" in launcher and "local.merging(installed)" in launcher
assert "BloomBoxLocalROMFiles.moveToTrash" in launcher
for screen in ("BloomBoxHomeScreen.swift", "BloomBoxMinimalView.swift", "BloomBoxGameBoxV2Screen.swift"):
    assert "BloomBoxROMRemovalAction(game: rom)" in (b / screen).read_text()
print("PASS: downloaded ROM artwork, immediate library refresh and launcher removal routes.")
