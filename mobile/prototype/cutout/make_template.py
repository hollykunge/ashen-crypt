"""把裸模部件按拆件配置排成一张 3×4 白底图，给出图当底：AI 在这些部件上原地画衣服，空格里画新件。

    python3 make_template.py body_f_v2 body_f_v2/source/qingshe_fit.json

配置里写了 "base" 的格子（裸模部件图，如 parts/torso.png）放进图里，所有部件同一个缩放 template_scale，
居中摆在自己那一格；其余格子留空给新件（裙片、飘带、靴筒）。存成配置里的 "template"（source/ 下）。
出图后照常用 fit_gear.py 切：base 件对齐回裸模部件，再按 clip 用裸模的轮廓裁一遍，外形和关节跟裸模一致。
"""
import json
import sys
from pathlib import Path

from PIL import Image

W, H = 1536, 1024


def main(who, cfg_path):
    who = Path(__file__).resolve().parent / who
    cfg = json.load(open(cfg_path))
    rows, cols = cfg["grid"]
    k = cfg.get("template_scale", 0.6)
    sheet = Image.new("RGB", (W, H), "white")
    for key, spec in cfg["pieces"].items():
        if "base" not in spec:
            continue
        r, c = map(int, key.rstrip("b").split(","))
        part = Image.open(who / spec["base"]).convert("RGBA")
        part = part.crop(part.getchannel("A").getbbox())
        small = part.resize((round(part.size[0] * k), round(part.size[1] * k)), Image.LANCZOS)
        cw, ch = W / cols, H / rows
        x, y = round(c * cw + (cw - small.size[0]) / 2), round(r * ch + (ch - small.size[1]) / 2)
        if spec.get("room_top"):  # 头上要画头饰：往下放，上面留出地方
            y = round(r * ch + ch - small.size[1] - 14)
        sheet.paste(small, (x, y), small)
    out = who / "source" / cfg["template"]
    sheet.save(out)
    print("底图", out)


if __name__ == "__main__":
    main(*sys.argv[1:])
