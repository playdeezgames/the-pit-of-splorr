#!/usr/bin/env python3
"""Renders the real build to assets/screenshots/*.png (800 by 1008) with headless Chrome and tools/shot.js, then
draws assets/cover.png (630 by 500, itch.io's cover size). Needs google-chrome and PIL. Run tools/build.sh first."""
import base64, functools, http.server, io, os, re, shutil, subprocess, tempfile, threading
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCENES = ["title", "queue", "shaft", "burp", "nearly", "full", "cover"]
# Compiling the wasm in the background lets headless Chrome's virtual clock run out first.
NOW = """<script>WebAssembly.instantiate = async (b, i) => { const m = new WebAssembly.Module(b); return { module: m, instance: new WebAssembly.Instance(m, i) }; };
WebAssembly.instantiateStreaming = async (r, i) => WebAssembly.instantiate(await (await r).arrayBuffer(), i); window.AudioContext = undefined;</script>"""


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


def shot(tmp, port, scene):
    out = subprocess.run(["google-chrome", "--headless=new", "--disable-gpu", "--window-size=1000,1250", f"--user-data-dir={tmp}/{scene}",
                          "--virtual-time-budget=5000", "--dump-dom", f"http://127.0.0.1:{port}/shot.html?scene={scene}"],
                         capture_output=True, text=True, timeout=50).stdout
    data = re.search(r'id="shot">data:image/png;base64,([^<]+)', out)
    if not data:
        raise SystemExit(f"no picture of {scene}")
    im = Image.open(io.BytesIO(base64.b64decode(data[1]))).convert("RGB")
    assert im.size == (800, 1008), im.size
    return im


def title(text, scale, color):
    """The text in m5x7: 8 by 9 cells, 16 to a row, from the space on."""
    font = Image.open(f"{ROOT}/assets/font/m5x7.png").convert("RGBA").getchannel("A")
    mask, width = Image.new("L", (len(text) * 8, 9)), 0
    for ch in text:
        i = ord(ch) - 32
        cell = font.crop((i % 16 * 8, i // 16 * 9, i % 16 * 8 + 8, i // 16 * 9 + 9))
        box = cell.getbbox()
        mask.paste(255, (width, 0), cell)
        width += box[2] + 1 if box else 3
    mask = mask.crop(mask.getbbox())
    mask = mask.resize((mask.width * scale, mask.height * scale), Image.NEAREST)
    return Image.new("RGB", mask.size, color), mask


with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
    web = f"{tmp}/web"
    shutil.copytree(f"{ROOT}/build/web", web)
    page = open(f"{web}/index.html").read().replace("<head>", "<head>" + NOW, 1)
    open(f"{web}/shot.html", "w").write(page.replace("</body>", f"<script>{open(f'{ROOT}/tools/shot.js').read()}</script></body>"))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=web))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with ThreadPoolExecutor(3) as pool:
        shots = dict(zip(SCENES, pool.map(lambda s: shot(tmp, server.server_port, s), SCENES)))
    server.shutdown()

os.makedirs(f"{ROOT}/assets/screenshots", exist_ok=True)
for n, scene in enumerate(SCENES[:-1], 1):
    shots[scene].save(f"{ROOT}/assets/screenshots/0{n}-{scene}.png", optimize=True)

# The cover: the long piece over its shaft, the pit's eyes on it, under the title.
cover = shots["cover"].crop((0, 40, 800, 675)).resize((630, 500), Image.LANCZOS)
cover.paste((12, 9, 7), (90, 0, 540, 50)) # not the next piece
for text, y, scale, color in (("THE PIT", 66, 11, (255, 255, 255)), ("OF SPLORR!!", 156, 6, (255, 201, 74))):
    picture, mask = title(text, scale, color)
    cover.paste(picture, ((630 - mask.width) // 2, y), mask)
cover.save(f"{ROOT}/assets/cover.png", optimize=True)
