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
