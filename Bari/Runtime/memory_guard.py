"""Validate the signed output, independently of a requested preference."""
import plistlib
import time
import json
import os
import zipfile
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
        info = plistlib.loads((path / "Info.plist").read_bytes())
        host["id"] = info["CFBundleIdentifier"]
        host["revision"] = info.get("BloomBoxBuildCommit")
        host["build"] = str(info.get("CFBundleVersion", ""))
        host["name"] = path.name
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
        host["ram"] = claims.get("com.apple.developer.kernel.increased-memory-limit") is True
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


def validate(prepared, updating=False, memory=True):
    from baristore import install
    from baristore.sign import bundle
    if memory and prepared.increased_memory is not True:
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
            if memory and (item is main or item.dir.endswith("/" + process)):
                if any(source.get(install.INCREASED_MEMORY) is not True for source in (claims, grants)):
                    raise Failure("El perfil o la firma de " + item.name + " no confirmó RAM+. No se instaló nada.")
            if updating:
                expected = host["team"] + "." + item.id
                if any(source.get("application-identifier") != expected for source in (claims, grants)):
                    raise Failure("El perfil de " + item.name + " no conserva la identidad de instalación.")
                if item is main and not host["groups"].issubset(claims.get("com.apple.security.application-groups", [])):
                    raise Failure("Cambiarían los grupos con datos de BloomBox. Se detuvo la exportación.")


    return main.info


def report(root):
    """A request isn't a successful update. Only compare the next installed build."""
    host["receipt"] = root / "pending-host.json"
    try:
        expected = json.loads(host["receipt"].read_bytes())
    except FileNotFoundError:
        return {}
    except (ValueError, OSError):
        return {"message": "No se pudo verificar la actualización. Revisa la versión de BloomBox."}
    same = all(host.get(k) == expected.get(k) for k in ("team", "id", "build", "revision"))
    if same and expected.get("revision") and expected.get("changed"):
        host["receipt"].unlink(missing_ok=True)
        return {"message": "Actualización confirmada. BloomBox build " + host["build"]}
    return {"message": "Actualización sin confirmar. Build actual " + host.get("build", "?")
            + ". Comprueba la versión antes de volver a intentarlo."}


def candidate(path):
    with zipfile.ZipFile(path) as archive:
        return any(name.endswith("/PlugIns/" + panel + "/Info.plist") for name in archive.namelist())


def protect(base):
    """Apply one update policy to the web, native and renewal routes."""
    class ProtectedApp(base):
        def _prepare(self, job, ipa, opts, reuse, entry, new):
            from baristore import app, install
            from baristore.sign import bundle
            if not (is_host(entry.original_id) or is_host(entry.bundle_id) or candidate(ipa)):
                return super()._prepare(job, ipa, opts, reuse, entry, new)
            info = bundle.peek(ipa)
            if (not candidate(ipa) or info.id not in ("com.kdt.livecontainer", host.get("id"))
                    or job.other or opts.copy or opts.keep_signature or opts.effects or opts.libraries):
                raise app.TaskError("Elige la IPA completa y original de BloomBox sin modificaciones.")
            try:
                stamp(entry, job.team.id, ipa)
            except Failure as error:
                raise app.TaskError(str(error)) from None
            # Preserve the existing IDs. No removal of extensions, auto-selected
            # replacement ID or downgrade of a granted memory capability.
            opts = opts.but(remove_extensions=False, main_profile=False, keep_id=True,
                            increased_memory=bool(opts.increased_memory or host.get("ram")))
            ready = super()._prepare(job, ipa, opts, install.Reuse(pick=entry.bundle_id), entry, new)
            ready.bloom_update = True
            return ready

        def _put(self, job, ready):
            from baristore import app
            updating = getattr(ready, "bloom_update", False)
            if not updating and (is_host(ready.prepared.main_id) or is_host(ready.entry.original_id)
                                 or any(k.endswith("/" + panel) for k in ready.prepared.ids)):
                raise app.TaskError("No se pudo verificar la identidad de BloomBox. Conserva tu instalación.")
            try:
                if updating or ready.opts.increased_memory:
                    info = validate(ready.prepared, updating, ready.opts.increased_memory)
            except Failure as error:
                raise app.TaskError(str(error)) from None
            if not updating:
                return super()._put(job, ready)
            build = str(info.get("CFBundleVersion", ""))
            revision = info.get("BloomBoxBuildCommit")
            if not build or ready.prepared.main_id != host["id"] or ready.moved:
                raise app.TaskError("La copia firmada no corresponde a la instalación actual.")
            choice = "Actualizar BloomBox"
            answer = self.ask("choice", "¿Actualizar BloomBox sobre la instalación actual?",
                "Build " + host.get("build", "?") + " → " + build + ". " + host["id"] +
                ". Usa solo una IPA de confianza y respalda tus datos. Mantén el panel abierto. "
                "iOS puede cerrar BloomBox al sustituirla. Vuelve a abrir Firmas para verificar.",
                ["Cancelar", choice])
            if answer != choice:
                raise app.Cancelled()
            self.check_cancel()
            target = host["receipt"]
            receipt = dict(id=host["id"], team=host["team"], revision=revision, build=build,
                           changed=revision != host.get("revision") or build != host.get("build"))
            temp = target.with_suffix(".tmp")
            with temp.open("w") as stream:
                json.dump(receipt, stream)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temp, target)
            # Only iOS performs the replacement. Never uninstall or replay it.
            return super()._put(job, ready)

    return ProtectedApp
