"""Record the real canvas calls of src/index.html (pond.js + app.js) in Playwright WebKit.

Writes native/Checks/Fixtures/pond-<scene>-<size>-<water>.json, each
{ size: [w, h], dpr, water, frames: [{ T, time, box, calls: [[m, glyph, x, y, w, h, alpha, fill, font], ...] }], resize? }.
The live loop never runs (KOI_HIDDEN = true); every frame comes from pond.seek(T), which is deterministic.

  "$HOME/BidFlow Transfer/bidflow-LIVE-SOURCE/venv/bin/python" native/tools/record_fixtures.py [--shots]
"""
import base64
import functools
import http.server
import json
import sys
import threading
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
FIX = ROOT / "native/Checks/Fixtures"
# Served over local HTTP: from file:// WebKit refuses the web fonts (NetworkError) and draws the clock in a
# fallback face. The app inlines the fonts, so http is the faithful setup.
_srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(ROOT / "src")))
_srv.RequestHandlerClass.log_message = lambda *a: None
threading.Thread(target=_srv.serve_forever, daemon=True).start()
PAGE = f"http://127.0.0.1:{_srv.server_address[1]}/index.html"

INIT = r"""
window.KOI_HIDDEN = true;
const calls = []; window.__calls = calls;
const P = CanvasRenderingContext2D.prototype;
for (const m of ["fillRect", "fillText"]) {
  const o = P[m];
  P[m] = function (...a) {
    const c = this.canvas;
    if (c.id === "pond" || c.classList.contains("wordmark") || c.classList.contains("wordmark-tag")) {
      const r = m === "fillRect" ? [m, null, a[0], a[1], a[2], a[3]] : [m, a[0], a[1], a[2], 0, 0];
      r.push(this.globalAlpha, this.fillStyle, this.font, c.id || c.className);
      calls.push(r);
    }
    return o.apply(this, a);
  };
}
"""

SIZES = {"laptop": (1680, 1050, 2), "wide": (3440, 1440, 1)}
# scene: (feeds [(at, x, y)], frame times, resize-to or None)
SCENES = {
    "still": ([], [0, 7.5, 30], None),
    "feed": ([(10, 600, 400)], [10.2, 11, 14], None),
    "feeds3": ([(10, 500, 300), (10.3, 900, 500), (10.7, 700, 350)], [11, 14], None),
    "resize": ([], [12], (1680, 1050)),
}
PLAN = [(s, z, w) for z in SIZES for s in SCENES for w in ["pond"]] + \
       [(s, z, w) for z in SIZES for s in ["still", "feed"] for w in ["black", "light"]]

PNG_FRAMES = {("still", 30), ("feed", 11)}

FRAME = r"""
(T) => {
  window.__calls.length = 0;
  const pond = window.AsciiKoi.pond;
  pond.seek(T);
  const r = document.getElementById("intro-box").getBoundingClientRect();
  return { T, time: pond.time, box: r.width ? [r.left, r.top, r.right, r.bottom] : null,
           calls: window.__calls.filter(c => c[9] === "pond").map(c => c.slice(0, 9)) };
}
"""


def record(browser, scene, size, water, shots):
    w, h, dpr = SIZES[size]
    feeds, times, resize = SCENES[scene]
    if resize:
        w, h = 3440, 1440
    ctx = browser.new_context(viewport={"width": w, "height": h}, device_scale_factor=dpr)
    ctx.add_init_script(INIT)
    page = ctx.new_page()
    page.goto(f"{PAGE}?theme={water}&ui=0")
    page.wait_for_function("document.getElementById('intro-box').classList.contains('go') && document.fonts.status === 'loaded'")
    page.wait_for_timeout(300)
    out = {"size": [w, h], "dpr": dpr, "water": water, "feeds": feeds, "frames": []}
    if resize:
        page.set_viewport_size({"width": resize[0], "height": resize[1]})
        page.wait_for_timeout(400)  # app.js rebuilds the words 120 ms after a resize
        out["resize"] = list(resize)
    for at, x, y in feeds:
        page.evaluate("([at, x, y]) => window.AsciiKoi.pond.at(at, () => window.AsciiKoi.pond.feed(x, y))", [at, x, y])
    for T in times:
        fr = page.evaluate(FRAME, T)
        if shots and (scene, T) in PNG_FRAMES:
            # the pond canvas's own pixels (no page compositing), lossless
            fr["png"] = f"canvas-{scene}-{size}-{water}-{T}.png"
            url = page.evaluate("() => document.getElementById('pond').toDataURL('image/png')")
            (FIX / "shots" / fr["png"]).write_bytes(base64.b64decode(url.split(",", 1)[1]))
        out["frames"].append(fr)
    ctx.close()
    return out


def sanity(name, d):
    for fr in d["frames"]:
        calls = fr["calls"]
        glyphs = {c[1] for c in calls if c[0] == "fillText"}
        tiles = sum(1 for c in calls if c[0] == "fillRect")
        assert len(calls) > 1000, f"{name} T={fr['T']}: only {len(calls)} calls"
        assert tiles > 50, f"{name} T={fr['T']}: {tiles} rects"
        for g in "@~:" if fr["T"] >= 7 else "~":
            if g not in glyphs:
                print(f"  note {name} T={fr['T']}: no '{g}' glyph")
        assert glyphs & set("@%#*+=-:."), f"{name}: no koi glyphs"


def main():
    shots = "--shots" in sys.argv
    (FIX / "shots").mkdir(parents=True, exist_ok=True)
    with sync_playwright() as p:
        b = p.webkit.launch()
        for scene, size, water in PLAN:
            name = f"pond-{scene}-{size}-{water}"
            d = record(b, scene, size, water, shots)
            sanity(name, d)
            (FIX / f"{name}.json").write_text(json.dumps(d, separators=(",", ":")))
            print(name, [len(f["calls"]) for f in d["frames"]])
        b.close()


if __name__ == "__main__":
    main()
