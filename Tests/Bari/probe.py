# Appended to an ephemeral simulator copy of the adapter, never to the IPA.
def dispatch(base):
    import http.client
    import time
    import traceback
    try:
        base = Path(base)
        assert sys.platform == "ios" and sys.version_info[:2] == (3, 13)
        from PIL import Image
        from cryptography.hazmat.primitives import hashes
        assert Image.new("RGB", (3, 4)).size == (3, 4)
        assert len(hashes.Hash(hashes.SHA256()).finalize()) == 32
        assert ios.foreground() and ios.interfaces()
        command(dict(op="initialize", root=str(base), ios="27.0", languages=["es"]))
        activate(base, "1.7.5", base / "upstream.zip")
        connect()
        from baristore import main, app
        main.local_network_first = lambda: None
        app.App.refresh_catalog = lambda *args: None
        url = urlsplit(page()["page"])
        client = http.client.HTTPConnection(url.hostname, url.port, timeout=8)
        client.request("GET", url.path + "api/state")
        assert json.loads(client.getresponse().read())["version"] == "1.7.5"
        close_page()
        command({"op": "refresh"})
        while (result := command({"op": "poll"})).get("working"):
            time.sleep(.1)
        assert result["message"] == "No hay apps para renovar.", result
        return "PASS Python 3.13, native modules, page, refresh"
    except Exception:
        return traceback.format_exc()
