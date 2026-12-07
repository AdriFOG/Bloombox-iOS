# BloomBox 4.2.2 — JITLess setup recovery

- Before launching a guest on iOS 26 or later, BloomBox attempts to recover an existing compatible signing certificate from bundled SideStore. A complete existing certificate is not replaced automatically.
- The account setup can reuse the bundled certificate after login or when continuing. The built-in signing engine remains reachable without a JITLess certificate.
- Settings > Security exposes the SideStore certificate option even when the original installer is not recognized. Missing or mismatched signing certificates produce actionable instructions.
- Error, Copy and OK have readable Spanish/English fallbacks. Both guest bootstrap paths retain the upstream iOS 26+ JITLess requirement.
- Pairing and JIT remain separate from certificate setup. If the no-PC installer did not provide a compatible certificate to bundled SideStore, sign in and complete signing setup or import the original compatible P12 manually. No Apple certificates are automatically created or revoked.

Automated build and IPA validation are required for publication. Certificate recovery on a freshly installed no-PC device still needs physical-device confirmation.

## Integrated fixes

- BloomBuild Turbo: cached dependencies, parallel native archive and signing-engine build, and verified packaging.
- MediaBloom shared volume slider in immersive guest controls and first-use guidance.
- Nikaido Studio: preserve controller effects across Studio dismissal and guest sessions; prefer Nikaido RGB when the user enables that option.
- Official BloomBox catalog icon assets and packaging dependency fixes.

The integration branch produces a verified test IPA without publishing a stable release. Physical-device verification of JITLess, MediaBloom and Nikaido is still required.

## Simplified guest setup

The Set up apps action opens Security directly, attempts automatic recovery, and guides the user to the original signing account or file only when necessary. The account screen uses the host adapter boundary. No certificate is generated or revoked silently.
