# GameBox · RPG Legacy local library

In GameBox's tools choose **RPG Legacy**. The local catalog reads `Documents/ROMs/RPG Legacy`, the same ROM root exposed by BloomBox's Files view. Each extracted project needs `RPG_RT.ldb` and `RPG_RT.lmt` in the same directory. The project's identity is the relative database path, not the filename. Refresh rescan; nothing is copied, written or uploaded. Archives are not extracted. Hidden entries and symlinks are skipped. Traversal has depth and entry limits; incomplete results show a notice.

The browsable list does not depend on RetroArch playlists or its library callback. A separate, experimental **Test in RetroArch** action sends the selected game to an existing compatible guest. Neither ContainerGuard nor guest permissions change.

## Direct launch investigation

The inventoried Nightly 1.20261216.1609's [iOS handler](https://github.com/libretro/RetroArch/blob/91eeb2e8f/ui/drivers/ui_cocoatouch.m#L1448-L1500) exposes a Top Shelf route that takes a content path and its core path. The experimental action builds that request internally, for the canonical local entry and only the inventoried guest's bundled EasyRPG framework. No URL from outside the index selects a core. The action rejects ambiguous guest installations, closed/unavailable profile mappings, running containers, disabled ContainerGuard, symbolic links, missing content and missing cores. It requires an existing per-game read/write grant; it neither changes grants nor accepts broad grants for this experiment.

### iPhone acceptance test (tested by the maintainer on iPhone 14 Pro, iOS 27.0)

1. Put two extracted test games in distinct top-level folders under `ROMs/RPG Legacy`. Both should have their own `RPG_RT.ldb`.
2. With RetroArch closed, grant read/write to the two game folders in the matching RetroArch container. Keep ContainerGuard on. If a parent grant overlaps, resolve it manually in settings first; no grant is changed automatically.
3. In GameBox → RPG Legacy, select **Test in RetroArch** on each game separately. Confirm the correct title actually loads with EasyRPG, not just the RetroArch menu. Close RetroArch between tests so folder grants apply again.
4. Save and reopen a game to verify that it keeps its own save; do not use existing saves for the first test.

## Portable scanner and launch request tests

```sh
swiftc LiveContainerSwiftUI/Views/BloomBox/BloomBoxRPGGameLibrary.swift LiveContainerSwiftUI/Views/BloomBox/BloomBoxRPGLegacyLaunch.swift Tests/emulator-hub/rpg-legacy/main.swift -o /tmp/bb-rpg-legacy-test
/tmp/bb-rpg-legacy-test
```
