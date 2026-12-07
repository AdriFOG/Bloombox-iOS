# BloomBox 4.2.2 — JITLess setup recovery

- Before launching a guest on iOS 26 or later, BloomBox attempts to recover an existing compatible signing certificate from bundled SideStore. A complete existing certificate is not replaced automatically.
- The account setup can reuse the bundled certificate after login or when continuing. The built-in signing engine remains reachable without a JITLess certificate.
- Settings > Security exposes the SideStore certificate option even when the original installer is not recognized. Missing or mismatched signing certificates produce actionable instructions.
- Error, Copy and OK have readable Spanish/English fallbacks. Both guest bootstrap paths retain the upstream iOS 26+ JITLess requirement.
- Pairing and JIT remain separate from certificate setup. If the no-PC installer did not provide a compatible certificate to bundled SideStore, sign in and complete signing setup or import the original compatible P12 manually. No Apple certificates are automatically created or revoked.

Automated build and IPA validation are required for publication. Certificate recovery on a freshly installed no-PC device still needs physical-device confirmation.
