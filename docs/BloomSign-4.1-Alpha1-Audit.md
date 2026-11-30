# BloomSign 4.1 — Alpha 1: integration audit / auditoría

Date: 2026-11-29. Documentation-only preparation; not an installable feature release.

## Verified baseline
- BloomBox stable: v4.0.0, build 40009; main snapshot 32557cf135e027aec9dea5fd6d47439b81ed01ad.
- The combined IPA already embeds SideStore as SideStoreApp.framework, rather than building its Swift sources. See .github/build_github.sh and Scripts/bundled-dependencies.json.
- Exact embedded artifact: LiveContainer/SideStore nightly 0.7.0-20261107.512+044bd72a, source commit 044bd72ad4eb270c3900bd04dc6f508d0ac474db. Release asset digest matches the manifest: f65f5a5e1adca962e663563bc8ade90f64da98dd7f1d1b51f2d5b33002ced00e. Verified metadata, not a fresh binary download.
- Reference: https://github.com/LiveContainer/SideStore/tree/044bd72ad4eb270c3900bd04dc6f508d0ac474db
- Upstream SideStore 0.7.0-alpha (6032424a0e56c1c319762e786099bdd9186a238b) is a comparison reference, not the embedded build. Do not silently upgrade to upstream HEAD.
- Both source projects use AGPLv3. Preserve all notices, corresponding source and modification dates; verify transitive notices and reproducible source distribution before release.

## Existing integration
| Location | Role / función |
|---|---|
| SideStoreSupport/SideStoreHooks.m | Existing native authentication routing, repair and guest hooks |
| SideStoreSupport/SideStore.swift and SideStoreClient.swift | Refresh intents, LiveProcess/XPC and progress callbacks |
| SideStoreSupport/BloomBoxRAMBridge.swift and BloomBoxRAMPortal.swift | Existing RAM+ integration; preserve |
| LiveContainerSwiftUI/Views/BloomBox/BloomBoxIntegrationContracts.swift | Existing BloomBoxSigningService boundary; expand rather than duplicate |
| LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift | Existing categorized settings, Apple account, certificate import and recovery |
| LiveContainerSwiftUI/Views/BloomBox/BloomBoxExpiryReminderCenter.swift and BloomBoxExpiryReminderSettings.swift | Existing expiration reminders; preserve persisted keys |
| LiveContainerSwiftUI/Utilities/BloomBoxUpdateRelease.swift | Existing update release validation; do not weaken integrity checks |
| .github/build_github.sh | Packages signer, App Intents, LiveWidget and app group metadata |

## UI inventory / redistribución propuesta
The following covers the top-level sections and named settings rows of the exact pinned SettingsViewController, plus related preference families. Submenu-level parity and actual device availability remain acceptance gates.

| Destination in BloomBox | SideStore functionality to preserve |
|---|---|
| Profile > Apple Account | Sign-in, 2FA, name/email/team/account type, sign-out, account verification, authorized account import/export, logout retention options |
| Security > Signing and certificates | Local and portal certificates, App IDs, app groups, provisioning profiles, device registration, developer services; explicit consent for revocation |
| Advanced > Connection | Pairing file management, connection configuration, network discovery, VPN, backend selection, compatible pairing protocol, retry and timeout; LocalDevVPN remains external |
| Advanced > Anisette | Server selection, custom server metadata, local/offline mode, rotation, repair, reset adi.pb and SideSign configuration; advanced identifiers protected |
| Advanced > JIT | SideJIT server and existing BloomBox JIT provider controls; no duplicate defaults |
| Updates > Renewal | Manual/automatic refresh, no-idle option, Siri/Shortcuts, refresh attempts, expiry, widgets, background service modes and notification settings; background work is best effort |
| Updates > Channels | Stable/Beta/Nightly BloomBox policy retained; signer-specific beta tracks kept separate from BloomBox host updates |
| Apps > Native apps | Install IPA, confirmation, activation/deactivation, update, refresh, remove, launch, sorting, source import, export signed IPA, storage and cache |
| Apps > Advanced signing | App icon, Info.plist, bundle identity, extensions, app group mapping, provisioning and entitlement selection limited to legitimate signing authorization |
| App Store > Sources | Browse, add/remove compatible sources, news, app versions and permissions review; distinguish native vs guest |
| Security > Backups | Backup/restore and non-copyable file handling, recovery actions, confirmation and retention; keep host and signer data distinct |
| Appearance | Theme/display, user customizations; host theme is authoritative; unsupported signer-only icons documented rather than faked |
| Diagnostics | Health check, error log, refresh history, storage explorer, cache, developer options, experimental features, per-component logs, log rotation, response caching, database recovery |
| Learning / About | Instructions, feedback, social links, project support/Patreon where applicable, developer/operations/designer credits and software licenses |

