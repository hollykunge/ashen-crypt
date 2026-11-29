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
trim：只留上面这么多（0～1），剪掉多画的手。align: bottom：贴着 like 轮廓的下沿放（脚踝环）。
pivot：新件顶上的铆钉放到骨骼里这件的 pivot（换哪款都绕同一点转）；length：铆钉到下端缩成多长；
scale_like：跟另一件新件同样缩放。
mirror_of：远侧件直接复用另一格的结果再对齐到自己的 like（只出了一只靴子时）。
rivet_at：件上的铆钉（rivet_band 写它在哪段高度，0～1）放到 like 画布这一点，靴筒下沿的铆钉压在脚踝关节上。
base：（配合 make_template.py）这一格放裸模的这件部件当底图，AI 在上面原地画衣服，切回来按底图的缩放还原。
clip：外形严格用裸模的：衣服画到轮廓往里这么多像素，最外一圈是裸模自己的描边，裸模垫在底下（镂空露出皮肤）。
underlay：只把裸模垫在底下、不裁（高跟鞋的鞋跟伸出脚外）。
白底和镂空处的白都抠成透明，所以装备上不能画白色。打印每件的重合度，再出一张对齐检查图。
"""
import json
import sys
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image

DOWN = 3  # 找对齐时先缩小这么多倍算


def _grow(mask, n=1):
    for _ in range(n):
        g = mask.copy()
        g[1:] |= mask[:-1]; g[:-1] |= mask[1:]; g[:, 1:] |= mask[:, :-1]; g[:, :-1] |= mask[:, 1:]
        mask = g
    return mask


def bleed(rgb, known, n):
    """known 以外的像素用旁边已知像素的平均色往外填 n 圈（边缘不带白底的颜色）。"""
    rgb = rgb.astype(np.float32).copy()
    known = known.copy()
    for _ in range(n):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(known.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            k = np.roll(known, (dy, dx), (0, 1))
            acc += np.roll(rgb, (dy, dx), (0, 1)) * k[..., None]
            cnt += k
        new = (~known) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        known = known | new
    return rgb


HOLE_MIN = 60  # 封闭的白块至少这么大才算镂空抠掉；更小的是铆钉、珠子上的高光，留着


def key_white(im):
    """白底抠成透明：跟图边连着的白底，加上够大的封闭白块（镂空）。边缘 2 像素按深浅渐隐，颜色取里面的，不带白边。"""
    rgb = np.asarray(im.convert("RGB")).astype(np.float32)
    lo = rgb.min(axis=2)
    light = (lo >= 228) & (rgb.max(axis=2) - lo < 24)
    label, comps = components(light)
    h, w = light.shape
    bg = np.zeros_like(light)
    for i, pts in enumerate(comps):
        ys, xs = pts[:, 0], pts[:, 1]
        if len(pts) >= HOLE_MIN or ys.min() == 0 or xs.min() == 0 or ys.max() == h - 1 or xs.max() == w - 1:
            bg[ys, xs] = True
    fg = ~bg
    # 边上两圈：混了白底的浅色像素，按多浅定透明度，颜色换成再往里一点的颜色
    band = fg & _grow(bg, 2)
    a = np.where(band, np.clip((250.0 - lo) / 110.0, 0.0, 1.0), fg.astype(np.float32))
    col = bleed(rgb, fg & ~band, 3)
    col = np.where(band[..., None], col, rgb)
    return np.dstack([np.clip(col, 0, 255), a * 255.0]).astype(np.uint8)


def resize(img, size):
    """按预乘透明度缩放，半透明边缘不发黑、不发白。"""
    return img.convert("RGBa").resize(size, Image.LANCZOS).convert("RGBA")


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


def rivet(piece, band=(0.0, 0.25)):
    """铜铆钉的中心：默认在上面四分之一里找最圆的一块金色，band 改找的高度范围（0～1）。"""
    im = np.asarray(piece).astype(int)
    r, g, b, a = im[..., 0], im[..., 1], im[..., 2], im[..., 3]
    gold = (a > 128) & (r > 110) & (g > 0.4 * r) & (r > b + 50)  # 铜色和铆钉顶上的高光
    gold[:round(piece.size[1] * band[0])] = False
    gold[round(piece.size[1] * band[1]):] = False
    # 腐蚀几圈，断开和金边、腰带连着的细线，剩下的圆块就是铆钉
    for _ in range(3):
        e = gold.copy()
        e[1:] &= gold[:-1]; e[:-1] &= gold[1:]; e[:, 1:] &= gold[:, :-1]; e[:, :-1] &= gold[:, 1:]
        gold = e
    label, comps = components(gold)
    def roundness(pts):
        h = np.ptp(pts[:, 0]) + 1
        w = np.ptp(pts[:, 1]) + 1
        return len(pts) * min(h, w) / max(h, w) * (len(pts) / (h * w))
    comps = [c for c in comps if len(c) >= 12]
    if not comps:
        raise ValueError("找不到铆钉")
    best = max(comps, key=roundness)
    cy, cx = best.mean(axis=0)
    return float(cx), float(cy)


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
        if "trim" in spec:  # 只留上面这么多（AI 把手连在前臂上画了，剪到手镯下沿）
            piece = piece.crop((0, 0, piece.size[0], round(piece.size[1] * spec["trim"])))
            ys = np.nonzero(np.asarray(piece.getchannel("A")).max(axis=1) > 8)[0]
            piece = piece.crop((0, 0, piece.size[0], ys.max() + 1))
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
            if "base" in spec and "template_scale" in cfg:
                # 底图上这件就是裸模部件按 template_scale 缩的：缩放还原回去是定的，只找位置
                fixed = (1 / cfg["template_scale"],) * 2
            sx, sy, dx, dy, iou = fit(piece, like, spec.get("loose", False), fixed)
            done[key] = (sx, sy)
            big = resize(piece, (round(piece.size[0] * sx), round(piece.size[1] * sy)))
            if spec.get("align") == "bottom":
                # 小件（脚踝环）贴着 like 轮廓的最下沿、左右居中，不靠重合度找位置
                a = np.asarray(like.getchannel("A")) > 128
                rows = np.nonzero(a.any(axis=1))[0]
                low = a[rows.max() - max(3, (rows.max() - rows.min()) // 8):rows.max() + 1]
                cx = np.nonzero(low.any(axis=0))[0].mean()
                dx, dy = round(cx - big.size[0] / 2), rows.max() + 1 - big.size[1]
            if "rivet_at" in spec:
                # 靴筒、脚踝环上的铆钉压在脚踝关节上（rivet_band 指铆钉在件的哪一段高度）
                rx, ry = rivet(big, tuple(spec.get("rivet_band", [0.0, 1.0])))
                dx, dy = round(spec["rivet_at"][0] - rx), round(spec["rivet_at"][1] - ry)
            canvas = Image.new("RGBA", (like.size[0] + 2 * m, like.size[1] + 2 * m))
            place(canvas, big, dx + m, dy + m)
            if "clip" in spec or "underlay" in spec:
                # 裸模这片垫在底下：衣服的镂空露出的是皮肤，不是透明的洞
                under = Image.new("RGBA", canvas.size)
                under.alpha_composite(like, (m, m))
                body = np.asarray(under.getchannel("A")) > 8
                if "clip" in spec:
                    # 外形就是裸模的：衣服只画到轮廓往里 clip 像素，最外一圈用裸模自己的描边，边缘干净没有毛刺
                    inner = ~_grow(~body, spec["clip"])
                    a = np.asarray(canvas).copy()
                    a[..., 3] = np.where(inner, a[..., 3], 0)
                    canvas = Image.fromarray(a)
                under.alpha_composite(canvas)
                canvas = under
            canvas.save(out_dir / f"{spec['file']}.png")
            print(f"{key} → {spec['dir']}/{spec['file']}  缩放 {sx:.2f}×{sy:.2f}  重合度 {iou:.2f}")
            check = Image.new("RGBA", like.size, (245, 235, 215, 255))
            ghost = like.copy()
            ghost.putalpha(like.getchannel("A").point(lambda v: v // 2))
            check.alpha_composite(ghost)
            check.alpha_composite(canvas.crop((m, m, m + like.size[0], m + like.size[1])))
            checks.append(check)
        else:
            sx, sy = done[spec["scale_from"]] if "scale_from" in spec else (1.0, 1.0)
            k = spec.get("scale", 1.0)
            if "scale_like" in spec:  # 跟另一件新件同样缩放（飘带下节跟上节）
                sx, sy, k = done[spec["scale_like"]][0], done[spec["scale_like"]][1], 1.0
            if "length" in spec:  # 铆钉到下端缩成这么长（和骨骼里上节的 end 对上）
                ry = rivet(piece)[1]
                k = spec["length"] / ((piece.size[1] - ry) * (sx + sy) / 2)
            done[key] = (sx * k, sy * k)
            big = resize(piece, (round(piece.size[0] * sx * k), round(piece.size[1] * sy * k)))
            if "pivot" in spec:
                # 顶上的铆钉放到骨骼里这件的 pivot（加 margin），换哪款都绕同一个点转
                rx, ry = rivet(big)
                px, py = spec["pivot"][0] + m - rx, spec["pivot"][1] + m - ry
                canvas = Image.new("RGBA", (round(px) + big.size[0] + m, round(py) + big.size[1] + m))
                place(canvas, big, round(px), round(py))
            else:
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
        prev = who / d / "outfit.json"
        if prev.exists() and "joints" in json.load(open(prev)):
            # 人工标的关节点留着；图重切过的话位置可能变了，要重新标（mark_joints.py）
            out["joints"] = json.load(open(prev))["joints"]
            print(f"{d} 保留了标过的关节点；重切的图要重新标")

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
