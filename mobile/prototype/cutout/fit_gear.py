"""把白底的装备拆件图切开，逐件对齐到光身部件，存成换装目录。

    python3 fit_gear.py body_f_v2 source/parts_fenghuo-1.png fenghuo.json

配置（json）写每一格（行列从 0 数）放到哪：
  {"grid": [3, 4],
   "pieces": {"0,1": {"dir": "gear/armor/凤火", "file": "torso", "like": "parts/torso.png"},
              "0,2": {"dir": "gear/armor/凤火", "file": "skirt_front", "scale_from": "0,1"}},
   "margins": {"gear/armor/凤火": 40}}
like：对齐到这张图的轮廓（找最贴合的横竖缩放和位置），画布跟它一样大，四周再加 margin。
margin：单张图另留的边（凤冠羽毛伸出头很多），写进 outfit.json 的 files。
loose：对齐时伸出 like 轮廓的部分不怎么扣分（头上加了羽毛这种）。
scale_from：跟 like 一起写时，缩放定死成那一格的（等比），只找位置（靴筒比原来的高，别压扁）。
没有 like 时：没有对应光身件的新件（裙片、飘带），沿用那一格的缩放，紧贴裁切、四周加 margin。
mirror_of：远侧件直接复用另一格的结果再对齐到自己的 like（只出了一只靴子时）。
白底和镂空处的白都抠成透明，所以装备上不能画白色。打印每件的重合度，再出一张对齐检查图。
"""
import json
import sys
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image

DOWN = 3  # 找对齐时先缩小这么多倍算


def key_white(im):
    rgb = np.asarray(im.convert("RGB")).astype(np.float32)
    lo = rgb.min(axis=2)
    a = np.clip((246.0 - lo) / 36.0, 0.0, 1.0)
    # 边缘半透明的像素原来混了白底，去掉白底还原颜色
    safe = np.maximum(a, 1e-3)[..., None]
    col = np.clip((rgb - 255.0 * (1.0 - a[..., None])) / safe, 0, 255)
    return np.dstack([col, a * 255.0]).astype(np.uint8)


def components(mask):
    h, w = mask.shape
    label = np.zeros((h, w), np.int32)
    found = []
    for y0, x0 in zip(*np.nonzero(mask)):
        if label[y0, x0]:
            continue
        n = len(found) + 1
        label[y0, x0] = n
        q = deque([(y0, x0)])
        pts = []
        while q:
            y, x = q.popleft()
            pts.append((y, x))
            for yy, xx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if 0 <= yy < h and 0 <= xx < w and mask[yy, xx] and not label[yy, xx]:
                    label[yy, xx] = n
                    q.append((yy, xx))
        found.append(np.array(pts))
    return label, found


def cells(rgba, rows, cols):
    """按格子收件：同一格里的连通块（流苏、碎片）合成一件。"""
    h, w = rgba.shape[:2]
    label, comps = components(rgba[..., 3] > 128)
    out = {}
    for i, pts in enumerate(comps):
        if len(pts) < 40:
            continue
        cy, cx = pts.mean(axis=0)
        key = f"{int(cy * rows / h)},{int(cx * cols / w)}"
        out.setdefault(key, []).append(i + 1)
    pieces = {}
    for key, ids in out.items():
        keep = np.isin(label, ids)
        # 把挨着的半透明边缘也带上
        grow = keep.copy()
        for _ in range(3):
            g = grow.copy()
            g[1:] |= grow[:-1]; g[:-1] |= grow[1:]; g[:, 1:] |= grow[:, :-1]; g[:, :-1] |= grow[:, 1:]
            grow = g
        part = rgba.copy()
        part[..., 3] = np.where(grow, part[..., 3], 0)
        ys, xs = np.nonzero(part[..., 3] > 8)
        pieces[key] = Image.fromarray(part[ys.min():ys.max() + 1, xs.min():xs.max() + 1])
    return pieces


def place(canvas, img, x, y):
    """贴到画布上，伸出画布的部分剪掉（会打印出来，太多就加大 margin）。"""
    cx, cy = max(0, -x), max(0, -y)
    img = img.crop((cx, cy, min(img.size[0], canvas.size[0] - x), min(img.size[1], canvas.size[1] - y)))
    lost = 1 - img.size[0] * img.size[1] / max(1, (img.size[0] + cx) * (img.size[1] + cy))
    if cx or cy or lost > 0.001:
        print(f"  伸出画布被剪掉一些（左上 {cx},{cy}）")
    canvas.alpha_composite(img, (x + cx, y + cy))


def small(mask_img, size):
    return np.asarray(mask_img.getchannel("A").resize(size, Image.BILINEAR)).astype(np.float32) / 255.0


