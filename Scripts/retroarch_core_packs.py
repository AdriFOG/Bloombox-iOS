"""Prepare one vetted iOS libretro core for an ordinary RetroArch Xcode build.

Offline only. Does not install, sign, edit a signed bundle, or run a core.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import sys

PACKS = {
    "easyrpg": ("EasyRPG", ("RPG Maker 2000/2003",), "easyrpg"),
    "nds": ("melonDS DS", ("Nintendo DS",), "melondsds"),
    "snes": ("bsnes", ("SNES",), "bsnes"),
    "nes": ("FCEUmm", ("NES",), "fceumm"),
    "gba": ("mGBA", ("Game Boy Advance",), "mgba"),
    "gb-gbc": ("Gambatte", ("Game Boy", "Game Boy Color"), "gambatte"),
    "n64": ("Mupen64Plus-Next", ("Nintendo 64",), "mupen64plus_next"),
}
MAX_CORE = 64 * 1024 * 1024


def verify_ios_dylib(data):
    """Require a thin iOS device arm64 Mach-O dylib, not simulator or macOS."""
    if len(data) < 32:
        raise ValueError("Truncated Mach-O")
    magic, cpu, _, kind, ncmds, size, _, _ = struct.unpack_from("<8I", data)
    if (magic, cpu, kind) != (0xfeedfacf, 0x0100000c, 6):
        raise ValueError("Expected a thin arm64 Mach-O dylib")
    if ncmds < 1 or not 8 <= size <= min(65536, len(data) - 32):
        raise ValueError("Invalid Mach-O command table")
    end = 32 + size
    cursor = 32
    platforms = []
    for _ in range(ncmds):
        if cursor + 8 > end:
            raise ValueError("Truncated load command")
        command, length = struct.unpack_from("<II", data, cursor)
        if length < 8 or length % 8 or cursor + length > end:
            raise ValueError("Invalid load command")
        if command == 0x32 and length >= 24:  # LC_BUILD_VERSION
            platforms.append(struct.unpack_from("<I", data, cursor + 8)[0])
        elif command in (0x24, 0x25, 0x2f, 0x30) and length == 16:
            # Legacy version commands: an arm64 iOS simulator needs LC_BUILD_VERSION.
            platforms.append(2 if command == 0x25 else -1)
        cursor += length
    if cursor != end or platforms != [2]:
        raise ValueError("Expected exactly one iOS device platform command")


def stage(pack, source, expected_sha, checkout):
    if pack not in PACKS or re.fullmatch(r"[0-9a-f]{64}", expected_sha) is None:
        raise ValueError("Unknown pack or missing trusted SHA-256")
    _, systems, slug = PACKS[pack]
    source = Path(source)
    if (source.name not in (f"{slug}_libretro.dylib", f"{slug}_libretro_ios.dylib")
            or source.is_symlink() or not source.is_file()):
        raise ValueError(f"Expected the {slug} core from a reviewed build")
    with source.open("rb") as stream:
        data = stream.read(MAX_CORE + 1)
    if not data or len(data) > MAX_CORE or hashlib.sha256(data).hexdigest() != expected_sha:
        raise ValueError("Core size or SHA-256 did not match")
    verify_ios_dylib(data)

    checkout = Path(checkout).resolve(strict=True)
    apple = checkout / "pkg/apple"
    project = apple / "RetroArch_iOS13.xcodeproj/project.pbxproj"
    ios = apple / "iOS"
    modules = ios / "modules"
    for expected in (apple, project, ios, modules):
        if expected.resolve() != expected:
            raise ValueError("Expected real paths in the RetroArch checkout")
    if not project.is_file() or not ios.is_dir():
        raise ValueError("Use a dedicated libretro/RetroArch iOS checkout")
    if modules.exists() and (not modules.is_dir() or any(
            p.name != ".gitkeep" or p.is_symlink() or not p.is_file() for p in modules.iterdir())):
        raise ValueError("Modules must be empty; use a fresh checkout per pack")
    modules.mkdir(exist_ok=True)
    # Preserve the upstream module name. Xcode will embed and sign it normally.
    with (modules / source.name).open("xb") as target:
        target.write(data)
    return {"pack": pack, "systems": systems, "module": source.name, "sha256": expected_sha,
            "bytes": len(data), "state": "staged-not-signed-not-tested"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("list", help="List the supported build profiles")
    prepare = sub.add_parser("stage", help="Stage one build input in a clean RetroArch checkout")
    prepare.add_argument("pack", choices=PACKS)
    prepare.add_argument("core")
    prepare.add_argument("--sha256", required=True, help="Expected digest from a separately reviewed source")
    prepare.add_argument("--retroarch", required=True, help="Dedicated upstream Xcode checkout")
    args = parser.parse_args()
    try:
        data = (PACKS if args.action == "list" else
                stage(args.pack, args.core, args.sha256, args.retroarch))
        print(json.dumps(data, ensure_ascii=False, indent=2))
    except (ValueError, OSError) as error:
        sys.exit(f"BLOCKED: {error}")


if __name__ == "__main__":
    main()