Capability-dependent rows (including app-limit controls and experimental features) are inventoried, not automatically enabled. Unsupported mechanisms must be shown as unavailable or documented; no promise of bypassing Apple account limits, sandbox or permissions. Preserve verification defaults and do not introduce verification-disable switches into the normal user flow.

## Dependency and permission inventory
Pinned Swift packages: AnisetteKit, CodeSignKit, GSACryptoKit, KeychainAccess, libdeflate, MarkdownKit 1.7.3, Nuke 13.2.0, RemotePairingKit, SemanticVersion 0.4.0, Starscream 4.0.8, swift-asn1 1.6.0, swift-crypto 4.3.1, ZIPFoundation 0.9.20. Exact revisions remain in the pinned source Package.resolved. Submodules: minimuxer, SideSign; resolve their gitlink revisions before source build. Existing host dependencies fishhook, OpenSSL and litehook unchanged.
Free signing source entitlement includes an application group. Actual installed entitlement/profile and extension identity need device validation; do not assume capability from a plist. Existing build transforms signer to a framework and preserves LiveWidget, LiveProcess and URL scheme integrations.

## Architecture decision / proposed
Use BloomBoxSigningService as a typed boundary. UI receives only safe snapshots, status, progress and explicit operations; the signer owns authentication, keychain, certificates, pairing and database. No passwords, tokens, private keys, pairing content or raw anisette identifiers in host logs, preferences, cloud sync or UI snapshots. No cross-app credential extraction. Keep one owner for each setting, do not mirror UserDefaults blindly. Add version/capability negotiation before exposing a new setting.
First Alpha 2 milestone: read-only capability/account/installed-app snapshots and a minimal signer adapter; decide whether an exact pinned source rebuild or an adapter to the existing binary is viable. Avoid additional private runtime hooks if a typed source interface works. Keep original UI as recovery until parity is proven.

## Regression and acceptance
- Preserve bundle ID, app-group mapping, extensions, Keychain/session and host profile/guest data; no uninstall-first migration.
- Test no account, existing account, 2FA, expired session, cancellation, VPN offline, pairing invalid, certificate errors, low storage, import, native versus guest, and real install completion. Verify submitted vs completed vs installed.
- Keep update size/digest/identity validation, stable alerts and existing channel opt-ins.
- Explicit approval before destructive reset, revoke, delete, export or reinstall. Redact exported diagnostics.
- Full parity checklist: enumerate nested screens and storyboard actions, map every persistent setting to owner, check platform conditions and compare source to real device. License review, dependency gitlink verification and source compilation proof remain pending.
- Alpha 1 is an audit-only branch; no Swift, Objective-C, packaging or version changes. Current build.yml does not list this branch in push triggers. No Alpha 1 build or IPA generated. Do not present stable 4.0 as an Alpha 1 IPA.

## Source references
- https://github.com/LiveContainer/SideStore/releases/tag/nightly (mutable tag; recorded digest and commit above)
- https://github.com/LiveContainer/SideStore/blob/044bd72ad4eb270c3900bd04dc6f508d0ac474db/AltStore/Settings/SettingsViewController.swift
- https://github.com/LiveContainer/SideStore/blob/044bd72ad4eb270c3900bd04dc6f508d0ac474db/AltStore/Core/Extensions/UserDefaults%2BAltStore.swift
- https://github.com/AdriFOG/Bloombox-iOS/blob/32557cf135e027aec9dea5fd6d47439b81ed01ad/docs/BloomBox-Native-SideStore.md
- https://github.com/AdriFOG/Bloombox-iOS/blob/32557cf135e027aec9dea5fd6d47439b81ed01ad/docs/BloomBox-4.0.0-Release-Notes.md
