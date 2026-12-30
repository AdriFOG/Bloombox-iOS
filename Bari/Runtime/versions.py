"""Only explicitly approved trees from the publisher can become importable."""
from hashlib import sha256
from pathlib import Path
import json
import os
import tempfile
import zipfile

# Fixed commit and SHA-256 over sorted relative paths and file digests. ZIP
# metadata may change when GitHub regenerates an archive. No mutable branch.
PINS = {
    "1.7.5": ("068828d45fb95052b9afba6e83bc3da55b6a2e5e",
              "cf9f7a8cc44b240e9b54f821aa2b203de8963bb9935cdd6119f83c0fa7a6414c"),
    "1.7.4": ("0063e2301f1c5ff7cc97cc8e90a890bf70c2e051",
              "f81a56b74aef545aba5004ff47d45540f29c965a8ee268a540d29ccb59a2727a")
}


class Failure(Exception):
    pass


def verify(folder, version):
    digest = sha256()
    if folder.is_symlink() or not folder.is_dir():
        raise Failure("Faltan archivos de BariStore.")
    for path in sorted(folder.rglob("*"), key=lambda p: p.relative_to(folder).as_posix()):
        if path.is_symlink():
            raise Failure("Enlace inesperado en BariStore.")
        if path.is_dir():
            continue
        name = path.relative_to(folder).as_posix()
        data = path.read_bytes()
        digest.update(name.encode() + b"\0" + sha256(data).digest())
        if path.suffix == ".py":
            compile(data, name, "exec", dont_inherit=True)
    if digest.hexdigest() != PINS[version][1]:
        raise Failure("La copia de BariStore no coincide con la versión aprobada.")


def unpack(archive, target, version):
    prefix = "BariStore-" + PINS[version][0] + "/baristore/"
    with zipfile.ZipFile(archive) as package:
        left = 8 << 20
        for member in package.infolist():
            if not member.filename.startswith(prefix) or member.is_dir():
                continue
            name = member.filename[len(prefix):]
            left -= member.file_size
            if (left < 0 or "\\" in name or {"", ".", ".."}.intersection(name.split("/"))
                    or (member.external_attr >> 28) not in (0, 8)):
                raise Failure("Contenido inválido en la descarga.")
            file = target / name
            file.parent.mkdir(parents=True, exist_ok=True)
            with file.open("xb") as out:
                out.write(package.read(member))
    verify(target, version)


def selected(root):
    path = root / "selection.json"
    return json.loads(path.read_bytes()) if path.exists() else {}


def activate(root, version, archive=None):
    if version not in PINS:
        raise Failure("Versión no autorizada.")
    before = selected(root).get("active")
    directory = root / PINS[version][0]
    if not directory.exists():
        if archive is None:
            raise Failure("Descarga la versión antes de activarla.")
        with tempfile.TemporaryDirectory(dir=root) as tmp:
            folder = Path(tmp) / "release"
            unpack(archive, folder / "baristore", version)
            os.replace(folder, directory)
    else:
        verify(directory / "baristore", version)
    if before == version:
        return
    pending = root / "selection.tmp"
    pending.write_text(json.dumps(dict(active=version, previous=before)))
    os.replace(pending, root / "selection.json")


def download(root, version):
    import ssl
    import certifi
    import urllib.request
    url = "https://codeload.github.com/barismd/BariStore/zip/" + PINS[version][0]
    with tempfile.TemporaryFile(dir=root) as archive:
        with urllib.request.urlopen(url, timeout=35, context=ssl.create_default_context(cafile=certifi.where())) as source:
            if source.geturl() != url:
                raise Failure("Origen inesperado en la descarga.")
            while block := source.read(128 << 10):
                if archive.tell() + len(block) > 16 << 20:
                    raise Failure("La descarga supera el tamaño previsto.")
                archive.write(block)
        activate(root, version, archive)
