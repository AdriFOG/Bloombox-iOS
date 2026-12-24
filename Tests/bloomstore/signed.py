"""Offline producer/consumer boundary. Never reads production keys or makes network requests."""
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec

root = Path(__file__).resolve().parents[2]
src = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxCommunityCatalog.swift").read_text()


def part(start, end):
    return src[src.index(start):src.index(end, src.index(start))]


# Production actor cache/refresh with isolated storage and fixture transport.
# Verify ECDSA externally in Python, then allow only those exact envelope bytes in Swift.
suite = "\n".join([
    "import Foundation",
    'let suiteName = "SignedTest." + UUID().uuidString',
    'let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)',
    'extension Notification.Name { static let bloomBoxVerifiedDirectoryUpdated = Self("Test") }',
    'enum BBStoreDraft {',
    part('    static let filename = "bloombox-store.json"', '    var additionalFilename:'),
    '}',
    part("enum BBBuiltInStoreID:", "struct BBBuiltInPolicy:"),
    """actor Fixture {
    private let defaults = UserDefaults(suiteName: suiteName)!
    private static let limit = 512 * 1024
    private var catalogCache = [String: Int]()
    private struct Pending { let task: Task<Void, Never>; let token: UUID }
    private let catalogRequests = [String: Pending]()
    private func complete(_ key: String, token: UUID, result: Result<Int, Error>) { fatalError() }
    private var file = 0
    func select(_ number: Int) { file = number }
    static func freshEndpoint() -> URL { root }
    private func read(_ url: URL, limit: Int, fresh: Bool, firstPartyDirectory: Bool) async throws -> Data {
        try await Task.sleep(nanoseconds: 30_000_000)
        return try Data(contentsOf: root.appendingPathComponent(String(file)))
    }
    func inFlight() -> Bool { refreshing }
    private func loadedKey() -> Set<Data>? {
        try? Set((0...5).map { try Data(contentsOf: root.appendingPathComponent(String($0))) })
    }
    """,
    part('    struct Store: Codable', '    struct HomeTarget:'),
    part('    private struct Envelope: Decodable', '    private struct GitHubIdentity:'),
    part('    private enum Invalid: Error { case directory }', '    private final class NoRedirect:'),
    part('    private struct SavedDirectory:', '    private let legacyURL ='),
    '    private let legacyURL = root.appendingPathComponent("legacy.json")',
    part('    private var cacheURL: URL {', '    private lazy var session:'),
    part('    private func verify(_ data: Data, key:', '              key.isValidSignature(')
        .replace("P256.Signing.PublicKey", "Set<Data>"),
    '              key.contains(data) else { throw Invalid.directory }',
    part('        let directory = try decoder.decode(Directory.self', '    private func loadedKey()'),
    part('    private var revisionFloor:', '    private func read(_ url: URL').replace('UserDefaults.standard', 'defaults'),
    "}",
    """
    let first = Fixture()
    let migrated = await first.cached()
    precondition(migrated.count == 1 && migrated.first?.catalogRevision == 1)
    await first.select(1)
    let latest = await first.refresh(force: true)
    precondition(latest.count == 1 && latest[0].catalogRevision == 2)
    let second = Fixture()
    let restored = await second.cached()
    precondition(restored.first?.catalogKey == latest.first?.catalogKey)
    await second.select(2)
    let removal = Task { await second.refresh(force: true) }
    for _ in 0..<100 where !(await second.inFlight()) { try await Task.sleep(nanoseconds: 100_000) }
    let whileRefreshing = await second.refresh()
    let blocked = await removal.value
    precondition(whileRefreshing.isEmpty && blocked.isEmpty)
    let third = Fixture()
    for n in [3, 4] {
        await third.select(n)
        let denied = await third.refresh(force: true)
        precondition(denied.isEmpty)
    }
    await third.select(5)
    let accepted = await third.refresh(force: true)
    precondition(accepted.first?.catalogRevision == 3)
    await third.select(1)
    let older = await third.refresh(force: true)
    precondition(older.first?.catalogRevision == 3)
    print("PASS legacy directory cache, atomic restart, concurrent withdrawal, rollback, conflict, recovery")
    """,
])

with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    private_key = ec.generate_private_key(ec.SECP256R1())
    public_key = private_key.public_key()
    for index, revision in enumerate([1, 2, 2, 1, 2, 3]):
        name = "bloombox-store.bstore"
        digest = hashlib.sha256(str(42 if index == 4 else revision).encode()).hexdigest()
        row = dict(repoID=31, ownerID=7, repository="example/garden", name="Garden", featured=False,
                   verified=True, manifestPath=name, catalogFormat="bstore-v1", catalogRevision=revision,
                   catalogSHA256=digest, catalogOrigin="https://raw.githubusercontent.com/example/garden/"
                   + "a" * 40 + "/" + name)
        doc = dict(schemaVersion=1, revision=index+1, stores=[], storesV2=[], packagesV1=[row],
                   blockedRepoIDs=[31] if index == 2 else [], blockedOwnerIDs=[])
        payload = json.dumps(doc, separators=(",", ":")).encode()
        signature = private_key.sign(payload, ec.ECDSA(hashes.SHA256()))
        public_key.verify(signature, payload, ec.ECDSA(hashes.SHA256()))
        try:
            public_key.verify(signature, payload.replace(b"Garden", b"Tamper"), ec.ECDSA(hashes.SHA256()))
        except InvalidSignature:
            pass
        else:
            raise AssertionError("tampering accepted")
        envelope = json.dumps(dict(payload=base64.b64encode(payload).decode(),
                                   signature=base64.b64encode(signature).decode())).encode()
        (folder / str(index)).write_bytes(envelope)
        if not index:
            (folder / "legacy.json").write_bytes(envelope)
    (folder / "main.swift").write_text(suite)
    subprocess.run([os.getenv("SWIFTC", "swiftc"), "-swift-version", "5", str(folder / "main.swift"),
                    "-o", str(folder / "read")], check=True)
    subprocess.run([str(folder / "read"), tmp], check=True, timeout=30)
