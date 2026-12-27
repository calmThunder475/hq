"""Makes the app's models.  Blender -b --factory-startup -P Art/blender/app/export.py -- [names, or part of names]
Without names it makes everything. The files go to App/HQ/Hall, which the app bundles."""
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
import gather  # noqa: E402
import base  # noqa: E402
import hall  # noqa: E402,F401
import things  # noqa: E402,F401
import paint  # noqa: E402

OUT = Path(__file__).resolve().parents[3] / "App/HQ/Hall"
wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

base.start()
paint.start("a")
import pieces  # noqa: E402
import wingplan as W  # noqa: E402
gather.lighten()
gather.tagging()
pieces.start()
OUT.mkdir(parents=True, exist_ok=True)
began = time.time()
for name, build in pieces.PIECES.items():  # all are gathered, so that the palette is always the same; only the wanted are saved
    gather.LAST[0] = {"building": 99.0, "wing": W.EAST + 0.5}.get(name, 14.6)
    parts = gather.gather(build)
    assert parts, name
    if not wanted or any(w in name for w in wanted):
        gather.save(name, parts, OUT)
gather.save_palette(OUT)
gather.save_games(OUT)
if not wanted or "tiles" in wanted:
    import tiles
    paint.floor(), paint.floor(True)  # the app's own floors
    print("TILES", tiles.make(OUT))
if not wanted or "figures" in wanted:
    import figures
    figures.make(OUT)
pieces.anchors(OUT)
for name, triangles in sorted(gather.report.items(), key=lambda kv: -kv[1])[:14]:
    print("PIECE", name, triangles)
print("HEAVY", sorted(gather.heavy.items(), key=lambda kv: -kv[1])[:14])
print("DONE", len(gather.report), "pieces,", sum(gather.report.values()), "triangles,", len(gather.palette), "colours,", round(time.time() - began), "s")
