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
    opts = parser.parse_args()
    src = opts.checkout.resolve()
    check_sources(src)
    files = [METAL]
    patches = ["metal.patch"]
    headers = ["bm_present.h", "bm_stats.h"]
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
        print("PASS: clean pin, iOS source entry, Metal stats patch, stock present preserved")
        shutil.copyfile(ROOT/"test.c", copy/"test.c")
        run("cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pedantic",
            "-I", copy/"gfx/drivers", copy/"test.c", "-lm", "-o", copy/"test", cwd=copy)
        print(run(copy/"test", cwd=copy).decode().strip())
    if opts.apply:
        check_sources(src)
        install(src, patches, headers)
        print("Applied to", src)


if __name__ == "__main__":
    main()
