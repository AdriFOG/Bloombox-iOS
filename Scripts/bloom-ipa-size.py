"""Report compression and redundancy without editing the IPA or extracting files."""
import collections
import hashlib
import pathlib
import sys
import zipfile
import zlib

def group(name):
    path = name.removeprefix("Payload/LiveContainer.app/")
    if "SideStore" in path or "sidestore" in path.lower():
        return "SideStore"
    if path.startswith(("Frameworks/BBPy.", "Frameworks/Python.", "PlugIns/BloomBari.appex/")):
        return "Bari panel + Python"
    if path.startswith("Frameworks/"):
        return "/".join(path.split("/")[:2])
    if path.startswith("PlugIns/"):
        return "/".join(path.split("/")[:2])
    if path.endswith((".png", ".gif", ".jpg", ".webp", ".car", ".jpeg", ".mp4")):
        return "Artwork"
    return path.split("/")[0] if "/" in path else "Other host files"

def report(ipa):
    packed, raw, individual = (collections.Counter() for _ in range(3))
    copies = collections.defaultdict(list)
    savings = metadata = 0
    with zipfile.ZipFile(ipa) as archive:
        for info in archive.infolist():
            if info.is_dir():
                continue
            name = info.filename
            payload = archive.read(info)
            bucket = group(name)
            packed[bucket] += info.compress_size
            raw[bucket] += info.file_size
            individual[name] += info.compress_size
            metadata += len(info.extra)
            if info.file_size >= 8192:
                copies[hashlib.sha256(payload).digest()].append(info)
            if info.compress_type == zipfile.ZIP_STORED:
                savings += max(0, info.file_size - len(zlib.compress(payload, 9)) + 6)
    print("IPA-BYTES", ipa.stat().st_size, "EXPANDED", sum(raw.values()))
    for name, size in packed.most_common(18):
        print("COMPONENT", size, raw[name], name)
    for name, size in individual.most_common(18):
        print("LARGE", size, name)
    repeated = sorted(((sum(x.compress_size for x in matches[1:]), [x.filename for x in matches])
                       for matches in copies.values() if len(matches) > 1), reverse=True)
    print("DUPLICATE-BYTES", sum(n for n, _ in repeated), "STORED-SAVING", savings, "EXTRA", metadata)
    for size, names in repeated[:8]:
        print("REPEATED", size, len(names), names[:2])

if __name__ == "__main__":
    report(pathlib.Path(sys.argv[1]))
