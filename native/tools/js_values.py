"""Dump reference values from src/pond.js, run in Playwright WebKit, to Checks/Fixtures/values.json.

Exposes the module-private helpers by editing the pond.js TEXT in the test page only
(src/pond.js itself is not changed). Run with the BidFlow venv python:
  "$HOME/BidFlow Transfer/bidflow-LIVE-SOURCE/venv/bin/python" native/tools/js_values.py
"""
import json
import random
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "native/Checks/Fixtures/values.json"

src = (ROOT / "src/pond.js").read_text()
expose = "global.AsciiKoi = { createPond, AsciiMark, seeded };"
assert expose in src
src = src.replace(expose, "global.AsciiKoi = { createPond, AsciiMark, seeded, h2, noise, halfW, tailW, classify, markings, skin, hit, lineGlyphFree: null };")
hook = "\n    function render() {"
assert hook in src
src = src.replace(hook, "\n    global.__getP = () => P;" + hook, 1)

rnd = random.Random(42)
h2_in = []
for _ in range(10000):
    kind = rnd.random()
    if kind < 0.4:
        h2_in.append([rnd.randint(-300, 300), rnd.randint(-300, 300)])
    elif kind < 0.8:
        h2_in.append([rnd.randint(-2**31, 2**31 - 1), rnd.randint(-2**31, 2**31 - 1)])
    else:  # values beyond int32 and fractions: `| 0` must wrap and truncate
        h2_in.append([rnd.uniform(-1e10, 1e10), rnd.uniform(-1e3, 1e3)])
noise_in = [[rnd.uniform(-50, 400), rnd.uniform(-50, 400), rnd.choice([7, 11, 13, 110, 1274, rnd.randint(0, 2000)])] for _ in range(10000)]
fx = [[rnd.uniform(-1e3, 1e3), rnd.uniform(-1e3, 1e3)] for _ in range(5000)] + [[rnd.uniform(-3, 3), rnd.uniform(-3, 3)] for _ in range(5000)]
cls_in = []
for _ in range(20000):
    ahead = 0 if rnd.random() < 0.8 else rnd.uniform(0, 0.08)
    past = 0 if rnd.random() < 0.7 else rnd.uniform(0, 0.1)
    cls_in.append([rnd.uniform(-0.05, 1.05), rnd.uniform(0, 0.25), past, rnd.uniform(0.6, 1.5), ahead, rnd.uniform(0, 0.12)])
skin_in = [[rnd.uniform(-0.05, 0.8), rnd.uniform(-0.2, 0.2), rnd.uniform(0, 1)] for _ in range(3000)]

JS = r"""
({h2_in, noise_in, fx, cls_in, skin_in}) => {
  const K = window.AsciiKoi;
  const out = {};
  out.h2 = h2_in.map(([a, b]) => [a, b, K.h2(a, b)]);
  out.noise = noise_in.map(([x, y, s]) => [x, y, s, K.noise(x, y, s)]);
  out.seeded = [];
  for (let i = 0; i < 14; i++) { const r = K.seeded("koi" + i); out.seeded.push(Array.from({length: 50}, r)); }
  // libm probes: does JavaScriptCore's maths match Darwin's?
  out.libm = fx.map(([a, b]) => [a, b, Math.sin(a), Math.cos(a), Math.atan2(a, b), Math.hypot(a, b), Math.exp(b / 100), Math.abs(b) ** 0.85, Math.pow(Math.abs(a), 2.2), Math.sqrt(Math.abs(a)), Math.hypot(a, b, 1)]);
  out.halfW = Array.from({length: 1101}, (_, i) => { const s = -0.05 + i / 1000; return [s, K.halfW(s), K.tailW(s)]; });
  out.classify = cls_in.map(a => { const r = K.classify(...a); return [...a, r ? 1 : 0, K.hit.kind, K.hit.across, K.hit.rs, K.hit.ra]; });
  const VAR = ["kohaku", "sanke", "kohaku", "sanke", "kohaku", "sanke", "kohaku", "sanke", "kohaku", "tancho", "sanke", "kohaku", "sanke", "kohaku"];
  out.markings = VAR.map((v, i) => K.markings(v, i * 97 + 13));
  out.skin = VAR.map((v, i) => { const f = { seed: i * 97 + 13, marks: K.markings(v, i * 97 + 13) }; return skin_in.map(([s, vn, ac]) => K.skin(f, s, vn, ac)); });
  // palette P for each water, as colors() builds it from the CSS
  out.P = {};
  for (const w of ["pond", "black", "light"]) {
    document.documentElement.dataset.theme = w;
    const cs = getComputedStyle(document.documentElement), v = n => cs.getPropertyValue(n).trim();
    const c = document.createElement("canvas");
    const pond = K.createPond({ canvas: c, palette: () => ({ water: v("--pond"), ink: v("--ink"), accent: v("--accent"), koiLight: v("--koi-light"), koiDark: v("--koi-dark"), dark: v("color-scheme").includes("dark") }), dpr: () => 1 });
    pond.size(800, 600);
    out.P[w] = window.__getP();
  }
  return out;
}
"""

with sync_playwright() as p:
    b = p.webkit.launch()
    page = b.new_page()
    page.goto((ROOT / "src/index.html").as_uri().replace("index.html", "") + "pond.css")  # same origin for the CSS
    page.set_content('<html data-theme="pond"><head><link rel="stylesheet" href="' + (ROOT / "src/pond.css").as_uri() + '"></head><body></body></html>')
    page.wait_for_load_state("load")
    page.add_script_tag(content=src)
    data = page.evaluate(JS, {"h2_in": h2_in, "noise_in": noise_in, "fx": fx, "cls_in": cls_in, "skin_in": skin_in})
    data["skin_in"] = skin_in
    b.close()

def clean(v):  # NaN (halfW below 0) is not JSON: write null
    if isinstance(v, float) and v != v:
        return None
    if isinstance(v, list):
        return [clean(x) for x in v]
    if isinstance(v, dict):
        return {k: clean(x) for k, x in v.items()}
    return v


OUT.write_text(json.dumps(clean(data), allow_nan=False))
print(OUT, OUT.stat().st_size, "bytes;", {k: len(v) for k, v in data.items()})
