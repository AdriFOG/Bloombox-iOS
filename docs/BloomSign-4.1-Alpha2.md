# BloomSign Alpha 2 — first integration slice

This experimental branch implements the read-only capability/account/app-status adapter described in the Alpha 1 audit. It displays the actual bundled engine version when readable, the existing presence-only account status, and the count, earliest expiration, and publication date of SideStore's shared widget snapshot. A missing/malformed snapshot is unavailable, not zero installed apps. The snapshot is historical, never proof of a current session or installation. The onboarding path is unchanged; the new status card is in Settings > Apple Account only.

No password, token, private key, pairing record, or private database is read by the new adapter. No new private hooks or dependency changes. Original login, 2FA, repair and management remain available. Full inline authentication, certificate actions, Anisette management, pairing import, native installation, and renewal orchestration remain pending. The signer stays pinned to the audited build.

The portable integration contract tests now cover valid, empty, malformed, duplicate, future-dated and oversized metadata. An Xcode build and real-device validation are required before calling this a functional Alpha 2. This is the first slice, not the complete Alpha 2 roadmap.
