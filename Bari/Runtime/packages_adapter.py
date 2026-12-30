"""BariStore 1.7.4/5 local IPA adapter. All inputs are copies made by the extension."""
import memory_guard
import os
from pathlib import Path
import re
import time
import zipfile

from versions import Failure


def input_file(root, token):
    if not re.fullmatch("[a-fA-F0-9-]{36}", token):
        raise Failure("Selección de archivo inválida.")
    path = root / "Inbox" / (token + ".ipa")
    if path.is_symlink() or not path.is_file() or path.resolve().parent != (root / "Inbox").resolve():
        raise Failure("Vuelve a elegir la IPA.")
    return path


def inspect(root, token):
    from baristore import app
    from baristore.sign import bundle
    path = input_file(root, token)
    try:
        with zipfile.ZipFile(path) as archive:
            plugins = [Path(n).parent.name for n in archive.namelist()
                       if n.endswith(".appex/Info.plist") and "/PlugIns/" in n]
            if any(file.file_size > 4 << 20 for file in archive.infolist()
                   if file.filename.endswith(".app/Info.plist")):
                raise Failure("La información de la IPA es demasiado grande.")
        info = bundle.peek(str(path))
    except (bundle.BundleError, ValueError, OSError, zipfile.BadZipFile):
        raise Failure("El archivo no es una IPA válida.") from None
    setup = app.App(reading=True).i["setup"]
    signers = [{"id": "apple", "name": "Apple ID"}] if setup["signed_in"] else []
    for cert in setup["enterprise"]:
        if not cert["expires"] or cert["expires"] > time.time():
            signers.append({"id": cert["serial"], "name": cert["name"] + " · " + cert["serial"][-6:]})
    if not signers:
        raise Failure("Configura tu Apple ID o importa un certificado y su perfil en BariStore.")
    updating = memory_guard.panel in plugins or memory_guard.is_host(info.id)
    if updating:
        memory_guard.check_identity(plugins)
    return dict(token=token, host=updating, title=(info.name or info.id)[:120], identifier=info.id,
                version=info.version, signers=signers)


def run(operation, root, token, action, signer, memory=False, host_only=False):
    from baristore import app, enterprise, install, state, texts
    from baristore.sign import bundle
    if action not in {"install", "sign"}:
        raise Failure("Acción inválida.")
    details = inspect(root, token)
    if signer not in [item["id"] for item in details["signers"]]:
        raise Failure("La firma elegida ya no está disponible.")
    updating = details["host"]
    if updating and action != "sign":
        raise Failure("Para conservar BloomBox usa Firmar y actualiza desde fuera de la app.")
    if host_only and not updating:
        raise Failure("Selecciona la IPA de BloomBox con su extensión BloomBari.")
    incoming = input_file(root, token)
    folder = Path(state.path("ipas"))
    folder.mkdir(mode=0o700, exist_ok=True)
    path = folder / (token + ".ipa")
    # The publisher prunes unregistered ipas older than one hour at App()
    # startup and after tasks. File providers preserve the original mtime.
    # Start cleanup before admission, and date only our private copy.
    instance = app.App()
    os.utime(incoming, None)
    os.replace(incoming, path)
    target = root / "Output" / (token + ".ipa")
    settings = state.settings()
    profile = settings["install_main_profile"]
    use_main = profile == "on" or (not profile and instance.i["setup"]["free"] is True)
    options = install.Options(main_profile=use_main and not updating, keep_id=updating or settings["keep_id"],
                              remove_extensions=settings["remove_extensions"] and not updating,
                              increased_memory=memory or updating or settings["increased_memory"])
    reuse = install.Reuse()

    def perform(store):
        if action == "install":
            return store.install_local(str(path), options, reuse, signer=signer)
        # _prepare stops before install_ready/_put. No device install or
        # installed-app record. Move the file before the task prunes leftovers.
        info = bundle.peek(str(path))
        entry = install.Installed(original_id=info.id, name=info.name, version=info.version, ipa_path=str(path))
        if signer == "apple":
            job = store.job(signer, download=True)
        else:
            certificate = enterprise.load(signer)
            if certificate is None:
                raise app.TaskError("El certificado ya no está disponible.")
            job = store.enterprise_job(None, certificate)
        if updating:
            memory_guard.stamp(entry, job.team.id, path)
        ready = store._prepare(job, str(path), options, reuse, entry, True)
        store.check_cancel()
        if options.increased_memory:
            store.step("Comprobando RAM+ en la firma y el perfil")
            memory_guard.validate(ready.prepared, updating)
            store.check_cancel()
        output = Path(ready.prepared.path)
        if output != Path(install.signed_path()) or not output.is_file() or output.stat().st_size == 0:
            raise app.TaskError("BariStore no generó la IPA firmada.")
        target.parent.mkdir(mode=0o700, exist_ok=True)
        os.replace(output, target)
        if updating:
            return "Copia firmada con RAM+ para BloomBox y LiveProcess. Guarda y actualiza desde fuera sin borrar BloomBox."
        return "IPA firmada. Elige dónde guardarla."

    title = ("Installing " if action == "install" else "Firmar ") + details["title"]
    try:
        if not instance.spawn(title, {"action": "install_local"}, perform):
            raise Failure("BariStore está ocupado.")
        operation.follow(instance, title)
        task = instance.i["task"]
        if task.get("error"):
            return {"error": texts.tr(task["error"]), "fallback": not operation.cancelled.is_set()}
        if action == "sign":
            if not target.exists():
                raise Failure("No se encontró la IPA firmada.")
            return {"output": token, "message": task["step"]}
        return {"message": texts.tr(task["step"] or "Done.")}
    finally:
        if action == "sign":
            path.unlink(missing_ok=True)
