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

## Floating card and transport checkpoint

In the glass GameBox header tap Música (or press Y). B, the close icon and a tap outside dismiss only the card. The controller cycles actions with the D-pad/stick and activates with A. An expired sample freezes progress. No session or stale metadata offers Abrir MediaBloom; only an unsuccessful user-initiated handoff changes it to Descargar MediaBloom. A second tap opens the official release page. Installed native sources and visible unlocked shared media guests have open-only shortcuts.

With the new MediaBloom build, opt in to BloomAudio and start YouTube Music. The receiver advertises a one-use ticket only for a matching AVPlayer. A pending command keeps showing the last reported playback state. After eight seconds without a matching receipt it expires. A paused, fresh eligible player offers Reanudar. Spotify, Apple Music and queue navigation have no transport capability in this revision.

The existing build runs the Foundation mailbox/freshness tests. Device gate: verify the same selected game and continuous audio after B/outside, actual pause/resume, and disconnect by suspending/terminating the guest. Repeat the empty action with and without a signed MediaBloom installation. Verify large text, VoiceOver, and all installed shortcuts in both orientations.

Saved playlists: open the list icon, choose a service and paste its shared playlist URL. One canonical URL per service is saved locally. Abrir lista sends it to the visible shared guest when available, or opens the HTTPS link in the service/browser. GameBox has no playlist membership or exact-track playback authorization; shuffle is available in the source when that source offers it.

Run `python3 Tests/gamebox-media-bridge/test_snapshot.py` with Swift installed and `bash Tests/gamebox-media-bridge/simulator.sh` with Xcode, XcodeGen and an iPhone runtime. The simulator fixture hosts the production Music button/card, injects an App Group directory and successful/failed URL opens, and checks portrait handoff and landscape outside dismissal. It uses synthetic metadata and records the command mailbox, not audible playback.

## BloomBox 5.1 sender

Open GameBox → Música or Settings → iPhone appearance → MediaBloom and tap the Home track. Both use the same opt-in group, command file, one-use UUID and receipts. A heartbeat can rotate the ticket between painting a button and tapping it. The sender rechecks the source, track, artist, duration, playback state, action and latest ticket. A changed track, expired sample or outstanding command stops submission. The latest rate remains authoritative until the receiver updates it.

The previously documented receiver only grants play/pause to eligible YouTube Music players. For a compatible receiver, an optional plist array `supportedActions` explicitly lists any of `play`, `pause`, `next` granted by its current ticket. An empty list disables transport. A queue command needs an advertised `next` and matching receipt on the same V2 route. This repository contains the sender only. The test receiver exercises this extension, which still needs verification with an actual companion. Metadata, artwork, volume and progress never grant queue access.

On the phone verify the active App Group and BloomAudio opt-in first. Compare real audio and the next reported rate/title after tapping in both surfaces. Test unavailable source, missing ticket, changing track during a tap, paused player, stale snapshot, missing group and eight seconds without a receipt. Repeat with VoiceOver and GameBox controller focus. No extra entitlements are needed.
