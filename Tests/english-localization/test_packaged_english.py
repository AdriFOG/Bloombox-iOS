#!/usr/bin/env python3
"""Fail the build if English Localizable.strings was not shipped in the actual IPA."""
from pathlib import Path
import plistlib
import sys
import zipfile

ipa = Path(sys.argv[1])
assert ipa.exists(), f"IPA missing: {ipa}"
with zipfile.ZipFile(ipa) as archive:
    files = archive.namelist()
    matches = [
        name for name in files
        if name.startswith("Payload/") and
           name.endswith(".app/en.lproj/Localizable.strings")
    ]
    assert matches, "English localization missing from packaged app (en.lproj/Localizable.strings)"
    main = [path for path in matches if path.count("/") == 3]
    assert len(main) == 1, main
    root = main[0].removesuffix("en.lproj/Localizable.strings")
    for lang in ("en", "es"):
        plural = plistlib.loads(archive.read(root + lang + ".lproj/Localizable.stringsdict"))
        assert "lc.appList.appCounter %lld" in plural
        assert "lc.settings.moveDanglingFolderComplete %lld %lld" in plural
    data = archive.read(main[0])
    try:
        contents = plistlib.loads(data)
    except (ValueError, TypeError, UnicodeDecodeError):
        contents = data.decode("utf-8-sig")
    for key in ("Módulos", "Instalar app", "Temas", "Juegos", "Sugerencias", "Mis tweaks",
                "lc.settings.removeCertificate", "lc.settings.jitlessDiagnose",
                "lc.settings.silentSwitchApp", "lc.settings.silentOpenWebPage",
                "lc.settings.dontSign", "lc.webView.installAppDesc"):
        assert key in contents, f"English localization key not packaged: {key}"
    print(f"English localization packaged: {main[0]} ({len(data)} bytes)")
