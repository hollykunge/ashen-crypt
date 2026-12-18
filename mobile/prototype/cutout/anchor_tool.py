"""画锚点的工具：在 PSD 原画上拖关节圆、裙子切线、飘带和蛛足的折线，存进 split.json，一键重切、看弯折效果。

    python anchor_tool.py            # 在 prototype/cutout 下运行（或双击 anchor_tool.bat），浏览器开 http://127.0.0.1:8765

只在本机开。改动写进 <角色>/source/split.json，存之前的那一版留在 split.prev.json。
"""
import io
import json
import os
import shutil
import subprocess
import sys
import threading
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import numpy as np
from PIL import Image
from psd_tools import PSDImage

import psd_to_rig as P

HERE = Path(__file__).resolve().parent
PORT = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 8765
MOBILE = HERE.parent.parent
LOCK = threading.RLock()
CACHE = {}


def heroes():
    return sorted(p.parent.parent.name for p in HERE.glob("*/source/split.json"))


def split_path(who):
    if who not in heroes():
        raise KeyError(who)
    return HERE / who / "source" / "split.json"


def read_cfg(who):
    return json.loads(split_path(who).read_text(encoding="utf-8"))


def psd_data(who):
    """(图层表, 图层清单, 画布大小)，PSD 没变就用缓存"""
    path = split_path(who).parent / read_cfg(who)["psd"]
    stamp = path.stat().st_mtime
    with LOCK:
        if who in CACHE and CACHE[who][0] == stamp:
            return CACHE[who][1:]
        layers, size = P.load_layers(path)
        info = []
        for gi, group in enumerate(PSDImage.open(path)):
            if "精修原画" in group.name:
                continue
            for layer in group:
                if layer.name in layers:
                    info.append({"name": layer.name, "group": group.name})
        for e in info:
            a = layers[e["name"]][..., 3]
            ys, xs = np.nonzero(a > 0)
            e["box"] = [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1] if len(xs) else [0, 0, 1, 1]
        CACHE[who] = (stamp, P.LayerSet(layers), info, size)
        return CACHE[who][1:]


def circles(who, cfg, seek=None):
    layers, _, _ = psd_data(who)
    with LOCK:
        g = P.geometry(cfg, layers, seek)
    return {k: {"c": [round(float(v), 1) for v in g["C"][k]], "r": round(float(g["R"][k]), 1)} for k in g["C"]}


def auto_circles(who, cfg):
    c = dict(cfg)
    c.pop("anchors", None)
    return circles(who, c)


EDITABLE = ("anchors", "skirt", "chains", "spider_legs", "rivet_from")


def merge(cfg, edit):
    """只收工具里能改的几项，别的照旧"""
    for k in EDITABLE:
        if k in edit and edit[k] is not None:
            cfg[k] = edit[k]
    for part, on in edit.get("mirror", {}).items():
        if part in ("far_upper_arm", "far_thigh"):
            if on:
                cfg["parts"][part]["mirror_of"] = part[4:]
            else:
                cfg["parts"][part].pop("mirror_of", None)
    return cfg


def save(who, edit):
    path = split_path(who)
    cfg = merge(read_cfg(who), edit)
    if not cfg.get("anchors"):
        cfg.pop("anchors", None)
    shutil.copyfile(path, path.with_name("split.prev.json"))
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(cfg, ensure_ascii=False, indent=1), encoding="utf-8", newline="\n")
    os.replace(tmp, path)


