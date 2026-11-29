"""人工标关节：每套（光身、每个款式）一个分层 PSD，每个部件一个图层，最上面一个空的 MARK 图层。
在 MARK 图层上，每颗关节铆钉正中点一个品红点；读出来当关节点，相连两节按两颗钉的中心拼。

    python3 mark_joints.py body_f_v2 export   # 出 <角色>/source/marks/<套>.psd（已有的不覆盖）
    python3 mark_joints.py body_f_v2 read     # 读 MARK 图层的点，写回 rig.json（光身）和各款式的 outfit.json（装备）

标记：纯品红 #FF00FF 的实心圆点，直径 4～12 像素，圆心对准铆钉中心，只画在 MARK 图层；只标关节，装饰上的钉不标。
每个部件要标几个点见 export 打印的清单（躯干 5 个：脖子、两肩、两胯；上臂 2 个：肩、肘……）。
点落在哪个部件图层上就算那件的；整层挪动不影响。点对应哪个关节按离现在的关节点最近来分。
读完出一张 marks/检查.png：红十字是读到的关节点。
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent
# 每个部件要标的关节（rig.json 里的键）。靴筒标的是脚踝，读出来换算成靴筒的 pivot
KEYS = {
    "torso": ["neck", "shoulder", "far_shoulder", "hip", "far_hip"],
    "head": ["pivot"],
    "upper_arm": ["pivot", "end"], "far_upper_arm": ["pivot", "end"],
    "forearm": ["pivot", "wrist"], "far_forearm": ["pivot", "wrist"],
    "hand": ["pivot"], "far_hand": ["pivot"],
    "thigh": ["pivot", "end"], "far_thigh": ["pivot", "end"],
    "shin": ["pivot", "ankle"], "far_shin": ["pivot", "ankle"],
    "foot": ["pivot"], "far_foot": ["pivot"],
    "skirt_front": ["pivot"], "skirt_back": ["pivot"],
    "drape_1": ["pivot", "end"], "drape_2": ["pivot"],
    "boot_shaft": ["ankle"], "far_boot_shaft": ["ankle"],
}
NAMES = {"pivot": "上端/挂点", "end": "下端", "wrist": "手腕", "ankle": "脚踝", "neck": "脖子",
         "shoulder": "近侧肩", "far_shoulder": "远侧肩", "hip": "近侧胯", "far_hip": "远侧胯"}


def shin_of(part):
    return "far_shin" if part.startswith("far_") else "shin"


def expected(parts, part, key):
    p = parts[part]
    if part.endswith("boot_shaft"):  # 脚踝在靴筒图里的位置
        s = parts[shin_of(part)]
        return [p["pivot"][0] + s["ankle"][0] - s["pivot"][0], p["pivot"][1] + s["ankle"][1] - s["pivot"][1]]
    return p[key]


def images(who):
    """[(原图, 套名, 图层名, 部件, margin, 款式目录或 None)]"""
    rig = json.load(open(who / "rig.json"))
    parts = rig["parts"]
    out = []
    for part, keys in KEYS.items():
        if part not in parts:
            continue
        f = parts[part].get("file", part)
        base = who / "parts" / f"{f}.png"
        if base.exists():
            out.append((base, "光身", f, part, 0, None))
        for d in sorted((who / "gear").glob("*/*")):
            img = d / f"{f}.png"
            if not img.exists():
                continue
            cfg = json.load(open(d / "outfit.json")) if (d / "outfit.json").exists() else {}
            m = cfg.get("files", {}).get(f, cfg.get("margin", 0))
            out.append((img, d.name, f"{d.parent.name}_{f}", part, m, d))
    return rig, out


def dots(img):
    a = np.asarray(img.convert("RGBA")).astype(int)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    mask = (r > 190) & (b > 190) & (g < 90) & (al > 100)
    seen = np.zeros_like(mask)
    found = []
    for y, x in zip(*np.nonzero(mask)):
        if seen[y, x]:
            continue
        stack, pts = [(y, x)], []
        seen[y, x] = True
        while stack:
            cy, cx = stack.pop()
            pts.append((cy, cx))
            for ny, nx in ((cy + 1, cx), (cy - 1, cx), (cy, cx + 1), (cy, cx - 1)):
                if 0 <= ny < mask.shape[0] and 0 <= nx < mask.shape[1] and mask[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    stack.append((ny, nx))
        if len(pts) >= 4:
            pts = np.array(pts)
            found.append((float(pts[:, 1].mean()), float(pts[:, 0].mean())))
    return found


GAP = 60  # 图层之间留的空


def write_psd(path, size, layers):
    """写一个分层 RGBA 的 PSD（不压缩）。layers：[(图层名, RGBA 图, 左, 上)]，从下往上。"""
    import struct
    w, h = size

    def pascal(name):
        b = name.encode("ascii")
        b = bytes([len(b)]) + b
        return b + b"\0" * (-len(b) % 4)

    records, chans = b"", b""
    for name, im, left, top in layers:
        im = im.convert("RGBA")
        lw, lh = im.size
        planes = [(-1, im.getchannel("A")), (0, im.getchannel("R")), (1, im.getchannel("G")), (2, im.getchannel("B"))]
        rec = struct.pack(">iiiiH", top, left, top + lh, left + lw, 4)
        for cid, ch in planes:
            rec += struct.pack(">hI", cid, 2 + lw * lh)
            chans += struct.pack(">H", 0) + ch.tobytes()
        extra = struct.pack(">II", 0, 0) + pascal(name)
        rec += b"8BIMnorm" + struct.pack(">BBBB", 255, 0, 0, 0) + struct.pack(">I", len(extra)) + extra
        records += rec
    info = struct.pack(">h", -len(layers)) + records + chans  # 负数：合成图的第一个附加通道是透明度
    info += b"\0" * (len(info) % 2)
    layer_mask = struct.pack(">I", len(info)) + info + struct.pack(">I", 0)
    merged = Image.new("RGBA", size, (255, 255, 255, 255))
    for _, im, left, top in layers:
        merged.alpha_composite(im.convert("RGBA"), (left, top))
    with open(path, "wb") as f:
        f.write(b"8BPS" + struct.pack(">H6xHIIHH", 1, 4, h, w, 8, 3))
        f.write(struct.pack(">I", 0) + struct.pack(">I", 0))
        f.write(struct.pack(">I", len(layer_mask)) + layer_mask)
        f.write(struct.pack(">H", 0) + b"".join(merged.getchannel(c).tobytes() for c in "RGBA"))


def export(who):
    _, imgs = images(who)
    sets = {}
    for item in imgs:
        sets.setdefault(item[1], []).append(item)
    out_dir = who / "source/marks"
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, items in sets.items():
        path = out_dir / f"{name}.psd"
        if path.exists():
            print(f"已有 {path.relative_to(who)}，不覆盖")
            continue
        # 每件裁到画出来的范围，从左到右排，一行排满换行
        crops, x, y, row_h, width = [], GAP, GAP, 0, 2400
        for src, _, layer, part, m, d in items:
            im = Image.open(src).convert("RGBA")
            box = im.getchannel("A").getbbox()
            im = im.crop(box)
            if x + im.size[0] + GAP > width and x > GAP:
                x, y, row_h = GAP, y + row_h + GAP, 0
            crops.append((layer, im, x, y, box))
            x += im.size[0] + GAP
            row_h = max(row_h, im.size[1])
        size = (width, y + row_h + GAP)
        layout = {layer: [box[0], box[1]] for layer, im, lx, ly, box in crops}  # 图层左上角是原图里的这一点
        write_psd(path, size, [("BG", Image.new("RGBA", size, (255, 255, 255, 255)), 0, 0)]
                  + [(layer, im, lx, ly) for layer, im, lx, ly, box in crops]
                  + [("MARK", Image.new("RGBA", size), 0, 0)])
        json.dump(layout, open(out_dir / f"{name}.json", "w"), ensure_ascii=False, indent=1)
        print(f"出了 {path.relative_to(who)}")
        for src, _, layer, part, m, d in items:
            print(f"    {layer}：标 {len(KEYS[part])} 个（{'、'.join(NAMES[k] for k in KEYS[part])}）")


def read(who):
    from psd_tools import PSDImage
    rig, imgs = images(who)
    parts = rig["parts"]
    gear = {}
    tiles = []
    by_set = {}
    for item in imgs:
        by_set.setdefault(item[1], {})[item[2]] = item
    for name, items in by_set.items():
        path = who / "source/marks" / f"{name}.psd"
        if not path.exists():
            continue
        psd = PSDImage.open(path)
        layout = json.load(open(path.with_suffix(".json")))
        layers = {l.name: l for l in psd.descendants() if l.kind == "pixel"}
        if "MARK" not in layers:
            print(f"！ {path.name} 里没有 MARK 图层")
            continue
        mark = layers["MARK"]
        found_all = [(x + mark.offset[0], y + mark.offset[1]) for x, y in dots(mark.topil())]
        for layer_name, (src, _, _, part, m, d) in items.items():
            if layer_name not in layers:
                continue
            l = layers[layer_name]
            x0, y0, x1, y1 = l.bbox
            # 这个图层范围里的点，换回原图坐标
            found = [(fx - l.offset[0] + layout[layer_name][0], fy - l.offset[1] + layout[layer_name][1])
                     for fx, fy in found_all if x0 - 4 <= fx <= x1 + 4 and y0 - 4 <= fy <= y1 + 4]
            if not found:
                continue
            keys = KEYS[part]
            if len(found) != len(keys):
                print(f"！ {name} 的 {layer_name} 标了 {len(found)} 个点，应该 {len(keys)} 个，跳过")
                continue
            pairs = sorted(((np.hypot(fx - expected(parts, part, k)[0] - m, fy - expected(parts, part, k)[1] - m), i, k)
                            for i, (fx, fy) in enumerate(found) for k in keys))
            got, used = {}, set()
            for _, i, k in pairs:
                if k not in got and i not in used:
                    got[k], used = [round(found[i][0] - m, 1), round(found[i][1] - m, 1)], used | {i}
            if part.endswith("boot_shaft"):
                s_ = parts[shin_of(part)]
                a = got.pop("ankle")
                got["pivot"] = [round(a[0] - s_["ankle"][0] + s_["pivot"][0], 1), round(a[1] - s_["ankle"][1] + s_["pivot"][1], 1)]
            if part == "forearm" and "split" in parts[part]:  # 近侧前臂在手腕处接手
                got["split"], got["split_x"] = got["wrist"][1], got["wrist"][0]
            if d is None:
                parts[part].update(got)
            else:
                gear.setdefault(d, {})[parts[part].get("file", part)] = got
            print(f"{name} {layer_name}  {got}")
            im = Image.open(src).convert("RGBA")
            bg = Image.new("RGBA", im.size, (90, 95, 100, 255))
            bg.alpha_composite(im)
            dr = ImageDraw.Draw(bg)
            for fx, fy in found:
                dr.line((fx - 12, fy, fx + 12, fy), fill="red", width=2)
                dr.line((fx, fy - 12, fx, fy + 12), fill="red", width=2)
            tiles.append(bg)
    json.dump(rig, open(who / "rig.json", "w"), ensure_ascii=False, indent=1)
    for d, files in gear.items():
        cfg = json.load(open(d / "outfit.json")) if (d / "outfit.json").exists() else {}
        cfg.setdefault("joints", {}).update(files)
        json.dump(cfg, open(d / "outfit.json", "w"), ensure_ascii=False)
    if tiles:
        h = 400
        tiles = [t.resize((max(1, round(t.size[0] * h / t.size[1])), h)) for t in tiles]
        sheet = Image.new("RGB", (sum(t.size[0] + 10 for t in tiles), h), (40, 40, 40))
        x = 0
        for t in tiles:
            sheet.paste(t.convert("RGB"), (x, 0))
            x += t.size[0] + 10
        sheet.save(who / "source/marks/检查.png")
        print("检查图", who / "source/marks/检查.png")


if __name__ == "__main__":
    {"export": export, "read": read}[sys.argv[2]](ROOT / sys.argv[1])
