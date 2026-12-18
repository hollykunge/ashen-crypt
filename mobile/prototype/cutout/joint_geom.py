"""皮影分片的关节几何（规范见 split-strategy/README.md）。

一个关节＝一个圆：圆心在肢体中轴线上，半径 R＝关节处肢体半宽。每节肢体的两端都是这个圆的整圆盘，
离关节 R～(1+TAPER)·R 这一段的外轮廓改成「圆和截面两端点的凸包」，跟圆相切，转到任何角度轮廓都是光滑的。
圆盘里的颜色全部重画（把肢体关节外侧那一段镜像过来），原画里画偏的铜钉、圆头线一起抹掉，
再按原画描边色画圆圈，在上层那片的圆心点铜钉。

躯干：腰在胸腔和骨盆并起来最窄的地方，过腰心、垂直脊柱的线以上归胸腔（下面多带半个圆盘垫在骨盆底下），
以下归骨盆；骨盆还拿走两条大腿在髋线（过髋心、垂直大腿）以上的部分（胯的外轮廓），大腿顶端换成髋心圆盘藏在骨盆底下。
"""
import math

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd

TAPER = 0.6  # 关节外相切过渡段的长度（×R）
RING_W = 3.0  # 圆圈线宽（PSD 像素）


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def perp(u):
    return np.array([-u[1], u[0]])


def section(mask, c, n, span=220):
    """mask 上过 c、沿 n 方向的横截面（取包含 c 或离 c 最近的连续一段）：(中点, 半宽, (端点1, 端点2))"""
    H, W = mask.shape
    ss = np.arange(-span, span + 1, 1.0)
    xs = np.round(c[0] + n[0] * ss).astype(int)
    ys = np.round(c[1] + n[1] * ss).astype(int)
    ok = (xs >= 0) & (xs < W) & (ys >= 0) & (ys < H)
    inside = np.zeros(ss.shape, bool)
    inside[ok] = mask[ys[ok], xs[ok]]
    if not inside.any():
        return None
    idx = np.nonzero(inside)[0]
    segs = np.split(idx, np.where(np.diff(idx) > 2)[0] + 1)
    z = span
    seg = min(segs, key=lambda s: 0 if s[0] <= z <= s[-1] else min(abs(s[0] - z), abs(s[-1] - z)))
    a, b = ss[seg[0]], ss[seg[-1]]
    return c + n * (a + b) / 2, (b - a) / 2, (c + n * a, c + n * b)


class Line:
    """一节肢体的中轴线：在 A→B 的 t0～t1 之间切横截面，拟合一条直线；ws 是各截面的半宽"""

    def __init__(self, mask, A, B, t0=0.2, t1=0.8, k=13):
        u = unit(B - A)
        n = perp(u)
        L = np.linalg.norm(B - A)
        pts, ws = [], []
        for t in np.linspace(t0, t1, k):
            s = section(mask, A + u * L * t, n)
            if s:
                pts.append(s[0])
                ws.append(s[1])
        pts = np.array(pts)
        self.c = pts.mean(0)
        d = np.linalg.svd(pts - self.c)[2][0]
        self.d = d if np.dot(d, u) > 0 else -d
        self.ws = np.array(ws)

    def at(self, P0, u=None):
        """中轴线上和 P0 处在同一横截面（沿 u 投影相同）的点"""
        u = self.d if u is None else u
        return self.c + self.d * (np.dot(P0 - self.c, u) / np.dot(self.d, u))


def disc_soft(gx, gy, C, R):
    d = np.hypot(gx - C[0], gy - C[1])
    return np.clip(R + 0.5 - d, 0, 1), d


def poly_soft(shape, pts, ss=4):
    """多边形的抗锯齿覆盖率（4 倍超采样）"""
    H, W = shape
    im = Image.new("L", (W * ss, H * ss), 0)
    ImageDraw.Draw(im).polygon([(float(x) * ss, float(y) * ss) for x, y in pts], fill=255)
    return np.asarray(im.resize((W, H), Image.BOX), np.float32) / 255.0


def convex_hull(pts):
    pts = sorted(map(tuple, pts))

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def straight(comp):
    a = comp[..., 3:4]
    return np.where(a > 1e-4, comp[..., :3] / np.maximum(a, 1e-4), 0)


