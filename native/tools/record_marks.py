"""Record the clock ("wordmark") and day ("wordmark-tag") canvases of src/index.html in Playwright WebKit.

Writes native/Checks/Fixtures/mark-<size>-<water>.json. The page's Date is fixed at 2026-12-05 19:02
(then 19:03 for the minute rebuild). pond.js and app.js are served with small edits that only EXPOSE
internals (coverage, measure, glow pixels); src/ is not changed.

  "$HOME/BidFlow Transfer/bidflow-LIVE-SOURCE/venv/bin/python" native/tools/record_marks.py
"""
import datetime as dt
import json

from playwright.sync_api import sync_playwright

from record_fixtures import INIT, PAGE, SIZES, FIX, ROOT

pond_js = (ROOT / "src/pond.js").read_text()
a = "const s = Math.min(1, o.maxW / mw);"
assert a in pond_js
pond_js = pond_js.replace(a, a + " canvas.__m = { asc, desc, left, tw, pad, mw, mh, s, font: o.font, text: o.text, cw: o.cw, ch: o.ch };")
b = "return { build, draw, get glow() { return glow; }, get size() { return { w: cols * cw, h: rows * ch }; } };"
assert b in pond_js
pond_js = pond_js.replace(b, "return { build, draw, get glow() { return glow; }, get size() { return { w: cols * cw, h: rows * ch }; }, get cov() { return Array.from(cov); }, get born() { return Array.from(born); }, get G() { return gimg ? Array.from(gimg.data) : null; }, get cols() { return cols; }, get rows() { return rows; } };")
app_js = (ROOT / "src/app.js").read_text()
c = "  pond.start();\n"
assert c in app_js
app_js = app_js.replace(c, "  window.__koi = { title, tag, setCurrent: w => { current = w; }, words, buildWords };\n" + c)

RECT = "s => { const e = document.querySelector(s); if (!e) return null; const r = e.getBoundingClientRect(); return [r.left, r.top, r.width, r.height]; }"

DRAW = """
(now) => {
  window.__calls.length = 0;
  const K = window.__koi;
  K.title.draw(now); K.tag.draw(now);
  const pick = n => window.__calls.filter(c => c[9] === n).map(c => c.slice(0, 9));
  return { now, title: pick("wordmark"), tag: pick("wordmark-tag"), titleG: K.title.G, tagG: K.tag.G };
}
"""

STATE = """
() => {
  const K = window.__koi, rect = %s;
  const m = n => { const c = document.querySelector(n); return c.__m; };
  const ds = getComputedStyle(document.getElementById("intro-date"));
  const one = (mk, sel) => ({ measure: m(sel), cov: mk.cov, born: mk.born, cols: mk.cols, rows: mk.rows,
    canvas: rect(sel), px: [document.querySelector(sel).width, document.querySelector(sel).height] });
  return { title: one(K.title, ".wordmark"), tag: one(K.tag, ".wordmark-tag"),
    box: rect("#intro-box"), date: rect("#intro-date"), glows: [...document.querySelectorAll(".mark-glow")].map(g => { const r = g.getBoundingClientRect(); return [r.left, r.top, r.width, r.height, g.width, g.height]; }),
    dateText: document.getElementById("intro-date").textContent,
    dateStyle: { font: ds.font, fontSize: ds.fontSize, fontWeight: ds.fontWeight, letterSpacing: ds.letterSpacing, color: ds.color, transform: ds.textTransform, lineHeight: ds.lineHeight } };
}
""" % RECT


