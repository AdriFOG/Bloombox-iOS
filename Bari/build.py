"""Build the private signing extension into an unsigned BloomBox archive."""
import hashlib
import os
from pathlib import Path
import platform
import plistlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
LOCK = {
    "python.tar.gz": ("817b564fc4cc89be39ae1b165c8e1840efcbbfa3dfdd4e66dc2937319ce229a5",
        "https://github.com/beeware/Python-Apple-support/releases/download/3.13-b20/Python-3.13-iOS-support.b20.tar.gz"),
    "crypto.whl": ("e62eec90567173553046e20e05c8e190dd785e002cca300e01b8202788bee948",
        "https://pypi.anaconda.org/beeware/simple/cryptography/47.0.0/cryptography-47.0.0-cp313-abi3-ios_13_0_arm64_iphoneos.whl"),
    "cffi.whl": ("b5bdfd1c873d4e093aabc0ca84c4ca6dbc4f752afb5c86f146d9742580c9da2e",
        "https://files.pythonhosted.org/packages/9d/f4/035513d4117049066b4779dc3b7c0c0fdad175fa13731c9f4003f1cd1478/cffi-2.1.1-cp313-cp313-ios_13_0_arm64_iphoneos.whl"),
    "pycparser.whl": ("a076f3f489b39b43ed13563a1dafe42447445bec2e294154ec5c57fcdda4c85e",
        "https://files.pythonhosted.org/packages/b6/ae/315bbeee126a769cbde43cf4908acb4b40408d8bf8bbf334dd7368d8dadf/pycparser-3.12-py3-none-any.whl"),
    "certifi.whl": ("7422df25243767b9877031a2248cb14d09ddac9beee846f4cef3d5c9191d488f",
        "https://files.pythonhosted.org/packages/6d/39/5eec3296860b94ac20bb8ed807725b88f6adfab3f343df592afd975f5f86/certifi-2026.11.20-py3-none-any.whl"),
    "pillow.whl": ("e98b4f91f99b24b1da72e10621ba181f7281922384a7403094debb4199de6c00",
        "https://files.pythonhosted.org/packages/82/e2/9132d38df320e8099e2642d9fa538f18a7dfebf68a875a31725dc2a115aa/pillow-13.0.0-cp313-cp313-ios_13_0_arm64_iphoneos.whl")
}


SIM_LOCK = {
    "simcrypto.whl": ("3d9650d49dfd995971d79201800e5dc46a1c0bf35391c4e7af8266efb6bf8262",
        "https://pypi.anaconda.org/beeware/simple/cryptography/47.0.0/cryptography-47.0.0-cp313-abi3-ios_13_0_arm64_iphonesimulator.whl"),
    "simcffi.whl": ("31348097ff5bbe827ccc41795d4dd099d9f0625e7def00ee653c137a490c2a6c",
        "https://files.pythonhosted.org/packages/76/af/2aeb4dbb5fc41a04161ae9ff1518de7cec08e164f44a8ce6a4cf7fd2cd1d/cffi-2.1.1-cp313-cp313-ios_13_0_arm64_iphonesimulator.whl"),
    "simpillow.whl": ("34fb3db1149c879343861831728c243c432d4a5afc8f1878ca7612ef8de2a033",
        "https://files.pythonhosted.org/packages/cb/be/436dac0996876f65ef1916ffb711c5ef4af2ebc57414b6f16642e07f6b47/pillow-13.0.0-cp313-cp313-ios_13_0_arm64_iphonesimulator.whl")
}


SIM_INTEL_LOCK = {
    "intelcrypto.whl": ("753502bd2f3591eade673ff72ff8965d38007276a6a4b76a7953ed3c38c9a7e1",
        "https://pypi.anaconda.org/beeware/simple/cryptography/47.0.0/cryptography-47.0.0-cp313-abi3-ios_13_0_x86_64_iphonesimulator.whl"),
    "intelcffi.whl": ("09b8a5c07b985e455b6f61121b055e492c20a29009e0ef7fc5aba416d22a3ec5",
        "https://pypi.anaconda.org/beeware/simple/cffi/2.0.0/cffi-2.0.0-cp313-cp313-ios_13_0_x86_64_iphonesimulator.whl"),
    "intelpillow.whl": ("2d50500a4a3bc6469adcdb319cf05d688b08ca3bf0f22a05339f3b25b433a599",
        "https://files.pythonhosted.org/packages/60/16/7c1007162e4169ea0d5bec47e2e0b2174f56c50cf5b8c02a1dc23e41037e/pillow-13.0.0-cp313-cp313-ios_13_0_x86_64_iphonesimulator.whl")
}


