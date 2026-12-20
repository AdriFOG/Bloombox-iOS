"""Exercise the real parser with inert binary headers, never executable test content."""
import gzip, io, lzma, os, pathlib, plistlib, shutil, struct, subprocess, sys, tarfile, tempfile

root = pathlib.Path(__file__).resolve().parents[2]
views = root / "LiveContainerSwiftUI/Views"
inspector = views / "BloomBox/BloomDebInspector.swift"
manager = (views / "BloomBoxMyTweaksView.swift").read_text()
assert 'BloomDebImportButton(catalogue: catalog.entries, didKeep: reload)' in manager
entry = manager.split("private struct BloomDebImportButton:", 1)[1].split("private struct BloomBoxMyTweakDetail:", 1)[0]
for required in ['.fileImporter(', 'BloomDebInspector.inspect(file)', 'keepReviewed(package, name: chosen', 'disabled(chosen.isEmpty)']:
    assert required in entry
for forbidden in ['signTweaks','LCParseMachO','LCPatch', 'Process(', 'dlopen(', 'archive_read_extract', 'tweakPath', 'support_filter_all']:
    assert forbidden not in entry + inspector.read_text()

def tar(entries):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as tarfile_out:
        for entry in entries:
            name, contents, *kind = entry
            item = tarfile.TarInfo(name)
            if kind:
                item.type = kind[0]
                if item.type in [tarfile.SYMTYPE,tarfile.LNKTYPE]:
                    item.linkname = "../escape"
            item.size = len(contents)
            tarfile_out.addfile(item, io.BytesIO(contents))
    return buf.getvalue()

def member(name, data):
    header = f"{name:<16}{0:<12}{0:<6}{0:<6}{100644:<8}{len(data):<10}" + "\x60\n"
    assert len(header) == 60
    return header.encode() + data + (b"\n" if len(data)%2 else b"")

def sample():
    # Only metadata to exercise thin iOS arm64 checks. No instructions.
    build = struct.pack("<6I", 0x32,24,2,0,0,0)
    version = struct.pack("<6I", 0xd,32,24,0,0,0) + b"Test\0\0\0\0"
    text = struct.pack("<II16s4Q4I", 0x19,72,b"__TEXT",0,160,0,160,5,5,0,0)
    return struct.pack("<8I", 0xfeedfacf,0x0100000c,0,6,3,128,0,0) + build + version + text

binary = sample()
manifest = b"Package: org.example.demo\nVersion: 1.0\nArchitecture: iphoneos-arm64\nDepends: Example\n"
path = "./var/jb/Library/MobileSubstrate/DynamicLibraries/"
framework = "Library/Frameworks/Test.framework/"
payload = [(path + "Test.dylib", binary)]
def package(entries=payload, architecture=manifest, add_control=(), extension=".gz"):
    encode = {".gz":gzip.compress, ".xz":lzma.compress, "":lambda data:data}[extension]
    control = tar([("./control", architecture), *add_control])
    return (b"!<arch>\n" + member("debian-binary", b"2.0\n") +
            member("control.tar"+extension, encode(control)) + member("data.tar"+extension, encode(tar(entries))))

with tempfile.TemporaryDirectory() as tmp:
    folder = pathlib.Path(tmp)
    def write(name, data): (folder/(name+".deb")).write_bytes(data)
    write("good-gz", package(payload+[(path+"Test.plist",plistlib.dumps({"Filter":{"Bundles":[]}}))]))
    write("good-plain", package(extension=""))
    write("good-xz", package(extension=".xz"))
    write("good-framework", package([(framework+"Info.plist",plistlib.dumps({"CFBundleExecutable":"Test","CFBundlePackageType":"FMWK"})),
                                    (framework+"Test", binary)]))
    # Build an inert package using Debian's own archive writer when available.
    if shutil.which("dpkg-deb"):
        src = folder / "fixture"
        (src/"DEBIAN").mkdir(parents=True)
        (src/"DEBIAN/control").write_bytes(manifest + b"Maintainer: Fixture <test@example.org>\nDescription: no executable code\n")
        (src/path).mkdir(parents=True)
        (src/path/"Test.dylib").write_bytes(binary)
        subprocess.run(["dpkg-deb", "-Zxz", "--build", src, folder/"good-dpkg.deb"],check=True)
        if shutil.which("zstd"):
            subprocess.run(["dpkg-deb", "-Zzstd", "--build", src, folder/"good-zstd.deb"],check=True)
    write("bad-script", package(add_control=[("./postinst", b"fixture")]))
    write("bad-link-control", package(add_control=[("md5sums", b"", tarfile.SYMTYPE)]))
    write("bad-arch", package(architecture=manifest.replace(b"iphoneos-arm64",b"amd64")))
    write("bad-version", package().replace(b"2.0\n", b"3.0\n", 1))
    write("bad-truncated", package()[:-12])
    write("bad-extra", package()+member("extra",b"unsafe"))
    write("bad-empty", package([]))
    write("bad-framework", package([(framework+"Info.plist",b"test")]))
    write("bad-nonios", package([(path+"Test.dylib",b"invalid")]))
    write("bad-platform", package([(path+"Test.dylib",binary[:40]+bytes([7])+binary[41:])]))
    write("bad-loader", package([(path+"TweakLoader.dylib",binary)]))
    write("bad-oversize", package([(path+"Test.dylib",bytes((16<<20)+1))]))
    write("bad-count", package(payload+[(f"dir{i}",b"",tarfile.DIRTYPE) for i in range(256)]))
    write("bad-collision", package(payload+[(path+"test.dylib",binary)]))
    write("bad-duplicate", package(payload+payload))
    write("bad-absolute", package(payload+[("/etc/file",b"inert")]))
    write("bad-relative", package(payload+[("./../escape",b"inert")]))
    write("bad-backslash", package(payload+[(path+"..\\escape",b"inert")]))
    for i, kind in enumerate([tarfile.SYMTYPE,tarfile.LNKTYPE,tarfile.FIFOTYPE,tarfile.CHRTYPE]):
        write("bad-kind-"+str(i), package(payload+[(path+"Link",b"",kind)]))
    os.symlink(folder/"good-gz.deb",folder/"bad-symlink.deb")
    linux = sys.platform.startswith("linux")
    bridge = root/("Tests/download-archives/LinuxBridge.h" if linux else "LiveContainerSwiftUI/Utilities/BloomBoxDownloadArchive.h")
    lib = ["-Xlinker","-l:libarchive.so.13"] if linux else ["-larchive"]
    subprocess.run(["swiftc","-import-objc-header",bridge,inspector, pathlib.Path(__file__).with_name("main.swift"),*lib,"-o",folder/"test"],check=True)
    subprocess.run([folder/"test",folder], check=True)
