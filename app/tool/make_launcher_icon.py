"""Draw the Android launcher icon: a mushroom under a magnifying glass on moss green.

Writes, under android/app/src/main/res/:
    mipmap-<density>/ic_launcher.png             legacy icon (48 dp, rounded square)
    mipmap-<density>/ic_launcher_foreground.png  adaptive-icon foreground (108 dp)
    mipmap-<density>/ic_launcher_monochrome.png  themed-icon shape (Android 13+, alpha only)
    mipmap-anydpi-v26/ic_launcher.xml            adaptive icon = colour background + foreground
    values/ic_launcher_background.xml            the background colour

Shapes are drawn on the 108-unit adaptive canvas (everything inside the 66-unit safe circle)
at 8x size, then downsampled. Needs Pillow (in the ml venv):
    ../ml/.venv/Scripts/python.exe tool/make_launcher_icon.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

RES = Path(__file__).resolve().parents[1] / "android" / "app" / "src" / "main" / "res"
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}

MOSS = "#5B6B3A"  # theme seed colour (lib/app/theme.dart)
GLASS = "#6F8049"
CREAM = "#F3E9D2"
CAP = "#B5652E"
CAP_SHADE = "#8F4A1F"
GILLS = "#E3CFA4"
SS = 8  # supersampling


def foreground(px: int, mono: bool = False) -> Image.Image:
    """Transparent 108-unit canvas with the lens and the mushroom, `px` pixels wide. `mono`:
    one colour with the glass and the gill band cut out (themed icons only use the alpha)."""
    s = px * SS / 108
    clear, white = (0, 0, 0, 0), "#FFFFFF"
    cream, glass, gills = (white, clear, clear) if mono else (CREAM, GLASS, GILLS)
    cap, cap_shade, highlight = (white,) * 3 if mono else (CAP, CAP_SHADE, "#C97A43")
    im = Image.new("RGBA", (px * SS, px * SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    def box(cx, cy, rx, ry):
        return [(cx - rx) * s, (cy - ry) * s, (cx + rx) * s, (cy + ry) * s]

    cx, cy, r_out, ring = 49, 49, 24, 4.5
    # Handle first, so the ring covers its end.
    d.line([(cx + 15) * s, (cy + 15) * s, 75 * s, 75 * s], fill=cream, width=round(8 * s))
    d.ellipse(box(75, 75, 4, 4), fill=cream)  # rounded end
    d.ellipse(box(cx, cy, r_out, r_out), fill=cream)
    d.ellipse(box(cx, cy, r_out - ring, r_out - ring), fill=glass)

    # Mushroom: stem, gill band, cap dome (upper half of an ellipse) with a shaded rim.
    stem_top, stem_bottom = 50, 62
    d.rounded_rectangle([(cx - 4.5) * s, stem_top * s, (cx + 4.5) * s, stem_bottom * s],
                        radius=3 * s, fill=cream)  # fmt: skip
    d.ellipse(box(cx, 50, 12.5, 3.2), fill=gills)
    d.pieslice(box(cx, 50, 15, 14), 180, 360, fill=cap_shade)
    d.pieslice(box(cx, 49.2, 14.2, 13), 180, 360, fill=cap)
    d.ellipse(box(cx - 5, 41, 3.2, 2.2), fill=highlight)
    return im.resize((px, px), Image.LANCZOS)


def legacy(px: int) -> Image.Image:
    """Pre-Android-8 icon: the central 72 units of the adaptive icon in a rounded square."""
    big = px * 108 // 72
    full = Image.new("RGBA", (big, big), MOSS)
    full.alpha_composite(foreground(big))
    off = (big - px) // 2
    icon = full.crop((off, off, off + px, off + px))
    mask = Image.new("L", (px * SS, px * SS), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, px * SS - 1, px * SS - 1], radius=px * SS * 0.22,
                                           fill=255)  # fmt: skip
    out = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    out.paste(icon, (0, 0), mask.resize((px, px), Image.LANCZOS))
    return out


def main() -> None:
    for name, scale in DENSITIES.items():
        folder = RES / f"mipmap-{name}"
        folder.mkdir(exist_ok=True)
        legacy(round(48 * scale)).save(folder / "ic_launcher.png", optimize=True)
        foreground(round(108 * scale)).save(folder / "ic_launcher_foreground.png", optimize=True)
        mono = foreground(round(108 * scale), mono=True)
        mono.save(folder / "ic_launcher_monochrome.png", optimize=True)
    (RES / "mipmap-anydpi-v26").mkdir(exist_ok=True)
    (RES / "mipmap-anydpi-v26" / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />\n'
        "</adaptive-icon>\n",
        newline="\n",
    )
    (RES / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        f'    <color name="ic_launcher_background">{MOSS}</color>\n</resources>\n',
        newline="\n",
    )
    print(f"wrote launcher icons under {RES}")


if __name__ == "__main__":
    main()
