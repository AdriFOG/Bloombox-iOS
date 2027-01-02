#!/usr/bin/env python3
"""Wizard page 3 Anisette menu, reset and warning contracts. No Apple login."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
account = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxAppleAccountView.swift").read_text()
adapter = (root / "LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift").read_text()
engine = (root / "Vendor/BloomSign/BloomSignEngineV1.swift").read_text()
preflight = (root / "Vendor/BloomSign/Login/Preflight.swift").read_text()
select = (root / "Vendor/BloomSign/Login/Select.swift").read_text()
storage = (root / "LiveContainerSwiftUI/Views/BloomBoxRemotePairingRecord.swift").read_text()

assert 'if onNext != nil { wizardAnisetteControls }' in account
assert "USA SOLO CUENTAS SECUNDARIAS NO TU CUENTA PRINCIPAL" in account
assert 't("Automático", "Automatic")' in account
assert 'bloombox.wizard.account.anisette-menu' in account
assert 'bloombox.wizard.account.reset-adi' in account
assert 'bloombox.wizard.account.secondary-warning' in account
assert 'Reset adi.pb' in account
assert "resetAdiConfirm" in account and "resetAdiDone" in account
assert ".disabled(busy || isPreview || !BloomSignSourceAdapter.available)" in account
assert 'manage(action: "anisette-choice", target: value)' in account
assert 'manage(action: "anisette-reset")' in account
assert '"anisette-choice", "anisette-reset"' in adapter
assert 'case "anisette-choice":' in engine and "BBWizardAnisetteChoice.save(target)" in engine
assert 'case "anisette-reset":' in engine and "BBLoginSelect.resetKeepingHeaders()" in engine
assert "BBWizardAnisetteChoice.manualServer()" in preflight
assert "action: .manualServer" in preflight
assert 'static let automatic = "automatic"' in select
assert "trusted.contains(stored)" in storage
assert 'return "automatic"' in storage
print("PASS: wizard Anisette menu defaults to automatic, persists choice, resets adi.pb, and shows the secondary-account warning")
