# BloomBox 5.2.0

## What's new
- BloomStore (.bstore): local creation, import and export; SQLite catalog, embedded images, revision validation, and legacy JSON interoperability. Public web section anchors such as #actualizar are supported.
- Pre Shortcut: guided Safari home-screen shortcuts, with an optional experimental Web Clip export. Restores normal host initialization for cold launches.
- Remote sources: managed source directory and built-in catalog visibility, with opt-in and review; existing JSON catalogs remain compatible. Publishing the new signed BloomStore package directory from Radar is separate.
- Host renewal reminder: local notification for the usual seven-day signing profile after three days, plus an experimental test notification.
- BloomSign: 5.1.1 login recovery for eligible Apple ID error -29004, preserving existing accounts, certificates, two-factor authentication and bounded retry.

## Validation
CI must pass before publication. Physical-device testing of the new export, renewal and login recovery remains pending. Do not treat all Apple service errors as resolved. Cellular renewal and BloomTurbo are not part of this release.
