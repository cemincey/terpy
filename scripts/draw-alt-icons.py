#!/usr/bin/env python3
"""Procedural alternate app icons for Terpy (v1.1 section 3.4).

Draws two 1024x1024 icons from pure geometry (no stock or generated art):
  Sage            frosted leaf-drop on moss
  Grandaddy Purp  violet glass drop with glow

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
