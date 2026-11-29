"""v3 底身：把一张透明底拆件图切成 parts/，自动找关节铆钉，照 v2 的动作参数写 rig.json。

    python3 body_f_v3/source/build_rig.py body_f_v3/source/parts-2.png     # 在 prototype/cutout 下运行

拆件图要照 v2 的排布（source/v2-parts-layout.png）：最上头、中间躯干，左列是近侧（右）上臂、前臂、手、拳，
右列是远侧（左）上臂、前臂、手，中间两条大腿、两条小腿、两只脚，左边那只是近侧。
关节：先按每件的形状估一个位置，再在附近找「暗圈包着亮心」的圆钉，找到的点打印出来，
出一张 source/rig-check.png（红十字是关节）。不准的话可以照 v2 的办法人工标（mark_joints.py）。
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

HERE = Path(__file__).resolve().parent
WHO = HERE.parent
V2 = WHO.parent / "body_f_v2"
PAD = 6  # 每件四周留的透明边
RIVET_R = 9.0  # 拆件图里铆钉半径（像素）


def pieces(rgba):
    """按透明度分连通块，太小的碎屑并进最近的大块（发丝）"""
    alpha = rgba[:, :, 3] > 16
    lab, n = ndimage.label(alpha)
    sizes = ndimage.sum(alpha, lab, range(1, n + 1))
    big = [i + 1 for i, s in enumerate(sizes) if s >= 1500]
    centers = {i: np.array(ndimage.center_of_mass(alpha, lab, i)) for i in range(1, n + 1)}
    for i in range(1, n + 1):
        if i in big:
            continue
        near = min(big, key=lambda j: np.linalg.norm(centers[i] - centers[j]))
        lab[lab == i] = near
    out = []
    for i in big:
        ys, xs = np.nonzero(lab == i)
        out.append({"id": i, "box": (xs.min(), ys.min(), xs.max() + 1, ys.max() + 1), "mask": lab == i})
    return out


def name_pieces(ps, width):
    if len(ps) != 15:
        sys.exit("拆件图里应该正好 15 件，找到 %d 件" % len(ps))
    cx = lambda p: (p["box"][0] + p["box"][2]) / 2
    cy = lambda p: (p["box"][1] + p["box"][3]) / 2
    left = sorted([p for p in ps if cx(p) < width * 0.3], key=cy)
    right = sorted([p for p in ps if cx(p) > width * 0.7], key=cy)
    mid = sorted([p for p in ps if width * 0.3 <= cx(p) <= width * 0.7], key=cy)
    if (len(left), len(right), len(mid)) != (4, 3, 8):
        sys.exit("排布不对：左列 %d 件、右列 %d 件、中间 %d 件（应为 4、3、8）" % (len(left), len(right), len(mid)))
    names = {}
    for p, n in zip(left, ["upper_arm_right", "forearm_right", "hand_right", "fist_right"]):
        names[n] = p
    for p, n in zip(right, ["upper_arm_left", "forearm_left", "hand_left"]):
        names[n] = p
    names["head"], names["torso"] = mid[0], mid[1]
    for k, part in enumerate(["thigh", "shin", "foot"]):
        a, b = sorted(mid[2 + k * 2: 4 + k * 2], key=cx)
        names[part + "_right"], names[part + "_left"] = a, b
    return names


def lum_map(rgba, mask):
    lum = rgba[:, :, 0] * 0.3 + rgba[:, :, 1] * 0.59 + rgba[:, :, 2] * 0.11
    return np.where(mask, lum, np.nan)


def find_rivet(lum, guess, search):
    """在 guess 附近找圆钉：里面亮、外面亮、中间一圈暗"""
    r = RIVET_R
    yy, xx = np.mgrid[-int(r * 1.8):int(r * 1.8) + 1, -int(r * 1.8):int(r * 1.8) + 1]
    d = np.hypot(xx, yy)
    inner, rim, outer = d <= r * 0.6, (d > r * 0.85) & (d <= r * 1.15), (d > r * 1.35) & (d <= r * 1.75)
    best, at = -1e9, guess
    gx, gy = guess
    h, w = lum.shape
    for y in range(int(gy - search), int(gy + search) + 1):
        for x in range(int(gx - search), int(gx + search) + 1):
            y0, x0 = y - yy.shape[0] // 2, x - xx.shape[1] // 2
            if y0 < 0 or x0 < 0 or y0 + yy.shape[0] > h or x0 + xx.shape[1] > w:
                continue
            win = lum[y0:y0 + yy.shape[0], x0:x0 + xx.shape[1]]
            if np.isnan(win[inner]).any() or np.isnan(win[rim]).mean() > 0.05:
                continue
            o = np.nanmean(win[outer]) if not np.isnan(win[outer]).all() else np.nanmean(win[inner])
            s = np.nanmean(win[inner]) * 0.5 + o * 0.5 - np.nanmean(win[rim])
            if s > best:
                best, at = s, (x, y)
    return at, best


def span(mask, y):
    xs = np.nonzero(mask[int(y)])[0]
    return (xs.min(), xs.max()) if len(xs) else (0, 0)


def guesses(name, p):
    """每件的关节大概在哪（拆件图坐标）"""
    x0, y0, x1, y1 = p["box"]
    m = p["mask"]
    if name == "torso":
        w = x1 - x0
        a, b = span(m, y1 - 40)
        return {"neck": ((x0 + x1) / 2, y0 + 16), "shoulder": (x0 + w * 0.12, y0 + 55), "far_shoulder": (x1 - w * 0.12, y0 + 55),
                "hip": (a + 30, y1 - 42), "far_hip": (b - 30, y1 - 42)}
    if name == "head":
        a, b = span(m, y1 - 20)
        return {"pivot": ((a + b) / 2, y1 - 18)}
    if name.startswith(("hand", "fist", "foot")):
        a, b = span(m, y0 + 10)
        return {"pivot": ((a + b) / 2, y0 + 11)}
    end = {"upper_arm": "end", "forearm": "wrist", "thigh": "end", "shin": "ankle"}[name.rsplit("_", 1)[0]]
    a, b = span(m, y0 + 20)
    c, d = span(m, y1 - 20)
    return {"pivot": ((a + b) / 2, y0 + (b - a) * 0.45), end: ((c + d) / 2, y1 - (d - c) * 0.5)}


def main(sheet):
    rgba = np.asarray(Image.open(sheet).convert("RGBA")).astype(float)
    img = Image.open(sheet).convert("RGBA")
    named = name_pieces(pieces(rgba), rgba.shape[1])
    out_dir = WHO / "parts"
    out_dir.mkdir(exist_ok=True)
    joints = {}
    check = Image.new("RGBA", img.size, (60, 60, 70, 255))
    for name, p in named.items():
        x0, y0, x1, y1 = p["box"]
        piece = np.asarray(img).copy()
        piece[~p["mask"]] = 0
        Image.fromarray(piece).crop((x0 - PAD, y0 - PAD, x1 + PAD, y1 + PAD)).save(out_dir / (name + ".png"))
        check.alpha_composite(Image.fromarray(piece))
        lum = lum_map(rgba, p["mask"])
        local = {}
        for key, g in guesses(name, p).items():
            at, score = find_rivet(lum, g, 22)
            if score < 25:  # 没找到像样的钉，用估的位置
                at = g
            local[key] = [round(float(at[0] - x0 + PAD), 2), round(float(at[1] - y0 + PAD), 2)]
            print("%-16s %-13s 估 (%4d,%4d) → 钉 (%4d,%4d) 对比 %.0f" % (name, key, g[0], g[1], at[0], at[1], score))
        joints[name] = local
    # 脚尖着地点：最低一行
    for side in ["right", "left"]:
        p = named["foot_" + side]
        ys, xs = np.nonzero(p["mask"])
        low = ys.max()
        joints["foot_" + side]["sole"] = [round(float(xs[ys >= low - 2].mean() - p["box"][0] + PAD), 2), round(float(low - p["box"][1] + PAD), 2)]
    # 拳头握刀的点：照 v2 在拳头图里的比例
    fb = named["fist_right"]["box"]
    joints["fist_right"]["grip"] = [round(float((fb[2] - fb[0]) * 0.68 + PAD), 2), round(float((fb[3] - fb[1]) * 0.76 + PAD), 2)]

    draw = ImageDraw.Draw(check)
    for name, p in named.items():
        for key, (x, y) in joints[name].items():
            X, Y = x + p["box"][0] - PAD, y + p["box"][1] - PAD
            draw.line((X - 8, Y, X + 8, Y), fill=(255, 0, 0, 255), width=2)
            draw.line((X, Y - 8, X, Y + 8), fill=(255, 0, 0, 255), width=2)
    check.save(HERE / "rig-check.png")

    # 本套已经调过的动作（站姿、猫步、头的角度）重切时保留，只换部件的关节点
    mine = WHO / "rig.json"
    rig = json.loads((mine if mine.exists() else V2 / "rig.json").read_text())
    head_tilt = rig["parts"].get("head", {}).get("tilt")
    j = joints
    t = j["torso"]
    parts = rig["parts"]
    parts["head"] = {"pivot": j["head"]["pivot"], "behind": True, "file": "head"}
    if head_tilt is not None:
        parts["head"]["tilt"] = head_tilt
    hip_mid = [round((t["hip"][0] + t["far_hip"][0]) / 2, 2), round((t["hip"][1] + t["far_hip"][1]) / 2, 2)]
    parts["torso"] = {"pivot": hip_mid, "neck": t["neck"], "shoulder": t["shoulder"], "far_shoulder": t["far_shoulder"],
                      "hip": t["hip"], "far_hip": t["far_hip"], "file": "torso"}
    parts["upper_arm"] = {"pivot": j["upper_arm_right"]["pivot"], "end": j["upper_arm_right"]["end"], "file": "upper_arm_right"}
    parts["far_upper_arm"] = {"pivot": j["upper_arm_left"]["pivot"], "end": j["upper_arm_left"]["end"], "file": "upper_arm_left"}
    w = j["forearm_right"]["wrist"]
    parts["forearm"] = {"pivot": j["forearm_right"]["pivot"], "wrist": w, "split": w[1], "split_x": w[0], "cleaned": True,
                        "file": "forearm_right"}
    parts["far_forearm"] = {"pivot": j["forearm_left"]["pivot"], "wrist": j["forearm_left"]["wrist"], "file": "forearm_left"}
    parts["hand"] = {"pivot": j["fist_right"]["pivot"], "grip": j["fist_right"]["grip"], "grip_angle": 28, "file": "fist_right"}
    parts["far_hand"] = {"pivot": j["hand_left"]["pivot"], "file": "hand_left"}
    for near, side in [("", "right"), ("far_", "left")]:
        parts[near + "thigh"] = {"pivot": j["thigh_" + side]["pivot"], "end": j["thigh_" + side]["end"], "file": "thigh_" + side}
        foot = j["foot_" + side]
        ankle = j["shin_" + side]["ankle"]
        sole = [round(ankle[0] + foot["sole"][0] - foot["pivot"][0], 2), round(ankle[1] + foot["sole"][1] - foot["pivot"][1], 2)]
        parts[near + "shin"] = {"pivot": j["shin_" + side]["pivot"], "ankle": ankle, "sole": sole, "file": "shin_" + side}
        parts[near + "foot"] = {"pivot": foot["pivot"], "sole": foot["sole"], "file": "foot_" + side}
    # 腿长换算缩放，让游戏里身高跟 v2 一样
    leg = lambda pp: np.hypot(*np.subtract(pp["thigh"]["end"], pp["thigh"]["pivot"])) + np.hypot(*np.subtract(pp["shin"]["sole"], pp["shin"]["pivot"]))
    v2 = json.loads((V2 / "rig.json").read_text())
    rig["scale"] = round(float(v2["scale"] * leg(v2["parts"]) / leg(parts)), 4)
    rig["base_dir"] = "res://prototype/cutout/body_f_v3/parts"
    (WHO / "rig.json").write_text(json.dumps(rig, ensure_ascii=False, indent=1))
    print("写好 rig.json，scale =", rig["scale"])


if __name__ == "__main__":
    main(sys.argv[1])
