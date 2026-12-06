"""Packs src/ (page, styles, scripts, fonts) into one ../index.html."""
import base64, re, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
s = root / "src"
css = (s / "pond.css").read_text()
for f in ["noto-serif-display-700.woff2", "geist-mono.woff2"]:
    b = base64.b64encode((s / "fonts" / f).read_bytes()).decode()
    css = css.replace(f'url("fonts/{f}")', f'url("data:font/woff2;base64,{b}")')
html = (s / "index.html").read_text()
html = re.sub(r'<link rel="(icon|preload)"[^>]*>\n', "", html)
html = html.replace('<link rel="stylesheet" href="pond.css">', "<style>\n" + css + "\n</style>")
html = html.replace('<div class="ui" id="ui">', '<div class="ui" id="ui" hidden>')
for js in ["pond.js", "app.js"]:
    html = html.replace(f'<script src="{js}"></script>', "<script>\n" + (s / js).read_text().replace("</script", "<\\/script") + "\n</script>")
assert "fonts/" not in html and 'src="' not in html
(root / "index.html").write_text(html)