def stage(host, work, cache, simulator=False):
    ext = host / "PlugIns/BloomBari.appex"
    ext.mkdir(parents=True)
    info = plistlib.loads((host / "Info.plist").read_bytes())
    spec = {key: info[key] for key in ("CFBundleVersion", "CFBundleShortVersionString")}
    spec.update(CFBundleIdentifier=info["CFBundleIdentifier"] + ".BloomBari",
                CFBundleName="BloomBari", CFBundleDisplayName="BloomBox • Firmas",
                CFBundlePackageType="XPC!", CFBundleExecutable="BloomBari",
                CFBundleInfoDictionaryVersion="6.0", CFBundleDevelopmentRegion="es",
                CFBundleSupportedPlatforms=["iPhoneSimulator" if simulator else "iPhoneOS"],
                UIDeviceFamily=[1, 2], MinimumOSVersion="17.4",
                NSFaceIDUsageDescription="Desbloquea la firma y el emparejamiento de BloomBox.",
                NSLocalNetworkUsageDescription=info["NSLocalNetworkUsageDescription"],
                NSBonjourServices=["_remotepairing._tcp", "_remotepairing-pairable-host._tcp"],
                NSAppTransportSecurity={"NSAllowsLocalNetworking": True},
                NSExtension=dict(NSExtensionPointIdentifier="com.apple.ui-services",
                                 NSExtensionPrincipalClass="BloomBariController",
                                 NSExtensionAttributes=dict(NSExtensionActivationRule=
                                    'SUBQUERY(extensionItems, $item, SUBQUERY($item.attachments, $a, ANY $a.registeredTypeIdentifiers UTI-CONFORMS-TO "com.adrifog.bloombox.firmas").@count == 1).@count == 1')))
    (ext / "Info.plist").write_bytes(plistlib.dumps(spec))
    cache.mkdir(parents=True, exist_ok=True)
    site = ext / "packages"
    pins = dict(LOCK)
    arch = platform.machine() if simulator else "arm64"
    if simulator:
        for name in ("crypto.whl", "cffi.whl", "pillow.whl"):
            del pins[name]
        pins.update(SIM_INTEL_LOCK if arch == "x86_64" else SIM_LOCK)
    for name, (expected, url) in pins.items():
        archive = cache / name
        if not archive.exists():
            subprocess.run(["curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https",
                            "--retry", "3", url, "-o", archive], check=True)
        if hashlib.sha256(archive.read_bytes()).hexdigest() != expected:
            raise ValueError("Unverified dependency: " + name)
        if name.endswith(".whl"):
            with zipfile.ZipFile(archive) as wheel:
                wheel.extractall(site)
        else:
            with tarfile.open(archive) as source:
                source.extractall(work, filter="data")
    python = work / "Python.xcframework"
    ios = python / ("ios-arm64_x86_64-simulator" if simulator else "ios-arm64")
    frameworks = host / "Frameworks"
    shutil.copytree(ios / "Python.framework", frameworks / "Python.framework",
                    ignore=shutil.ignore_patterns("Headers", "_CodeSignature"))
    python_info = frameworks / "Python.framework/Info.plist"
    metadata = plistlib.loads(python_info.read_bytes())
    # BeeWare b20 has the build interpreter patch version in its plist.
    if b"3.13.18" not in (frameworks / "Python.framework/Python").read_bytes():
        raise ValueError("Unexpected runtime version")
    for key in ("CFBundleShortVersionString", "CFBundleLongVersionString", "CFBundleVersion"):
        metadata[key] = metadata[key].replace("3.13.17", "3.13.18")
    python_info.write_bytes(plistlib.dumps(metadata))
    std = ext / "lib/python3.13"
    shutil.copytree(python / "lib/python3.13", std,
                    ignore=shutil.ignore_patterns("test", "tests", "idlelib", "ensurepip", "tkinter",
                                                 "__pycache__", "*.pyc"))
    shutil.copytree(ios / ("lib-" + arch) / "python3.13", std, dirs_exist_ok=True)
    # AppleFrameworkLoader resolves each marker relative to sys.executable (the extension).
    for root in [std / "lib-dynload", site]:
        for so in sorted(root.rglob("*.so")):
            symbol = so.name.split(".")[0]
            name = "BBPy." + ".".join((*so.parent.relative_to(root).parts, symbol))
            target = frameworks / (name + ".framework")
            target.mkdir()
            binary = target / name
            shutil.move(so, binary)
            binary.chmod(0o755)
            marker = so.with_suffix(".fwork")
            marker.write_text(os.path.relpath(binary, ext))
            (target / (name + ".origin")).write_text(str(marker.relative_to(ext)))
            meta = dict(CFBundleIdentifier="org.bloom.python." + name.replace("_", "-"),
                        CFBundleName=name, CFBundleExecutable=name, CFBundleVersion="1",
                        CFBundleShortVersionString="1.0", CFBundlePackageType="FMWK",
                        CFBundleInfoDictionaryVersion="6.0", MinimumOSVersion="13.0",
                        CFBundleSupportedPlatforms=["iPhoneSimulator" if simulator else "iPhoneOS"])
            (target / "Info.plist").write_bytes(plistlib.dumps(meta))
    for file in (HERE / "Runtime").glob("*.py"):
        shutil.copyfile(file, ext / file.name)
    for module in ("_ssl", "_socket", "_ctypes", "_cffi_backend", "_rust", "_imaging", "zlib"):
        if not any(ext.rglob(module + ".*.fwork")):
            raise ValueError("Missing iOS module: " + module)
    if any(ext.rglob("*.so")) or any(ext.rglob("baristore")):
        raise ValueError("Unexpected executable or upstream package")
    return ios, ext


