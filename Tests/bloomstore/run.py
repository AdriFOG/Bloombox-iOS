"""Run the production BloomStore codec, file, HTTP parser, cache and directory paths offline."""
import hashlib
import json
import os
import shutil
import sqlite3
import zipfile
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

here = Path(__file__).resolve().parent
views = here.parents[1] / 'LiveContainerSwiftUI/Views/BloomBox'
catalog = (views / 'BloomBoxCommunityCatalog.swift').read_text()
storefront = (views / 'BloomBoxStorefront.swift').read_text()
community = (views / 'BloomBoxCommunityView.swift').read_text()
index = (views / 'BloomBoxStoreIndex.swift').read_text()
fetch = (views / 'BloomBoxPublicFetch.swift').read_text()


def part(s, start, end):
    return s[s.index(start):s.index(end, s.index(start))]


model = part(catalog, 'struct BBStoreDraft:', '    struct HomeTarget:')
model = model.replace(part(model, '    static let shared = BBCommunityCache', '    private var folder: URL'),
                      '    static let shared = BBCommunityCache(folder: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Shared"))\n')
model = model.replace('UserDefaults.standard', 'fixtureDefaults')
reader = part(fetch, '    struct Reader', '    // Every mutable field')
flags = shlex.split(os.environ.get('SQLITE_FLAGS', ''))
imports = 'import CryptoKit\nimport ImageIO'
if sys.platform == 'linux':
    # Same Foundation CRLF workaround as the transport suites. No Apple ImageIO on Linux.
    reader = reader.replace('let raw = String(data: buffer[..<end.lowerBound], encoding: .isoLatin1) else { throw Failure.response }',
                            'true else { throw Failure.response }\n                let raw = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)')
    model = model.replace(part(model, '    static func validImage', '    private static func validID'),
                          '    static func validImage(_ bytes: Data, cover: Bool) -> Bool { bytes == fixtureJPEG }\n')
    flags.append('-lcrypto')
    imports = '''
@_silgen_name("SHA256") func digest256(_ data: UnsafeRawPointer?, _ count: Int, _ out: UnsafeMutablePointer<UInt8>) -> UnsafeMutablePointer<UInt8>?
enum SHA256 {
    static func hash(data: Data) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { _ = digest256($0.baseAddress, data.count, &out) }
        return out
    }
}'''

