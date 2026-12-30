"""Serial, in-memory task state shared only by the adapter and its Swift view."""
import threading
import time
import uuid

from versions import Failure


class Operation:
    def __init__(self):
        self.store = None
        self.thread = None
        self.result = None
        self.cancelled = threading.Event()
        self.token = uuid.uuid4().hex
        self.answered = set()

    def start(self, operation):
        if self.thread is not None:
            raise Failure("Ya hay una operación en curso.")
        self.thread = threading.Thread(target=self._run, args=(operation,), daemon=True)
        self.thread.start()
        return {"working": True}

    def _run(self, operation):
        try:
            self.result = operation(self)
        except Failure as exc:
            self.result = {"error": str(exc), "fallback": True}
        except Exception as exc:
            self.result = {"fallback": True, "error": "No se pudo completar la tarea (" + type(exc).__name__ + ")."}
        finally:
            if self.store:
                self.store._drop_session(wait=False)
            self.store = None

    def poll(self):
        if self.thread.is_alive():
            from baristore import texts
            result = {"working": True}
            store = self.store
            if not store or self.cancelled.is_set():
                return result
            # Only the fields the native UI needs. Never serialize the whole
            # store snapshot, an answer, the task's retry payload, or its log.
            with store.lock:
                task = dict(store.i.get("task") or {})
                question = store.i.get("question")
                if question and question["id"] not in self.answered:
                    code = question["kind"] == "code"
                    labels = [raw.split("\t", 1)[-1] if code else raw for raw in question["options"]]
                    result["question"] = dict(id=self.token + "-" + str(question["id"]),
                                              title=texts.tr(question["title"]),
                                              message=texts.tr(question["message"]),
                                              kind=question["kind"],
                                              options=[texts.tr(label) for label in labels])
            if not task.get("done") and task:
                result.update(message=texts.tr(task.get("step") or task["title"]),
                              percent=task.get("progress"), waiting=bool(task.get("wait")),
                              note=texts.tr(task.get("note")))
            return result
        return dict(self.result, working=False)

    def cancel(self):
        self.cancelled.set()
        if self.store:
            self.store.cancel_task()
        return {"message": "Cancelando al terminar el paso actual…"}

    def answer(self, request):
        store = self.store
        if not store:
            raise Failure("La pregunta ya terminó.")
        with store.lock:
            q = store.i.get("question")
            if (not q or request.get("id") != self.token + "-" + str(q["id"])
                    or q["id"] in self.answered or self.cancelled.is_set()):
                raise Failure("La pregunta ya terminó.")
            choice = request.get("choice")
            if type(choice) is int and 0 <= choice < len(q["options"]):
                value = q["options"][choice]
                if q["kind"] == "code":
                    value = value.partition("\t")[0]
            else:
                value = request.get("value")
                if (q["kind"] not in {"text", "code", "password"} or not isinstance(value, str)
                        or not 0 < len(value) <= 2048):
                    raise Failure("Respuesta inválida.")
                if q["kind"] == "code" and not (len(value) == 6 and value.isascii() and value.isdigit()):
                    raise Failure("Escribe los seis dígitos.")
            self.answered.add(q["id"])
            store.answer(q["id"], value)
        return {"working": True}

    def follow(self, store, failing, cli=False):
        from baristore import main
        self.store = store
        while store.busy():
            if self.cancelled.is_set():
                store.cancel_task()
            time.sleep(0.15)
        with store.lock:
            task = dict(store.i.get("task") or {})
        if not task.get("done"):
            raise Failure("BariStore no confirmó el resultado.")
        if not cli:
            return 1 if task.get("error") else 0
        return 0 if main.ended(task, failing) else 1


def refresh(operation):
    """Run the upstream CLI dispatcher. No shell, local server or WebKit."""
    from baristore import main
    lines = []
    say, follow = main.say, main.follow_here
    try:
        main.say = lambda text="": lines.append(str(text))
        main.follow_here = lambda store, title: operation.follow(store, title, cli=True)
        code = main.main(["refresh"])
    finally:
        main.say, main.follow_here = say, follow
    text = lines[-1] if lines else "BariStore no devolvió un resultado."
    if code == 0 and lines:
        return {"message": text}
    return {"error": text, "fallback": not operation.cancelled.is_set()}


