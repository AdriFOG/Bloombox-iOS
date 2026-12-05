# BloomWidget format v1 — Studio / BloomBox contract

A .bloomwidget is UTF-8 JSON, not executable code. Maximum 2 MiB, maximum 48 layers.
Studio builds and exports designs; BloomBox will render them independently. Never embed Studio in BloomBox.

## Root
- format: "bloomwidget"; version: 1; name: up to 80 characters.
- size: small (160×160), medium (320×160), large (320×320) logical points.
- background: #RRGGBB; radius: 0–50 logical points.
- layers: array, ordered back-to-front.

## Layers
Each layer has an id (local identity), type, x/y/w/h (percent of canvas), fontSize (6–64 logical points), color/fill (#RRGGBB), radius (0–50 logical points), opacity (0–1), align (left/center/right), text (up to 500 characters), image (optional embedded PNG/JPEG/WebP data URI). Width and height: 2–100; clamp x/y so the layer stays inside the canvas. Scale logical sizes consistently with canvas width. Regenerate duplicate/missing IDs on import.

Types: text, image, shape, clock, date, battery, track, artist, artwork, playPause, previous, next.
The editor displays placeholder track/artist/artwork/battery data; the host supplies live data when available.
Allowed actions are derived from type, not from arbitrary supplied action strings: playPause -> music.playPause, previous -> music.previous, next -> music.next. If no provider is available, render controls disabled. Never launch arbitrary URLs, commands or scripts.

## Importer requirements (not implemented yet)
Reject malformed JSON, unknown versions/types, over-limit payloads and unsafe image sources. Validate decoded image dimensions and memory cost before rendering; impose an explicit decoded pixel budget. No network requests or JavaScript execution from widget data. Unknown optional fields may be ignored. Require consent for any future privileged action. Use existing BloomBox host services for MediaBloom data, and avoid duplicating image caches.

## Editor-only features
Undo/redo, snap/grid, layer alignment and keyboard nudges change design coordinates or remain editor state; they do not require extra runtime code in BloomBox.

## Example
```json
{"format":"bloomwidget","version":1,"name":"Reloj","size":"small","background":"#28213d","radius":15,"layers":[{"id":"clock-1","type":"clock","x":5,"y":35,"w":90,"h":30,"fontSize":32,"color":"#ffffff","fill":"#8268d4","radius":8,"opacity":1,"align":"center","text":"","image":""}]}
```

## Alpha 0.3 optional extensions to v1

Missing fields default to previous behavior. Hosts must implement these before claiming full Studio Plus compatibility.

- Root: backgroundMode (solid, gradient, transparent), background2 (#RRGGBB), backgroundAngle (0–360 degrees, CSS angle convention). Transparent previews may show a checkerboard in Studio; never export the checkerboard.
- Layer: fontFamily (system, rounded, serif, mono), fontWeight (300–900 in steps of 100), italic (boolean), strokeWidth (0–8 logical points), strokeColor, shadow (0–24 logical points), shadowColor, rotation (-180 to 180 degrees), imageFit (cover, contain, fill), fill2, gradient (boolean). Colors use the existing hex syntax. Gradients on shapes and bars are 135 degrees. Shadow offset y = shadow/3.
- locked is editor-only; it prevents drag/resize and keyboard movement, and does not restrict the host renderer.
- Additional types: progress (music fraction, clamped 0–1), batteryBar (battery fraction, clamped 0–1), weekday (local weekday), ram (host-provided RAM information), storage (host-provided free storage). Do not represent unavailable data as real values; display an unavailable state. Bars use fill/fill2 and a neutral translucent track.
- Studio library and template selection are local editor features, never required by BloomBox. No network dependencies or new privileges. Older designs are accepted with defaults; older renderers must reject unsupported new types rather than silently presenting incorrect data.

## Alpha 0.4 — Motion Studio
Optional backward-compatible fields: hidden (boolean, skip rendering), flipX and flipY (boolean, reflect layer content), motion (none, pulse, float, spin, fade), duration (0.5–20 seconds, default 2), delay (0–10 seconds, default 0). Animation repeats in preview and must honor Reduce Motion in the future host. Pulse scales 1–1.08–1; float translates up six logical points and returns; spin rotates continuously; fade varies opacity 1–0.35–1. Layer geometry remains static; animated content is separate. GIF data URIs are permitted within the existing 2 MiB document limit; GIF source limit 1 MiB and logical dimensions at most 512 × 512. Host must independently validate decoded frame dimensions, frame count and memory before animation. Do not fetch remote URLs. Copy/paste and z-order shortcuts are editor-only. Clock/date updates should not recreate animated layers.

## Alpha 0.5 — Unlimited Studio
- Root author (up to 80 characters), accent (#RRGGBB), variable (one shared text value, up to 80 characters).
- Layer accentColor (boolean), source (battery, music, ram, storage, manual, variable), value (manual percentage 0–100), prefix/suffix (up to 60 characters), condition (always, batteryBelow, batteryAbove, playing, paused), threshold (0–100). batteryBelow is strictly less than threshold; batteryAbove includes threshold. Conditions require valid host data; do not treat missing data as a measurement.
- New types gauge (ring with numeric percentage), lineChart and barChart (up to 32 manually specified comma-separated numbers, clamped 0–100), countdown (targetDate YYYY-MM-DD, days remaining, local midnight, zero minimum), calendar (current month, Monday-first, today highlighted), analogClock (local time, hour/minute/second hands), symbol (star, heart, music, moon, sun, cloud, bolt, flower, game, check, diamond, circle, arrow), value (numeric percentage or shared text variable). Gauge lineWidth is 2–24; series defaults to 20,40,30,65,48,80,70. dateStyle is short, long, numeric, 24h, 12h; prefix/suffix wrap text values.
- Scenario selector and element search are editor-only. Battery, music, RAM and storage values in Studio are simulated; the BloomBox host must supply data. Charts currently use manual samples, not historical device data. No arbitrary expressions, JavaScript, file paths, or URL actions are supported.
- Render calendars only when the local date changes; update clock hands and dynamic text without replacing the whole widget.
