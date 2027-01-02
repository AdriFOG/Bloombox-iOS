#!/usr/bin/env python3
"""BloomSign wizard login must offer the same Apple verification methods as SideStore."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
handler = (root / "Vendor/BloomSign/BloomSignAuthHandler.swift").read_text()
host = (root / "SideStoreSupport/BloomSignNativeHost.m").read_text()

assert 'case .selectDeliveryMethod(let preferredMode, let phones):' in handler
assert 'ask("delivery", labels: labels, preferred: preferred)' in handler
assert "return .requestTrustedDevice" in handler
assert "return index == 1 ? .requestSMS(phoneID: phoneID) : .requestVoice(phoneID: phoneID)" in handler
assert 'ask("delivery-phone", labels: labels)' in handler
assert 'mark("Dispositivos Apple"' in handler
assert 'mark("Mensaje de texto (SMS)"' in handler
assert 'mark("Llamada telefónica"' in handler
assert "Text Message (SMS)" in handler and "Phone Call" in handler and "Apple Devices" in handler
assert "(Recommended)" in handler and "(recomendado)" in handler
assert 'SMS · ' not in handler and "Dispositivo de confianza" not in handler

assert 'Método de verificación / Verification Method' in host
assert "How would you like to receive your verification code?" in host
assert "¿Cómo quieres recibir el código de verificación?" in host
assert 'delivery-phone' in host
assert "alert.preferredAction" in host
assert 'Cancelar / Cancel' in host
print("PASS: BloomSign verification method dialog matches SideStore choices in Spanish and English")
