# BloomBox 5.1.1 — Hotfix

Based on the stable v5.1.0 release (no 5.2 features).

- Adds specific handling and localized notices for Apple ID error -29004 during initial sign-in in both BloomSign and the embedded original login.
- A confirmed initial authentication-environment mismatch can trigger one isolated, automatically re-provisioned attempt; only a successful Apple sign-in commits the new local provisioning state. Existing linked accounts, certificates, and two-factor verification remain unchanged.
- Refuses retries after verification begins, when cancellation or service limits are detected, or when the selected environment changes.

Apple-side failures can still occur; this hotfix does not guarantee authentication for every account. Do not repeatedly request verification codes. Device validation by testers remains needed.