def sample(img, xs, ys):
    return np.stack([nd.map_coordinates(img[..., c], [ys, xs], order=1, mode="nearest") for c in range(img.shape[-1])], -1)


def outline_color(comp):
    """这件的描边色：轮廓上最暗那一截的中位色"""
    a = comp[..., 3] > 0.6
    edge = a & ~nd.binary_erosion(a, iterations=3)
    rgb = straight(comp)[edge]
    lum = rgb @ np.array([0.3, 0.59, 0.11])
    dark = rgb[lum <= np.percentile(lum, 25)]
    return np.median(dark, 0)


def make_stamp(layer, C, r):
    """从原画里摘一颗铜钉（圆形）当印章"""
    x0, y0 = int(C[0] - r - 2), int(C[1] - r - 2)
    size = int(2 * r + 5)
    patch = layer[y0:y0 + size, x0:x0 + size].copy()
    yy, xx = np.mgrid[0:size, 0:size]
    d = np.hypot(xx + x0 - C[0], yy + y0 - C[1])
    patch[..., 3] *= np.clip(r + 0.5 - d, 0, 1)
    return patch, np.array([C[0] - x0, C[1] - y0])


def paste(comp, stamp, at):
    patch, center = stamp
    x0 = int(round(at[0] - center[0]))
    y0 = int(round(at[1] - center[1]))
    h, w = patch.shape[:2]
    pre = patch.copy()
    pre[..., :3] *= pre[..., 3:4]
    region = comp[y0:y0 + h, x0:x0 + w]
    region[:] = pre + region * (1 - pre[..., 3:4])


class End:
    """一节肢体的一端：圆心 C、半径 R、u 从关节指向这节身体、top 是这一片在关节处压在上面"""

    def __init__(self, C, R, u, top, room=None):
        self.C, self.R, self.u, self.top = np.asarray(C, float), float(R), unit(u), top
        self.room = room  # 沿 u 往身体里最远能取色到哪（另一头关节以内）


def build_piece(comp, ends, keep, gx, gy, stamp=None, accessories=None):
    """只在这件占的范围里算（整张画布算太慢），切法见 _build_piece"""
    H, W = comp.shape[:2]
    ys, xs = np.nonzero(comp[..., 3] > 0.004)
    x0 = min([xs.min()] + [e.C[0] - e.R for e in ends])
    x1 = max([xs.max()] + [e.C[0] + e.R for e in ends])
    y0 = min([ys.min()] + [e.C[1] - e.R for e in ends])
    y1 = max([ys.max()] + [e.C[1] + e.R for e in ends])
    x0, y0 = max(0, int(x0) - 20), max(0, int(y0) - 20)
    x1, y1 = min(W, int(x1) + 20), min(H, int(y1) + 20)
    box = (slice(y0, y1), slice(x0, x1))
    off = np.array([x0, y0], float)
    moved = [End(e.C - off, e.R, e.u, e.top, e.room) for e in ends]
    g = gx[:y1 - y0, :x1 - x0], gy[:y1 - y0, :x1 - x0]
    out = np.zeros_like(comp)
    out[box] = _build_piece(comp[box], moved, keep[box], *g, stamp)
    return out if accessories is None else accessories + out * (1 - accessories[..., 3:4])