def build(host):
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        ios, ext = stage(host, work, Path(os.environ.get("RUNNER_TEMP", folder)) / "bari-deps")
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
        flags = ["-target", "arm64-apple-ios17.4", "-F", str(ios)]
        subprocess.run(["xcrun", "clang", *flags, "-isysroot", sdk, "-fapplication-extension", "-O2",
                        "-c", HERE / "Engine.c", "-o", work / "Engine.o"], check=True)
        exe = ext / "BloomBari"
        subprocess.run(["xcrun", "swiftc", *flags, "-swift-version", "5", "-sdk", sdk, "-O",
                        "-application-extension", "-parse-as-library", "-module-name", "BloomBari",
                        "-import-objc-header", HERE / "Engine.h", "-framework", "Python",
                        "-framework", "Foundation", "-framework", "UIKit", "-framework", "WebKit",
                        "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-rpath",
                        "-Xlinker", "@executable_path/../../Frameworks", *sorted(HERE.glob("*.swift")),
                        work / "Engine.o", "-o", exe], check=True)
        subprocess.run(["lipo", exe, "-verify_arch", "arm64"], check=True)
        subprocess.run(["plutil", "-lint", ext / "Info.plist"], check=True)


def embed(compiled, host):
    # Xcode resolves team and build variables. Use the final host's values.
    app = plistlib.loads((host / "Info.plist").read_bytes())
    path = compiled / "PlugIns/BloomBari.appex/Info.plist"
    ext = plistlib.loads(path.read_bytes())
    ext["CFBundleIdentifier"] = app["CFBundleIdentifier"] + ".BloomBari"
    for key in ("CFBundleVersion", "CFBundleShortVersionString"):
        ext[key] = app[key]
    path.write_bytes(plistlib.dumps(ext))
    for container in ("PlugIns", "Frameworks"):
        for item in (compiled / container).iterdir():
            dest = host / container / item.name
            if dest.exists():
                raise ValueError("Conflicting bundle " + item.name)
            shutil.move(item, dest)


if __name__ == "__main__":
    stage_dir = Path(sys.argv[1]).resolve()
    if len(sys.argv) == 2:
        stage_dir.mkdir()
        shutil.copyfile(HERE.parent / "LiveContainer/Info.plist", stage_dir / "Info.plist")
        build(stage_dir)
    else:
        embed(stage_dir, Path(sys.argv[2]).resolve())
