# SPDX-License-Identifier: GPL-3.0-or-later
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tarfile
import zipfile
from prepare import APP_NAME, APP_ID, KIT, PINS, RA, ER, run

OUT = Path("out")
CORE = "easyrpg.libretro"
KEY = "BloomMetalVT"
SETTINGS = {
    "PreferenceSpecifiers": [
        {"Type": "PSGroupSpecifier", "Title": "BloomMetal · Diagnóstico",
         "FooterText": "Solo con Estadísticas activadas en RetroArch. Procesa tres imágenes locales. No presenta intermedios. Reinicia la app después del cambio."},
        {"Type": "PSToggleSwitchSpecifier", "Title": "Prueba VT fuera de pantalla",
         "Key": KEY, "DefaultValue": False},
    ]
}


def data(path):
    return plistlib.loads(path.read_bytes())


def identity(app):
    d = data(app/"Info.plist")
    assert d["CFBundleIdentifier"] == APP_ID
    assert d["CFBundleDisplayName"] == APP_NAME
    assert not any(d.get(k) for k in ["CFBundleURLTypes", "NSUbiquitousContainers"])
    assert not (app/"PlugIns").exists()
    assert not list(app.rglob("*.mobileprovision"))


def bundle(app):
    identity(app)
    settings = app/"Settings.bundle"
    settings.mkdir()
    (settings/"Root.plist").write_bytes(plistlib.dumps(SETTINGS))
    item = data(settings/"Root.plist")["PreferenceSpecifiers"][1]
    assert item["DefaultValue"] is False and item["Key"] == KEY
    assert 'boolForKey:@"'+KEY+'"' in (RA/"gfx/drivers/metal.m").read_text()
    for suffix, kind, origin in [("dsp","audio","libretro-common/audio/dsp_filters"),
                                 ("filt","video","gfx/video_filters")]:
        folder = app/"filters"/kind
        folder.mkdir(parents=True, exist_ok=True)
        for src in (RA/origin).glob("*."+suffix):
            shutil.copyfile(src, folder/src.name)
    fw = app/"Frameworks"/(CORE+".framework")
    fw.mkdir(parents=True)
    tmpl = (RA/"pkg/apple/iOS/fw.tmpl").read_text()
    for field, value in [("%CORE%", CORE), ("%BUNDLE%", CORE), ("%IDENTIFIER%", APP_ID+".core"), ("%OSVER%", "16.0")]:
        tmpl = tmpl.replace(field, value)
    (fw/"Info.plist").write_text(tmpl)
    assert data(fw/"Info.plist")["CFBundleExecutable"] == CORE
    legal = app/"Licenses"
    legal.mkdir()
    notices = [RA/"COPYING", ER/"COPYING", ER/"lib/liblcf/COPYING", ER/"src/external/dr_wav.h",
               ER/"builds/libretro/libretro-common/rthreads/rthreads.c", KIT/"BUILD.md"]
    notices += [ER/"resources"/p for p in ["wenquanyi/doc/COPYING","ttyp0/LICENSE","shinonome/korean/COPYING"]]
    notices += [Path("deps")/p for p in ["icu/LICENSE","fmt/LICENSE","inih/LICENSE.txt","json/LICENSE.MIT",
                "mpg/COPYING","ogg/COPYING","pixman/COPYING","png/LICENSE","speex/COPYING","vorbis/COPYING"]]
    for i, src in enumerate(notices):
        shutil.copyfile(src, legal/f"{i:02d}-{src.parent.name}-{src.name}.txt")
    (legal/"Versions.json").write_text(json.dumps({str(k):v for k,v in PINS.items()},indent=2))
    with zipfile.ZipFile(app/"assets.zip") as z:
        assert "info/easyrpg_libretro.info" in z.namelist()
        (legal/"Assets.txt").write_bytes(z.read("assets/COPYING"))
    return fw/CORE


def sources():
    # Snapshot the exact patched inputs, scripts and original dependency archives.
    # Strip VCS state, caches, device provisioning material and unused binary frameworks.
    def allowed(info):
        p = Path(info.name)
        if (any(c in {".git","__pycache__","MoltenVK.xcframework"} for c in p.parts)
                or p.suffix in {".p12",".p8",".key",".mobileprovision"}):
            return None
        if info.issym() and (Path(info.linkname).is_absolute() or ".." in Path(info.linkname).parts):
            raise ValueError(f"Check source link {p}")
        return info
    with tarfile.open(OUT/"BM-sources.tar.gz", "w:gz", compresslevel=3) as archive:
        for p in [KIT, RA, ER, *Path("deps").glob("*.src")]:
            archive.add(p, "kit" if p == KIT else str(p), filter=allowed)
        archive.add(OUT/"manifest.txt","manifest.txt")


def package():
    app = Path("Payload/RetroArch.app")
    shutil.copytree("DD/Build/Products/Release-iphoneos/RetroArch.app", app)
    core = bundle(app)
    shutil.copy2("build/er/easyrpg_libretro.dylib",core)
    run("install_name_tool", "-id", "@rpath/"+CORE+".framework/"+CORE, core)
    binary = app/data(app/"Info.plist")["CFBundleExecutable"]
    for item in [binary,core]:
        assert subprocess.check_output(["lipo","-archs",item]).decode().strip() == "arm64"
        assert "platform IOS" in subprocess.check_output(["xcrun","vtool","-show-build",item]).decode()
        if subprocess.run(["codesign","-d",item], capture_output=True).returncode == 0:
            run("codesign","--remove-signature",item)
        assert subprocess.run(["codesign","-d",item],capture_output=True).returncode != 0
        item.chmod(0o755)
        run("otool","-L",item)
    assert "_retro_load_game" in subprocess.check_output(["nm","-gU",core]).decode()
    assert b"BloomMetal FPS" in binary.read_bytes() and KEY.encode() in binary.read_bytes()
    for line in subprocess.check_output(["otool","-L",core]).decode().splitlines()[2:]:
        assert line.strip().startswith(("/usr/lib/","/System/Library/")),line
    for folder in list(app.rglob("_CodeSignature")):
        shutil.rmtree(folder)
    assert not list(app.rglob("*.dylib"))
    assert list(app.rglob("*.framework")) == [core.parent]
    assert not any(p.suffix.lower() in {".ipa",".ldb",".lmu",".lsd",".key",".p8",".p12",".mobileprovision"} for p in app.rglob("*"))
    ipa = OUT/"BM-RPG-Lab.ipa"
    run("zip","-qry",ipa,"Payload")
    with zipfile.ZipFile(ipa) as z:
        assert z.testzip() is None
        assert str(core) in z.namelist() and str(app/"Settings.bundle/Root.plist") in z.namelist()
    print("Verified unsigned arm64 iOS app, VT setting and EasyRPG framework")


if __name__ == "__main__":
    if sys.argv[1] == "sources":
        sources()
    elif sys.argv[1] == "app":
        package()
    else:
        raise SystemExit(2)
