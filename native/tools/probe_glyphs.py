"""Probe how WebKit's canvas places one glyph (textAlign center, textBaseline middle) for the atlas.

Writes Checks/Fixtures/mark-glyph-probe.json: for each font, scale, glyph and position, the alpha pixels of a
48x48 device-pixel canvas with white text on transparent.
"""
import json
import sys

from playwright.sync_api import sync_playwright

from record_fixtures import FIX, PAGE

CASES = {"fonts": ['600 10px', '600 13px', 'bold 8.5px', 'bold 4.8px'], "glyphs": ["@", "·", "~", "|", "o", "°", "%"],
         "pos": [[20, 20], [20.25, 20.25], [20.5, 20.5], [20.75, 20.75], [20.1, 20.6], [20.4, 20.9]], "scales": [1, 2]}
JS = r"""async (C) => { const out = [];
  await document.fonts.load('600 13px "Geist Mono"'); await document.fonts.load('700 13px "Geist Mono"');
  for (const s of C.scales) for (const f of C.fonts) for (const g of C.glyphs) for (const [x, y] of C.pos) {
    const c = document.createElement("canvas"); c.width = 48; c.height = 48; const k = c.getContext("2d");
    k.setTransform(s, 0, 0, s, 0, 0); k.font = f + ' "Geist Mono", ui-monospace, Menlo, monospace'; k.textAlign = "center"; k.textBaseline = "middle";
    k.fillStyle = "#fff"; k.fillText(g, x / s * (s === 2 ? 1 : 1), y / s * (s === 2 ? 1 : 1));
    const d = k.getImageData(0, 0, 48, 48).data, a = []; for (let i = 3; i < d.length; i += 4) a.push(d[i]);
    out.push({ s, f, g, x: x / s, y: y / s, a, w: k.measureText(g).width });
  } return out; }"""

with sync_playwright() as p:
    b = p.webkit.launch()
    pg = b.new_page()
    pg.goto(PAGE + "?ui=0")
    pg.wait_for_function("document.fonts.status === 'loaded'")
    out = pg.evaluate(JS, CASES)
    b.close()
(FIX / "mark-glyph-probe.json").write_text(json.dumps(out, separators=(",", ":")))
print(len(out), "cases", file=sys.stderr)
