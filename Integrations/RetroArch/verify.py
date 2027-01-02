# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate on an isolated copy, or explicitly install into a clean source checkout."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent
PIN = "95cdf26ee2051e2f49c7f9c5770f8938b453000e"
METAL = "gfx/drivers/metal.m"


def run(*args, cwd=ROOT):
    return subprocess.run(args, cwd=cwd, check=True, stdout=subprocess.PIPE).stdout


def check_sources(folder):
    if run("git", "rev-parse", "HEAD", cwd=folder).decode().strip() != PIN:
        raise SystemExit("Wrong RetroArch revision. Use " + PIN)
    if run("git", "status", "--porcelain", cwd=folder):
        raise SystemExit("Use a clean, dedicated checkout")
    if run("git", "rev-parse", "--show-toplevel", cwd=folder).decode().strip() != str(folder):
        raise SystemExit("Pass the checkout root")


def install(folder, patches, headers):
    for header in headers:
        target = folder / "gfx/drivers" / header
        if target.exists() or target.is_symlink():
            raise SystemExit(f"Refusing to replace {target}")
    for patch in patches:
        args = ["git", "apply", "--whitespace=error-all"]
        run(*args, "--check", ROOT / patch, cwd=folder)
        run(*args, ROOT / patch, cwd=folder)
    for header in headers:
        shutil.copyfile(ROOT / header, folder / "gfx/drivers" / header)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--apply", action="store_true", help="also patch the supplied clean sources")
    parser.add_argument("--vt", action="store_true", help="include optional offscreen VideoToolbox probe")
    parser.add_argument("--apple", action="store_true", help="type-check headers using the iPhoneOS SDK")
    opts = parser.parse_args()
    src = opts.checkout.resolve()
    check_sources(src)
    files = [METAL]
    patches = ["metal.patch"]
    headers = ["bm_present.h", "bm_stats.h"]
    if opts.vt:
        files.extend(["gfx/video_driver.c", "gfx/video_driver.h"])
        patches.append("vt.patch")
        headers.extend(["bm_color.h", "bm_vt.h"])
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp)
        run("git", "init", "-q", cwd=copy)
        for path in files:
            (copy/path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src/path, copy/path)
        install(copy, patches, headers)
        source = (copy/METAL).read_text()
        assert source.count("[drawable present]") == (src/METAL).read_text().count("[drawable present]")
        assert source.index("bmra_attach(context") < source.index("[drawable present]")
        assert "video_info->frame_repeat || video_info->current_subframe" in source
        assert "bmra_label(_context" in source and "video_info->statistics_show" in source
        assert "metal_presented_at," in source and "bmStats, nil" in source
        assert "BM_GENERATED" not in source
        assert "griffin_objc.m in Sources" in (src/"pkg/apple/RetroArch_iOS13.xcodeproj/project.pbxproj").read_text()
        assert 'gfx/drivers/metal.m"' in (src/"griffin/griffin_objc.m").read_text()
        assert '"statistics_show"' in (src/"settings/settings_def_notification_views.h").read_text()
        assert "DEFAULT_STATISTICS_SHOW false" in (src/"config.def.h").read_text()
        assert "MENU_ENUM_LABEL_STATISTICS_SHOW" in (src/"menu/menu_displaylist.c").read_text()
        assert "video_info->statistics_show" in (src/"gfx/video_driver.c").read_text()
        if opts.vt:
            assert source.index("[p take:frame") < source.index("metal_main_view_update_frame(_frameView, frame")
            assert "video_info->bm_vrr" in source and "video_info->bm_vrr" in (copy/files[1]).read_text()
            assert "bmra_cancel(_context->bmStats)" in source
            assert 'containsObject:@"-BloomMetalVT"' in source
            assert "BM_GENERATED" not in (copy/"gfx/drivers/bm_vt.h").read_text()
            print("PASS: separate VT diagnostic before upload, opt-in, VRR snapshot, no presentation")
        print("PASS: clean pin, iOS source entry, Metal stats patch, stock present preserved")
        shutil.copyfile(ROOT/"test.c", copy/"test.c")
        run("cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pedantic",
            *(["-DTEST_VT"] if opts.vt else []), "-I", copy/"gfx/drivers", copy/"test.c", "-lm", "-o", copy/"test", cwd=copy)
        print(run(copy/"test", cwd=copy).decode().strip())
        if opts.apple:
            shutil.copyfile(ROOT/"apple_check.m", copy/"apple_check.m")
            run("xcrun", "--sdk", "iphoneos", "clang", "-fsyntax-only", "-fobjc-arc",
                "-fblocks", "-target", "arm64-apple-ios13.0", "-Werror=unguarded-availability-new",
                *(["-DBMRA_VT"] if opts.vt else []), "-I", copy/"gfx/drivers",
                copy/"apple_check.m", cwd=copy)
            print("PASS: iPhoneOS header check")
    if opts.apply:
        check_sources(src)
        install(src, patches, headers)
        print("Applied to", src)


if __name__ == "__main__":
    main()