def _build_piece(comp, ends, keep, gx, gy, stamp=None):
    """按关节几何切一节：comp 是这节叠好的图（预乘），keep 是沿轴线留下的范围（0～1）。
    返回切好、补好圆头、描好圈、点好钉的预乘图"""
    a0 = comp[..., 3]
    body = a0 > 0.5
    m = a0 * keep
    owner = np.full(a0.shape, -1, int)  # 每个要重画的像素归哪一端
    best = np.full(a0.shape, 1e9, np.float32)
    rings = []
    for i, e in enumerate(ends):
        n = perp(e.u)
        s = (gx - e.C[0]) * e.u[0] + (gy - e.C[1]) * e.u[1]
        reach = e.R * (1 + TAPER)
        sec = section(body, e.C + e.u * reach, n)
        if sec is None or sec[1] < 0.4 * e.R:
            p1, p2 = e.C + e.u * reach + n * e.R, e.C + e.u * reach - n * e.R
        else:
            p1, p2 = sec[2]
        circle = [e.C + e.R * np.array([math.cos(t), math.sin(t)]) for t in np.linspace(0, 2 * math.pi, 96, endpoint=False)]
        hull = convex_hull(circle + [p1, p2])
        hs = poly_soft(a0.shape, hull)
        band = (s >= -0.5) & (s <= reach)
        # 过渡段跟身体相接的那一头，凸包的抗锯齿边不能把身体切出一圈虚线
        m = np.where(band, np.where(s > reach - 3, np.maximum(hs, a0), hs), m)
        ds, dist = disc_soft(gx, gy, e.C, e.R)
        m = np.maximum(m, ds)
        # 圆盘里全部重画，过渡段里原画缺的也补
        need = (dist <= e.R + 1.5) | (band & (hs > 0.02) & (a0 < 0.9))
        # 过渡段里被包在凸包里面的旧描边也重画，不然肢体里会横着、竖着留几道线
        x_in = nd.distance_transform_edt(body)
        h_in = nd.distance_transform_edt(hs > 0.5)
        need |= band & (s < reach - 3) & (h_in > 4) & (x_in < 9)
        closer = need & (dist < best)
        owner[closer] = i
        best[closer] = dist[closer]
        rings.append((e, hull, band, p1, p2, sec))
    rgb = straight(comp)
    out_rgb = rgb.copy()
    for i, (e, hull, band, p1, p2, sec) in enumerate(rings):
        sel = owner == i
        if not sel.any():
            continue
        n = perp(e.u)
        sm = e.R * (1 + TAPER) + 4
        ys, xs = np.nonzero(sel)
        q = np.stack([xs, ys], -1).astype(float)
        s = (q - e.C) @ e.u
        # 以关节外 sm 处的截面为镜子，把身体那一段翻过来填进圆盘；身体不够长就按比例压进去，不取到另一头关节外面
        room = (e.room if e.room is not None else 3 * e.R) - sm
        k = min(1.0, max(room, 4.0) / (sm + e.R))
        sp = sm + np.abs(sm - s) * k
        # 沿轴每一截的中点和半宽：横向按「离中线占半宽的几成」取色，只取描边以内的 0.72，圆里不会带进描边
        grid = np.linspace(sm, max(sp.max(), sm + 1), 24)
        mids, ws, last = [], [], (0.0, e.R)
        for g in grid:
            sec_g = section(body, e.C + e.u * g, n)
            if sec_g and sec_g[1] > 0.3 * e.R:
                last = (float((sec_g[0] - e.C) @ n), sec_g[1])
            mids.append(last[0])
            ws.append(last[1])
        rel = np.clip(((q - e.C) @ n) / e.R, -1.1, 1.1)
        nn = np.interp(sp, grid, mids) + rel * 0.72 * np.interp(sp, grid, ws)
        src4 = np.concatenate([rgb, a0[..., None]], -1)
        base = e.C + np.outer(sp, e.u)
        col = sample(src4, *(base + np.outer(nn, n)).T)
        out_rgb[ys, xs] = col[:, :3]
    out = np.concatenate([out_rgb * m[..., None], m[..., None]], -1).astype(np.float32)
    # 描边：每端的圆圈，加上相切过渡段的两条切线
    ink = outline_color(comp)
    edge = np.clip(RING_W + 0.5 - nd.gaussian_filter(nd.distance_transform_edt(m > 0.5), 0.7), 0, 1)
    for e, hull, band, p1, p2, sec in rings:
        _, dist = disc_soft(gx, gy, e.C, e.R)
        ring = np.clip(RING_W / 2 + 0.5 - np.abs(dist - (e.R - RING_W / 2)), 0, 1)
        # 关节这一段的外轮廓描一圈连续的边（圆头和两条切线一起），上层片再加整圈圆
        line = edge * (band | (dist <= e.R + 1))
        if e.top:
            line = np.maximum(line, ring)
        line = line * (out[..., 3] > 0.05)
        out[..., :3] = ink * line[..., None] + out[..., :3] * (1 - line[..., None])
    if stamp is not None:
        for e in ends:
            if e.top:
                paste(out, stamp, e.C)
    return out
