#!/usr/bin/env bash
set -euo pipefail
directory="$(cd "$(dirname "$0")" && pwd)"
consumer="${1:?Supply the exact BloomBoxCommunityCatalog.swift source to test}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
python3 - "$consumer" "$directory/signed-fixture.json" "$scratch/check.swift" "$scratch/payload.json" <<'PY'
import base64, json, re, sys
from pathlib import Path
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
src, fixture, swift, output = map(Path, sys.argv[1:])
f = json.loads(fixture.read_text())
key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(),base64.b64decode(f['testPublicKey']))
payload = base64.b64decode(f['envelope']['payload'])
sig = base64.b64decode(f['envelope']['signature'])
key.verify(sig, payload, ec.ECDSA(hashes.SHA256()))
try:
    key.verify(sig, payload.replace(b'Fixture A',b'Fixture X'), ec.ECDSA(hashes.SHA256()))
except InvalidSignature:
    print('P-256 DER fixture and tampering: OK')
else:
    raise AssertionError('tampered fixture was accepted')
# Compile the actual Foundation model without requiring the Apple CryptoKit/UI SDK.
s = src.read_text()
parts = []
for start, end in [('    struct Store:','    private struct Envelope:'),('    private struct Directory:','    private struct GitHubIdentity:')]:
    parts.append(s[s.index(start):s.index(end)].replace('private struct Directory:', 'struct Directory:'))
swift.write_text('import Foundation\nenum Invalid: Error { case directory }\n' + ''.join(parts) + '''
let original = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
func read(_ data: Data) throws -> [Int64] {
    try JSONDecoder().decode(Directory.self, from: data).approved().map(\\.id)
}
let good = try read(original)
precondition(good == [31, 32])
let reviewed = try JSONDecoder().decode(Directory.self, from: original).approved()[0]
let saved = try JSONDecoder().decode(Store.self, from: JSONEncoder().encode(reviewed))
precondition(saved.valid && saved.catalogKey == reviewed.catalogKey && saved.catalogURL == reviewed.catalogURL)

var object = try JSONSerialization.jsonObject(with: original) as! [String: Any]
let valid = object
func changed(_ object: [String: Any]) throws -> [Int64] { try read(JSONSerialization.data(withJSONObject: object)) }
object["blockedRepoIDs"] = [31]
let repoBlock = try changed(object)
precondition(repoBlock == [32])
object = valid
object["blockedOwnerIDs"] = [41]
let ownerBlock = try changed(object)
precondition(ownerBlock == [31])
// A correctly signed empty publication must withdraw every recommendation.
object = valid
object["stores"] = []
let emptyPublished = try changed(object)
precondition(emptyPublished.isEmpty)
for (key,value) in [("revision",0),("schemaVersion",2)] {
    object = valid
    object[key] = value
    if (try? changed(object)) != nil { fatalError("Accepted invalid " + key) }
}
var entries = valid["stores"] as! [[String:Any]]
entries.append(entries[0])
object = valid
object["stores"] = entries
precondition((try? changed(object)) == nil)
entries = valid["stores"] as! [[String:Any]]
entries[0]["repository"] = "user/.."
object["stores"] = entries
precondition((try? changed(object)) == nil)
print("Swift decoder: order, repo/owner blocks, schema, revision and invalid/duplicate IDs or paths: OK")
''')
output.write_bytes(payload)
PY
"${SWIFT:-swift}" -module-cache-path "$scratch/module-cache" "$scratch/check.swift" "$scratch/payload.json"
