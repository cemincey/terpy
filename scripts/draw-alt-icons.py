#!/usr/bin/env python3
"""Procedural alternate app icons for Terpy (v1.1 section 3.4).

Draws 1024x1024 icons from pure geometry (no stock or generated art):
  Sage            frosted leaf-drop on moss
  Grandaddy Purp  violet glass drop with glow
Cosmetic-catalog icons (v1.1 section 5.4), built from the layered scene model below:
  Kief            a mound of golden crystals with glints
  Gold Leaf       a gold-foil leaf with veins and facets
  Resin Drop      an amber drop hanging from a strand over a pool
  Lungs of Steel  armoured steel lungs (the Final Boss icon)

Outputs, per icon:
  scripts/alt-icons/<name>.svg          vector source (stdlib only)
  App/Resources/Assets.xcassets/AppIcon-<Name>.appiconset/AppIcon-<Name>-1024.png
The PNG step needs Pillow (pip install pillow); with --svg-only it is skipped.
Run:  python scripts/draw-alt-icons.py
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SVG_DIR = os.path.join(ROOT, "scripts", "alt-icons")
CATALOG = os.path.join(ROOT, "App", "Resources", "Assets.xcassets")
S = 1024

# Drop outline: cubic beziers in 1024 space (tip, right side, bottom, left side).
DROP = [((512, 150), (512, 150), (770, 420), (770, 610)),
        ((770, 610), (770, 752), (655, 868), (512, 868)),
        ((512, 868), (369, 868), (254, 752), (254, 610)),
        ((254, 610), (254, 420), (512, 150), (512, 150))]


def flatten(segs, n=48):
    pts = []
    for p0, p1, p2, p3 in segs:
        for i in range(n):
            t = i / n
            u = 1 - t
            pts.append((u**3*p0[0] + 3*u*u*t*p1[0] + 3*u*t*t*p2[0] + t**3*p3[0],
                        u**3*p0[1] + 3*u*u*t*p1[1] + 3*u*t*t*p2[1] + t**3*p3[1]))
    return pts


def drop_path():
    d = "M%g,%g" % DROP[0][0]
    for _, a, b, c in DROP:
        d += " C%g,%g %g,%g %g,%g" % (a + b + c)
    return d + " Z"


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))


# ---- scene descriptions (shared by the SVG writer and the Pillow renderer) ----
SAGE = dict(
    name="Sage", folder="AppIcon-Sage",
    bg=dict(inner="#36503C", outer="#18211B", cx=512, cy=420, r=760),
    glow=None,
    body=dict(top="#E6DDB8", bottom="#B9D3A0", alpha=0.78),
    rim=dict(color="#E6DDB8", alpha=0.85, width=10),
    # leaf veins: midrib plus three vein pairs, as (x0,y0,x1,y1) lines
    veins=[(512, 250, 512, 800)] + [
        seg for j in range(3) for seg in (
            (512, 700 - 120*j, 512 - 105 + 14*j, 610 - 120*j),
            (512, 700 - 120*j, 512 + 105 - 14*j, 610 - 120*j))],
    vein=dict(color="#18211B", alpha=0.30, width=9),
    highlight=dict(color="#E6DDB8", alpha=0.65, cx=420, cy=560, rx=34, ry=130, rot=-12),
    frost=True)

PURP = dict(
    name="GrandaddyPurp", folder="AppIcon-GrandaddyPurp",
    bg=dict(inner="#2A1458", outer="#07050D", cx=512, cy=560, r=720),
    glow=dict(color="#8A46FF", alpha=0.75, blur=70, grow=26),
    body=dict(top="#B58BFF", bottom="#6A2FE0", alpha=0.92),
    rim=dict(color="#D6C4FF", alpha=0.9, width=9),
    veins=[],
    vein=None,
    highlight=dict(color="#D6C4FF", alpha=0.85, cx=408, cy=590, rx=36, ry=140, rot=-10),
    frost=False)


# ---------------------------- SVG output ----------------------------
def write_svg(sc):
    b, body, rim = sc["bg"], sc["body"], sc["rim"]
    h = sc["highlight"]
    o = ['<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">',
         '<defs>',
         '<radialGradient id="bg" gradientUnits="userSpaceOnUse" cx="%d" cy="%d" r="%d">'
         '<stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></radialGradient>'
         % (b["cx"], b["cy"], b["r"], b["inner"], b["outer"]),
         '<linearGradient id="body" x1="0" y1="0" x2="0" y2="1">'
         '<stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>'
         % (body["top"], body["bottom"]),
         '<clipPath id="drop"><path d="%s"/></clipPath>' % drop_path()]
    if sc["glow"]:
        o.append('<filter id="glow" x="-50%%" y="-50%%" width="200%%" height="200%%">'
                 '<feGaussianBlur stdDeviation="%d"/></filter>' % (sc["glow"]["blur"] / 2))
    o.append('<filter id="soft"><feGaussianBlur stdDeviation="6"/></filter></defs>')
    o.append('<rect width="1024" height="1024" fill="url(#bg)"/>')
    if sc["glow"]:
        g = sc["glow"]
        o.append('<path d="%s" fill="%s" fill-opacity="%g" stroke="%s" stroke-opacity="%g" '
                 'stroke-width="%d" filter="url(#glow)"/>'
                 % (drop_path(), g["color"], g["alpha"], g["color"], g["alpha"], g["grow"] * 2))
    o.append('<path d="%s" fill="url(#body)" fill-opacity="%g"/>' % (drop_path(), body["alpha"]))
    o.append('<g clip-path="url(#drop)">')
    if sc["vein"]:
        v = sc["vein"]
        for x0, y0, x1, y1 in sc["veins"]:
            o.append('<line x1="%g" y1="%g" x2="%g" y2="%g" stroke="%s" stroke-opacity="%g" '
                     'stroke-width="%d" stroke-linecap="round"/>'
                     % (x0, y0, x1, y1, v["color"], v["alpha"], v["width"]))
    if sc["frost"]:
        o.append('<ellipse cx="512" cy="330" rx="230" ry="190" fill="#FFFFFF" '
                 'fill-opacity="0.12" filter="url(#soft)"/>')
    else:
        o.append('<ellipse cx="512" cy="760" rx="220" ry="120" fill="#FFFFFF" '
                 'fill-opacity="0.10" filter="url(#soft)"/>')
    o.append('</g>')
    o.append('<ellipse cx="%d" cy="%d" rx="%d" ry="%d" fill="%s" fill-opacity="%g" '
             'transform="rotate(%d %d %d)" filter="url(#soft)"/>'
             % (h["cx"], h["cy"], h["rx"], h["ry"], h["color"], h["alpha"], h["rot"], h["cx"], h["cy"]))
    o.append('<path d="%s" fill="none" stroke="%s" stroke-opacity="%g" stroke-width="%d"/>'
             % (drop_path(), rim["color"], rim["alpha"], rim["width"]))
    o.append('</svg>')
    os.makedirs(SVG_DIR, exist_ok=True)
    path = os.path.join(SVG_DIR, sc["name"] + ".svg")
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(o) + "\n")
    return path


# ---------------------------- PNG output (Pillow) ----------------------------
def render_png(sc, out_path, ss=2):
    from PIL import Image, ImageDraw, ImageFilter, ImageChops
    N = S * ss
    k = ss

    def sc_pts(pts):
        return [(x * k, y * k) for x, y in pts]

    def radial(inner, outer, cx, cy, r):
        g = Image.radial_gradient("L")  # 256px: 0 at centre -> 255 at the edge midpoints
        side = int(2 * r * k)
        g = g.resize((side, side), Image.BILINEAR)
        full = Image.new("L", (N, N), 255)  # outside the pasted square reads as the outer colour
        full.paste(g, (int(cx * k - side / 2), int(cy * k - side / 2)))
        return Image.composite(Image.new("RGB", (N, N), hexrgb(outer)),
                               Image.new("RGB", (N, N), hexrgb(inner)), full)

    def vgrad(top, bottom, y0, y1):
        g = Image.linear_gradient("L").resize((N, max(1, int((y1 - y0) * k))), Image.BILINEAR)
        full = Image.new("L", (N, N), 0)
        full.paste(255, (0, int(y1 * k), N, N))
        full.paste(g, (0, int(y0 * k)))
        return Image.composite(Image.new("RGB", (N, N), hexrgb(bottom)),
                               Image.new("RGB", (N, N), hexrgb(top)), full)

    def scale_mask(m, a):
        return m.point(lambda v: int(v * a))

    def ellipse_mask(cx, cy, rx, ry, rot, blur):
        m = Image.new("L", (N, N), 0)
        ImageDraw.Draw(m).ellipse([(cx - rx) * k, (cy - ry) * k, (cx + rx) * k, (cy + ry) * k], fill=255)
        m = m.rotate(rot, center=(cx * k, cy * k), resample=Image.BICUBIC)
        return m.filter(ImageFilter.GaussianBlur(blur * k))

    def lay(img, color, mask):
        img.paste(Image.new("RGB", (N, N), hexrgb(color)), (0, 0), mask)

    pts = flatten(DROP)
    b = sc["bg"]
    img = radial(b["inner"], b["outer"], b["cx"], b["cy"], b["r"])
    dmask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(dmask).polygon(sc_pts(pts), fill=255)

    if sc["glow"]:
        g = sc["glow"]
        grown = Image.new("L", (N, N), 0)
        d = ImageDraw.Draw(grown)
        d.polygon(sc_pts(pts), fill=255)
        d.line(sc_pts(pts + [pts[0]]), fill=255, width=g["grow"] * 2 * k, joint="curve")
        gm = grown.filter(ImageFilter.GaussianBlur(g["blur"] / 2 * k))
        lay(img, g["color"], scale_mask(gm, g["alpha"]))

    body = sc["body"]
    y0 = min(p[1] for p in pts)
    y1 = max(p[1] for p in pts)
    img.paste(vgrad(body["top"], body["bottom"], y0, y1), (0, 0), scale_mask(dmask, body["alpha"]))

    if sc["vein"]:
        v = sc["vein"]
        deco = Image.new("L", (N, N), 0)
        dd = ImageDraw.Draw(deco)
        r = v["width"] / 2 * k
        for x0, ya, x1, yb in sc["veins"]:
            dd.line([(x0 * k, ya * k), (x1 * k, yb * k)], fill=255, width=v["width"] * k)
            for cx, cy in ((x0, ya), (x1, yb)):
                dd.ellipse([cx * k - r, cy * k - r, cx * k + r, cy * k + r], fill=255)
        lay(img, v["color"], scale_mask(ImageChops.multiply(deco, dmask), v["alpha"]))
    if sc["frost"]:
        fm, fa = ellipse_mask(512, 330, 230, 190, 0, 6), 0.12
    else:
        fm, fa = ellipse_mask(512, 760, 220, 120, 0, 6), 0.10
    lay(img, "#FFFFFF", scale_mask(ImageChops.multiply(fm, dmask), fa))

    h = sc["highlight"]
    lay(img, h["color"], scale_mask(ellipse_mask(h["cx"], h["cy"], h["rx"], h["ry"], -h["rot"], 6), h["alpha"]))

    rim = sc["rim"]
    ring = Image.new("L", (N, N), 0)
    ImageDraw.Draw(ring).line(sc_pts(pts + [pts[0]]), fill=255, width=rim["width"] * k, joint="curve")
    lay(img, rim["color"], scale_mask(ring, rim["alpha"]))

    out = img.resize((S, S), Image.LANCZOS)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    out.save(out_path, "PNG", optimize=True)


# ---------------------------- layered scenes (catalog icons) ----------------------------
# A layered scene is a radial background plus a list of layers, drawn in order:
#   poly     pts, fill (hex or (top, bottom)), a, optional blur, clip (pts), stroke (color, a, w)
#   ellipse  cx, cy, rx, ry, rot, fill, a, blur
#   line     pts, color, a, w, optional clip (pts), closed
# One description feeds both the SVG writer and the Pillow rasteriser.
import math
import random


def ell_pts(cx, cy, rx, ry, rot=0.0, n=120):
    c, s_ = math.cos(math.radians(rot)), math.sin(math.radians(rot))
    out = []
    for i in range(n):
        t = 2 * math.pi * i / n
        x, y = rx * math.cos(t), ry * math.sin(t)
        out.append((cx + x * c - y * s_, cy + x * s_ + y * c))
    return out


def rot_pts(pts, deg, cx=512, cy=512):
    c, s_ = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return [(cx + (x - cx) * c - (y - cy) * s_, cy + (x - cx) * s_ + (y - cy) * c) for x, y in pts]


def hexagon(cx, cy, r, rot=0.0):
    return [(cx + r * math.cos(math.radians(rot + 60 * k)), cy + r * math.sin(math.radians(rot + 60 * k)))
            for k in range(6)]


def star4(cx, cy, r):
    pts = []
    for k in range(8):
        a = k * math.pi / 4 - math.pi / 2
        rr = r if k % 2 == 0 else r * 0.2
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    return pts


def bez(p0, p1, p2, p3, n=48):
    out = []
    for i in range(n):
        t = i / n
        u = 1 - t
        out.append((u**3*p0[0] + 3*u*u*t*p1[0] + 3*u*t*t*p2[0] + t**3*p3[0],
                    u**3*p0[1] + 3*u*u*t*p1[1] + 3*u*t*t*p2[1] + t**3*p3[1]))
    return out


def _kief():
    rng = random.Random(11)
    mound = []
    for i in range(0, 101):
        x = 190 + 644 * i / 100
        u = (x - 512) / 322
        mound.append((x, 800 - 380 * max(0.0, 1 - u * u) ** 0.85))
    mound.append((190, 800))
    layers = [dict(t="ellipse", cx=512, cy=820, rx=360, ry=58, rot=0, fill="#000000", a=0.45, blur=24),
              dict(t="poly", pts=mound, fill=("#F6E7A8", "#B8862A"), a=1.0),
              dict(t="ellipse", cx=430, cy=560, rx=150, ry=70, rot=-18, fill="#FFF8D8", a=0.35, blur=26)]
    for _ in range(70):  # crystals resting on the mound
        x = rng.uniform(240, 784)
        u = (x - 512) / 322
        top = 800 - 380 * max(0.0, 1 - u * u) ** 0.85
        y = rng.uniform(top + 8, 790)
        r = rng.uniform(9, 20)
        shade = rng.choice(["#FFF3BF", "#F2D57A", "#E3BE5A", "#FFE9A0"])
        layers.append(dict(t="poly", pts=hexagon(x, y, r, rng.uniform(0, 60)), fill=shade, a=0.9,
                           stroke=("#8A6516", 0.35, 2)))
    for _ in range(18):  # grains floating above
        layers.append(dict(t="poly", pts=hexagon(rng.uniform(250, 774), rng.uniform(230, 470), rng.uniform(6, 12),
                                                 rng.uniform(0, 60)), fill="#F7E7A0", a=rng.uniform(0.5, 0.9)))
    for cx, cy, r in ((330, 330, 46), (690, 270, 34), (560, 410, 26)):
        layers.append(dict(t="poly", pts=star4(cx, cy, r), fill="#FFFBE6", a=0.95))
    return dict(name="Kief", folder="AppIcon-Kief",
                bg=dict(inner="#3C3B1F", outer="#10110A", cx=512, cy=620, r=760), layers=layers)


def _gold_leaf():
    right = bez((512, 170), (770, 330), (770, 700), (512, 860))
    left = bez((512, 860), (254, 700), (254, 330), (512, 170))
    outline = rot_pts(right + left, 28)
    layers = [dict(t="ellipse", cx=512, cy=520, rx=330, ry=400, rot=28, fill="#C8921E", a=0.35, blur=60),
              dict(t="poly", pts=outline, fill=("#FFE9A6", "#BF8A1C"), a=1.0)]
    rib = rot_pts([(512, 860), (512, 215)], 28)
    layers.append(dict(t="line", pts=rib, color="#6E4A0C", a=0.65, w=14, clip=outline))
    for j in range(5):
        y = 760 - 118 * j
        for sgn in (-1, 1):
            seg = rot_pts([(512, y), (512 + sgn * (150 - 18 * j), y - 90)], 28)
            layers.append(dict(t="line", pts=seg, color="#6E4A0C", a=0.5, w=9, clip=outline))
    rng = random.Random(5)
    for _ in range(14):  # foil facets
        cx, cy = rng.uniform(380, 640), rng.uniform(260, 780)
        tri = rot_pts([(cx, cy), (cx + rng.uniform(40, 90), cy + rng.uniform(-40, 40)),
                       (cx + rng.uniform(-30, 50), cy + rng.uniform(40, 100))], 28)
        layers.append(dict(t="poly", pts=tri, fill=rng.choice(["#FFF6CF", "#8F5F0F"]), a=rng.uniform(0.12, 0.26),
                           clip=outline))
    layers.append(dict(t="ellipse", cx=440, cy=420, rx=34, ry=150, rot=10, fill="#FFFBE0", a=0.55, blur=10))
    layers.append(dict(t="line", pts=outline, color="#FFF3C4", a=0.8, w=9, closed=True))
    return dict(name="GoldLeaf", folder="AppIcon-GoldLeaf",
                bg=dict(inner="#2B2118", outer="#0B0806", cx=512, cy=520, r=740), layers=layers)


def _resin_drop():
    sc = 0.78
    drop = [(512 + (x - 512) * sc, 520 + (y - 520) * sc) for x, y in flatten(DROP)]
    strand = [(500, 70), (524, 70), (528, 300), (556, 400), (468, 400), (496, 300)]
    layers = [dict(t="ellipse", cx=512, cy=860, rx=300, ry=64, rot=0, fill="#2A0F00", a=0.55, blur=22),
              dict(t="ellipse", cx=512, cy=520, rx=260, ry=300, rot=0, fill="#FF9F1A", a=0.55, blur=70),
              dict(t="ellipse", cx=512, cy=850, rx=250, ry=48, rot=0, fill="#FFB347", a=0.95),
              dict(t="ellipse", cx=470, cy=838, rx=90, ry=12, rot=-4, fill="#FFE9B8", a=0.7, blur=4),
              dict(t="poly", pts=strand, fill=("#FFC85A", "#E08A12"), a=0.95),
              dict(t="poly", pts=drop, fill=("#FFD27A", "#C96A00"), a=0.95, stroke=("#FFE7B0", 0.9, 9)),
              dict(t="ellipse", cx=430, cy=590, rx=34, ry=130, rot=-12, fill="#FFF3D0", a=0.8, blur=6)]
    return dict(name="ResinDrop", folder="AppIcon-ResinDrop",
                bg=dict(inner="#5A2A06", outer="#130803", cx=512, cy=560, r=720), layers=layers)


def _lungs():
    left = ell_pts(346, 620, 158, 240, 10)
    right = ell_pts(678, 620, 158, 240, -10)
    layers = [dict(t="ellipse", cx=512, cy=560, rx=380, ry=360, rot=0, fill="#8FB3D9", a=0.22, blur=70)]
    layers.append(dict(t="poly", pts=[(478, 170), (546, 170), (552, 440), (472, 440)], fill=("#EEF2F7", "#7C8998"),
                       a=1.0, stroke=("#2B3440", 0.8, 6)))
    for k in range(5):  # tracheal rings
        y = 215 + 48 * k
        layers.append(dict(t="line", pts=[(476, y), (548, y)], color="#2B3440", a=0.55, w=7))
    layers.append(dict(t="line", pts=[(512, 430), (420, 520)], color="#B9C4D0", a=1.0, w=38))
    layers.append(dict(t="line", pts=[(512, 430), (604, 520)], color="#B9C4D0", a=1.0, w=38))
    for lobe in (left, right):
        layers.append(dict(t="poly", pts=lobe, fill=("#E8EEF5", "#6F7C8C"), a=1.0))
        for j in range(9):  # brushed plate lines
            y = 420 + 50 * j
            layers.append(dict(t="line", pts=[(190, y), (840, y)], color="#2B3440", a=0.16, w=5, clip=lobe))
        layers.append(dict(t="line", pts=lobe, color="#2B3440", a=0.85, w=10, closed=True))
    for cx, cy in ((266, 520), (278, 740), (758, 520), (746, 740), (386, 450), (638, 450)):
        layers.append(dict(t="poly", pts=ell_pts(cx, cy, 13, 13, 0, 24), fill=("#D9E1EA", "#58626F"), a=1.0,
                           stroke=("#1B222B", 0.8, 3)))
    layers.append(dict(t="ellipse", cx=330, cy=560, rx=28, ry=120, rot=12, fill="#FFFFFF", a=0.5, blur=12))
    layers.append(dict(t="ellipse", cx=694, cy=560, rx=28, ry=120, rot=-12, fill="#FFFFFF", a=0.5, blur=12))
    return dict(name="LungsOfSteel", folder="AppIcon-LungsOfSteel",
                bg=dict(inner="#3A4655", outer="#0B0F15", cx=512, cy=470, r=760), layers=layers)


def _pstr(pts):
    return " ".join("%.1f,%.1f" % p for p in pts)


def write_layered_svg(sc):
    b = sc["bg"]
    defs = ['<radialGradient id="bg" gradientUnits="userSpaceOnUse" cx="%d" cy="%d" r="%d">'
            '<stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></radialGradient>'
            % (b["cx"], b["cy"], b["r"], b["inner"], b["outer"])]
    body = ['<rect width="1024" height="1024" fill="url(#bg)"/>']
    for i, L in enumerate(sc["layers"]):
        attrs = ""
        if L.get("blur"):
            defs.append('<filter id="b%d" x="-50%%" y="-50%%" width="200%%" height="200%%">'
                        '<feGaussianBlur stdDeviation="%g"/></filter>' % (i, L["blur"]))
            attrs += ' filter="url(#b%d)"' % i
        if L.get("clip"):
            defs.append('<clipPath id="c%d"><polygon points="%s"/></clipPath>' % (i, _pstr(L["clip"])))
            attrs += ' clip-path="url(#c%d)"' % i
        if L["t"] == "ellipse":
            body.append('<ellipse cx="%g" cy="%g" rx="%g" ry="%g" fill="%s" fill-opacity="%g" '
                        'transform="rotate(%g %g %g)"%s/>'
                        % (L["cx"], L["cy"], L["rx"], L["ry"], L["fill"], L["a"], L["rot"], L["cx"], L["cy"], attrs))
        elif L["t"] == "poly":
            fill = L["fill"]
            if isinstance(fill, tuple):
                ys = [y for _, y in L["pts"]]
                defs.append('<linearGradient id="g%d" gradientUnits="userSpaceOnUse" x1="0" y1="%.1f" x2="0" y2="%.1f">'
                            '<stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>'
                            % (i, min(ys), max(ys), fill[0], fill[1]))
                fill = "url(#g%d)" % i
            st = ""
            if L.get("stroke"):
                c, a, w = L["stroke"]
                st = ' stroke="%s" stroke-opacity="%g" stroke-width="%g" stroke-linejoin="round"' % (c, a, w)
            body.append('<polygon points="%s" fill="%s" fill-opacity="%g"%s%s/>'
                        % (_pstr(L["pts"]), fill, L["a"], st, attrs))
        else:
            tag = "polygon" if L.get("closed") else "polyline"
            body.append('<%s points="%s" fill="none" stroke="%s" stroke-opacity="%g" stroke-width="%g" '
                        'stroke-linecap="round" stroke-linejoin="round"%s/>'
                        % (tag, _pstr(L["pts"]), L["color"], L["a"], L["w"], attrs))
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
           '<defs>' + "".join(defs) + '</defs>' + "\n".join(body) + '</svg>\n')
    os.makedirs(SVG_DIR, exist_ok=True)
    path = os.path.join(SVG_DIR, sc["name"] + ".svg")
    with open(path, "w", newline="\n") as f:
        f.write(svg)
    return path


def render_layered_png(sc, out_path, ss=2):
    from PIL import Image, ImageDraw, ImageFilter, ImageChops
    N = S * ss
    k = ss

    def sp(pts):
        return [(x * k, y * k) for x, y in pts]

    b = sc["bg"]
    g = Image.radial_gradient("L")
    side = int(2 * b["r"] * k)
    g = g.resize((side, side), Image.BILINEAR)
    full = Image.new("L", (N, N), 255)
    full.paste(g, (int(b["cx"] * k - side / 2), int(b["cy"] * k - side / 2)))
    img = Image.composite(Image.new("RGB", (N, N), hexrgb(b["outer"])),
                          Image.new("RGB", (N, N), hexrgb(b["inner"])), full)

    def scaled(m, a):
        return m.point(lambda v: int(v * a))

    def blurred(m, r):
        return m.filter(ImageFilter.GaussianBlur(r * k)) if r else m

    def clip_mask(pts):
        m = Image.new("L", (N, N), 0)
        ImageDraw.Draw(m).polygon(sp(pts), fill=255)
        return m

    def fill_img(fill, pts):
        if isinstance(fill, tuple):
            y0 = min(y for _, y in pts)
            y1 = max(y for _, y in pts)
            gr = Image.linear_gradient("L").resize((N, max(1, int((y1 - y0) * k))), Image.BILINEAR)
            f2 = Image.new("L", (N, N), 0)
            f2.paste(255, (0, int(y1 * k), N, N))
            f2.paste(gr, (0, int(y0 * k)))
            return Image.composite(Image.new("RGB", (N, N), hexrgb(fill[1])),
                                   Image.new("RGB", (N, N), hexrgb(fill[0])), f2)
        return Image.new("RGB", (N, N), hexrgb(fill))

    def lay(src, mask, a, clip):
        if clip:
            mask = ImageChops.multiply(mask, clip_mask(clip))
        img.paste(src, (0, 0), scaled(mask, a))

    for L in sc["layers"]:
        clip = L.get("clip")
        if L["t"] == "ellipse":
            m = Image.new("L", (N, N), 0)
            ImageDraw.Draw(m).ellipse([(L["cx"] - L["rx"]) * k, (L["cy"] - L["ry"]) * k,
                                       (L["cx"] + L["rx"]) * k, (L["cy"] + L["ry"]) * k], fill=255)
            m = m.rotate(-L["rot"], center=(L["cx"] * k, L["cy"] * k), resample=Image.BICUBIC)
            lay(Image.new("RGB", (N, N), hexrgb(L["fill"])), blurred(m, L.get("blur", 0)), L["a"], clip)
        elif L["t"] == "poly":
            m = clip_mask(L["pts"])
            lay(fill_img(L["fill"], L["pts"]), blurred(m, L.get("blur", 0)), L["a"], clip)
            if L.get("stroke"):
                c, a, w = L["stroke"]
                ring = Image.new("L", (N, N), 0)
                ImageDraw.Draw(ring).line(sp(L["pts"] + [L["pts"][0]]), fill=255, width=int(w * k), joint="curve")
                lay(Image.new("RGB", (N, N), hexrgb(c)), ring, a, clip)
        else:
            pts = L["pts"] + ([L["pts"][0]] if L.get("closed") else [])
            m = Image.new("L", (N, N), 0)
            d = ImageDraw.Draw(m)
            d.line(sp(pts), fill=255, width=int(L["w"] * k), joint="curve")
            r = L["w"] * k / 2
            ends = [] if L.get("closed") else [pts[0], pts[-1]]
            for x, y in ends:
                d.ellipse([x * k - r, y * k - r, x * k + r, y * k + r], fill=255)
            lay(Image.new("RGB", (N, N), hexrgb(L["color"])), m, L["a"], clip)

    out = img.resize((S, S), Image.LANCZOS)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    out.save(out_path, "PNG", optimize=True)


def write_catalog(sc):
    folder = os.path.join(CATALOG, sc["folder"] + ".appiconset")
    fname = sc["folder"] + "-1024.png"
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "Contents.json"), "w", newline="\n") as f:
        json.dump({"images": [{"filename": fname, "idiom": "universal", "platform": "ios",
                               "size": "1024x1024"}],
                   "info": {"author": "xcode", "version": 1}}, f, indent=2)
        f.write("\n")
    return os.path.join(folder, fname)


if __name__ == "__main__":
    svg_only = "--svg-only" in sys.argv
    for scene in (SAGE, PURP):
        print("svg:", write_svg(scene))
        png = write_catalog(scene)
        if not svg_only:
            render_png(scene, png)
            print("png:", png)
    for make in (_kief, _gold_leaf, _resin_drop, _lungs):
        scene = make()
        print("svg:", write_layered_svg(scene))
        png = write_catalog(scene)
        if not svg_only:
            render_layered_png(scene, png)
            print("png:", png)
