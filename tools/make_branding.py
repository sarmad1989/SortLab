"""Renders Sort Lab's icon and Play Store graphics (Pillow only, supersampled for smooth edges).

Usage:  python tools/make_branding.py
Outputs (app/branding/):
  icon-1024.png                 full icon (legacy launcher + iOS)
  icon-foreground-1024.png      adaptive icon foreground (tubes only, transparent, inside the safe zone)
  icon-background-1024.png      adaptive icon background (purple gradient)
  play-store-icon-512.png       Google Play icon
  feature-graphic-1024x500.png  Google Play feature graphic
Then regenerate launcher icons:  cd app && dart run flutter_launcher_icons
"""
import pathlib

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "app" / "branding"
SS = 4  # supersampling factor

TOP = (126, 87, 194)      # #7E57C2
BOTTOM = (49, 27, 146)    # #311B92
BALLS = [(229, 57, 53), (30, 136, 229), (67, 160, 71), (253, 216, 53), (251, 140, 0), (0, 172, 193)]
FONT_BOLD = r"C:\Windows\Fonts\segoeuib.ttf"
FONT = r"C:\Windows\Fonts\segoeui.ttf"


def gradient(w, h):
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            t = min(1.0, (x / w) * 0.35 + (y / h) * 0.65)
            px[x, y] = tuple(int(TOP[i] + (BOTTOM[i] - TOP[i]) * t) for i in range(3))
    return img


def ball(draw, cx, cy, r, color):
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=color)
    light = tuple(min(255, c + 90) for c in color)
    hr = r * 0.38
    draw.ellipse([cx - r * 0.55 - hr / 2, cy - r * 0.55 - hr / 2, cx - r * 0.55 + hr, cy - r * 0.55 + hr], fill=light)


def tubes_layer(size, scale=1.0):
    """Three tubes; the middle one is sorted and glows. `scale` shrinks them into a safe zone."""
    S = size * SS
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    tube_w, gap = 0.19 * S * scale, 0.07 * S * scale
    r = tube_w * 0.34
    step = 2 * r + tube_w * 0.07              # ball pitch
    tube_h = 4 * step + tube_w * 0.55         # room for 4 balls (capacity) plus the rounded bottom and the rim
    total = 3 * tube_w + 2 * gap
    x0 = (S - total) / 2
    y0 = (S - tube_h) / 2
    line = int(0.013 * S * scale) or 1
    contents = [[0, 1, 3], [2, 2, 2, 2], [1, 0, 4]]
    for i, col in enumerate(contents):
        x = x0 + i * (tube_w + gap)
        outline = (255, 255, 255, 235) if i != 1 else (178, 255, 89, 255)
        d.rounded_rectangle([x, y0, x + tube_w, y0 + tube_h], radius=tube_w / 2, fill=(255, 255, 255, 46),
                            outline=outline, width=line)
        # Open top: cover the rounded top with a flat rim attached to the tube.
        d.rectangle([x + line, y0 - 1, x + tube_w - line, y0 + tube_w / 2], fill=(255, 255, 255, 46))
        d.rectangle([x, y0 + tube_w * 0.1, x + line, y0 + tube_w / 2], fill=outline)
        d.rectangle([x + tube_w - line, y0 + tube_w * 0.1, x + tube_w, y0 + tube_w / 2], fill=outline)
        d.rounded_rectangle([x - tube_w * 0.1, y0, x + tube_w * 1.1, y0 + tube_w * 0.12], radius=tube_w * 0.06, fill=outline)
        for j, c in enumerate(col):
            cy = y0 + tube_h - tube_w * 0.5 - j * step
            ball(d, x + tube_w / 2, cy, r, BALLS[c])
    return layer


def downsample(img, size):
    return img.resize((size, size) if isinstance(size, int) else size, Image.LANCZOS)


def main():
    OUT.mkdir(parents=True, exist_ok=True)

    bg = gradient(1024, 1024)
    bg.save(OUT / "icon-background-1024.png")

    # Adaptive foreground: Android crops to a circle/squircle, keep content within ~66% of the canvas.
    fg = downsample(tubes_layer(1024, scale=0.62), 1024)
    fg.save(OUT / "icon-foreground-1024.png")

    full = bg.convert("RGBA")
    full.alpha_composite(downsample(tubes_layer(1024, scale=0.86), 1024))
    full.convert("RGB").save(OUT / "icon-1024.png")
    full.convert("RGB").resize((512, 512), Image.LANCZOS).save(OUT / "play-store-icon-512.png")

    # Feature graphic 1024x500: tubes on the left, title on the right.
    W, H = 1024, 500
    fgx = gradient(W, H).convert("RGBA")
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([60, 20, 480, 480], fill=(255, 255, 255, 40))
    fgx.alpha_composite(glow.filter(ImageFilter.GaussianBlur(40)))
    tubes = downsample(tubes_layer(460, scale=0.95), 460)
    fgx.alpha_composite(tubes, (40, 20))
    d = ImageDraw.Draw(fgx)
    d.text((520, 140), "Sort Lab", font=ImageFont.truetype(FONT_BOLD, 96), fill="white")
    sub = ImageFont.truetype(FONT, 38)
    d.text((524, 268), "Sort the balls.", font=sub, fill=(236, 230, 255))
    d.text((524, 318), "Race friends online.", font=sub, fill=(178, 255, 89))
    fgx.convert("RGB").save(OUT / "feature-graphic-1024x500.png")

    for f in sorted(OUT.glob("*.png")):
        print(f.relative_to(ROOT), Image.open(f).size)


if __name__ == "__main__":
    main()
