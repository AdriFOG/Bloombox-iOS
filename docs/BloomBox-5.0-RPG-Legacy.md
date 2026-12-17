# GameBox · RPG Legacy local library

In GameBox's tools choose **RPG Legacy**. The local catalog reads `Documents/ROMs/RPG Legacy`, the same ROM root exposed by BloomBox's Files view. Each extracted project needs `RPG_RT.ldb` and `RPG_RT.lmt` in the same directory. The project's identity is the relative database path, not the filename. Refresh rescan; nothing is copied, written or uploaded. Archives are not extracted. Hidden entries and symlinks are skipped. Traversal has depth and entry limits; incomplete results show a notice.

The first version is a browsable list, not a direct launcher. It does not depend on RetroArch playlists or its library callback and leaves existing diagnostics unchanged. Neither ContainerGuard nor guest permissions change.

## Direct launch investigation

The tested Nightly's [iOS handler](https://github.com/libretro/RetroArch/blob/91eeb2e8f/ui/drivers/ui_cocoatouch.m#L1448-L1500) exposes a Top Shelf route that takes both a content path and a core path; the regular game shortcut looks up a filename. The Top Shelf route is only a candidate: source presence does not establish that the invited build can resolve its authorized shared folder or select its bundled EasyRPG core. Do not wire the filename shortcut or accept a catalog-supplied core path. A future on-device check must confirm that two local projects with the same internal basename each open the selected game with EasyRPG, and that no additional folders are exposed. Leave manual opening in place until confirmed.

## Portable scanner test

```sh
swiftc LiveContainerSwiftUI/Views/BloomBox/BloomBoxRPGGameLibrary.swift Tests/emulator-hub/rpg-legacy/main.swift -o /tmp/bb-rpg-legacy-test
/tmp/bb-rpg-legacy-test
```
