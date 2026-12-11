#!/usr/bin/env python3
"""Prevent a portrait guest from stranding the landscape GameBox view."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
orientation = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxOrientation.swift").read_text()
gamebox = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxGameBoxV2Screen.swift").read_text()
for needle in (
    "var recoveryID: Int = 0",
    "view.lastRecoveryID != recoveryID",
    "view.lastRecoveryID = recoveryID",
    "scene.requestGeometryUpdate(.iOS(interfaceOrientations: next))",
    "next == .landscape && !scene.interfaceOrientation.isLandscape",
):
    assert needle in orientation, needle

for needle in (
    "@State private var orientationRecoveryID = 0",
    ".id(orientationRecoveryID)",
    "BloomBoxOrientationLock(mask: .landscape, recoveryID: orientationRecoveryID)",
    ".onChange(of: nativeScenePhase)",
    "UIApplication.didBecomeActiveNotification",
    "UIScene.didActivateNotification",
    "orientationRecoveryID &+= 1",
    "geometry.size.width : 1",
    "geometry.size.height : 1",
):
    assert needle in gamebox, needle

assert "geometry.size.width : 844" not in gamebox
assert "geometry.size.height : 390" not in gamebox
print("PASS: GameBox re-requests landscape and remeasures after a portrait guest.")
