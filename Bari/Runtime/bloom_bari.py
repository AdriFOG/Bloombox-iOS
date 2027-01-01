"""In-process adapter, private to the BloomBari extension. No shell or command strings."""
import json
import os
from pathlib import Path
import queue
import sys
import threading
from urllib.parse import urlsplit

import _bloom_ios as ios
import operations
import memory_guard
import packages_adapter
from versions import Failure, PINS, activate, download, selected, verify

root = None
loaded = None
server = None
operation = None
events = queue.Queue()
closing = threading.Event()


def interfaces():
    groups = {}
    for name, ipv6, address, mask, peer in ios.interfaces():
        row = groups.setdefault(name, [name + ": flags=1<UP>"])
        if ipv6:
            row.append("\tinet6 " + address)
        else:
            row.append("\tinet " + address + (" --> " + peer if peer else "") +
                       (" netmask " + mask if mask else ""))
    return "\n".join(line for group in groups.values() for line in group), "getifaddrs"


class Window:
    on = True
    own = None

    def start(self, url):
        self.on = True

    def state(self):
        return dict(on=self.on, own=True, edges=True)

    def shown(self):
        return ios.foreground() and self.on

    def reload(self):
        events.put({"reload": True})

    def look(self, theme):
        pass

    def hide_nav(self):
        return True

    def clear_history(self):
        return False

    def stop(self, **kwargs):
        self.on = False

    def end_page(self):
        return False


def open_url(url, hidden_at=None):
    if urlsplit(url).scheme not in {"https", "clashmi", "shortcuts"} or len(url) > 2048:
        return False
    import time
    events.put({"external": url})
    for _ in range(32):
        if not ios.foreground():
            return True
        time.sleep(0.125)
    return False


def show_page(url=None):
    if server is None or (url and url != server.url()):
        return False
    events.put(dict(page=server.url()))
    return True


def blocked(*args, **kwargs):
    raise Failure("Acción no disponible en BloomBox.")


def connect():
    global loaded
    version = selected(root).get("active")
    if version not in PINS:
        raise Failure("Primero descarga BariStore.")
    if loaded == version:
        return
    if loaded or "baristore" in sys.modules:
        raise Failure("Cierra el panel de firmas y ábrelo de nuevo para cargar la versión seleccionada.")
    base = root / PINS[version][0]
    verify(base / "baristore", version)
    # Import only the verified package, never other names from writable storage.
    import importlib.util
    spec = importlib.util.spec_from_file_location("baristore", base / "baristore/__init__.py")
    package = importlib.util.module_from_spec(spec)
    sys.modules["baristore"] = package
    spec.loader.exec_module(package)
    if package.VERSION != version:
        raise Failure("La versión instalada no coincide.")
    from baristore import ashell, awake, main, modules, update, validate
    from baristore.pairing import netinfo
    from baristore import app, install, web
    from PIL import Image
    import cryptography.hazmat.bindings._rust
    validate.check(str(base / "baristore"))
    name_sign_in()
    netinfo.run_ifconfig = interfaces
    ashell.app_name = lambda: "BloomBox"
    ashell.languages = lambda: languages
    ashell.ios_version = lambda: os_version
    ashell.show_page = ashell.show_browser = show_page
    ashell.open_url = open_url
    ashell.is_foreground = ios.foreground
    ashell.progress = lambda done, total, text="": events.put(dict(message=text)) is None
    # Never copy upstream diagnostics or account data to the system clipboard.
    ashell.copy = lambda text: False
    ashell._run = blocked
    main.read_line = lambda: ""
    main.say = lambda *args, **kw: None
    # No silent audio loop. The pairing page starts PiP from the user's tap.
    awake.hold = lambda: (lambda: None)
    modules.safe_mode()
    update.newer_available = lambda: None
    update.download_and_replace = blocked
    app.App = memory_guard.protect(app.App)
    app.App.give_certificate = lambda *args: False
    install.reads_pairing_file = lambda kind: False
    install.place_pairing_file = blocked
    install.takes_certificate = lambda kind: False
    # Certain installers request a private P12 inside the signed IPA. Never
    # allow a key or pairing record to travel as part of a renewal either.
    def no_export(*args):
        return []

    install.alt_certificate = no_export

    def deny_transfer(kind, *args):
        # The combined host contains a SideStore framework. There is no
        # certificate payload: the embedding provider returns an empty list.
        if kind != "certificate" or install.alt_certificate is not no_export:
            blocked()

    app.App._authorize_handoff = lambda self, entry: deny_transfer
    original = web.action

    def constrained(instance, request, window):
        action = request.get("action")
        if (action in {"update", "export_pairing", "save_export", "lc_certificate",
                       "place_pairing", "export_certificate", "link", "window_shows",
                       "add_home", "sidestore", "jit", "lc_install", "lc_install_local",
                       "script_add", "report", "copy"}
                or action == "modules" and request.get("op") != "model"):
            return {"ok": False, "message": "Esta acción está bloqueada en BloomBox."}
        return original(instance, request, window)

    web.action = constrained
    loaded = version