def run(args, cwd, timeout=300):
    env = dict(os.environ, PYTHONUTF8="1", PYTHONIOENCODING="utf-8")
    p = subprocess.run(args, cwd=cwd, env=env, capture_output=True, timeout=timeout)
    return p.returncode, (p.stdout + p.stderr).decode("utf-8", "replace")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def send(self, body, kind="application/json; charset=utf-8", code=200, cache=False):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "max-age=3600" if cache else "no-store")
        self.end_headers()
        self.wfile.write(body)

    def local(self):
        """只认本机打开的页面，别的网站借浏览器发来的请求不理"""
        host = (self.headers.get("Host") or "").split(":")[0]
        origin = self.headers.get("Origin")
        ok = host in ("127.0.0.1", "localhost")
        if origin:
            ok = ok and urlparse(origin).netloc == self.headers.get("Host")
        return ok

    def handle_safely(self, fn):
        if not self.local():
            return self.send({"error": "只能在本机打开"}, code=403)
        try:
            fn()
        except (BrokenPipeError, ConnectionError):
            pass
        except BaseException as e:  # psd_to_rig 出错时会 sys.exit，也要告诉页面
            self.send({"error": "%s: %s" % (type(e).__name__, e)}, code=500)

    def do_GET(self):
        self.handle_safely(self.get)

    def do_POST(self):
        self.handle_safely(self.post)

    def get(self):
        u = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if u.path == "/":
            return self.send((HERE / "anchor_tool.html").read_bytes(), "text/html; charset=utf-8")
        if u.path == "/api/list":
            return self.send(heroes())
        who = q.get("who", "")
        if u.path == "/api/state":
            cfg = read_cfg(who)
            _, info, size = psd_data(who)
            return self.send({"cfg": cfg, "layers": info, "size": size, "auto": auto_circles(who, cfg)})
        if u.path == "/layer":
            layers, info, _ = psd_data(who)
            e = next(i for i in info if i["name"] == q["name"])
            x0, y0, x1, y1 = e["box"]
            im = Image.fromarray((layers[e["name"]][y0:y1, x0:x1] * 255 + 0.5).astype(np.uint8), "RGBA")
            buf = io.BytesIO()
            im.save(buf, "PNG", compress_level=1)
            return self.send(buf.getvalue(), "image/png", cache=True)
        split_path(who)  # 认一下角色名
        if u.path == "/rig":
            return self.send((HERE / who / ("rig_nude.json" if q.get("nude") == "1" else "rig.json")).read_bytes())
        if u.path == "/part":
            name = q["file"]
            if not name.replace("_", "").isalnum():
                raise KeyError(name)
            return self.send((HERE / who / ("parts_nude" if q.get("nude") == "1" else "parts") / (name + ".png")).read_bytes(), "image/png")
        if u.path == "/shot":
            return self.send((HERE / who / "source" / "preview.jpg").read_bytes(), "image/jpeg")
        self.send({"error": "没有这个地址"}, code=404)

    def post(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if "application/json" not in (self.headers.get("Content-Type") or ""):
            return self.send({"error": "要 JSON"}, code=400)
        d = json.loads(body)
        who = d["who"]
        if self.path == "/api/snap":
            cfg = merge(read_cfg(who), d["edit"])
            return self.send(circles(who, cfg, (d["name"], d["at"]))[d["name"]])
        if self.path == "/api/auto":  # 换了「翻过来」之类的设置，重算自动圆
            return self.send(auto_circles(who, merge(read_cfg(who), d["edit"])))
        with LOCK:
            if self.path == "/api/save":
                save(who, d["edit"])
                return self.send({"ok": True})
            if self.path == "/api/recut":
                save(who, d["edit"])
                code, log = run([sys.executable, "psd_to_rig.py", who], HERE)
                return self.send({"ok": code == 0, "log": log})
            if self.path == "/api/shot":
                godot = shutil.which("godot")
                if not godot:
                    return self.send({"ok": False, "log": "找不到 godot 命令"})
                split_path(who)
                code, log = run([godot, "--headless", "--path", str(MOBILE), "--import"], MOBILE)
                png = HERE / who / "source" / "_shot.png"
                code, log2 = run([godot, "--path", str(MOBILE), "--script", "res://tests/_yaojing_shot.gd", "--", who,
                                  str(png), "stand,ready,walk,run,attack", "4"], MOBILE)
                if not png.exists():
                    return self.send({"ok": False, "log": (log + log2)[-3000:]})
                Image.open(png).convert("RGB").save(png.with_name("preview.jpg"), quality=88)
                png.unlink()
                return self.send({"ok": True, "log": log2[-1500:]})
        self.send({"error": "没有这个地址"}, code=404)


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    url = "http://127.0.0.1:%d" % PORT
    print("画锚点工具：" + url, flush=True)
    if "--no-open" not in sys.argv:
        webbrowser.open(url)
    srv.serve_forever()
