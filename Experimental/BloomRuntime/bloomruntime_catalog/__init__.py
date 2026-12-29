"""Read-only synthetic data for the BloomRuntime prototype. No external input."""
import json

# Editorial order, stable IDs and local descriptions. No files or links.
_CARDS = (
    ("garden", "Jardín de bolsillo", "Creatividad", "1.2", "Organiza flores de papel y compón una postal con cada estación."),
    ("orbit", "Órbita de tinta", "Ciencia", "2.0", "Explora una colección imaginaria de lunas dibujadas a mano."),
    ("tempo", "Reloj de arena", "Bienestar", "1.0", "Una pequeña pausa para mirar cómo cambia el color del cielo."),
)


def catalog_v1():
    """Return a bounded presentation document, never markup or actions."""
    rows = [dict(id=key, title=title, category=category, version=version, summary=summary)
            for key, title, category, version, summary in _CARDS]
    return json.dumps({"schema": "1", "items": rows}, ensure_ascii=False, separators=(",", ":"))
