# BloomSign — installed app state vs renewal eligibility

Base v5.2.1, with pinned LiveContainer/SideStore 044bd72a. A reported 5.3 test build (d99f0a2) uses the same pinned engine.

- Ordinary app installation updates the renewal eligibility after the device reports installation success. Self-reinstall staging remains before suspension; backups and distinct host containers remain excluded.
- In the free-profile case, count the other active apps and extensions once, including unknown teams conservatively. The manual activation preflight uses the same conservative count. No change to the configured account limit.
- An inactive record is not proof that an app is absent: the app may still be present but not renewable. The paused section uses the existing iOS UTI presence indicator, explicitly not proof of a current valid provisioning profile. English, Spanish and Portuguese strings distinguish the status.
- Existing inactive apps remain excluded from automatic renewal even when their UTI exists (intentional deactivation can leave the app and UTI present). Use existing Activate flow to renew when eligible; if the limit is reached, the normal confirmed app-selection flow remains. No new automatic deactivation, deletion, certificate or account reset.
- Validation: anchor matching and offline contract checks on the pinned source. Xcode/iPhone validation pending. Test (1) new app within limit; (2) new app at limit; (3) activate when room becomes available; (4) activation at limit requires user selection; (5) deliberately inactive app stays inactive on start/refresh; (6) failed installation doesn't mark a new app as active; (7) self-reinstall; (8) paid team; (9) extension slot accounting.

Note: a registration signal or cached profile expiration date cannot certify live provisioning validity. Do not promise four active free-profile apps or force renewal outside the account's authorized limits. No IPA or release in this branch.
