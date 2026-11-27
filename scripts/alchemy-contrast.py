#!/usr/bin/env python3
"""Measure actual R4 simulator witnesses with the real CRT overlay enabled. Requires Pillow.
python scripts/alchemy-contrast.py build-output/r4-shots --output build-output/r4-contrast.json
Each witness is a screenshot of AlchemyContrastProbe, not synthetic palette data.
"""
from pathlib import Path
import argparse
import io
import json
from PIL import Image, ImageCms

PALETTES = ["Citrinitas", "Nigredo", "Albedo", "Rubedo", "Azoth", "Mercurius", "Viriditas", "Vitriol", "Saturnus"]

def luminance(rgb):
    def channel(v):
        v = v / 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return sum(channel(v) * weight for v, weight in zip(rgb, (0.2126, 0.7152, 0.0722)))

def extrema(image, x, y):
    w, h = image.size
    # Centers are well inside the 200pt-high patches, excluding label antialiasing and edges.
    box = (round((x - 0.035) * w), round((y - 0.025) * h), round((x + 0.035) * w), round((y + 0.025) * h))
    colors = set(image.crop(box).getdata())
    ordered = sorted(colors, key=luminance)
    return [ordered[0], ordered[-1]]

def contrast(foreground, background):
    return min((max(luminance(f), luminance(b)) + 0.05) /
               (min(luminance(f), luminance(b)) + 0.05) for f in foreground for b in background)

def measure(root):
    records = []
    for palette in PALETTES:
        matches = list(root.rglob("alchemy-*-contrast-" + palette + ".png"))
        if len(matches) != 1:
            raise RuntimeError(f"Expected one actual witness for {palette}, found {len(matches)}")
        path = matches[0]
        im = Image.open(path)
        icc = im.info.get("icc_profile")
        if icc:
            im = ImageCms.profileToProfile(im, ImageCms.ImageCmsProfile(io.BytesIO(icc)), ImageCms.createProfile("sRGB"), outputMode="RGB")
        else:
            im = im.convert("RGB")
        base = extrema(im, 0.5, 0.84)
        patches = [extrema(im, x, 0.5) for x in (1 / 6, 0.5, 5 / 6)]
        values = {key: contrast(patch, base) for key, patch in zip(("ink", "secondary", "alarm"), patches)}
        if any(value < floor for value, floor in zip(values.values(), (7, 4.5, 4.5))):
            raise AssertionError(f"{palette}: contrast floor failed: {values}")
        records.append(dict(palette=palette, screenshot=str(path), size=im.size, colors=dict(base=base, ink=patches[0], secondary=patches[1], alarm=patches[2]), ratios=values))
    assert len(records) == 9
    return dict(method="Actual simulator captures; ICC-converted to sRGB when present. Independent worst luminance pixels from flat text-color witnesses vs base under CRT. Not antialiased glyph-edge pixels.", palettes=records)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("screenshots", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = measure(args.screenshots)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    for row in result["palettes"]:
        print(row["palette"], {k: round(v, 3) for k, v in row["ratios"].items()})
