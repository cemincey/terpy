#!/usr/bin/env python3
"""Build Alchemy's offline assets; never downloads or modifies project config.

Usage: python scripts/alchemy-assets.py --source D:/Research/Alchemical
       python scripts/alchemy-assets.py --verify
Requires installed Pillow. Uses the canonical tools/transmute.py when NumPy is
available, otherwise the inspected, equivalent Pillow + Python Atkinson pipeline.
The fallback exists because uv run --offline cannot resolve absent cached wheels.
Fonts are copied unmodified: all glyphs, names and OFL texts remain intact.
"""
from __future__ import annotations
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageOps

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "App/Resources"
ART = RES / "Alchemy"
CAT = RES / "Assets.xcassets"
FONTS = ["CormorantGaramondLight", "CormorantGaramondRegular", "CormorantGaramondMedium",
         "CinzelRegular", "CinzelMedium", "IBMPlexMonoRegular", "IBMPlexMonoMedium"]
LICENSES = ["OFL-cormorantgaramond.txt", "OFL-cinzel.txt", "OFL-ibmplexmono.txt"]
GLYPHS = {
    "done": '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="2" fill="black" stroke="none"/>',
    "live": '<path d="M7 3A5 5 0 0 0 17 3M12 17V23M8 20H16"/><circle cx="12" cy="11" r="5"/>',
    "queued": '<path d="M7 2V14M3 6H11M7 13C12 8 19 11 15 16C12 20 13 22 18 20"/>',
    "idle": '<path d="M16 3A9 9 0 1 0 16 21A10 10 0 0 1 16 3Z"/>',
    "saved": '<circle cx="12" cy="12" r="8"/><path d="M4 12H20"/>',
    "active": '<path d="M12 2L4 14H20ZM12 14V23M8 20H16"/>',
    "alarm": '<path d="M12 3L2 21H22Z"/>',
    "info": '<path d="M2 3H22L12 21Z"/>',
}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def dump(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def ps_name(path):
    data = path.read_bytes()
    count = struct.unpack_from(">H", data, 4)[0]
    for i in range(count):
        tag, _, offset, _ = struct.unpack_from(">4sIII", data, 12 + 16 * i)
        if tag == b"name":
            _, n, strings = struct.unpack_from(">HHH", data, offset)
            for j in range(n):
                platform, _, _, name_id, length, loc = struct.unpack_from(">HHHHHH", data, offset + 6 + 12 * j)
                if name_id == 6 and platform in (0, 3):
                    return data[offset + strings + loc:offset + strings + loc + length].decode("utf-16-be")
    raise ValueError(f"No PostScript name: {path}")


def record(path, **extra):
    return dict(file=path.relative_to(ROOT).as_posix(), bytes=path.stat().st_size, sha256=sha(path), **extra)


def image_set(name, filename, vector=False):
    folder = CAT / (name + ".imageset")
    folder.mkdir(parents=True, exist_ok=True)
    props = {"template-rendering-intent": "template"}
    if vector:
        props["preserves-vector-representation"] = True
    dump(folder / "Contents.json", {"images": [{"filename": filename, "idiom": "universal"}],
                                    "info": {"author": "xcode", "version": 1}, "properties": props})
    return folder / filename


def transmute_fallback(src, dst):
    # Exact lines-mode Atkinson path inspected in the reference tools/transmute.py:
    # autocontrast(1), unsharp(2,120,2), contrast(1.15), LANCZOS(160),
    # invert dark marks to light ink, diffuse 1/8 to six neighbours, alpha mask.
    im = ImageOps.autocontrast(Image.open(src).convert("L"), cutoff=1)
    im = im.filter(ImageFilter.UnsharpMask(radius=2, percent=120, threshold=2))
    im = ImageEnhance.Contrast(im).enhance(1.15)
    im = im.resize((160, round(im.height * 160 / im.width)), Image.Resampling.LANCZOS)
    w, h = im.size
    g = [[1.0 - im.getpixel((x, y)) / 255.0 for x in range(w)] for y in range(h)]
    out = Image.new("RGBA", (w, h))
    for y in range(h):
        for x in range(w):
            old = g[y][x]
            new = 1.0 if old >= 0.5 else 0.0
            out.putpixel((x, y), (255, 255, 255, 255) if new else (0, 0, 0, 0))
            err = (old - new) / 8
            for dx, dy in [(1, 0), (2, 0), (-1, 1), (0, 1), (1, 1), (0, 2)]:
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and ny < h:
                    g[ny][nx] += err
    out.save(dst, optimize=True)


def one_bit_alpha(path):
    im = Image.open(path).convert("RGBA")
    # Two-entry indexed PNG: transparent paper / opaque white template ink.
    indexed = Image.new("P", im.size)
    indexed.putpalette([0, 0, 0, 255, 255, 255] + [0, 0, 0] * 254)
    indexed.putdata([1 if a else 0 for a in im.getchannel("A").tobytes()])
    indexed.save(path, bits=1, transparency=0, optimize=True)


def sigil_mask(size):
    # Original vessel/sulfur sigil, 48-unit grid. At 16 px every principal
    # stroke is >=1 px; no tiny inscriptions, fake glyphs or generated imagery.
    im = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(im)
    k = size / 48
    pts = lambda box: tuple(round(v * k) for v in box)
    stroke = max(1, round(3 * k))
    draw.ellipse(pts((5, 5, 43, 43)), outline="white", width=stroke)
    draw.line(pts((24, 12, 14, 29, 34, 29, 24, 12)), fill="white", width=stroke, joint="curve")
    draw.line(pts((24, 29, 24, 38)), fill="white", width=stroke)
    return im


def build(source):
    ART.mkdir(parents=True, exist_ok=True)
    fonts_dir = RES / "Fonts"
    fonts_dir.mkdir(parents=True, exist_ok=True)
    entries = []
    for name in FONTS:
        target = fonts_dir / (name + ".ttf")
        shutil.copyfile(source / "fonts" / target.name, target)
        entries.append(record(target, kind="font", postScriptName=ps_name(target), modified=False))
    for name in LICENSES:
        target = fonts_dir / name
        shutil.copyfile(source / "fonts" / name, target)
        entries.append(record(target, kind="font-license"))
    for state, shape in GLYPHS.items():
        name = "AlchemyGlyph-" + state
        svg = image_set(name, name + ".svg", vector=True)
        svg.write_text('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">'
                       '<g fill="none" stroke="black" stroke-width="2" stroke-linecap="square" stroke-linejoin="miter">'
                       + shape + '</g></svg>\n', encoding="utf-8")
        entries.append(record(svg, kind="state-vector", asset=name, grid=[24, 24]))
    reference = json.loads((source / "reference/manifest.json").read_text(encoding="utf-8"))
    plate = next(p for p in reference if p["id"] == "atalanta-21")
    assert plate["license"] == "Public domain"
    original = source / "reference" / plate["file"]
    name = "AlchemyPlate-SquaringCircle"
    target = image_set(name, name + ".png")
    pipeline = source / "tools/transmute.py"
    if importlib.util.find_spec("numpy"):
        subprocess.run([sys.executable, str(pipeline), str(original), str(target), "--width", "160", "--scale", "1",
                        "--algo", "atkinson", "--mode", "lines", "--transparent", "--ink", "#FFFFFF"], check=True)
        engine = "reference tools/transmute.py"
    else:
        transmute_fallback(original, target)
        engine = "inspected tools/transmute.py; equivalent Pillow/Python Atkinson fallback (NumPy absent)"
    one_bit_alpha(target)
    entries.append(record(target, kind="public-domain-plate", asset=name, dimensions=list(Image.open(target).size),
                          title="Emblem XXI: Squaring the Circle", creator="Michael Maier",
                          work="Atalanta fugiens (first issued 1617; most copies dated 1618)",
                          source=plate["page"], license=plate["license"], attributionRequired=False,
                          sourceFile=plate["file"], sourceBytes=original.stat().st_size, sourceSHA256=sha(original),
                          referenceManifestSHA256=sha(source / "reference/manifest.json"),
                          pipelineSHA256=sha(pipeline), pipeline=engine,
                          settings={"mode": "lines", "algo": "atkinson", "width": 160, "scale": 1, "transparent": True}))
    name = "AlchemySigil"
    target = image_set(name, name + ".png")
    sigil_mask(96).save(target)
    one_bit_alpha(target)
    entries.append(record(target, kind="original-geometry", asset=name, dimensions=[96, 96],
                          title="Terpy vessel and sulfur sigil", source="Original straight-line and arc construction on a 48-unit grid"))
    svg = ART / "AlchemySigil.svg"
    svg.write_text('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">'
                   '<g fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="square">'
                   '<circle cx="24" cy="24" r="19"/><path d="M24 12L14 29H34ZM24 29V38"/></g></svg>\n', encoding="utf-8")
    entries.append(record(svg, kind="original-geometry-source"))
    icon_folder = CAT / "AppIcon-Alchemy.appiconset"
    icon_folder.mkdir(parents=True, exist_ok=True)
    icon = Image.new("RGB", (1024, 1024), "#0B0B0C")
    mask = sigil_mask(1024).getchannel("A")
    icon.paste("#C8C2B2", (0, 0), mask)
    icon_path = icon_folder / "AppIcon-Alchemy-1024.png"
    icon.save(icon_path, optimize=True)
    dump(icon_folder / "Contents.json", {"images": [{"filename": icon_path.name, "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
                                        "info": {"author": "xcode", "version": 1}})
    entries.append(record(icon_path, kind="alternate-icon", asset="AppIcon-Alchemy", dimensions=[1024, 1024]))
    for size in [16, 24, 32, 48, 180, 512]:
        target = ART / f"AlchemySigil-{size}.png"
        sigil_mask(size).save(target, optimize=True)
        one_bit_alpha(target)
        entries.append(record(target, kind="sigil-export", dimensions=[size, size]))
    provenance = ART / "AlchemyProvenance.txt"
    provenance.write_text("Alchemy art provenance\n\nEmblem XXI: Squaring the Circle\nMichael Maier, Atalanta fugiens. First issued 1617; most copies dated 1618.\n"
                          + plate["page"] + "\nPublic domain; no attribution required. Courtesy source credit retained.\n"
                          "Dark engraved marks are mapped to a two-entry transparent ink mask using the inspected OPUS MAGNUM transmute.py Atkinson lines pipeline.\n"
                          "The plate is decorative, never a status or safety indicator. Display only at integer scale.\n\n"
                          "Terpy sigil and state glyphs\nOriginal vector geometry; no generated mystical imagery or third-party icon artwork.\n"
                          "The sigil combines an outer vessel circle, a sulfur triangle and a central stem. Nothing rotates.\n\n"
                          "Reproducibility\nAlchemyAssetManifest.json records source and output bytes, SHA-256 hashes, font PostScript names and processing settings.\n"
                          "Only seven unmodified static font weights ship, each covered by its accompanying SIL OFL 1.1 text.\n", encoding="utf-8")
    entries.append(record(provenance, kind="art-provenance"))
    # Also account for every catalog metadata file, not just image payloads.
    for folder in sorted(CAT.iterdir()):
        if folder.name.startswith("Alchemy") or folder.name == "AppIcon-Alchemy.appiconset":
            entries.append(record(folder / "Contents.json", kind="asset-catalog-metadata"))
    manifest = {"schemaVersion": 1, "offline": True, "rawAssetBudgetBytes": 2000000,
                "fontsSubset": False, "assets": entries}
    dump(ART / "AlchemyAssetManifest.json", manifest)
    verify()


def verify():
    path = ART / "AlchemyAssetManifest.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    seen = set()
    for item in data["assets"]:
        target = ROOT / item["file"]
        assert item["file"] not in seen, item["file"]
        seen.add(item["file"])
        assert target.stat().st_size == item["bytes"] and sha(target) == item["sha256"], target
        if item["kind"] in ("public-domain-plate", "original-geometry", "sigil-export"):
            im = Image.open(target)
            assert im.mode == "P" and len(im.getcolors()) <= 2, target
            assert set(im.convert("RGBA").getchannel("A").tobytes()) <= {0, 255}, target
        if item["kind"] == "font":
            assert ps_name(target) == item["postScriptName"], target
    total = sum(item["bytes"] for item in data["assets"]) + path.stat().st_size
    assert total < data["rawAssetBudgetBytes"], total
    print(json.dumps({"verifiedFiles": len(seen) + 1, "totalRawAssetBytes": total,
                      "fonts": {Path(i["file"]).name: i["postScriptName"] for i in data["assets"] if i["kind"] == "font"},
                      "assetBytes": {i.get("asset", Path(i["file"]).name): i["bytes"] for i in data["assets"] if i["kind"] not in ("font", "asset-catalog-metadata")}}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path("D:/Research/Alchemical"))
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    verify() if args.verify else build(args.source)
