# SPDX-License-Identifier: GPL-3.0-or-later
"""Build inputs for the standalone iOS diagnostic target only."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import zipfile

KIT = Path(__file__).resolve().parent
RA = Path("upstream")
ER = Path("er")
APP_ID = "org.adrifog.bloommetal.easyrpg.test"
APP_NAME = "BM RPG Lab"
PINS = {
    RA: ("libretro/RetroArch", "95cdf26ee2051e2f49c7f9c5770f8938b453000e"),
    ER: ("libretro/easyrpg-libretro", "53418cc07b91be86fe260beebabc4c688b7e77bc"),
    ER/"lib/liblcf": ("EasyRPG/liblcf", "2df84eb9dc9ce239dc0627763f7e4c92e9a2aabb"),
    ER/"builds/libretro/libretro-common": ("libretro/libretro-common", "ae22debd425c33fe355ac2e51d9a140d7e8b3fa6"),
    ER/"builds/libretro/buildscripts": ("EasyRPG/buildscripts", "5b0a7bc1e16c5eb3c06ff14c63b6aef9293df3fb"),
}


def run(*args):
    subprocess.run(args, check=True)


def checkout(folder):
    name, sha = PINS[folder]
    if not (folder/".git").exists():
        run("git", "init", "-q", folder)
        run("git", "-C", folder, "fetch", "--depth=1", "--no-tags",
            "https://github.com/" + name + ".git", sha)
        run("git", "-C", folder, "checkout", "-q", "--detach", "FETCH_HEAD")
    head = subprocess.check_output(["git", "-C", folder, "rev-parse", "HEAD"]).decode().strip()
    if head != sha:
        raise ValueError(f"wrong revision for {name}")
    run("git", "-C", folder, "diff", "--exit-code", "--ignore-submodules", "HEAD", "--")


def deps(line):
    name, url, digest = line.split()
    path = Path("deps")/(name+".src")
    if not path.exists():
        run("curl", "-fsSL", "--proto", "=https", "--retry", "3", "--max-time", "180", url, "-o", path)
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Invalid source digest for {name}")
    source = path.with_suffix("")
    source.mkdir()
    run("tar", "-xf", path, "--strip-components=1", "-C", source)


def replace(path, old, new):
    s = path.read_text()
    if s.count(old) != 1:
        raise ValueError(f"unexpected layout {path}: {old}")
    path.write_text(s.replace(old, new))


def ios():
    # 2026-12-27: separate identity and local assets. No shared capabilities.
    apple = RA/"pkg/apple"
    info = apple/"iOS/Info.plist"
    d = plistlib.loads(info.read_bytes())
    d.update(CFBundleDisplayName=APP_NAME, CFBundleName=APP_NAME, UIFileSharingEnabled=True)
    for key in ["CFBundleURLTypes", "NSUbiquitousContainers", "UTExportedTypeDeclarations",
                "UTImportedTypeDeclarations", "CFBundleDocumentTypes"]:
        d.pop(key, None)
    info.write_bytes(plistlib.dumps(d))
    proj = apple/"RetroArch_iOS13.xcodeproj/project.pbxproj"
    for row in ("9292D6F528F549D500E47A75 /* Embed Foundation Extensions */,",
                "9292D6F028F549D200E47A75 /* PBXTargetDependency */,"):
        replace(proj, "\t\t\t\t"+row+"\n", "")
    # Package only the newly built core ourselves. Do not run upstream's
    # online content updater, MoltenVK copy, signing or App Store script.
    replace(proj, "\t\t\t\t9204BE271D319EF300BD49DB /* ShellScript */,\n", "")
    replace(apple/"BaseConfig.xcconfig", "OTHER_CFLAGS = $(inherited) -DHAVE_VULKAN\n",
            "// BM RPG Lab 2026-12-27: no Vulkan or prebuilt MoltenVK.\n")
    replace(RA/"configuration.c", "VIDEO_DEFAULT_DRIVER = VIDEO_GL;\n#else\n"
            "static const enum video_driver_enum VIDEO_DEFAULT_DRIVER = VIDEO_METAL;",
            "VIDEO_DEFAULT_DRIVER = VIDEO_METAL; /* BM RPG Lab 2026-12-27 */\n#else\n"
            "static const enum video_driver_enum VIDEO_DEFAULT_DRIVER = VIDEO_METAL;")
    # Pin the in-tree assets.zip. Never download a moving assets bundle.
    with zipfile.ZipFile(apple/"assets.zip") as assets:
        assert "overlays/gamepads/flat/retropad.cfg" in assets.namelist()
        assert "info/easyrpg_libretro.info" in assets.namelist()
    assert 'boolForKey:@"BloomMetalVT"' in (RA/"gfx/drivers/metal.m").read_text()
    assert "HAVE_METAL" in (apple/"BaseConfig.xcconfig").read_text()


def main():
    Path("deps").mkdir(exist_ok=True)
    with ThreadPoolExecutor(4) as pool:
        downloads = list(pool.submit(deps, line) for line in (KIT/"deps.lock").read_text().splitlines())
        checkout(RA)
        checkout(ER)
        for sub in list(PINS)[2:]:
            checkout(sub)
        for result in downloads:
            result.result()
    run(sys.executable, KIT/"verify.py", "--vt", "--apple", "--apply", RA)
    ios()


if __name__ == "__main__":
    main()
