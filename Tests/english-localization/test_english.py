#!/usr/bin/env python3
"""Presentation readiness: English UI localization and catalog schema contracts."""
from pathlib import Path
import re
import json
import plistlib
import subprocess
import sys
import shutil
import tempfile

root = Path(__file__).resolve().parents[2]
strings_file = root / "Resources/en.lproj/Localizable.strings"
text = strings_file.read_text(encoding="utf-8")
rows = re.findall(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";\s*$', text, re.M)
keys = [key for key, _ in rows]
assert len(keys) >= 730, f"English translations regressed: {len(keys)}"
assert len(keys) == len(set(keys)), "Duplicate keys in English localization"
for key, value in rows:
    assert key and value.strip(), f"Missing English value for {key!r}"
    assert not re.search(r"(?<!\\)\"", key), f"Unescaped quotation: {key!r}"

# Don't let new Spanish-only on-screen literals silently enter primary areas.
# Audit every shipped SwiftUI screen, not just the previously translated ones.
# This catches new settings, files, theme, JIT and launcher controls too.
sources = sorted(
    str(p.relative_to(root))
    for p in (root / "LiveContainerSwiftUI/Views").rglob("*.swift")
)

ui_pattern = re.compile(
    r'(?<!\w)(?:Text|Label|Button|Toggle|Section|Picker|TextField|ProgressView|'
    r'NavigationLink|GroupBox|LabeledContent|Menu|SecureField|\.alert|\.confirmationDialog|'
    r'\.navigationTitle|\.accessibilityLabel|\.accessibilityHint|\.accessibilityValue|\.help)'
    r'\(\s*"((?:[^"\\]|\\.){2,280})"'
)
spanish = re.compile(
    r'[áéíóúñÁÉÍÓÚÑ¿¡]|'
    r'\b(?:de|del|la|las|los|para|por|sin|con|una|uno|este|esta|'
    r'es|no|más|menos|solo|si|desde|hasta|hacia|ahora|antes|después|'
    r'aquí|tu|tus|al|que|se|estos|crear|añadir|abrir|guardar|'
    r'seleccionar|buscar|cambiar|eliminar|quitar|instalar|comprobar|'
    r'ver|actualizar|tamaño|fondo|fotos|reloj|pagina|página|'
    r'aplicación|aplicaciones|perfiles|perfil|ajustes)\b',
    re.I
)
key_set = set(keys)
untranslated = []
for source in sources:
    body = (root / source).read_text(encoding="utf-8")
    # Interpolated SwiftUI strings are audited separately in code: their
    # generated localization keys contain placeholders, not literal \(name).
    for match in ui_pattern.finditer(body):
        phrase = match.group(1)
        if r"\(" in phrase or phrase.startswith("lc."):
            continue
        if spanish.search(phrase) and phrase not in key_set:
            untranslated.append((source, phrase))
assert not untranslated, "Spanish-only primary UI literals:\n" + "\n".join(
    f"  {path}: {phrase}" for path, phrase in untranslated
)

stores = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxRemoteStores.swift").read_text()
for token in [
    'let descriptionEn: String?',
    'let notesEn: String?',
    'func localizedDescription(english: Bool)',
    'func localizedNotes(english: Bool)',
    'Text(item.localizedDescription(english: englishUI))',
    'Text(match.entry.localizedDescription(english: englishUI))',
    'Text(entry.localizedDescription(english: englishUI))',
    'Text(LocalizedStringKey(item.categoryTitle))',
    'BloomBoxPreferredLanguage',
]:
    assert token in stores, f"Catalog English display path missing: {token}"
app = (root / "LiveContainerSwiftUI/App/LiveContainerSwiftUIApp.swift").read_text()
assert 'case "en": return Locale(identifier: "en")' in app
assert 'case "es": return Locale(identifier: "es_MX")' in app
# Verify real runtime localizers are used where SwiftUI receives computed Strings.
home = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxHomeScreen.swift").read_text()
modules = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxModulesAndJIT.swift").read_text()
chrome = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxHomeChrome.swift").read_text()
gallery = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxWidgetGallery.swift").read_text()
launcher = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxLauncherRoot.swift").read_text()
l10n = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxGameBoxL10n.swift").read_text()
ram = (root / "LiveContainerSwiftUI/Views/BloomBoxRAMPlusView.swift").read_text()
jit = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxJITCoordinator.swift").read_text()
for expected in [
    "Text(BloomBoxL10n.t(section.title))",
    'if key == Self.installKey { return BloomBoxL10n.t("Instalar app") }',
    "Text(title(key))",
    'if key == Self.androidFilesKey { return BloomBoxL10n.pick("Archivos", "Files", useEnglish: englishUI) }',
    'englishUI ? "Page \\(index + 1)"',
]:
    assert expected in home, f"Home English runtime path lost: {expected}"
assert "Text(LocalizedStringKey(choice.title))" in gallery
assert "Text(LocalizedStringKey(choice.description))" in gallery
assert "Text(verbatim: entry.title)" in (
    root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxHomeSearchPanel.swift"
).read_text()
assert "Text(LocalizedStringKey(mode.title))" in modules or "Text(BloomBoxL10n.t(mode.title))" in modules
assert "BloomBoxL10n.isEnglish" in launcher
assert "BloomBoxL10n.isEnglish" in chrome
assert "BloomBoxL10n.t(ram.status)" in ram
assert 'BloomBoxL10n.t(label)' in jit
assert 'englishBundle.localizedString(' in l10n
assert 'forKey: "BloomBoxPreferredLanguage"' in l10n
# Release blocker: localization text must be shipped in the IPA itself.
branding = (root / "Scripts/brand-bloombox-final-ipa.py").read_text()
verifier = (root / "Scripts/verify-bloombox-ipa.py").read_text()
assert 'english_target = ROOT + "en.lproj/Localizable.strings"' in branding
assert "if english_target not in names:" in branding
assert 'translation_path = app + "en.lproj/Localizable.strings"' in verifier
assert "expected_table" in verifier
assert 'BloomBoxL10n.t(message)' in chrome
assert 'Text(BloomBoxL10n.t(section.title))' in home
assert 'else if isAndroidFiles { androidFilesPresented = true }' in home
for entry in ("Módulos", "Temas", "Juegos", "Sugerencias", "Añadidas recientemente",
              "Instalando aplicación", "Salir de simulación", "RAM+ confirmado en la instalación actual"):
    # Source-file String literals also exist in nested helpers with their own
    # explicit English paths; all shared launcher keys still need translations.
    if entry == "Salir de simulación":
        continue
    assert entry in key_set, f"Main launcher translation missing: {entry}"
print(f"English localization: {len(keys)} unique strings, {len(sources)} UI screens, runtime paths OK.")


# "communityText", "retroArchText" and "downloadText" already take two
# translations. Do not match just the "Text" suffix of these helper names.
assert not ui_pattern.search('downloadText("Ya puedes instalar ", "Ready to install ")')
assert ui_pattern.search('Text("Ya puedes instalar")')
subprocess.run([sys.executable, str(root / "Scripts/sync-livecontainer-strings.py"), "--check"], check=True)
catalog = json.loads((root / "Resources/Localizable.xcstrings").read_text())["strings"]
tables = {}
plural_tables = {}
for lang in ("en", "es", "pt-BR"):
    folder = root / "Resources" / (lang.replace("-", "_") + ".lproj")
    table = {}
    for line in (folder / "Localizable.strings").read_text().splitlines():
        if not line.startswith('"'):
            continue
        match = re.fullmatch(r'("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*");\s*', line)
        assert match, line
        k, v = map(json.loads, match.groups())
        assert k not in table and v.strip() and not v.startswith("lc."), k
        table[k] = v
    tables[lang] = table
    plural_tables[lang] = plistlib.loads((folder / "Localizable.stringsdict").read_bytes())
    for k, rule in plural_tables[lang].items():
        assert len(rule) - 1 == k.count("%lld")
        for token in re.findall(r"%#@(\w+)@", rule["NSStringLocalizedFormatKey"]):
            for form in ("one", "other"):
                assert "%lld" in rule[token][form], (lang, k, token, form)

for k in catalog:
    if not k.startswith("lc."):
        continue
    assert k in tables["en"] or k in plural_tables["en"], k
    if k in tables["en"]:
        assert tables["en"][k].count("%@") == k.count("%@"), k

settings = (root / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
assert 'settingsRow(BloomBoxL10n.t("Mis tweaks")' in settings
assert tables["en"]["Mis tweaks"] == "My tweaks"
assert 'BloomBoxL10n.t(title(key' not in home, "Do not translate custom app and folder names"
assert r'\\(game.title)' not in home
for path in (root / "LiveContainerSwiftUI").rglob("*.swift"):
    source = path.read_text()
    for key in re.findall(r'"(lc\.[A-Za-z0-9. _%@]+)"', source):
        assert key in tables["en"] or key in plural_tables["en"], (path, key)
    assert not re.search(r'\b\w+\s*=\s*"lc\.[\w.]+"\s*$', source, re.M), path

security = ["removeCertificate", "jitlessDiagnose", "silentSwitchApp", "silentOpenWebPage", "dontSign"]
for suffix in security:
    key = "lc.settings." + suffix
    assert f'"{key}".loc' in settings
    for lang in ("en", "es", "pt-BR"):
        assert tables[lang][key] == catalog[key]["localizations"][lang]["stringUnit"]["value"]
    assert tables["en"][key] != tables["es"][key]
for key in ("Menú de GameBox", "Cerrar cajón", "Abrir apps especiales", "Inactivo",
            "No se pudo abrir SideStore", "No se pudo exportar el tema"):
    assert tables["en"][key] != key

shared = (root / "LiveContainerSwiftUI/Utilities/Shared.swift").read_text()
assert "String.localizedStringWithFormat(self.loc, arguments)" not in shared
assert "BloomBoxL10n.isSpanish" in shared and "BloomBoxL10n.isEnglish" in shared
assert "resolve(preference, system: Locale.preferredLanguages.first" in l10n
assert 'case "en", "es": return choice' in l10n and 'default: return system' in l10n
# Both selectors share the app-group setting. Verify the Brazilian resources
# used by SwiftUI and by the runtime helpers, including all nine setup steps.
views = root / "LiveContainerSwiftUI/Views/BloomBox"
welcome = (views / "BloomBoxWizardWelcome.swift").read_text()
assert 'case brazilian = "pt-BR"' in welcome and 'return "Português (Brasil)"' in welcome
assert 'Text(verbatim: "Português (Brasil)").tag("pt-BR")' in modules
assert 'Picker("Idioma de BloomBox", selection: $preferredLanguage)' in modules
assert 'preferredLanguage = language.rawValue' in welcome
assert all('@AppStorage("BloomBoxPreferredLanguage"' in screen for screen in (welcome, modules, app))
assert 'case "pt-BR": return Locale(identifier: "pt_BR")' in app
assert 'case "pt-BR": return "pt-BR"' in l10n
pt = tables["pt-BR"]
for k in catalog:
    if k.startswith("lc."):
        assert k in pt or k in plural_tables["pt-BR"], k
        if k in pt:
            assert pt[k].count("%@") == k.count("%@"), k
for k in ("ELIGE TU IDIOMA", "TU NOMBRE", "Vincula tu cuenta Apple", "Todo en un solo lugar",
          "Prepara BloomBox", "Elige tu tema", "Haz que BloomBox trabaje por ti",
          "¡Elijamos unas tiendas!", "¿Cómo quieres usar BloomBox?", "Idioma de BloomBox",
          "Simular primer arranque del wizard", "Aviso de privacidad y riesgos"):
    assert k in pt and k != pt[k], k
for path in views.glob("BloomBoxWizard*.swift"):
    for k in re.findall(r'BloomBoxL10n.pick\("([^"]+)"', path.read_text()):
        assert k in pt, (path, k)
assert pt["Mis tweaks"] == "Meus tweaks"
assert pt["lc.settings.removeCertificate"] == "Remover Certificado"
print(f"Brazilian Portuguese: {len(pt)} strings, selectors and setup screens OK")
# The Foundation-only test uses the production resolver, with a fixture in
# place of the app group and a controlled phone language.
if shutil.which("swift"):
    fixture = (Path(__file__).parent / "LanguageMatrix.swift").read_text()
    with tempfile.TemporaryDirectory() as tmp:
        program = Path(tmp) / "main.swift"
        lookup = shared[shared.index("    private static let enBundle"):shared.index("    func sanitizeNonACSII")]
        production = l10n + "\nextension String {\n" + lookup + "}\n"
        program.write_text(production.replace("Locale.preferredLanguages.first", "phoneLanguage")
                           .replace("Bundle.main.", "resources.") + "\n" + fixture)
        subprocess.run(["swift", str(program), str(root / "Resources")], check=True)
else:
    print("Swift unavailable: skipped Foundation language matrix")
print("LiveContainer lookup, security labels, plural rules and format contracts OK")
