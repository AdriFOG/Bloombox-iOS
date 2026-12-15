# Community Stores Directory v1

Store Admin is the operator. BloomBox iOS is a read-only client. Community catalogs are hosted by their creators, not by these projects. Being listed is not an app-security audit, an installation permission, or a subscription.

## Publication

1. In Store Admin, review the repo in Radar. Approve, deny (dismiss locally), or block its repository or owner. In Approved, set the order and choose which stores are featured.
2. Export the signed file from your device. Keep its filename: `community-stores.signed.json`. Export includes only public listing metadata, repository/owner IDs, order, and block IDs. It does not include decision reasons, audit history, credentials, or the private key.
3. Using your authorized GitHub session, commit that exact file to `catalog/community-stores.signed.json` on `AdriFOG/Bloombox-Remote-Systems` (`main`). Do not edit the JSON after export (export again instead). No GitHub credential is needed or embedded in either app for this workflow.
4. BloomBox uses the pinned operator **public** key, not a key delivered next to the file. A production build must get that key from a reviewed code/config change before accepting any feed. Generate the private key on the trusted operator device and do not copy it to the repo, CI, or chat. If the key must change, update the app's pin; do not accept a replacement key from a feed.
5. Subsequent publications only change the catalog file. If an operator restores an older local registry or moves devices, the next export must carry a revision higher than the last published revision.

Fixed endpoint: `https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/community-stores.signed.json`.

## Wire format

The outer JSON contains two standard Base64 strings, `payload` and `signature`. The decoded payload is UTF‑8 JSON, signed byte for byte (do not reserialize for verification). The signature is ECDSA P‑256 with SHA‑256 in DER encoding. The configured public key is an uncompressed ANSI X9.63 point encoded as Base64.

Decoded payload fields:

| Field | Meaning |
| --- | --- |
| `schemaVersion` | Integer, `1`. |
| `revision` | Positive, strictly increasing integer. An equal revision is only the same publication when the payload bytes match. |
| `stores` | Ordered approved stores. Each has positive `repoID`, positive `ownerID`, `repository` as GitHub `owner/repo`, `name`, and Boolean `featured`. |
| `blockedRepoIDs` | Unique positive GitHub repo IDs. |
| `blockedOwnerIDs` | Unique positive GitHub account IDs (including organizations). |

IDs are not inferred from display names. Featured stores precede the rest; the reader preserves the sender's order within each group. Only the operator's own independently configured key can authenticate these statements. A repo renamed or transferred after approval is not silently trusted at the new URL; review and republish its association. A block applies to identified sources, not anonymous copies of JSON whose origin cannot be verified. No signed-feed action uninstalls an app.

The client verifies before presenting or caching, rejects older/altered publications while its verification state is present, and keeps its last verified directory when refresh fails. No network or empty initial state is not an approval. A clean installation has no prior revision to compare against.
