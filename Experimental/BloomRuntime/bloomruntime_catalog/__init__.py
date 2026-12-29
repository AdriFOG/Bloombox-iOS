"""Fixed local snapshot and synthetic data for the BloomRuntime prototype."""
import json
import sys

# Editorial order, stable IDs and local descriptions. No files or links.
_CARDS = (
    ("garden", "Jardín de bolsillo", "Creatividad", "1.2", "Organiza flores de papel y compón una postal con cada estación."),
    ("orbit", "Órbita de tinta", "Ciencia", "2.0", "Explora una colección imaginaria de lunas dibujadas a mano."),
    ("tempo", "Reloj de arena", "Bienestar", "1.0", "Una pequeña pausa para mirar cómo cambia el color del cielo."),
)


_reads = 0


def catalog_v1():
    """Read just the reviewed snapshot next to this module, without caller input."""
    global _reads
    if sys.implementation.name != "cpython" or sys.version_info[:2] != (3, 13):
        raise RuntimeError("unsupported runtime")
    with open(__file__.rsplit("/", 1)[0] + "/public.json", "rb") as resource:
        data = resource.read(2049)
    if len(data) > 2048:
        raise ValueError("catalog size")
    snapshot = json.loads(data.decode("utf-8"))
    if not isinstance(snapshot, list) or len(snapshot) != 3:
        raise ValueError("catalog shape")
    rows = []
    for index, row in enumerate(snapshot, 1):
        if (not isinstance(row, dict) or set(row) != {"id", "title", "version", "date"}
                or row["id"] != "public" + str(index)
                or not all(isinstance(s, str) and 0 < len(s) <= 48 for s in row.values())):
            raise ValueError("metadata")
        rows.append(dict(id=row["id"], title=row["title"], category="BariStore",
                         version=row["version"].removeprefix("v"),
                         summary="Fecha de la versión: " + row["date"] + ". Fuente pública de BariStore · 27cceacd."))
    rows.extend(dict(id=key, title=title, category=category, version=version, summary=summary)
                for key, title, category, version, summary in _CARDS)
    _reads += 1
    return json.dumps({"schema": "1", "items": rows, "python": sys.version.split()[0],
                       "reading": str(_reads)}, ensure_ascii=False, separators=(",", ":"))
