"""Stage or inspect only the experimental target. Run with python3 -IB."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import struct
import sys
import zipfile

ROOT = Path(__file__).resolve().parent
APP = "Payload/BloomRuntime.app/"
ID = "com.adrifog.bloomruntime.experimental"
STD = """_apple_support abc codecs io keyword operator reprlib types enum functools copyreg
_collections_abc linecache encodings/__init__ encodings/aliases encodings/utf_8
encodings/ascii encodings/latin_1 json/__init__ json/decoder json/encoder json/scanner
re/__init__ re/_casefix re/_compiler re/_constants re/_parser collections/__init__""".split()
FW = "Frameworks/Python.framework/"
CAT = "BloomRuntime/bloomruntime_catalog/"
FILES = {"BloomRuntime/lib/python3.13/" + m + ".py": "Lib/" + m + ".py" for m in STD}
FILES["CPython-LICENSE.txt"] = "LICENSE"
LOCAL = {CAT + f: ROOT / "bloomruntime_catalog" / f for f in ("__init__.py", "public.json")}
LOCAL.update({"BloomBox-LICENSE.txt": ROOT.parents[1] / "LICENSE",
              "AdditionalTerms.md": ROOT.parents[1] / "LICENSE-ADDITIONAL-TERMS.md",
              "Attribution.txt": ROOT / "Attribution.txt"})


def stage(source, app, platform):
    for name, path in {**LOCAL, **{k: source / v for k, v in FILES.items()}}.items():
        assert path.is_file() and not path.is_symlink()
        target = app / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, target)
    # CPython's mobile make target substitutes the *build* interpreter's patch
    # version. Keep the upstream credits, but describe the actual target.
    plist = app / FW / "Info.plist"
    if plist.is_file():
        framework = plistlib.loads(plist.read_bytes())
        assert framework["CFBundleShortVersionString"] == "3.13"
        _, separator, credits = framework["CFBundleLongVersionString"].partition(",")
        assert separator and "Python Software Foundation" in credits
        framework["CFBundleLongVersionString"] = "3.13.18," + credits
        framework["CFBundleSupportedPlatforms"] = [platform]
        plist.write_bytes(plistlib.dumps(framework))
    info = dict(CFBundleDisplayName="BR Experimental", CFBundleName="BloomRuntime",
                CFBundleVersion=os.environ.get("GITHUB_RUN_NUMBER", "1"),
                CFBundleShortVersionString="0.1.0", CFBundleIdentifier=ID,
                CFBundleExecutable="BloomRuntimeDev", CFBundlePackageType="APPL",
                CFBundleSupportedPlatforms=[platform], CFBundleDevelopmentRegion="es",
                CFBundleInfoDictionaryVersion="6.0", MinimumOSVersion="16.0",
                LSRequiresIPhoneOS=True, UIDeviceFamily=[1, 2], UILaunchScreen={},
                UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes": False,
                                            "UISceneConfigurations": {}},
                BloomRuntimeBuildCommit=os.environ.get("GITHUB_SHA", "local"))
    (app / "Info.plist").write_bytes(plistlib.dumps(info))


def verify(ipa, commit, source=None):
    with zipfile.ZipFile(ipa) as archive:
        assert archive.testzip() is None
        names = [f.filename for f in archive.infolist() if not f.is_dir()]
        assert len(names) == len(set(names))
        expected = set(LOCAL) | set(FILES) | {"Info.plist", "BloomRuntimeDev", FW+"Python", FW+"Info.plist"}
        assert set(names) == {APP + n for n in expected}
        assert all(f.external_attr >> 28 != 10 for f in archive.infolist())
        assert "BloomRuntime/lib/python3.13/_apple_support.py" in FILES
        for name, path in LOCAL.items():
            assert archive.read(APP + name) == path.read_bytes()
        if source:
            for name, path in FILES.items():
                assert archive.read(APP + name) == (source / path).read_bytes()
        app = plistlib.loads(archive.read(APP + "Info.plist"))
        assert app["CFBundleIdentifier"] == ID and app["BloomRuntimeBuildCommit"] == commit
        assert app["CFBundleDisplayName"] == "BR Experimental" and app["MinimumOSVersion"] == "16.0"
        assert app["CFBundleSupportedPlatforms"] == ["iPhoneOS"] and app["CFBundlePackageType"] == "APPL"
        assert app["CFBundleExecutable"] == "BloomRuntimeDev"
        framework = plistlib.loads(archive.read(APP + FW + "Info.plist"))
        assert framework["CFBundleExecutable"] == "Python" and framework["CFBundlePackageType"] == "FMWK"
        assert framework["CFBundleShortVersionString"] == "3.13"
        assert framework["CFBundleLongVersionString"].startswith("3.13.18,")
        assert framework["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
        assert framework["MinimumOSVersion"] == "16.0"
        for name, kind in (("BloomRuntimeDev", 2), (FW + "Python", 6)):
            data = archive.read(APP + name)
            magic, cpu, _, filetype, count = struct.unpack_from("<5I", data)
            assert (magic, cpu, filetype) == (0xfeedfacf, 0x100000c, kind)
            offset = 32
            platforms = []
            for _ in range(count):
                command, size = struct.unpack_from("<II", data, offset)
                if command == 0x32:
                    platforms.append(struct.unpack_from("<I", data, offset+8)[0])
                assert command != 0x1d, "unexpected code signature"
                offset += size
            assert platforms == [2], platforms
            assert b"@rpath/Python.framework/Python" in data
            if kind == 6:
                assert b"_Py_InitializeFromConfig" in data and b"3.13.18" in data
        print("PASS ZIP, inventory, arm64 iOS, unsigned, metadata, CPython 3.13.18", commit)
        print(ipa.stat().st_size, hashlib.sha256(ipa.read_bytes()).hexdigest())


def snapshot(file):
    raw = file.read_bytes()
    assert hashlib.sha256(raw).hexdigest() == "a5f001998ca82f54617da6c2306e15948df021dedde97d91ced7726e8988c56e"
    apps = json.loads(raw)["apps"]
    rows = []
    for i, key in enumerate(("com.willfaust.madeora", "dev.linuxrunner.app", "com.stremio.pal"), 1):
        row, = [a for a in apps if a["bundleIdentifier"] == key]
        version = row["versions"][0]
        rows.append(dict(id="public" + str(i), title=row["name"], version=version["version"], date=version["date"]))
    assert rows == json.loads((LOCAL[CAT+"public.json"]).read_bytes())
    print("PASS three metadata records match publisher snapshot")


if __name__ == "__main__":
    if sys.flags.optimize:
        raise SystemExit("Checks require assertions")
    match sys.argv[1:]:
        case ["stage", source, app, platform]:
            stage(Path(source), Path(app), platform)
        case ["verify", ipa, commit, *paths]:
            verify(Path(ipa), commit, Path(paths[0]) if paths else None)
        case ["snapshot", path]:
            snapshot(Path(path))
        case _:
            raise SystemExit("Expected stage, verify or snapshot")
