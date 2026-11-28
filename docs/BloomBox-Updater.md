# BloomBox updater (4.0 Beta 3)

- Stable: vX.Y.Z releases; Beta: vX.Y.Z-beta.N prereleases; Nightly: immutable nightly-RUN-COMMIT prereleases.
- New installs select the channel matching the installed build; users can change channels at any time. A channel change does not install anything until explicitly confirmed. Old builds without BloomBox release metadata only list versions.
- The updater uses the official repository and validates unique IPA asset name, URL, SHA-256, byte count, bundle identity and all installed extensions before handing off. The embedded SideStore receives a local verified IPA using the existing import route. External SideStore may fetch it again. Signing, user prompts and final installation remain controlled by SideStore and iOS.
- Notifications require permission. Foreground checks run every 30 minutes and on launch/activation. BGAppRefresh is best-effort, subject to iOS scheduling; metadata checks can run in background, but large automatic downloads are intentionally performed while the host is active.
- Wi-Fi-only applies to IPA downloads. Cache retains the most recent verified IPA. History lists the selected channel among the latest 100 releases. Older versions can be manually selected; data migrations may not be reversible. Back up important data separately before reinstalling.
- Nightly cron is 08:00 UTC on the default branch after merge. No scheduled build if the current commit has already been published as a nightly. Manual workflow dispatch supports modern nightly publication or the existing legacy AltStore source. Build tests must pass before publication.
- Update BLOOMBOX_VERSION when bumping the development version. CI stamps build commit/date and public release tag into the unsigned host IPA. Nightly tag is supplied by CI.
- On-device tests still required: local notifications, scheduling after signing, embedded SideStore file import, account/extension preservation, upgrades and downgrades.