def record(browser, size, water):
    w, h, dpr = SIZES[size]
    ctx = browser.new_context(viewport={"width": w, "height": h}, device_scale_factor=dpr)
    ctx.add_init_script(INIT)
    ctx.route("**/pond.js", lambda r: r.fulfill(body=pond_js, content_type="text/javascript"))
    ctx.route("**/app.js", lambda r: r.fulfill(body=app_js, content_type="text/javascript"))
    page = ctx.new_page()
    page.clock.set_fixed_time(dt.datetime(2026, 12, 5, 19, 2, 0))
    page.goto(f"{PAGE}?theme={water}&ui=0")
    page.wait_for_function("document.getElementById('intro-box').classList.contains('go') && document.fonts.status === 'loaded'")
    page.wait_for_timeout(300)
    page.evaluate("() => window.AsciiKoi.pond.seek(30)")
    out = {"size": [w, h], "dpr": dpr, "water": water, "pondT": 30}
    out["first"] = page.evaluate(STATE)
    t0, g0 = out["first"]["title"]["born"][0], out["first"]["tag"]["born"][0]
    out["draws"] = [page.evaluate(DRAW, t0 + d) for d in (0.1, 0.6, 3.0)]
    # the minute ticks: 19:03; only cells that changed settle again
    page.clock.set_fixed_time(dt.datetime(2026, 12, 5, 19, 3, 0))
    page.evaluate("async () => { const K = window.__koi; K.setCurrent(K.words()); await K.title.build(200); await K.tag.build(200.35); }")
    out["second"] = page.evaluate(STATE)
    out["draws2"] = [page.evaluate(DRAW, 200 + d) for d in (0.05, 0.5, 3.0)]
    out["builds"] = [t0, g0, 200, 200.35]
    ctx.close()
    return out


def main():
    with sync_playwright() as p:
        b = p.webkit.launch()
        for size in SIZES:
            for water in ["pond", "light"]:
                d = record(b, size, water)
                n = [len(x["title"]) + len(x["tag"]) for x in d["draws"] + d["draws2"]]
                assert all(k > 100 for k in n), n
                (FIX / f"mark-{size}-{water}.json").write_text(json.dumps(d, separators=(",", ":")))
                print(size, water, n, d["first"]["title"]["measure"], d["first"]["box"])
        b.close()


if __name__ == "__main__":
    main()


TEXTS = ["08:47", "23:59", "10:10", "16:36", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
RASTER = """async (texts) => { const r = {};
  for (const t of texts) { const f = /:/.test(t) ? '700 230px "Noto Serif Display", "Iowan Old Style", Georgia, serif' : '700 84px "Noto Serif Display", "Iowan Old Style", Georgia, serif';
    await document.fonts.load(f, t);
    const m = document.createElement("canvas").getContext("2d", { willReadFrequently: true }); m.font = f;
    const met = m.measureText(t); const asc = Math.ceil(met.actualBoundingBoxAscent), desc = Math.ceil(met.actualBoundingBoxDescent);
    const left = Math.ceil(met.actualBoundingBoxLeft), tw = Math.ceil(met.actualBoundingBoxLeft + met.actualBoundingBoxRight);
    const pad = Math.ceil(asc * 0.05), mw = Math.max(1, tw + pad * 2), mh = Math.max(1, asc + desc + pad * 2);
    m.canvas.width = mw; m.canvas.height = mh; m.font = f; m.fillStyle = "#000"; m.fillText(t, pad + left, pad + asc);
    const d = m.getImageData(0, 0, mw, mh).data; const a = []; for (let i = 3; i < d.length; i += 4) a.push(d[i]);
    r[t] = { size: /:/.test(t) ? 230 : 84, mw, mh, a }; }
  return r; }"""


def text_rasters():
    """mark-text.json: WebKit's raw text raster for every digit and weekday, for the exact TextRaster check."""
    with sync_playwright() as p:
        b = p.webkit.launch()
        pg = b.new_page()
        pg.goto(PAGE + "?ui=0")
        pg.wait_for_function("document.fonts.status === 'loaded'")
        out = pg.evaluate(RASTER, TEXTS)
        b.close()
    (FIX / "mark-text.json").write_text(json.dumps(out, separators=(",", ":")))
    print("mark-text.json", list(out))


if __name__ == "__main__":
    text_rasters()
