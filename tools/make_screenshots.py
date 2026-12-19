"""Frames app screenshots into Google Play images (1080x1920, 9:16) with a caption.

Sources (git-ignored, may contain real names):
  app/test/store_shots/*.png          rendered by app/test/store_screenshots_test.dart
  app/branding/screenshots/*.png      taken on a phone (adb / Power+Volume down)
Output: app/branding/play-screenshots/NN-name.png

Usage: python tools/make_screenshots.py
"""
import pathlib

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
RENDERED = ROOT / "app" / "test" / "store_shots"
PHONE = ROOT / "app" / "branding" / "screenshots"
OUT = ROOT / "app" / "branding" / "play-screenshots"
W, H = 1080, 1920
BOLD = r"C:\Windows\Fonts\segoeuib.ttf"
REG = r"C:\Windows\Fonts\segoeui.ttf"

# (source file, title, subtitle)
SHOTS = [
    (RENDERED / "01-home.png", "Sort the balls.\nRace the world.", "Glowing neon ball-sort puzzles"),
    (RENDERED / "02-level.png", "Satisfying to solve", "Tap, fly, drop - every move feels great"),
    (RENDERED / "03-battle.png", "Live 1v1 battles", "Watch your rival's board in real time"),
    (PHONE / "06-results.png", "Win coins & climb", "Beat players worldwide and rise in the ranks"),
    (RENDERED / "07-win.png", "Earn 3 stars", "Beat the par for a perfect score"),
    (RENDERED / "05-levels.png", "120 levels + endless", "Collect stars on every level"),
    (RENDERED / "06-shop.png", "Style your balls", "Unlock skins with the coins you win"),
]

TOP = (23, 15, 58)
BOTTOM = (11, 22, 54)


def background():
    img = Image.new("RGB", (W, H))
    px = img.load()
    for y in range(H):
        t = y / H
        c = tuple(int(TOP[i] + (BOTTOM[i] - TOP[i]) * t) for i in range(3))
        for x in range(W):
            px[x, y] = c
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(glow)
    d.ellipse([-200, -150, 700, 650], fill=(124, 58, 237, 110))
    d.ellipse([500, 900, 1350, 1800], fill=(6, 182, 212, 80))
    d.ellipse([-150, 1300, 600, 2100], fill=(236, 72, 153, 70))
    img = img.convert("RGBA")
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(140)))
    return img


def gradient_text(base, xy, text, font, colors):
    """Draws centred multi-line text filled with a horizontal gradient."""
    mask = Image.new("L", base.size, 0)
    ImageDraw.Draw(mask).multiline_text(xy, text, font=font, fill=255, anchor="ma", align="center", spacing=8)
    grad = Image.new("RGBA", base.size)
    gd = ImageDraw.Draw(grad)
    for x in range(base.width):
        t = x / base.width
        seg = min(len(colors) - 2, int(t * (len(colors) - 1)))
        lt = t * (len(colors) - 1) - seg
        c = tuple(int(colors[seg][i] + (colors[seg + 1][i] - colors[seg][i]) * lt) for i in range(3))
        gd.line([(x, 0), (x, base.height)], fill=c + (255,))
    base.paste(grad, (0, 0), mask)


def frame(src: pathlib.Path, title: str, subtitle: str, index: int):
    img = background()
    d = ImageDraw.Draw(img)
    title_font = ImageFont.truetype(BOLD, 84 if "\n" not in title else 76)
    gradient_text(img, (W // 2, 90), title, title_font, [(103, 232, 249), (196, 181, 253), (249, 168, 212)])
    title_h = d.multiline_textbbox((W // 2, 90), title, font=title_font, anchor="ma", align="center", spacing=8)[3]
    d.text((W // 2, title_h + 24), subtitle, font=ImageFont.truetype(REG, 40), fill=(220, 214, 255), anchor="ma")

    shot = Image.open(src).convert("RGB")
    top = title_h + 110
    avail_h = H - top - 60
    scale = min(avail_h / shot.height, (W - 160) / shot.width)
    sw, sh = int(shot.width * scale), int(shot.height * scale)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    x, y = (W - sw) // 2, top
    radius = 46

    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).rounded_rectangle([x - 6, y - 6, x + sw + 6, y + sh + 6], radius + 6, fill=(166, 108, 255, 150))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(28)))

    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], radius, fill=255)
    img.paste(shot, (x, y), mask)
    ImageDraw.Draw(img).rounded_rectangle([x, y, x + sw, y + sh], radius, outline=(255, 255, 255, 90), width=3)

    OUT.mkdir(parents=True, exist_ok=True)
    out = OUT / f"{index:02d}-{src.stem.split('-', 1)[-1]}.png"
    img.convert("RGB").save(out, optimize=True)
    print(out.relative_to(ROOT), img.size)


def main():
    for f in OUT.glob("*.png"):
        f.unlink()
    for i, (src, title, sub) in enumerate(SHOTS, start=1):
        if src.exists():
            frame(src, title, sub, i)
        else:
            print(f"skipped (missing): {src.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
