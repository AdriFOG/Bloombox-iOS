# BloomBox 4.2.3 — Nikaido controller hotfix

This hotfix includes the fixes tested on the Nikaido/GameBox development branch, rebased into the stable 4.2 release track.

## DualSense and GameBox
- DualSense adaptive trigger effects stay active when a hosted game launches (reported working on a physical device).
- The guest LiveProcess now applies supported controller effects while the game is in the foreground, rather than relying on BloomBox's host scene.
- LED effects keep the configured color and now use an independent guest-side update timer for animated styles (rainbow, breathe, wave, and more).
- BloomBox no longer competes with guest-side LED animation when a hosted game owns the session.
- Nikaido Studio adds **Copiar diagnóstico Nikaido** to share privacy-limited guest diagnostics if an effect still stops.

## Additional fixes included
- GameBox/Nikaido guest session handoff and persistence, including guest focus and runtime cleanup.
- Native build workflow reliability and improved packaging icon generation.

## Installation
Download **BloomBox-SideStore-unsigned.ipa** and install it with your normal SideStore-compatible signing method. Update over your existing installation if your signer permits so settings and apps are preserved.

## Verification
The release is built from this exact main commit, checks its version/tag and includes the compiled LiveProcess LED worker. The effects were not verified on every game or iOS version; adaptive triggers were confirmed on a physical DualSense, while animated light persistence still needs confirmation in games.