source = '\n'.join([
    'import Foundation\nimport CoreFoundation', imports,
    'enum BBExternalCatalog {', part(index, '    static func listingLink(', '    static func artwork('), '}',
    'enum BBPublicFetch {', part(fetch, '    enum Failure:', '    static func address('),
    part(fetch, '    static func spaceFits', '    // The supplied URL'), reader,
    '''
    static func staged<T: Sendable>(_ source: URL, kind: Kind,
        inspect: @Sendable (URL, URL) throws -> T) async throws -> T {
        guard kind == .bstore else { throw Failure.origin }
        return try inspect(URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("sample.bstore"), source)
    }
}
struct BBDriveROMSource {
    init?(_ url: URL) { return nil }
    static func attachmentName(_ value: String?) -> String? { nil }
}
''',
    model, part(catalog, '    private struct Directory:', '    private struct GitHubIdentity:'),
    '''
    enum Invalid: Error { case directory }
    static func approved(_ data: Data) throws -> [Store] { try JSONDecoder().decode(Directory.self, from: data).approved() }
    var snapshot = [Store]()
    func replace(_ list: [Store]) { snapshot = list }
    func refresh() -> [Store] { snapshot }
    func cached() -> [Store] { snapshot }
    private var fetches = 0
    private var cancelled = 0
    private var suspended = false
    func hold(_ value: Bool) { suspended = value }
    func counts(_ store: Store) -> (Int, Int, Int) {
        (fetches, cancelled, catalogRequests[store.catalogKey]?.waiters.count ?? 0)
    }
    private func fetchCatalog(_ store: Store) async throws -> BBSubscription {
        fetches += 1
        do {
            while suspended { try await Task.sleep(nanoseconds: 1_000_000) }
            return try BBSubscription(source: store.catalogURL, data: Data(contentsOf:
                URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("sample.bstore")), radarOrigin: store)
        } catch is CancellationError { cancelled += 1; throw CancellationError() }
    }
    ''',
    part(catalog, '    private struct LoadedCatalog', '    private func fetchCatalog('),
    '''
}''',
    part(catalog, 'enum BBBuiltInStoreID:', 'struct BBBuiltInPolicy:'),
    catalog[catalog.index('// MARK: - BloomStore 1'):],
    part(community, 'struct BBROMSearchResult:', 'struct BBCommunityDetail:'),
    part(index, 'enum BBStoreFavorites {', '/// Converts recognized'),
    '''
    struct BBStoreRecord: Sendable { let title: String; let id: String }
    enum BBStoreFilter: Sendable { case all, favorites }
    @MainActor final class StorefrontFixture {
        var enabledCommunityStores = [BBSubscription]()
        var unaddedSearchStores = [BBVerifiedDirectory.Store]()
        var previewSearchCatalogs = [String: BBPreviewLease]()
        var limit = 48
        var previewIncomplete = false, previewSearchLoading = false
        var approvedCommunityKeys = Set<String>()
        var visibleResults = [BBStoreRecord]()
        var previewSearchLimit = 6
        var query = "garden"
        var filter = BBStoreFilter.all
        var saved = Data()
        var reverse = false, indexRevision = 1
        var minimalTabVisible = true, bloomEnabled = true, accretionEnabled = true
        var searching = false, externalAccepted = true
        private var appliedSearch: Search? { search }
        func checkRows() async -> ([String], Int) {
            await refreshMatches()
            return (matches?.rows.map { $0.id } ?? [], matches?.total ?? -1)
        }
        var activePageKeys: [String] { searchPreviewTaskID }
        func loadPage() async { await loadSearchPreviews() }
        func check(_ expected: Int) async {
            await refreshMatches()
            precondition((matches?.rows.count ?? 0) + (matches?.favorites.count ?? 0) == expected)
        }
    ''',
    part(storefront, '    private struct SearchPreview:', '    private var unaddedSearchStores:'),
    part(storefront, '    private var searchPreviewTaskID:', '    private var searchingROMs:'),
    part(storefront, '    @MainActor private func clearSearchPreviews()', '    @MainActor private func refreshLinkedCatalogs()'),
    part(storefront, '    private var searchingROMs:', '    @State private var collections'),
    part(storefront, '    private struct Search: Equatable', '    var body: some View'),
    part(storefront, '    private struct CatalogQuery:', '    private func unifiedSearch').replace('@State ', ''),
    '}',
    (here / 'Fixtures.swift').read_text()
])
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    (path / 'suite.swift').write_text(source)
    subprocess.run([os.environ.get('SWIFTC', 'swiftc'), '-swift-version', '5', '-parse-as-library',
                    *flags, str(path / 'suite.swift'), '-o', str(path / 'run')], check=True)
    subprocess.run([path / 'run', path], check=True)
    for file in path.glob('*.bstore'):
        with zipfile.ZipFile(file) as archive:
            assert archive.testzip() is None
            meta = json.loads(archive.read("manifest.json"))
            for entry in meta["inventory"]:
                assert hashlib.sha256(archive.read(entry["path"])).hexdigest() == entry["sha256"]
            db = path / (file.stem + '.sqlite')
            db.write_bytes(archive.read('catalog.sqlite'))
            connection = sqlite3.connect(db.as_uri() + '?immutable=1&mode=ro', uri=True)
            assert connection.execute('SELECT count(*) FROM listings').fetchone()[0] == meta['count']
            connection.close()
    print('PASS independent ZIP, SHA-256 and SQLite readers')
    if len(sys.argv) == 3 and sys.argv[1] == '--fixtures':
        destination = Path(sys.argv[2])
        destination.mkdir()
        for file in path.iterdir():
            if file.suffix in ('.json', '.bstore'):
                shutil.copyfile(file, destination / file.name)
