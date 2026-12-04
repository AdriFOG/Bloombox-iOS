# NSW-Home native port

- BloomBox baseline: `43d8c25cee26a79379ff9b13c9054bdf845f75aa` (successful visual-polish IPA).
- Upstream: https://github.com/daniel-madrid-07/NSW-Home
- Exact upstream revision: `35f3cb16dcd8ae69fa15fa0ef1b74f16c153cc17` (Version 0.3.10).
- Source tree: `a6c5a2c316168d21bb90343b643d7b9a165073e6`.
- The 302 local ZIP entries were recovered and individually CRC-verified. The sorted path/Git blob-hash manifest matches this revision (302 files, FNV-1a 64: 2b601b6b1c2bca73). The upstream source is pinned as an unmodified submodule.

## Integration boundary

Do not redraw the original UI in SwiftUI. Reuse the original C++ screens (`src/ui.cpp`, `src/console_menus.cpp`, `src/ui_friends.inc`), original artwork and original sound mixer. Preserve the original Cairo drawing backend where viable, including dirty-region rendering, font metrics, vector paths and animation timing. Compare with the upstream reference screenshots.

The iOS host must replace desktop process launch, filesystem and platform windowing with a narrow Objective-C++/C bridge: BloomBox entries, artwork, profiles, game launches (existing JIT path), controller input, battery and lifecycle. Keep PC-only installers, network features and process control outside the iOS integration unless explicitly required. Do not bundle proprietary firmware assets.

This commit pins source only. It does not yet add an iOS render target or activate the theme. The baseline GameBox, Nova, widgets and News implementation remains unchanged. No release or automatic build is triggered by this source preparation.

License: upstream GPLv3; retain the source LICENSE and attribution in the eventual integration.
