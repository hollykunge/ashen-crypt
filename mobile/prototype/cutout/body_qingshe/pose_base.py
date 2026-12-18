"""用 PSD 光身分层摆一张底图：朝右、两腿分开、里侧（她的左）腿抬起，擦掉铆钉和关节圆。

    python pose_base.py    # 出 source/base_pose.png
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import psd_to_rig as P

PAD = (60, 40, 340, 40)  # 左上右下加的边
THIGH, SHIN = -62, 66    # 抬腿：大腿往右抬的角度，小腿在膝盖处往回弯的角度
INK = np.array([112, 66, 22]) / 255


def over(dst, src):
    a, b = src[..., 3:], dst[..., 3:]
    o = a + b * (1 - a)
    rgb = (src[..., :3] * a + dst[..., :3] * b * (1 - a)) / np.maximum(o, 1e-6)
    return np.concatenate([rgb, o], -1)


def turn(im, c, deg, to=None):
    """绕 c 转 deg 度（正＝画面上顺时针），再把 c 挪到 to"""
    to = c if to is None else to
    t = np.radians(deg)
    M = np.array([[np.cos(t), np.sin(t)], [-np.sin(t), np.cos(t)]])  # 目标(y,x)→原(y,x)的 (x,y) 版
    Minv = np.array([[M[0, 0], M[0, 1]], [M[1, 0], M[1, 1]]])
    A = np.array([[Minv[1, 1], Minv[1, 0]], [Minv[0, 1], Minv[0, 0]]])
    off = np.array([c[1], c[0]]) - A @ np.array([to[1], to[0]])
    pre = im.copy()
    pre[..., :3] *= pre[..., 3:]
    out = np.stack([ndi.affine_transform(pre[..., k], A, off, order=3, mode="constant") for k in range(4)], -1)
    out = np.clip(out, 0, 1)
    out[..., :3] = np.where(out[..., 3:] > 1e-3, out[..., :3] / np.maximum(out[..., 3:], 1e-3), 0)
    return np.clip(out, 0, 1)


def dist(shape, c):
    yy, xx = np.mgrid[:shape[0], :shape[1]]
    return np.hypot(xx - c[0], yy - c[1])


def heal(im, bad, donor):
    """擦掉 bad：低频从四周漫进来，细纹从 donor（平移量）处借"""
    m = im[..., 3] > 0.5
    lum = im[..., :3] @ [0.3, 0.59, 0.11]
    sat = lum > np.median(lum[ndi.binary_dilation(bad, iterations=18) & m & ~bad]) - 0.07
    good = m & ndi.binary_erosion(sat, iterations=2) & (ndi.distance_transform_edt(m) > 6) & ~ndi.binary_dilation(bad, iterations=2)
    ys, xs = np.nonzero(bad)
    if not len(ys):
        return im
    y0, y1, x0, x1 = max(ys.min() - 60, 0), ys.max() + 60, max(xs.min() - 60, 0), xs.max() + 60
    sub, g, b = im[y0:y1, x0:x1], good[y0:y1, x0:x1].astype(float), bad[y0:y1, x0:x1]
    low = np.zeros(sub.shape[:2] + (3,))
    need = np.ones(b.shape, bool)
    for s in (5, 8, 13, 22, 40):  # 近处有好皮就用近处的
        w = ndi.gaussian_filter(g, s)
        v = np.stack([ndi.gaussian_filter(sub[..., k] * g, s) for k in range(3)], -1) / np.maximum(w, 1e-6)[..., None]
        use = need & (w > (0.12 if s < 40 else 1e-5))
        low[use] = v[use]
        need &= ~use
    low = np.stack([ndi.gaussian_filter(low[..., k], 3) for k in range(3)], -1)
    hf_all = im[..., :3] - np.stack([ndi.gaussian_filter(im[..., k], 6) for k in range(3)], -1)
    ok = ndi.binary_erosion(good, iterations=3)
    num, den = np.zeros(im.shape[:2] + (3,)), np.full(im.shape[:2], 1e-6)
    dx, dy = donor
    for i, (sx, sy) in enumerate(((dx, dy), (-dx, -dy), (dy, dx), (-dy, -dx), (dx * 1.6, dy * 1.6), (0, -110), (0, 110))):
        sh = (int(sy), int(sx))
        w = ndi.gaussian_filter(np.roll(ok, sh, (0, 1)).astype(float), 3) ** 3 * 0.02 ** i
        num += np.roll(hf_all, sh, (0, 1)) * w[..., None]
        den += w
    hf = (num / den[..., None])[y0:y1, x0:x1]
    hf = np.clip(hf, -0.06, 0.06)
    k = ndi.gaussian_filter(ndi.binary_dilation(b, iterations=2).astype(float), 1.5)[..., None]
    k = np.maximum(k, b[..., None].astype(float))
    out = im.copy()
    out[y0:y1, x0:x1, :3] = sub[..., :3] * (1 - k) + np.clip(low + hf, 0, 1) * k
    return out


def clean(im, c, r, donor=(0, -75), keep_edge=5.5, nail=0):
    """关节附近离轮廓远的深色线、铜钉全擦掉"""
    edge = ndi.distance_transform_edt(im[..., 3] > 0.5)
    lum = im[..., :3] @ [0.3, 0.59, 0.11]
    ref = np.median(lum[(dist(lum.shape, c) < r + 20) & (edge > 8)])
    near = dist(lum.shape, c) < r
    bad = near & (edge > keep_edge) & (lum < ref - 0.07)
    bad = ndi.binary_closing(ndi.binary_dilation(bad, iterations=2), iterations=2) & (edge > keep_edge - 1)
    bad |= (dist(lum.shape, c) < nail) & (edge > 4)
    return heal(im, bad, donor)


def smooth(im, where, cut=0, s=2.2):
    """where 里的轮廓磨光（cut>0 时先削掉比 2cut 还细的尖刺），皮色往外延"""
    a = im[..., 3]
    m = a > 0.5
    if cut:
        yy, xx = np.mgrid[-cut:cut + 1, -cut:cut + 1]
        m = ndi.binary_opening(m, np.hypot(xx, yy) <= cut)
    soft = np.clip((ndi.gaussian_filter(m.astype(float), s) - 0.5) * 3 + 0.5, 0, 1)
    k = ndi.gaussian_filter(where.astype(float), 4)
    new = a * (1 - k) + soft * k
    idx = ndi.distance_transform_edt(a < 0.9, return_distances=False, return_indices=True)
    out = im[idx[0], idx[1]]
    out[..., 3] = new
    return out


def ring(im, where, w=3.6):
    """沿轮廓描一道墨线，只在 where 里"""
    d = ndi.distance_transform_edt(im[..., 3] > 0.5)
    k = (ndi.gaussian_filter((d <= w + 0.5).astype(float), 0.7) * ndi.gaussian_filter(where.astype(float), 3))[..., None]
    out = im.copy()
    out[..., :3] = out[..., :3] * (1 - k) + INK * k
    return out


def build():
    cfg = json.loads((HERE / "source" / "split.json").read_text(encoding="utf-8"))
    L, (W, H) = P.load_layers(HERE / "source" / cfg["psd"])
    g = P.geometry(cfg, P.LayerSet(L))
    l, t, r, b = PAD
    L = {k: np.pad(v.astype(float), ((t, b), (l, r), (0, 0))) for k, v in L.items()}
    C = {k: np.array(v, float) + [l, t] for k, v in g["C"].items()}
    R = {k: float(v) for k, v in g["R"].items()}
    empty = np.zeros((H + t + b, W + l + r, 4))

    def flat(*names):
        im = empty
        for n in names:
            im = over(im, L[n])
        return im

    leg = flat("画面右大腿", "画面右小腿", "画面右脚")
    yy, xx = np.mgrid[:leg.shape[0], :leg.shape[1]]
    knee_zone = (np.abs(yy - (C["knee"][1] + 70)) < 175)
    lum = leg[..., :3] @ [0.3, 0.59, 0.11]  # 小腿左边粘着一条里侧腿的残边，逐行削掉
    for y in range(int(C["knee"][1]) + 40, int(C["knee"][1]) + 170):
        xs = np.nonzero((leg[y, :, 3] > 0.9) & (lum[y] > 0.6))[0]
        leg[y, :xs[0] - 4, 3] = 0
    leg = clean(leg, C["knee"], R["knee"] + 22)
    leg = ring(smooth(leg, knee_zone, 9, 3), knee_zone)
    leg = clean(leg, C["ankle"], R["ankle"] + 12, keep_edge=7)
    hip_nail = np.array(cfg["joints"]["hip"], float) + [l, t]
    thigh_zone = (xx > 590 + l) & (yy > C["hip"][1] + 10) & (yy < C["knee"][1])
    top_zone = (yy > C["hip"][1] - 150) & (yy < C["hip"][1] + 60) & (xx > 560 + l)
    leg = ring(smooth(leg, thigh_zone | top_zone, 0, 2.5), thigh_zone | top_zone)
    leg_hip = clean(leg, hip_nail, 20, donor=(0, -60))

    # 里侧腿：外侧腿整条照抄，在膝盖切开，绕髋抬起
    root = C["hip"]
    far_hip = np.array([648, 652.0]) + [l, t]
    kn, rk = C["knee"], R["knee"]
    disc = dist(leg.shape[:2], kn) < rk
    th, sh = leg_hip.copy(), leg_hip.copy()
    th[..., 3] *= (yy <= kn[1]) | disc
    sh[..., 3] *= (yy >= kn[1]) | disc
    th = turn(th, root, THIGH, far_hip)
    a = np.radians(THIGH)
    v = kn - root
    kn2 = far_hip + [v[0] * np.cos(a) - v[1] * np.sin(a), v[0] * np.sin(a) + v[1] * np.cos(a)]
    sh = turn(sh, kn, THIGH + SHIN, kn2)
    far = over(th, sh)
    near_k = dist(far.shape[:2], kn2) < rk + 30
    far = clean(far, kn2, rk + 6, donor=(-70, -40), keep_edge=4)
    far = ring(smooth(far, near_k, 0, 2.5), near_k)

    j = {k: np.array(v, float) + [l, t] for k, v in cfg["joints"].items()}
    farm = flat("画面右上臂", "画面右前臂", "画面右手掌")
    for k, r in (("far_shoulder", 62), ("far_elbow", 34), ("far_wrist", 22)):
        farm = clean(farm, j[k], r, donor=(-60, -5) if k != "far_elbow" else (60, 5), keep_edge=6, nail=15 if k == "far_shoulder" else 0)
    Y, X = np.mgrid[:leg.shape[0], :leg.shape[1]]
    pel = L["骨盆（含丁字裤）"]
    red = pel[..., 0] - pel[..., 1] > 0.4
    for (hx, hy), side in ((j["far_hip"], X > j["far_hip"][0] - 22), (j["hip"], X < j["hip"][0] + 40)):
        pel[..., 3] *= ~(side & (Y > hy - 24) & ~ndi.binary_dilation(red, iterations=2))  # 垫在髋钉下面的皮不要
    pel = smooth(pel, (X > C["hip"][0]) & (Y > j["far_hip"][1] - 22), 0, 1.2)
    pel = ring(pel, (X > 604 + l) & (Y > j["far_hip"][1] - 18), 2)

    fig = over(over(far, farm), leg_hip)
    fig = over(over(fig, flat("颈项", "躯干（含胸贴）")), pel)
    arm = flat("画面左上臂", "画面左前臂", "画面左手掌")
    for k, r in (("elbow", 34), ("wrist", 24)):
        arm = clean(arm, j[k], r, donor=(50, 0), keep_edge=6)
    arm = clean(arm, j["shoulder"], 24, donor=(20, -60), keep_edge=6)
    fig = over(fig, arm)
    fig = over(fig, L["头部"])
    dbg = {"far": far, "kn2": kn2, "far_hip": far_hip}
    return fig, C, R, dbg, cfg


def main():
    fig, C, R, dbg, cfg = build()
    j = {k: np.array(v, float) + PAD[:2] for k, v in cfg["joints"].items()}
    for k, r in ():
        fig = clean(fig, j[k], r, donor=(-40, 0))
    Image.fromarray((np.clip(fig, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(HERE / "source" / "base_pose.png")


main()
