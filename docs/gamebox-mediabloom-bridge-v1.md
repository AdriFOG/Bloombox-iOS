# GameBox x MediaBloom — bridge V1 device gate

Base: 43d8c25cee26a79379ff9b13c9054bdf845f75aa. Companion branch: AdriFOG/MediaBloom-iOS feature/gamebox-media-bridge, commit ec3c3e6ec449be7d671e93c1fcefb303c2082841.

The existing Música button opens an explicitly read-only panel. It uses the actual App Group chosen by LCSharedUtils and never falls back to standard defaults. A enables/disables the bridge, B dismisses only the sheet; the original game focus state is unchanged. Snapshot is binary plist, bounded size, fresh for at most six seconds; stale metadata is labeled Última canción and not extrapolated. Controls and source choices are illustrative, not enabled: no acknowledged command route exists yet. No entitlements or game launch changes.

## Physical device gate
1. Build both branches without publishing. Sign both with the same existing SideStore signing identity and compatible App Group. Retain separate host bundle IDs.
2. Open GameBox > Música > Activar puente. Open MediaBloom and the shared YouTube Music guest; play a track. Return to GameBox and open Música. Check title, artwork, artist, reported time/rate against lock screen; do not restart the guest.
3. Pause and change tracks through iOS media controls; compare fresh samples. Force close MediaBloom; wait 6+ seconds and verify Última canción. A missing group or missing snapshot is a blocker; capture signed App Group identity and guest probe execution before adding commands.
4. Repeat with shared Spotify and Apple Music if installed; no confirmation is implied by their allowlist.
5. Disable bridge; verify no snapshot is displayed. Check B closes only the panel and the same game stays selected.

## Next after gate
Google YouTube Data API playlistItems.list can enumerate public/unlisted playlists with an application API key, not OAuth; private playlists require authorization. No key, account login, or scraper added. Save/validate a shared music.youtube.com playlist URL and open its playlist as fallback only after verifying the guest link route. Opening a track and confirmed playback are separate; only enable commands once acknowledged. Work handles visual polish and controller focus.
