"""Generate only small synthetic, non-executable data. No network or external game assets."""
from pathlib import Path
from ctypes import CDLL, c_void_p, c_int, c_char_p, c_longlong, c_size_t
from ctypes.util import find_library
from struct import pack
from subprocess import run
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
from zlib import crc32
import sys

root = Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)
files = {"RPG_RT.ldb": b"database", "RPG_RT.lmt": b"map", "Music/intro.mid": b"music"}

def zipped(name, entries):
    with ZipFile(root / name, "w", ZIP_DEFLATED) as writer:
        for path, data in entries.items():
            writer.writestr(path, data)

zipped("flat.zip", files)
zipped("nested.zip", {"Demo/" + name: data for name, data in files.items()})
zipped("apps.zip", {"A/Test.ipa": b"ipa", "B/Test.tipa": b"tipa", "Test.apk": b"apk",
                    "ignored.txt": b"ignore", "more.zip": (root / "flat.zip").read_bytes()})
zipped("one.zip", {"Test.ipa": b"ipa", "__MACOSX/._Test.ipa": b"metadata"})
zipped("apk.zip", {"Android/Test.apk": b"apk"})
zipped("nested-only.zip", {"inner.zip": (root / "one.zip").read_bytes()})
zipped("empty-wrapper.zip", {"Demo/": b"", "Demo/one": b"1", "Demo/empty/": b""})
zipped("duplicate.zip", {"Game.sfc": b"1", "game.SFC": b"2"})
for index, path in enumerate(["../other", "/root", "A/../../other", "C:/data", "a//b", "folder\\game", "./other"]):
    zipped("bad%d.zip" % index, {"normal": b"before", path: b"no"})
for name, mode in [("link", 0o120777), ("device", 0o020600), ("fifo", 0o010600)]:
    entry = ZipInfo("special")
    entry.create_system = 3
    entry.external_attr = mode << 16
    zipped(name + ".zip", {entry: b"target"})
(root / "plain").write_bytes(b"fixture")
run(["zip", "-q", "-P", "fixture", "encrypted.zip", "plain"], cwd=root, check=True)
(root / "broken.zip").write_bytes((root / "flat.zip").read_bytes()[:-16])

# Write a tiny 7z using the system libarchive writer.
lib = CDLL(find_library("archive"))
def api(name, result, *args):
    fn = getattr(lib, "archive_" + name)
    fn.argtypes, fn.restype = args, result
    return fn

a = api("write_new", c_void_p)()
assert api("write_set_format_7zip", c_int, c_void_p)(a) == 0
assert api("write_open_filename", c_int, c_void_p, c_char_p)(a, bytes(root / "flat.7z")) == 0
for path, data in files.items():
    entry = api("entry_new", c_void_p)()
    api("entry_set_pathname", None, c_void_p, c_char_p)(entry, path.encode())
    api("entry_set_size", None, c_void_p, c_longlong)(entry, len(data))
    api("entry_set_mode", None, c_void_p, c_int)(entry, 0o100600)
    assert api("write_header", c_int, c_void_p, c_void_p)(a, entry) == 0
    assert api("write_data", c_size_t, c_void_p, c_char_p, c_size_t)(a, data, len(data)) == len(data)
    api("entry_free", None, c_void_p)(entry)
assert api("write_close", c_int, c_void_p)(a) == 0
api("write_free", c_int, c_void_p)(a)

# A minimal RAR4 with stored entries, Unix regular-file mode and CRCs.
def block(kind, flags, payload=b""):
    header = pack("<BHH", kind, flags, len(payload) + 7) + payload
    return pack("<H", crc32(header) & 65535) + header

rar = b"Rar!\x1a\x07\x00" + block(0x73, 0, bytes(6))
for path, data in files.items():
    name = path.encode()
    fields = pack("<IIBIIBBHI", len(data), len(data), 3, crc32(data), 0, 20, 0x30, len(name), 0o100600)
    rar += block(0x74, 0x8000, fields + name) + data
(root / "flat.rar").write_bytes(rar + block(0x7b, 0x4000))
(root / "broken.rar").write_bytes(rar[:-2])
(root / "broken.7z").write_bytes((root / "flat.7z").read_bytes()[:-8])
(root / "missing-end.rar").write_bytes(rar)

# RAR5 stored records using the public RAR5 file format.
def vint(n):
    return bytes([n]) if n < 128 else bytes([128 | (n & 127)]) + vint(n >> 7)

def rar5header(fields):
    header = vint(len(fields)) + fields
    return pack("<I", crc32(header)) + header

archive = b"Rar!\x1a\x07\x01\x00" + rar5header(bytes([1, 0, 0]))
for path, data in files.items():
    name = path.encode()
    record = bytes([2, 2, len(data), 4, len(data)]) + vint(0o100600) + pack("<I", crc32(data))
    archive += rar5header(record + bytes([0, 1, len(name)]) + name) + data
(root / "version5.rar").write_bytes(archive + rar5header(bytes([5, 4, 0])))