def fit(piece, like, loose, fixed=None):
    """找 piece 横竖各缩多少、放在 like 画布哪里，轮廓最贴合。返回 (sx, sy, dx, dy, 重合度)。"""
    lw, lh = like.size
    B = small(like, (lw // DOWN, lh // DOWN))
    bb = np.nonzero(B > 0.5)
    guess_y = (bb[0].max() - bb[0].min() + 1) * DOWN / piece.size[1]
    guess_x = (bb[1].max() - bb[1].min() + 1) * DOWN / piece.size[0]
    guess = (guess_x + guess_y) / 2
    best = None
    k_out = 0.25 if loose else 1.0
    tries = [(f, g) for f in np.arange(0.8, 1.21, 0.025) for g in np.arange(0.8, 1.21, 0.025)]
    for fx, fy in tries if fixed is None else [(1, 1)]:
        sx, sy = (guess * fx, guess * fy) if fixed is None else fixed
        gw, gh = max(1, round(piece.size[0] * sx / DOWN)), max(1, round(piece.size[1] * sy / DOWN))
        G = small(piece, (gw, gh))
        H, W = B.shape[0] + gh, B.shape[1] + gw
        fb = np.fft.rfft2(B, (H, W))
        fg = np.fft.rfft2(G[::-1, ::-1], (H, W))
        ov = np.fft.irfft2(fb * fg, (H, W))  # ov[y, x]：G 左上角放在 (y-gh+1, x-gw+1)
        score = ov - (B.sum() - ov) - k_out * (G.sum() - ov)
        y, x = np.unravel_index(np.argmax(score), score.shape)
        s = score[y, x]
        if best is None or s > best[0]:
            iou = ov[y, x] / (B.sum() + G.sum() - ov[y, x])
            best = (s, sx, sy, (x - gw + 1) * DOWN, (y - gh + 1) * DOWN, iou)
    return best[1:]


def main():
    who, sheet, cfg_path = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
    cfg = json.load(open(cfg_path))
    rows, cols = cfg["grid"]
    pieces = cells(key_white(Image.open(who / sheet)), rows, cols)
    margins = cfg.get("margins", {})
    per_file = {}
    done = {}
    checks = []
    for key, spec in cfg["pieces"].items():
        piece = pieces[spec.get("mirror_of", key)] if "mirror_of" in spec else pieces[key]
        m = spec.get("margin", margins.get(spec["dir"], 0))
        if "margin" in spec:
            per_file.setdefault(spec["dir"], {})[spec["file"]] = m
        out_dir = who / spec["dir"]
        out_dir.mkdir(parents=True, exist_ok=True)
        if "like" in spec:
            like = Image.open(who / spec["like"]).convert("RGBA")
            fixed = None
            if "scale_from" in spec:
                fixed = (sum(done[spec["scale_from"]]) / 2,) * 2
            sx, sy, dx, dy, iou = fit(piece, like, spec.get("loose", False), fixed)
            done[key] = (sx, sy)
            big = piece.resize((round(piece.size[0] * sx), round(piece.size[1] * sy)), Image.LANCZOS)
            canvas = Image.new("RGBA", (like.size[0] + 2 * m, like.size[1] + 2 * m))
            place(canvas, big, dx + m, dy + m)
            canvas.save(out_dir / f"{spec['file']}.png")
            print(f"{key} → {spec['dir']}/{spec['file']}  缩放 {sx:.2f}×{sy:.2f}  重合度 {iou:.2f}")
            check = Image.new("RGBA", like.size, (245, 235, 215, 255))
            ghost = like.copy()
            ghost.putalpha(like.getchannel("A").point(lambda v: v // 2))
            check.alpha_composite(ghost)
            check.alpha_composite(canvas.crop((m, m, m + like.size[0], m + like.size[1])))
            checks.append(check)
        else:
            sx, sy = done[spec["scale_from"]]
            k = spec.get("scale", 1.0)
            big = piece.resize((round(piece.size[0] * sx * k), round(piece.size[1] * sy * k)), Image.LANCZOS)
            canvas = Image.new("RGBA", (big.size[0] + 2 * m, big.size[1] + 2 * m))
            canvas.alpha_composite(big, (m, m))
            canvas.save(out_dir / f"{spec['file']}.png")
            print(f"{key} → {spec['dir']}/{spec['file']}  {big.size[0]}×{big.size[1]}（不含 margin）")
            check = Image.new("RGBA", big.size, (245, 235, 215, 255))
            check.alpha_composite(big)
            checks.append(check)
    for d, m in margins.items():
        (who / d).mkdir(parents=True, exist_ok=True)
        out = {"margin": m}
        if d in per_file:
            out["files"] = per_file[d]
        json.dump(out, open(who / d / "outfit.json", "w"))
    h = max(c.size[1] for c in checks)
    sheet_img = Image.new("RGB", (sum(c.size[0] + 20 for c in checks), h), (90, 60, 40))
    x = 0
    for c in checks:
        sheet_img.paste(c.convert("RGB"), (x, 0))
        x += c.size[0] + 20
    out = Path(cfg_path).with_suffix(".check.png")
    sheet_img.save(out)
    print("对齐检查图", out)


if __name__ == "__main__":
    main()
