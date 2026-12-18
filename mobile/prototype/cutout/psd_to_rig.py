"""从分层 PSD 直接切出一套皮影底身（部件图 + rig.json）。

    PYTHONUTF8=1 python psd_to_rig.py body_qingshe          # 在 prototype/cutout 下运行

读 <角色>/source/split.json：
  joints   关节点（PSD 画布像素）：neck 头的转轴、waist 胸腔接骨盆、shoulder/elbow/wrist、hip/knee/ankle，far_ 是远侧。
  parts    每个部件由哪几层叠成（照 PSD 里的上下顺序）。far_thigh 可写 mirror_of：用近侧那件左右翻过来代替。
  skirt    前裙片怎么拆三片：belt_line 以上归腰封（压在最上面、底边羽化），以下按 split_line 分近侧、远侧两片，
           各跟一条大腿摆；keep_center 里的框（正中的坠子）留给腰封，不被劈成两半。
  anchors  手画的关节圆（anchor_tool.py 里画）：{关节: {c: [x, y], r: 半径, a: 切线转角}}，没写的由程序算。
  chains   飘带、长纱、披帛：沿 points 这条折线切成几节（bones 是折线上的分节点序号），每节挂在上一节末端，
           节与节之间互相叠 OVERLAP 像素、子节边缘羽化，转起来不露缝。mode world：图按画布原样（布往下垂，跟身体转角无关）；
           local：跟着父部件一起转正（蛛足这种长在身上的）。
  spider_legs  蛛足：根部原来被胳膊挡着，补的是乱色条。从 end 往里的部分切掉，最里面那一节顺着腿拉长，
           伸进躯干轮廓里至少 inset 像素，转轴放在那里。

处理：每层去掉很淡的半透明和零碎小块 → 按部件叠层 → 绕关节转正（胳膊、腿的两颗关节钉竖成一条线；
手、脚跟着前臂、小腿转，保持原画里的角度；胸腔、骨盆、头一起转到脊柱和胯线都差不多正）→ 裁边 → 写 parts/ 和 rig.json。
rig.json 里已有的动作参数（idle/ready/walk/...）保留，只重写 parts、chains、scale。
另出 source/split-check.png：每件转正后的样子和关节点。
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from psd_tools import PSDImage
from scipy import ndimage as nd

HERE = Path(__file__).resolve().parent
PAD = 4
OVERLAP = 12  # 相邻两片互相多叠的像素（羽化宽度的一半）
V3_LEG = 221.6  # body_f_v3 的腿长（部件像素 × scale），新角色缩到一样高
MIN_ALPHA = 10 / 255
MIN_PIECE = 40  # 比这小的零碎块（像素）当作抠图残渣扔掉


# ---------- 读层、清理、叠层（全用预乘的 float 数组，画布大小） ----------

def load_layers(psd_path):
    psd = PSDImage.open(psd_path)
    w, h = psd.size
    layers = {}
    for group in psd:
        for layer in group:
            im = layer.topil()
            if im is None:
                continue
            a = np.zeros((h, w, 4), np.float32)
            src = np.asarray(im.convert("RGBA"), np.float32) / 255.0
            y0, x0 = layer.top, layer.left
            sy, sx = max(0, -y0), max(0, -x0)
            y0, x0 = max(0, y0), max(0, x0)
            hh = min(src.shape[0] - sy, h - y0)
            ww = min(src.shape[1] - sx, w - x0)
            a[y0:y0 + hh, x0:x0 + ww] = src[sy:sy + hh, sx:sx + ww]
            layers[layer.name] = a
    return layers, (w, h)


def clean(img, min_alpha=MIN_ALPHA, keep_largest=False, min_frac=0.0):
    """去掉很淡的半透明（抠图时糊上的色条多半是半透明的）和零碎小块；返回预乘图"""
    a = img[..., 3].copy()
    a[a < min_alpha] = 0
    solid = a > 0.1
    lab, n = nd.label(solid)
    if n:
        sizes = nd.sum(solid, lab, range(1, n + 1))
        if keep_largest:
            keep = [int(np.argmax(sizes)) + 1]
        else:
            keep = [i + 1 for i, s in enumerate(sizes) if s >= max(MIN_PIECE, min_frac * sizes.max())]
        good = np.isin(lab, keep)
        # 半透明的边跟着它挨着的实块走
        good = nd.binary_dilation(good, iterations=3)
        a[~good] = 0
    out = img.copy()
    out[..., 3] = a
    out[..., :3] *= a[..., None]
    return out


def over(dst, src):
    return src + dst * (1.0 - src[..., 3:4])


def stack(layers, names, **kw):
    out = None
    for n in names:
        if n not in layers:
            sys.exit("PSD 里没有图层「%s」" % n)
        im = clean(layers[n], **kw)
        out = im if out is None else over(out, im)
    return out


# ---------- 几何 ----------

def ang(v):
    return math.degrees(math.atan2(v[1], v[0]))


def wrap(a):
    return (a + 180.0) % 360.0 - 180.0


class Xf:
    """绕 pivot 转 theta 度（画面坐标，y 朝下，正值顺时针），可先左右翻，再平移到裁好的图里"""

    def __init__(self, pivot, theta, mirror=False):
        self.p = np.array(pivot, float)
        self.t = math.radians(theta)
        self.m = mirror
        self.off = np.zeros(2)

    def fwd(self, pt):
        v = np.array(pt, float) - self.p
        if self.m:
            v[0] = -v[0]
        c, s = math.cos(self.t), math.sin(self.t)
        return self.p + np.array([c * v[0] - s * v[1], s * v[0] + c * v[1]]) - self.off

    def inv_grid(self, qx, qy):
        vx, vy = qx + self.off[0] - self.p[0], qy + self.off[1] - self.p[1]
        c, s = math.cos(-self.t), math.sin(-self.t)
        px, py = c * vx - s * vy, s * vx + c * vy
        if self.m:
            px = -px
        return px + self.p[0], py + self.p[1]

    def apply(self, img):
        """把画布上的这件转好、裁边，返回 RGBA uint8（非预乘）；self.off 记下裁剪的左上角"""
        a = img[..., 3]
        ys, xs = np.nonzero(a > 0.004)
        if len(xs) == 0:
            sys.exit("空部件")
        corners = [(xs.min(), ys.min()), (xs.max() + 1, ys.min()), (xs.min(), ys.max() + 1), (xs.max() + 1, ys.max() + 1)]
        self.off = np.zeros(2)
        pts = np.array([self.fwd(c) for c in corners])
        x0, y0 = np.floor(pts.min(0)) - PAD
        x1, y1 = np.ceil(pts.max(0)) + PAD
        self.off = np.array([x0, y0])
        qy, qx = np.mgrid[0:int(y1 - y0), 0:int(x1 - x0)].astype(np.float32)
        px, py = self.inv_grid(qx, qy)
        out = np.stack([nd.map_coordinates(img[..., c], [py, px], order=1, mode="constant", cval=0.0)
                        for c in range(4)], -1)
        al = out[..., 3:4]
        rgb = np.where(al > 1e-4, out[..., :3] / np.maximum(al, 1e-4), 0)
        return (np.clip(np.concatenate([rgb, al], -1), 0, 1) * 255 + 0.5).astype(np.uint8)


def polyline_y(line, x):
    """横折线在 x 处的 y（两端外推按端点水平延长）"""
    xs = np.array([p[0] for p in line], float)
    ys = np.array([p[1] for p in line], float)
    return np.interp(x, xs, ys)


def polyline_x(line, y):
    xs = np.array([p[0] for p in line], float)
    ys = np.array([p[1] for p in line], float)
    return np.interp(y, ys, xs)


def seg_dist(px, py, a, b):
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    t = np.clip(((px - ax) * dx + (py - ay) * dy) / max(dx * dx + dy * dy, 1e-6), 0, 1)
    return np.hypot(px - (ax + t * dx), py - (ay + t * dy))


def ramp(v):
    return np.clip(v, 0.0, 1.0)


def is_acc(n):
    return "饰" in n


def geometry(cfg, layers, seek=None):
    """算每个关节的圆心 C 和半径 R（规范见 split-strategy/README.md），cfg["anchors"] 里手画的盖掉算出来的。
    seek=(关节名, 点)：这个关节不看原画铆钉也不看手画，改成从给的点吸到肢体中轴线上（画锚点工具的「吸到中线」用）。"""
    import joint_geom as G
    H, W = next(iter(layers.values())).shape[:2]
    P = cfg["parts"]
    J = {k: np.array(v, float) for k, v in cfg["joints"].items()}
    hand = dict(cfg.get("anchors", {}))
    want = None
    if seek:
        want, at = seek[0], np.array(seek[1], float)
        hand.pop(want, None)
        if want in J:
            J[want] = at
    cache = layers if isinstance(layers, LayerSet) else LayerSet(layers)

    def amask(names):
        m = np.zeros((H, W), bool)
        for n in names:
            m |= cache.mask(n)
        return m

    def body_layers(name):  # 只看光身：每件的第一层是皮肤，后面的袜子、鞋、饰件不算
        return [n for n in P[name].get("layers", []) if not is_acc(n)][:1]

    pelvis_layer = cache.pelvis(P["torso"]["layers"][0])  # 去掉原画两颗旧髋钉圆片
    pelvis_m = pelvis_layer[..., 3] > 0.5
    C, R = {}, {}

    def put(name, c, r):
        h = hand.get(name)
        C[name] = np.array(h["c"], float) if h else np.array(c, float)
        R[name] = float(h["r"]) if h else float(r)

    up0 = G.unit((J["shoulder"] + J["far_shoulder"]) / 2 - (J["hip"] + J["far_hip"]) / 2)
    ys, xs = np.nonzero(pelvis_m)
    pts = np.stack([xs, ys], -1).astype(float)
    crotch = pts[np.argmin(pts @ up0)]
    for pre in ["", "far_"]:
        mirrored = {p: bool(P[pre + p].get("mirror_of")) for p in ("upper_arm", "thigh")}

        def line(part, a, b):
            ls = body_layers(pre + part)
            return G.Line(amask(ls), J[pre + a], J[pre + b]) if ls else None

        ua = None if mirrored["upper_arm"] else line("upper_arm", "shoulder", "elbow")
        fa = line("forearm", "elbow", "wrist")
        th = line("thigh", "hip", "knee")
        sh = line("shin", "knee", "ankle")

        def pair(l1, l2, P0):
            if l1 is None:
                return l2.at(P0), l2.ws[:3].mean()
            u = G.unit(l1.d + l2.d)
            return (l1.at(P0, u) + l2.at(P0, u)) / 2, (l1.ws[-3:].mean() + l2.ws[:3].mean()) / 2

        put(pre + "elbow", *pair(ua, fa, J[pre + "elbow"]))
        put(pre + "knee", *pair(None if mirrored["thigh"] else th, sh, J[pre + "knee"]))
        if ua is not None:
            put(pre + "shoulder", ua.at(J[pre + "shoulder"]), ua.ws[:2].mean())
        else:  # 远侧上臂用近侧翻过来的：肩钉用原画位置，半径跟近侧
            put(pre + "shoulder", J[pre + "shoulder"], R["shoulder"])
        put(pre + "wrist", fa.at(J[pre + "wrist"]), fa.ws[-2:].mean())
        put(pre + "ankle", sh.at(J[pre + "ankle"]), sh.ws[-2:].mean())
        # 髋：大腿中轴线上、和裆底（丁字裤最低点）同一高度的截面中点，半径取那里的大腿半宽。
        # 这条线以上的胯和大腿根归骨盆（不动），以下归大腿；接缝正好被短裙盖住
        start = th.at(J[pre + "hip"])
        t = 0.0 if want == pre + "hip" else ((crotch - start) @ up0) / (th.d @ up0)
        sec = G.section(amask(body_layers(pre + "thigh")), start + th.d * t, G.perp(th.d))
        put(pre + "hip", *(sec[:2] if sec else (start, th.ws[:2].mean())))
    for k in ("hip", "knee"):  # 远侧大腿是近侧翻过来的，两头半径跟近侧一样
        if P["far_thigh"].get("mirror_of") and "far_" + k not in hand:
            R["far_" + k] = R[k]
    hip_mid = (C["hip"] + C["far_hip"]) / 2
    sh_mid = (C["shoulder"] + C["far_shoulder"]) / 2
    up = G.unit(sh_mid - hip_mid)
    # 腰：胸腔＋骨盆并起来、垂直脊柱方向最窄的地方
    tor = amask(P["chest"]["layers"][1:2] + [P["thigh"]["layers"][0],
                (P["far_thigh"].get("layers") or P["thigh"]["layers"])[0]]) | pelvis_m
    if want == "waist":
        best = G.section(tor, at, G.perp(up), span=260) or (at, 40.0)
    else:
        best = None
        span = np.linalg.norm(sh_mid - hip_mid)
        for t in np.linspace(0.3, 0.75, 60):
            sec = G.section(tor, hip_mid + up * span * t, G.perp(up), span=260)
            if sec and (best is None or sec[1] < best[1]):
                best = sec
    put("waist", *best[:2])
    # 颈：脖子那层沿脊柱方向从上往下 30% 处的截面
    neck_m = amask(P["chest"]["layers"][:1])
    if want == "neck":
        start = at
    else:
        ys, xs = np.nonzero(neck_m)
        hh = (np.stack([xs, ys], -1) - hip_mid) @ up
        start = hip_mid + up * (hh.max() - 0.3 * (hh.max() - hh.min()))
    sec = G.section(neck_m, start, G.perp(up), span=300)
    put("neck", *(sec[:2] if sec else (start, 30.0)))
    return {"C": C, "R": R, "up": up, "hip_mid": hip_mid, "sh_mid": sh_mid, "crotch": crotch,
            "pelvis_layer": pelvis_layer, "pelvis_m": pelvis_m}


class LayerSet(dict):
    """图层表，带清理结果的缓存（画锚点工具会反复算）"""

    def mask(self, n):
        c = self.__dict__.setdefault("_m", {})
        if n not in c:
            c[n] = clean(self[n])[..., 3] > 0.5
        return c[n]

    def pelvis(self, n):
        c = self.__dict__.setdefault("_p", {})
        if n not in c:
            c[n] = clean(self[n], min_frac=0.2)
        return c[n]


# ---------- 主流程 ----------

def main(who):
    root = HERE / who
    cfg = json.loads((root / "source" / "split.json").read_text(encoding="utf-8"))
    layers, (W, H) = load_layers(root / "source" / cfg["psd"])
    J = {k: np.array(v, float) for k, v in cfg["joints"].items()}
    gy, gx = np.mgrid[0:H, 0:W].astype(np.float32)

    out_dir = root / "parts"
    out_dir.mkdir(exist_ok=True)
    nude_dir = root / "parts_nude"
    nude_dir.mkdir(exist_ok=True)
    parts = {}
    nude_parts = {}
    images = {}
    xfs = {}

    def save(name, img_canvas, xf, file, joints, nude=None):
        """存一件；nude 是同一刀口切的光身版，另存一套（parts_nude、rig_nude.json）"""
        if nude is not None:
            nx = Xf(xf.p, math.degrees(xf.t), xf.m)
            nim = nx.apply(nude)
            Image.fromarray(nim, "RGBA").save(nude_dir / (file + ".png"))
            nude_parts[name] = {"file": file, **{k: [round(float(c), 2) for c in nx.fwd(pt)] for k, pt in joints.items()}}
        im = xf.apply(img_canvas)
        Image.fromarray(im, "RGBA").save(out_dir / (file + ".png"))
        entry = {"file": file}
        for k, pt in joints.items():
            entry[k] = [round(float(c), 2) for c in xf.fwd(pt)]
        parts[name] = entry
        images[name] = (im, entry)
        xfs[name] = xf
        return entry

    # ---------- 身体：按关节几何切（规范见 split-strategy/README.md） ----------
    import joint_geom as G
    P = cfg["parts"]

    def body_layers(name, skin_only=False):
        ls = [n for n in P[name].get("layers", []) if not is_acc(n)]
        return ls[:1] if skin_only else ls

    def acc(name):
        ls = [n for n in P[name].get("layers", []) if is_acc(n)]
        return stack(layers, ls) if ls else None

    # 1) 关节圆心和半径：程序算的，再用手画的（split.json 的 anchors，anchor_tool.py 里画）盖掉
    geo = geometry(cfg, layers)
    C, R, up, hip_mid, sh_mid = geo["C"], geo["R"], geo["up"], geo["hip_mid"], geo["sh_mid"]
    pelvis_layer, pelvis_m = geo["pelvis_layer"], geo["pelvis_m"]
    hand_drawn = cfg.get("anchors", {})
    for k in sorted(C):
        print("%-13s 圆心 (%4.0f,%4.0f)  R %4.1f   原画 %s%s" % (k, C[k][0], C[k][1], R[k],
              tuple(int(v) for v in J[k]) if k in J else "-", "   手画" if k in hand_drawn else ""))
    J = {**J, **C}

    def cut_dir(name, d):
        """切线的法向；手画的可以再转一个角度 a（度，顺时针为正）"""
        t = math.radians(hand_drawn.get(name, {}).get("a", 0.0))
        return np.array([math.cos(t) * d[0] - math.sin(t) * d[1], math.sin(t) * d[0] + math.cos(t) * d[1]])

    spine = wrap(-90.0 - ang(sh_mid - hip_mid))
    level = wrap(-ang(C["far_hip"] - C["hip"]))
    body_t = cfg.get("torso_rot", (spine + level) / 2)
    print("脊柱要转 %.1f°，胯线要转 %.1f°，躯干取 %.1f°" % (spine, level, body_t))

    rf = cfg.get("rivet_from")  # 从原画哪层、哪个点、多大半径摘铜钉；没写就不点钉
    stamp = G.make_stamp(layers[rf[0]], np.array(rf[1:3], float), rf[3]) if rf else None

    # 2) 躯干：腰线以上胸腔（下面带半个腰圆垫着），以下骨盆；骨盆拿走大腿在髋线以上的胯
    th_layers = [P["thigh"]["layers"][0], (P["far_thigh"].get("layers") or P["thigh"]["layers"])[0]]
    flat = None
    for n in th_layers + P["chest"]["layers"][:2]:
        flat = clean(layers[n]) if flat is None else over(flat, clean(layers[n]))
    flat = over(flat, pelvis_layer)
    # 原画的两颗髋钉：用正下方的皮肤盖掉（新钉点在髋心上）
    for k in ("hip", "far_hip"):
        c0 = np.array(cfg["joints"][k], float)
        d = nd.gaussian_filter((np.hypot(gx - c0[0], gy - c0[1]) < 17).astype(np.float32), 2)[..., None]
        src = np.roll(flat, -40, axis=0)
        # 只换里面的颜色：轮廓边上 6 像素不动，拿来盖的地方也得是实心的皮肤
        d = d * nd.binary_erosion(flat[..., 3] > 0.9, iterations=6)[..., None] * nd.binary_erosion(src[..., 3] > 0.9, iterations=6)[..., None]
        flat = flat * (1 - d) + src * d
    flat_nude = flat
    for n in P["chest"]["layers"][2:]:
        flat = over(flat, clean(layers[n]))
    wu = cut_dir("waist", up)
    h = (gx - C["waist"][0]) * wu[0] + (gy - C["waist"][1]) * wu[1]
    wd, _ = G.disc_soft(gx, gy, C["waist"], R["waist"])
    chest_m = np.maximum(ramp(h + 0.5), wd)
    hn = (gx - C["neck"][0]) * up[0] + (gy - C["neck"][1]) * up[1]
    nd_, _ = G.disc_soft(gx, gy, C["neck"], R["neck"])
    chest_m = chest_m * np.where(hn > 0, nd_, 1.0)
    excl = np.zeros((H, W), np.float32)
    for pre, n in zip(["", "far_"], th_layers):
        u = cut_dir(pre + "hip", G.unit(C[pre + "knee"] - C[pre + "hip"]))
        s = (gx - C[pre + "hip"][0]) * u[0] + (gy - C[pre + "hip"][1]) * u[1]
        tm = nd.binary_dilation(clean(layers[n])[..., 3] > 0.02, iterations=2)
        excl = np.maximum(excl, tm * ramp(s / 5.0))
    excl *= ~pelvis_m
    pelvis_keep = ramp((3.0 - h) / 6.0) * (1 - excl)
    chest_img, chest_nude = flat * chest_m[..., None], flat_nude * chest_m[..., None]
    pelvis_img, pelvis_nude = flat * pelvis_keep[..., None], flat_nude * pelvis_keep[..., None]
    for k in ("hip", "far_hip") if stamp is not None else ():
        G.paste(pelvis_img, stamp, C[k])
        G.paste(pelvis_nude, stamp, C[k])

    torso_xf = Xf(hip_mid, body_t)
    save("torso", pelvis_img, torso_xf, "torso",
         {"pivot": hip_mid, "hip": C["hip"], "far_hip": C["far_hip"], "waist": C["waist"]}, pelvis_nude)
    save("chest", chest_img, Xf(C["waist"], body_t), "chest",
         {"pivot": C["waist"], "neck": C["neck"], "shoulder": C["shoulder"], "far_shoulder": C["far_shoulder"]}, chest_nude)
    save("head", stack(layers, P["head"]["layers"]), Xf(C["neck"], body_t), "head", {"pivot": C["neck"]},
         stack(layers, P["head"]["layers"][:1]))

    # 前裙片拆三片；左右两片和各自那条大腿同轴（转轴就是髋心）
    sk = cfg.get("skirt")
    if sk:
        layer = clean(layers[sk["layer"]])
        line_y = polyline_y(sk["belt_line"], gx)
        split_x = polyline_x(sk["split_line"], gy)
        in_box = np.zeros((H, W), bool)
        for x0, y0, x1, y1 in sk.get("keep_center", []):
            in_box |= (gx >= x0) & (gx < x1) & (gy >= y0) & (gy < y1)
        center = np.maximum(ramp((line_y + OVERLAP - gy) / (2 * OVERLAP)), in_box)
        below = (gy > line_y - 2 * OVERLAP) & ~in_box
        near = below * ramp((split_x + OVERLAP - gx) / (2 * OVERLAP))
        far = below & (gx > split_x - 2 * OVERLAP)
        for name, m, pv in [("belt", center, hip_mid), ("skirt_near", near, C["hip"]), ("skirt_far", far, C["far_hip"])]:
            e = save(name, layer * m[..., None].astype(np.float32), Xf(hip_mid, body_t), name, {"pivot": pv})
            e["at"] = [round(float(c), 2) for c in torso_xf.fwd(pv)]

    # 3) 肢体：每节两端都是关节圆盘，相切过渡，圆盘重画，上层片点钉
    def limb(name, a, b, top_a, top_b, skin_only=False):
        A, B = C[a], C[b]
        u = G.unit(B - A)
        Lh = np.linalg.norm(B - A)
        s = (gx - A[0]) * u[0] + (gy - A[1]) * u[1]
        keep = ((s >= 0) & (s <= Lh)).astype(np.float32)
        ends = [G.End(A, R[a], u, top_a, Lh - R[b]), G.End(B, R[b], -u, top_b, Lh - R[a])]
        return dress(name, stack(layers, body_layers(name, True)),
                     None if skin_only else stack(layers, body_layers(name)), ends, keep, skin_only)

    def dress(name, skin, dressed, ends, keep, skin_only=False):
        """同一刀口切光身、穿衣两件：(穿衣, 光身)。饰件叠在最上面，不参与补圆头"""
        nude = G.build_piece(skin, ends, keep, gx, gy, stamp)
        if skin_only:
            return nude, nude
        same = dressed is None or len(body_layers(name)) == 1
        out = nude if same else G.build_piece(dressed, ends, keep, gx, gy, stamp)
        ac = acc(name)
        return (out if ac is None else over(out, ac)), nude

    def tip(name, a, top, skin, dressed=None):
        Cj = C[a]
        ys, xs = np.nonzero(skin[..., 3] > 0.5)
        u = G.unit(np.array([xs.mean(), ys.mean()]) - Cj)
        s = (gx - Cj[0]) * u[0] + (gy - Cj[1]) * u[1]
        keep = (s >= 0).astype(np.float32)
        return dress(name, skin, dressed, [G.End(Cj, R[a], u, top)], keep)

    def theta(a, b):
        return wrap(90.0 - ang(C[b] - C[a]))

    built = {}
    for side, pre, tag in [("near", "", "right"), ("far", "far_", "left")]:
        sa, el, wr = pre + "shoulder", pre + "elbow", pre + "wrist"
        if P[pre + "upper_arm"].get("mirror_of"):
            # 远侧上臂被透视压短了：拿近侧上臂（只要皮，不要臂饰）左右翻过来，长度和近侧一样
            skin, _ = limb("upper_arm", "shoulder", "elbow", True, False, skin_only=True)
            save(pre + "upper_arm", skin, Xf(C["shoulder"], -theta("shoulder", "elbow"), mirror=True),
                 "upper_arm_" + tag, {"pivot": C["shoulder"], "end": C["elbow"]}, skin)
        else:
            im, nude = limb(pre + "upper_arm", sa, el, True, False)
            save(pre + "upper_arm", im, Xf(C[sa], theta(sa, el)), "upper_arm_" + tag, {"pivot": C[sa], "end": C[el]}, nude)
        im, nude = limb(pre + "forearm", el, wr, True, True)
        fa = save(pre + "forearm", im, Xf(C[el], theta(el, wr)), "forearm_" + tag, {"pivot": C[el], "wrist": C[wr]}, nude)
        if side == "near":
            fa["split"] = fa["wrist"][1]
            fa["split_x"] = fa["wrist"][0]
            fa["cleaned"] = True
        im, nude = tip(pre + "hand", wr, False, stack(layers, body_layers(pre + "hand")))
        save(pre + "hand", im, Xf(C[wr], theta(el, wr)), "hand_" + tag, {"pivot": C[wr]}, nude)

        hp, kn, an = pre + "hip", pre + "knee", pre + "ankle"
        if P[pre + "thigh"].get("mirror_of"):
            if "thigh" not in built:
                built["thigh"] = limb("thigh", "hip", "knee", False, False)
            save(pre + "thigh", built["thigh"][0], Xf(C["hip"], -theta("hip", "knee"), mirror=True), "thigh_" + tag,
                 {"pivot": C["hip"], "end": C["knee"]}, built["thigh"][1])
        else:
            built[pre + "thigh"] = limb(pre + "thigh", hp, kn, False, False)
            save(pre + "thigh", built[pre + "thigh"][0], Xf(C[hp], theta(hp, kn)), "thigh_" + tag,
                 {"pivot": C[hp], "end": C[kn]}, built[pre + "thigh"][1])
        # 袜子在脚踝线切开，脚背那截归脚
        u = G.unit(C[an] - C[kn])
        tq = (gx - C[an][0]) * u[0] + (gy - C[an][1]) * u[1]
        shin_layers = body_layers(pre + "shin")
        sock = stack(layers, shin_layers[1:]) if len(shin_layers) > 1 else None
        shin_skin = shin_comp = stack(layers, shin_layers[:1])
        foot_layers = body_layers(pre + "foot")
        foot_skin = foot_comp = stack(layers, foot_layers[:1])
        if sock is not None:
            shin_comp = over(shin_comp, sock * (tq <= 8)[..., None])
            foot_comp = over(foot_comp, sock * (tq > -8)[..., None])
        if len(foot_layers) > 1:
            foot_comp = over(foot_comp, stack(layers, foot_layers[1:]))
        A_, B_ = C[kn], C[an]
        s = (gx - A_[0]) * u[0] + (gy - A_[1]) * u[1]
        keep = ((s >= 0) & (s <= np.linalg.norm(B_ - A_))).astype(np.float32)
        Ls = np.linalg.norm(B_ - A_)
        shin, shin_n = dress(pre + "shin", shin_skin, shin_comp, [G.End(A_, R[kn], u, True, Ls - R[an]), G.End(B_, R[an], -u, False, Ls - R[kn])],
                             keep)
        sh = save(pre + "shin", shin, Xf(A_, theta(kn, an)), "shin_" + tag, {"pivot": A_, "ankle": B_}, shin_n)
        im, nude = tip(pre + "foot", an, True, foot_skin, foot_comp)
        ft = save(pre + "foot", im, Xf(B_, theta(kn, an)), "foot_" + tag, {"pivot": B_}, nude)
        nude_parts[pre + "foot"]["z"] = -2 if side == "near" else -5
        ft["z"] = -2 if side == "near" else -5  # 鞋口压小腿
        im, _ = images[pre + "foot"]
        a = im[..., 3] > 128
        ys = np.nonzero(a.any(1))[0]
        yb = ys.max()
        xs = np.nonzero(a[yb - 2:yb + 1].any(0))[0]
        ft["sole"] = [round(float(xs.mean()), 2), float(yb)]
        sh["sole"] = [round(sh["ankle"][0] + ft["sole"][0] - ft["pivot"][0], 2),
                      round(sh["ankle"][1] + ft["sole"][1] - ft["pivot"][1], 2)]

    # 链：飘带、长纱、披帛、蛛足
    chains = []
    torso_mask = None

    def cut_chain(name, img_canvas, pts, bones, parent, mode, z, extra):
        pts = [np.array(p, float) for p in pts]
        nb = len(bones)
        spans = [(bones[k], bones[k + 1] if k + 1 < nb else len(pts) - 1) for k in range(nb)]
        d = []
        for s0, s1 in spans:
            dk = np.full((H, W), 1e9, np.float32)
            for i in range(s0, s1):
                dk = np.minimum(dk, seg_dist(gx, gy, pts[i], pts[i + 1]))
            d.append(dk)
        d = np.stack(d)
        dmin = d.min(0)
        p_xf = xfs[parent]
        theta = math.degrees(p_xf.t) if mode == "local" else 0.0
        names = []
        for k, (s0, s1) in enumerate(spans):
            m = (d[k] <= dmin + OVERLAP).astype(np.float32)
            if k > 0:
                m *= ramp((d[k - 1] - d[k] + OVERLAP) / (2 * OVERLAP))
            piece = img_canvas * m[..., None]
            bn = "%s_%d" % (name, k + 1)
            e = save(bn, piece, Xf(pts[s0], theta), bn, {"pivot": pts[s0], "end": pts[s1]})
            e["z"] = z
            if k == 0:
                # 挂点：父部件图里的坐标
                q = pts[0]
                if p_xf.m:
                    # 父部件是近侧翻过来的：挂点先按它在远侧这节上的位置（沿骨头的比例、离骨头的距离）换到近侧那节上
                    a, b = {"far_upper_arm": ("shoulder", "elbow"), "far_thigh": ("hip", "knee")}[parent]
                    fu, nu = G.unit(C["far_" + b] - C["far_" + a]), G.unit(C[b] - C[a])
                    v = q - C["far_" + a]
                    t = (v @ fu) / np.linalg.norm(C["far_" + b] - C["far_" + a]) * np.linalg.norm(C[b] - C[a])
                    q = C[a] + nu * t - G.perp(nu) * (v @ G.perp(fu))
                e["at"] = [round(float(c), 2) for c in p_xf.fwd(q)]
            names.append(bn)
        ch = {"name": name, "parent": parent, "mode": mode, "bones": names}
        ch.update(extra)
        chains.append(ch)

    for c in cfg.get("chains", []):
        im = stack(layers, c["layers"], keep_largest=True)
        extra = {k: c[k] for k in ("springs", "drag", "wave") if k in c}
        cut_chain(c["name"], im, c["points"], c["bones"], c["parent"], c["mode"], c["z"], extra)

    legs = cfg.get("spider_legs")
    if legs:
        body = np.zeros((H, W), bool)
        for n in P["chest"]["layers"][:2] + P["torso"]["layers"]:
            body |= layers[n][..., 3] > 0.5
        body = nd.binary_fill_holes(body)
        inner = nd.binary_erosion(body, iterations=legs["inset"])
        # 每个画布点到内缩轮廓里最近的那个点
        _, (iy, ix) = nd.distance_transform_edt(~inner, return_indices=True)
        for i, leg in enumerate(legs["legs"]):
            src = clean(layers[leg["layer"]], min_alpha=40 / 255)
            RB = np.array(leg["points"][0], float)
            E = np.array(leg["end"], float)
            L = np.linalg.norm(E - RB)
            u = (E - RB) / L
            nrm = np.array([-u[1], u[0]])
            tq = (gx - RB[0]) * u[0] + (gy - RB[1]) * u[1]
            src = src * (tq <= L)[..., None]
            # 腿尖：离根部那颗宝石最远的不透明像素
            ys, xs = np.nonzero(src[..., 3] > 0.5)
            far_i = np.argmax(np.hypot(xs - RB[0], ys - RB[1]))
            tip = [float(xs[far_i]), float(ys[far_i])]
            # 根部那一节从宝石关节处转向躯干里最近的点，再拉长伸进去（关节在宝石上，拐一下看着是腿节在动）
            ex, ey = int(round(E[1])), int(round(E[0]))
            S = np.array([ix[ex, ey], iy[ex, ey]], float)
            S = S + (S - E) / max(np.linalg.norm(S - E), 1e-3) * 6.0
            L_new = np.linalg.norm(S - RB)
            u2 = (S - RB) / L_new
            n2 = np.array([-u2[1], u2[0]])
            t2 = (gx - RB[0]) * u2[0] + (gy - RB[1]) * u2[1]
            p2 = (gx - RB[0]) * n2[0] + (gy - RB[1]) * n2[1]
            r0 = 14.0
            band = (t2 > r0) & (t2 <= L_new) & (np.abs(p2) < 45)
            st = r0 + (t2 - r0) * (L - r0) / (L_new - r0)
            sx = RB[0] + u[0] * st + nrm[0] * p2
            sy = RB[1] + u[1] * st + nrm[1] * p2
            stretched = np.stack([nd.map_coordinates(src[..., c], [sy, sx], order=1, cval=0.0) for c in range(4)], -1)
            outer = src * ((tq <= r0) | (np.hypot(gx - RB[0], gy - RB[1]) <= r0))[..., None]
            leg_img = over(outer, stretched * band[..., None])
            pivot = S
            turn = math.degrees(math.acos(np.clip(np.dot(u, u2), -1, 1)))
            print("蛛足 %s：根部 %.0f → %.0f 像素，拐 %.0f°" % (leg["layer"], L, L_new, turn))
            pts = [pivot.tolist()] + leg["points"] + [tip]
            bones = [0, 2]
            side = -1 if RB[0] < J["waist"][0] else 1
            cut_chain("spider_leg_%d" % (i + 1), leg_img, pts, bones, "chest", "local", legs["z"],
                      {"springs": [[160, 0.55], [90, 0.45]], "drag": [0.15, 0.3],
                       "wave": [2.5 * side, 2.6 + 0.17 * i, i * 0.9], "spider": True,
                       # 出招时腿尖往上张：画面左边的腿顺时针转、右边的逆时针转
                       "flare": -side * 14.0})

    # rig.json：保留已有的动作参数，重写部件
    rig_path = root / "rig.json"
    old = json.loads(rig_path.read_text(encoding="utf-8")) if rig_path.exists() else \
        json.loads((HERE / "body_f_v3" / "rig.json").read_text(encoding="utf-8"))
    # 整个人的大小按原画关节的腿长算，手画锚点挪髋、挪膝都不会让人变大变小
    J0 = {k: np.array(v, float) for k, v in cfg["joints"].items()}
    sp = parts["shin"]
    foot_drop = np.linalg.norm(np.subtract(sp["sole"], sp["pivot"])) - np.linalg.norm(np.subtract(sp["ankle"], sp["pivot"]))
    leg_px = np.linalg.norm(J0["knee"] - J0["hip"]) + np.linalg.norm(J0["ankle"] - J0["knee"]) + foot_drop
    keep = {k: v for k, v in old.items() if k not in ("parts", "chains", "slots", "base_dir", "scale")}
    old_parts = old.get("parts", {}) if rig_path.exists() else {}
    for name, e in parts.items():
        # 调参面板调过的缩放、站姿底子（tilt）留着
        for k in ("scale", "tilt", "behind"):
            if k in old_parts.get(name, {}):
                e[k] = old_parts[name][k]
    z = {"torso": 1, "belt": 3, "skirt_near": 2, "skirt_far": 2, "head": 4}
    for name, v in z.items():
        if name in parts:
            parts[name].setdefault("z", v)
    if "belt" in parts:
        parts["belt"]["on"] = "torso"
    keep.setdefault("walk", {}).setdefault("waist", 3.0)
    rig = {"base_dir": "res://prototype/cutout/%s/parts" % who, "scale": round(V3_LEG / leg_px, 4), "parts": parts,
           "chains": chains}
    rig.update(keep)
    rig["far_tint"] = cfg.get("far_tint", rig.get("far_tint", 0.8))
    rig_path.write_text(json.dumps(rig, ensure_ascii=False, indent=1), encoding="utf-8")
    print("写好 %s（%d 件，%d 条链，scale %.4f）" % (rig_path, len(parts), len(chains), rig["scale"]))
    for name, e in nude_parts.items():
        if name in z:
            e["z"] = z[name]
    (root / "rig_nude.json").write_text(json.dumps({"scale": rig["scale"], "far_tint": rig["far_tint"], "parts": nude_parts,
                                                    "chains": []}, ensure_ascii=False, indent=1), encoding="utf-8")
    check_sheet(root / "source" / "split-check.png", images)


def check_sheet(path, images):
    font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 16) if Path("C:/Windows/Fonts/msyh.ttc").exists() else None
    cells = []
    for name, (im, e) in images.items():
        base = Image.new("RGBA", (im.shape[1], im.shape[0]), (58, 62, 70, 255))
        base.alpha_composite(Image.fromarray(im, "RGBA"))
        d = ImageDraw.Draw(base)
        for k, v in e.items():
            if isinstance(v, list) and len(v) == 2 and k not in ("at",):
                x, y = v
                col = (255, 40, 40) if k == "pivot" else (40, 255, 255)
                d.line([(x - 9, y), (x + 9, y)], fill=col, width=2)
                d.line([(x, y - 9), (x, y + 9)], fill=col, width=2)
        base.thumbnail((260, 300))
        cell = Image.new("RGB", (270, 330), (30, 30, 36))
        cell.paste(base.convert("RGB"), (5, 26))
        ImageDraw.Draw(cell).text((4, 2), name, fill=(255, 230, 120), font=font)
        cells.append(cell)
    cols = 8
    rows = (len(cells) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * 270, rows * 330), (0, 0, 0))
    for i, c in enumerate(cells):
        sheet.paste(c, ((i % cols) * 270, (i // cols) * 330))
    sheet.save(path)


if __name__ == "__main__":
    main(sys.argv[1])
