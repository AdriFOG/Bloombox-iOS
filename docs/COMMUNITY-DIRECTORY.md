# Community Stores Directory v1

BloomBox iOS reads and verifies a signed directory of community catalogs. Each catalog is hosted by its creator. Being listed is not an app-security audit, an installation permission, or a subscription.

## Directory updates

The public directory contains listing metadata, repository and owner IDs, order, and block IDs. It does not contain review history, credentials, or signing secrets. Directory updates do not require reinstalling BloomBox.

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