def name_sign_in():
    """-20970 since 2027-01-01: also name the app inside cpd on both password
    requests. Done in memory, so the verified BariStore files stay untouched."""
    from baristore.apple import gsa
    # Marker: the -20970 message shows how many requests the patch changed.
    changed = [0]
    error = getattr(gsa, "UnknownAccount", None)
    if error is not None:
        plain = error.__str__
        error.__str__ = lambda self: "%s [parche v2: %d]" % (plain(self), changed[0])
    original = getattr(gsa, "request_body", None)
    app = getattr(gsa, "APP", None)
    if original is None or not app:
        return

    # Try our own name: both headers and cpd read this same dict.
    app.update({"X-Apple-Client-App-Name": "BloomBox", "X-Apple-I-Client-Bundle-Id": "com.bloombox.signer"})

    def named(request):
        if request.get("o") in ("init", "complete") and "cpd" in request:
            changed[0] += 1
            request = dict(request, cpd=dict(request["cpd"], capp=app["X-Apple-Client-App-Name"],
                                             cbid=app["X-Apple-I-Client-Bundle-Id"]))
        return original(request)

    gsa.request_body = named


def page():
    global server
    connect()
    from baristore import app, held, main, web
    if server is None:
        main.local_network_first()
        held.start()
        instance = app.App()
        window = web.Web(instance, main.free_port(None), os.urandom(32).hex(), closing.set, Window())
        window.start()
        server = window
        threading.Thread(target=window.watch, daemon=True).start()
        instance.refresh_catalog()
    return {"page": server.url()}


def close_page():
    global server
    if server:
        if server.app.busy():
            raise Failure("Espera a que termine la operación o cancélala en la página.")
        server.stop()
        server.app._drop_session(wait=False)
        server = None
    closing.clear()
    while not events.empty():
        events.get_nowait()
    return {"closed": True}


def status():
    state = selected(root)
    active = state.get("active")
    # Only offer the latest verified release or a newer version. The
    # previously active tree has its own explicit, offline action.
    candidates = [max(PINS, key=version_key)] if not active else [
        v for v in PINS if version_key(v) > version_key(active) and v != state.get("previous")]
    return dict(state, versions=candidates, running=loaded)


def version_key(version):
    return tuple(map(int, version.split(".")))


def command(r):
    global root, languages, os_version, operation
    op = r["op"]
    if op == "initialize":
        root = Path(r["root"])
        memory_guard.configure(r.get("host"))
        os_version, languages = r["ios"], r["languages"]
        os.environ["BARISTORE_HOME"] = str(root / "Data")
        (root / "Data").mkdir(mode=0o700, exist_ok=True)
        return {**status(), **memory_guard.report(root), "groups": sorted(memory_guard.host.get("groups", []))}
    if operation:
        if op == "answer":
            return operation.answer(r)
        if op == "check" and operation.store:
            operation.store.wait_check()
            return {"working": True}
        if op == "cancel":
            return operation.cancel()
        if op == "poll":
            result = operation.poll()
            if not result["working"]:
                operation = None
            return result
        raise Failure("Ya hay una operación en curso.")
    if op == "poll":
        if closing.is_set():
            return close_page()
        return events.get_nowait() if not events.empty() else {}
    if op == "close":
        return close_page()
    if op == "page":
        return page()
    if server:
        raise Failure("Cierra la página para continuar.")
    if op == "inventory":
        connect()
        return operations.inventory()
    if op in {"login", "reauth", "refreshOne"}:
        connect()
        if op == "refreshOne":
            ident = r.get("id")
            if not ident or ident not in [a["id"] for a in operations.inventory()["registered"]]:
                raise Failure("Esta app no está registrada en BariStore.")
        operation = operations.Operation()
        if op == "login":
            return operation.start(operations.login)
        if op == "reauth":
            return operation.start(lambda t: operations.interactive(t, "Signing in", lambda a: a.reauthenticate()))
        return operation.start(lambda t: operations.interactive(t, "Refreshing", lambda a: a.refresh_app(ident)))
    if op == "jitless":
        connect()
        operation = operations.Operation()
        return operation.start(operations.jitless)
    if op == "adopt":
        connect()
        payload = r.get("payload")
        if not isinstance(payload, str) or not 0 < len(payload) <= 1400000:
            raise Failure("Archivo de certificado inválido.")
        operation = operations.Operation()
        return operation.start(lambda task: operations.reuse_certificate(task, payload))
    if op in {"inspect", "install", "sign"}:
        connect()
        token = r["token"]
        if op == "inspect":
            return {"package": packages_adapter.inspect(root, token)}
        signer = r["signer"]
        memory = r.get("memory") is True
        host_only = r.get("hostOnly") is True
        operation = operations.Operation()
        return operation.start(lambda task: packages_adapter.run(task, root, token, op, signer, memory, host_only))
    if op == "refresh":
        connect()
        operation = operations.Operation()
        return operation.start(operations.refresh)
    if op == "approve" and r.get("version") in status()["versions"]:
        download(root, r["version"])
        return status()
    if op == "rollback":
        activate(root, selected(root).get("previous"))
        return status()
    raise Failure("Acción desconocida.")


def dispatch(json_request):
    fallback = False
    try:
        request = json.loads(json_request)
        fallback = request.get("op") in {"inspect", "install", "sign", "adopt", "refresh", "login",
                                         "reauth", "refreshOne", "inventory", "jitless"} and not server and not operation
        return json.dumps(command(request))
    except Failure as exc:
        return json.dumps(dict(error=str(exc), fallback=fallback))
    except ImportError as exc:
        return json.dumps(dict(fallback=fallback, error="Falta un componente de iOS: " + (exc.name or "Python")))
    except Exception as exc:
        # Never return arbitrary exceptions, file names, local tokens or tracebacks.
        return json.dumps(dict(fallback=fallback, error="BariStore no pudo completar la operación (" + type(exc).__name__ + ")."))
