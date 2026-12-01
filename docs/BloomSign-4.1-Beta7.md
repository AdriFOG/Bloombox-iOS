# BloomSign Beta 7 — native account integration and build resilience

Beta 4 and 5 completed both CI jobs. Beta 6 failed resolving binary dependencies Unicorn and libimobiledevice (HTTP 618); no source compilation result. This patch caches SwiftPM downloads keyed by the pinned source and lockfiles and retries dependency-resolution failures at most twice. No checksum or signing policy changes.

Adds initial native Apple sign-in through the original SignInOperation and the dedicated LiveProcess XPC session. Host-owned UIKit prompts request Apple ID/password, six-digit code, delivery method and team selection. Only in-memory XPC replies are used; no credential exchange files, no logging by the new transport. Existing upstream keychain behavior remains. Revocation is not performed during native login. Account repair, unsupported challenges and self-resign require recovery; no automatic recovery switch. Session verification and certificate/device presence required before reporting completed setup. Native login is experimental and needs build and device validation. It is not a complete replacement for all original login/repair flows.

Existing Beta 6 app administration and certificate operations are included. Advanced certificate imports/revocation, profile changes, full signing customizations and independent self-update remain pending. No merge or release.
