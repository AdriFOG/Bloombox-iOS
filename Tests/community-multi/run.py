"""Exercise the production directory decoder without requiring CryptoKit or iOS."""
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[2]
swift = (root / 'LiveContainerSwiftUI/Views/BloomBox/BloomBoxCommunityCatalog.swift').read_text()
manifest = swift[swift.index('    static let filename = "bloombox-store.json"'):
                 swift.index('    var additionalFilename:')]
store = swift[swift.index('    struct Store: Codable, Identifiable, Sendable'):
              swift.index('    struct HomeTarget: Identifiable, Sendable')]
directory = swift[swift.index('    private struct Directory: Decodable'):
                  swift.index('    private struct GitHubIdentity: Decodable')]
suite = r'''
import Foundation
enum BBStoreDraft {
MANIFEST
}
enum BBBuiltInStoreID: String, Decodable, Sendable { case bloomBox = "bloombox", accretion }
enum Invalid: Error { case directory }
VERIFIED_STORE
DIRECTORY
func fixture(_ filename: String? = nil, id: Int = 42, verified: Bool = false) -> [String:Any] {
    var row: [String:Any] = ["repoID": id, "ownerID": 7, "repository": "example/roms",
                              "name": "Indie", "featured": false, "verified": verified]
    if let filename { row["manifestPath"] = filename }
    return row
}
func decode(_ override: [String: Any]) throws -> Directory {
    var doc: [String: Any] = ["schemaVersion": 1, "revision": 1, "stores": [fixture()],
                              "blockedRepoIDs": [], "blockedOwnerIDs": []]
    doc.merge(override) { _, next in next }
    return try JSONDecoder().decode(Directory.self, from: JSONSerialization.data(withJSONObject: doc))
}
func reject(_ stores: [[String:Any]]) throws {
    let success = try? decode(["storesV2": stores]).approved()
    precondition(success == nil)
}
let legacy = try decode([:]).approved()
precondition(legacy[0].catalogKey == "42:7:example/roms")
precondition(legacy[0].catalogURL.lastPathComponent == "bloombox-store.json")
let variant = "bloombox-store-indie.json"
let pick: [String:Any] = ["kind":"store","repoID":42,"manifestPath":variant,"label":"Indie"]
let doc = try decode(["storesV2": [fixture(), fixture(variant, verified: true)], "homePicksV3": [pick]])
let approved = try doc.approved()
precondition(approved.count == 2 && approved[0].id != approved[1].id)
precondition(approved[1].catalogURL.lastPathComponent == variant)
precondition(approved[0].verified == false && approved[1].verified == true)
let picks = try doc.highlights(approved: approved)
precondition(picks.count == 1 && picks[0].filename == variant)
let omitted = try decode(["storesV2": [fixture()], "homePicksV3": [pick]])
let filtered = try omitted.highlights(approved: omitted.approved())
precondition(filtered.isEmpty)
let newBlock = try decode(["blockedRepoIDs": [42], "blockedRepoIDsV2": [],
                           "storesV2": [fixture(variant, verified: true)]])
let listed = try newBlock.approved()
precondition(listed.count == 1 && listed[0].filename == variant)
let limit = (1...6).map { fixture("bloombox-store-\($0).json") }
let six = try decode(["storesV2": limit]).approved()
precondition(six.count == 6)
try reject(limit + [fixture()])
try reject([fixture(variant), fixture(variant)])
try reject([fixture("../bloombox-store-indie.json")])
try reject([fixture("bloombox-store-INDIE.json")])
try reject([fixture(variant), fixture(id: 43)])
print("PASS: legacy identity, six stores, no duplicate or unsafe filenames, independent verified state and exact highlights")
'''
suite = suite.replace('MANIFEST', manifest).replace('VERIFIED_STORE', store)
suite = suite.replace('DIRECTORY', directory.replace('private struct Directory', 'struct Directory'))
with TemporaryDirectory() as directory:
    source = Path(directory) / 'main.swift'
    source.write_text(suite)
    exe = Path(directory) / 'case'
    subprocess.run([os.environ.get('SWIFTC', 'swiftc'), str(source), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