def interactive(operation, title, job):
    """No retry payload: credentials must never enter persisted task metadata."""
    from baristore import app, texts
    instance = app.App()
    if not instance.spawn(title, None, job, renew=False):
        raise Failure("BariStore está ocupado.")
    operation.follow(instance, title)
    task = instance.i["task"]
    if task.get("error"):
        return {"error": texts.tr(task["error"]), "fallback": not operation.cancelled.is_set()}
    return {"message": texts.tr(task.get("step") or "Done.")}


def reuse_certificate(operation, encoded):
    def adopt(store):
        if not store.signed_in():
            raise Failure("Primero inicia sesión en BariStore con la misma cuenta.")
        password = store.ask("password", "Contraseña del P12",
                             "Se verificará con Apple antes de usarlo en BariStore.")
        if password is None:
            from baristore import app
            raise app.Cancelled()
        return store.import_certificate(encoded, password)
    return interactive(operation, "Importing a certificate", adopt)


def login(operation):
    from baristore import app

    def authenticate(store):
        email = store.ask("text", "Apple ID", "Escribe el correo de tu cuenta de Apple.")
        if not email or not email.strip():
            raise app.Cancelled()
        password = store.ask("password", "Contraseña de Apple", "La recibe BariStore dentro del panel protegido.")
        if not password:
            raise app.Cancelled()
        sign_in = store.add_account if store.signed_in() else store.login
        return sign_in(email.strip(), password)
    return interactive(operation, "Signing in", authenticate)


def inventory():
    # Both engines already persist their own records. Do not infer ownership
    # from the global choice, copy private keys or enumerate other containers.
    from baristore import install, app
    setup = app.App(reading=True).i["setup"]
    return {"registered": [dict(id=e.bundle_id, title=e.name or e.bundle_id,
                                expires=e.expires, memory=e.increased_memory)
                           for e in install.installed()],
            "signedIn": bool(setup["signed_in"])}


def jitless(operation):
    """Only the native, unlocked view can start this one-shot handoff."""
    import base64
    import secrets
    from datetime import datetime, timezone
    from cryptography import x509
    from cryptography.hazmat.primitives import serialization
    from baristore import app, crypto
    from baristore.apple import portal
    from baristore.sign import p12
    import memory_guard

    result = {}

    def prepare(store):
        if not store.signed_in():
            raise app.TaskError("Inicia sesión con tu Apple ID en BariStore.")
        team = store.team().id
        if not team or team != memory_guard.host.get("team"):
            raise app.TaskError("Elige el equipo de Apple con el que instalaste BloomBox.")
        client = portal.Portal(*store.apple()[:2])
        key = portal.load_key()
        der = None
        if key:
            public = crypto.rsa_public_pkcs1(key)
            for entry in client.certificates(team):
                data = entry.get("certContent")
                if not isinstance(data, bytes):
                    continue
                certificate = x509.load_der_x509_certificate(data)
                if certificate.public_key().public_bytes(serialization.Encoding.DER,
                                                          serialization.PublicFormat.PKCS1) == public:
                    der = data
                    break
        if der is None:
            choice = "Solicitar certificado"
            answer = store.ask("choice", "Falta un certificado de BariStore",
                "Puedes volver e importar un P12 existente. Si continúas se solicitará uno nuevo a Apple. "
                "No se revocará ningún certificado.", ["Cancelar", choice])
            if answer != choice:
                raise app.Cancelled()
            store.check_cancel()
            # Direct portal API never revokes, including at Apple's certificate limit.
            try:
                created = client.certificate(team)
            except portal.PortalError as exc:
                if exc.code == portal.CERTS_FULL:
                    raise app.TaskError("Alcanzaste el límite de certificados. Importa tu P12 en BariStore.")
                raise
            der, key = created.der, created.key
        cert = x509.load_der_x509_certificate(der)
        now = datetime.now(timezone.utc)
        if not cert.not_valid_before_utc <= now < cert.not_valid_after_utc:
            raise app.TaskError("El certificado no está vigente.")
        store.check_cancel()
        password = "".join(secrets.choice("abcdefghjkmnpqrstuvwxyz23456789") for _ in range(20))
        data = p12.pkcs12(der, key, password, "BloomBox JITLess")
        result.update(identity=base64.b64encode(data).decode(), passphrase=password)
        return "Identidad preparada para JITLess."

    response = interactive(operation, "JITLess", prepare)
    if not operation.cancelled.is_set() and not response.get("error"):
        response.update(result)
    return response
