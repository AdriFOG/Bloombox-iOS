"""Validate the signed output, independently of a requested preference."""
import plistlib
import time
from datetime import timezone
from pathlib import Path

from versions import Failure


host = {}
process = "LiveProcess.appex"
panel = "BloomBari.appex"


def configure(directory):
    """Read only public packaging metadata from the enclosing, installed .app."""
    global host
    host = {}
    if not directory or Path(directory).suffix != ".app":
        return
    path = Path(directory)
    try:
        host["id"] = plistlib.loads((path / "Info.plist").read_bytes())["CFBundleIdentifier"]
        host["extensions"] = {p.name: plistlib.loads((p / "Info.plist").read_bytes())["CFBundleIdentifier"]
                              for p in (path / "PlugIns").glob("*.appex")}
        raw = (path / "embedded.mobileprovision").read_bytes()
        start = raw.index(b"<?xml")
        profile = plistlib.loads(raw[start:raw.index(b"</plist>", start) + 8])
        claims = profile["Entitlements"]
        team, ident = claims["application-identifier"].split(".", 1)
        if ident != host["id"] or not team:
            return
        host["groups"] = set(claims.get("com.apple.security.application-groups") or ())
        host["team"] = team
    except (OSError, TypeError, ValueError, KeyError, plistlib.InvalidFileException):
        # Missing or wildcard profiles are not evidence of the current identity.
        return


def is_host(identifier):
    return bool(identifier) and identifier == host.get("id")


def check_identity(plugins):
    installed = host.get("extensions") or {}
    if not host.get("team") or not {panel, process} <= set(installed):
        raise Failure("No se pudo confirmar la identidad y las extensiones de BloomBox. Conserva tu instalación.")
    if set(plugins) != set(installed):
        raise Failure("La lista de extensiones no coincide. Elige la IPA completa de esta edición de BloomBox.")


def stamp(entry, team, path):
    """Keep the exact, previously installed IDs, including extension IDs."""
    from baristore.sign import bundle
    if team != host.get("team"):
        raise Failure("El equipo de Apple es diferente. No se firmó la actualización de BloomBox.")
    package = bundle.Ipa(str(path))
    main = package.main_app()
    plugs = {Path(b.dir).name: b.dir for b in package.bundles() if b.dir.endswith(".appex")}
    check_identity(plugs)
    entry.team = team
    entry.bundle_id = host["id"]
    entry.ids = {main.dir: host["id"], **{d: host["extensions"][name] for name, d in plugs.items()}}


def validate(prepared, updating=False):
    from baristore import install
    from baristore.sign import bundle
    if prepared.increased_memory is not True:
        raise Failure("El perfil no concedió Increased Memory Limit. No se instaló nada.")
    package = bundle.Ipa(str(prepared.path))
    main = package.main_app()
    targets = [main]
    if updating:
        plugs = {Path(b.dir).name: b for b in package.bundles() if b.dir.endswith(".appex")}
        check_identity(plugs)
        if main.id != host["id"] or any(b.id != host["extensions"][n] for n, b in plugs.items()):
            raise Failure("Cambió un identificador de BloomBox. No se exportó la copia.")
        targets.extend(plugs.values())
    with bundle.archive(package.path) as reader:
        for item in targets:
            claims = package.signed_entitlements(item.dir + "/" + item.executable, reader)
            data = reader.read(item.dir + "/embedded.mobileprovision")
            profile = bundle.profile_plist(data)
            grants = profile.get("Entitlements", {})
            expires = profile.get("ExpirationDate")
            if expires is None or expires.replace(tzinfo=timezone.utc).timestamp() <= time.time():
                raise Failure("El perfil firmado no tiene una vigencia válida.")
            if item is main or item.dir.endswith("/" + process):
                if any(source.get(install.INCREASED_MEMORY) is not True for source in (claims, grants)):
                    raise Failure("El perfil o la firma de " + item.name + " no confirmó RAM+. No se instaló nada.")
            if updating:
                expected = host["team"] + "." + item.id
                if any(source.get("application-identifier") != expected for source in (claims, grants)):
                    raise Failure("El perfil de " + item.name + " no conserva la identidad de instalación.")
                if item is main and not host["groups"].issubset(claims.get("com.apple.security.application-groups", [])):
                    raise Failure("Cambiarían los grupos con datos de BloomBox. Se detuvo la exportación.")


def protect(base):
    """Use the same interlock for native actions, page fallback and renewals."""
    class ProtectedApp(base):
        def _put(self, job, ready):
            from baristore import app
            if (is_host(ready.prepared.main_id) or is_host(ready.entry.original_id)
                    or any(key.endswith("/" + panel) for key in ready.prepared.ids)):
                raise app.TaskError("BloomBox no puede sustituirse desde su extensión. Usa Firmar y un instalador externo.")
            if ready.opts.increased_memory:
                try:
                    validate(ready.prepared)
                except Failure as error:
                    raise app.TaskError(str(error)) from None
            return super()._put(job, ready)

    return ProtectedApp
