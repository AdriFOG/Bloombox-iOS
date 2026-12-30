"""Serial, in-memory task state shared only by the adapter and its Swift view."""
import threading
import time

from versions import Failure


class Operation:
    def __init__(self):
        self.store = None
        self.thread = None
        self.result = None
        self.cancelled = threading.Event()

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
            return {"working": True}
        return dict(self.result, working=False)

    def cancel(self):
        self.cancelled.set()
        if self.store:
            self.store.cancel_task()
        return {"message": "Cancelando al terminar el paso actual…"}

    def follow(self, store, failing):
        from baristore import main
        self.store = store
        asked = None
        while store.busy():
            if self.cancelled.is_set():
                store.cancel_task()
            with store.lock:
                question = store.i.get("question")
                if question:
                    asked = question["title"]
                    store.answer(question["id"], None)
            time.sleep(0.15)
        with store.lock:
            task = dict(store.i.get("task") or {})
        if not task.get("done"):
            raise Failure("BariStore no confirmó el resultado.")
        return 0 if main.ended(task, failing, asked) else 1


def refresh(operation):
    """Run the upstream CLI dispatcher. No shell, local server or WebKit."""
    from baristore import main
    lines = []
    say, follow = main.say, main.follow_here
    try:
        main.say = lambda text="": lines.append(str(text))
        main.follow_here = operation.follow
        code = main.main(["refresh"])
    finally:
        main.say, main.follow_here = say, follow
    text = lines[-1] if lines else "BariStore no devolvió un resultado."
    return {"message" if code == 0 and lines else "error": text}
