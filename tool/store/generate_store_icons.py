"""Regenerates every launcher icon, launch image and store graphic from the
Uvilo mark (assets/brand/uvilo-mark.svg).

    pip install cairosvg pillow
    python3 tool/store/generate_store_icons.py

Writes:
  ios/Runner/Assets.xcassets/AppIcon.appiconset/*      (opaque, no alpha)
  ios/Runner/Assets.xcassets/LaunchImage.imageset/*
  android/app/src/main/res/mipmap-*/ic_launcher*.png    (legacy, round,
                                                        adaptive foreground,
                                                        monochrome)
  android/app/src/main/res/drawable-*/launch_mark.png
  android/app/src/main/ic_launcher-playstore.png
  docs/store/assets/app-store-icon-1024.png
  docs/store/assets/play-store-icon-512.png
  docs/store/assets/play-feature-graphic-1024x500.png
"""

import io
import json
import os
import re

import cairosvg
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
MARK_SVG = open(os.path.join(ROOT, 'assets/brand/uvilo-mark.svg')).read()
TEAL = (0, 124, 131)
TEAL_LIGHT = (112, 198, 203)
WHITE = (255, 255, 255)
# Mark aspect ratio from its viewBox (74.6667 x 77.3333).
MARK_W, MARK_H = 74.6667, 77.3333


def path(*parts):
    p = os.path.join(ROOT, *parts)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    return p


def mark(height, recolor=None):
    """The mark as RGBA at [height] px tall. recolor=(main, accent)."""
    svg = MARK_SVG
    svg = re.sub(r'preserveAspectRatio="none"', '', svg)
    if recolor:
        svg = svg.replace('#007C83', recolor[0]).replace('#70C6CB', recolor[1])
    width = round(height * MARK_W / MARK_H)
    png = cairosvg.svg2png(
        bytestring=svg.encode(), output_width=width, output_height=height
    )
    return Image.open(io.BytesIO(png)).convert('RGBA')


def centered(size, mark_height, background, recolor=None, mode='RGBA'):
    canvas = Image.new('RGBA', (size, size), background)
    m = mark(mark_height, recolor)
    canvas.alpha_composite(m, ((size - m.width) // 2, (size - m.height) // 2))
    return canvas.convert(mode)


def master(size):
    """Square, opaque, full-bleed icon: white with the mark at 60%."""
    return centered(size, round(size * 0.60), WHITE + (255,), mode='RGB')


def ios_icons():
    folder = path('ios/Runner/Assets.xcassets/AppIcon.appiconset/x')
    folder = os.path.dirname(folder)
    contents = json.load(open(os.path.join(folder, 'Contents.json')))
    big = master(1024)
    for image in contents['images']:
        name = image.get('filename')
        if not name:
            continue
        pt = float(image['size'].split('x')[0])
        px = round(pt * int(image['scale'].rstrip('x')))
        big.resize((px, px), Image.LANCZOS).save(os.path.join(folder, name))
    big.save(os.path.join(folder, 'ItunesArtwork@2x.png'))
    big.save(path('docs/store/assets/app-store-icon-1024.png'))


def ios_launch():
    folder = 'ios/Runner/Assets.xcassets/LaunchImage.imageset'
    for scale, name in [(1, 'LaunchImage.png'), (2, 'LaunchImage@2x.png'),
                        (3, 'LaunchImage@3x.png')]:
        mark(96 * scale).save(path(folder, name))


DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def android_icons():
    res = 'android/app/src/main/res'
    for density, f in DENSITIES.items():
        folder = f'mipmap-{density}'
        # Adaptive layers are 108 dp; the mark stays inside the 66 dp
        # safe zone so every launcher mask keeps it whole.
        fg = round(108 * f)
        centered(fg, round(48 * f), (0, 0, 0, 0)).save(
            path(res, folder, 'ic_launcher_foreground.png'))
        # Android 13 themed icons tint this single-colour layer.
        mono = mark(round(48 * f), ('#000000', '#000000'))
        canvas = Image.new('RGBA', (fg, fg), (0, 0, 0, 0))
        canvas.alpha_composite(mono, ((fg - mono.width) // 2,
                                      (fg - mono.height) // 2))
        canvas.save(path(res, folder, 'ic_launcher_monochrome.png'))
        # Legacy launchers (API < 26): 48 dp rounded square and circle.
        size = round(48 * f) * 4  # draw large, then downsample
        out = round(48 * f)
        for name, radius in [('ic_launcher.png', size * 0.22),
                             ('ic_launcher_round.png', size / 2)]:
            tile = Image.new('RGBA', (size, size), (0, 0, 0, 0))
            inset = round(size * 0.04)
            ImageDraw.Draw(tile).rounded_rectangle(
                (inset, inset, size - inset, size - inset), radius - inset,
                fill=WHITE + (255,))
            m = mark(round(size * 0.52))
            tile.alpha_composite(m, ((size - m.width) // 2,
                                     (size - m.height) // 2))
            tile.resize((out, out), Image.LANCZOS).save(
                path(res, folder, name))
        # Splash mark for launch_background on API < 31.
        mark(round(96 * f)).save(
            path(res, f'drawable-{density}', 'launch_mark.png'))
    play = master(512)
    play.save(path('android/app/src/main/ic_launcher-playstore.png'))
    play.save(path('docs/store/assets/play-store-icon-512.png'))


def font(size, weight='SemiBold'):
    for candidate in [
        f'/usr/share/fonts/opentype/inter/Inter-{weight}.otf',
        os.path.join(ROOT, 'assets/fonts/InterVariable.ttf'),
    ]:
        if os.path.exists(candidate):
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def feature_graphic():
    """Play feature graphic, 1024 x 500, no transparency."""
    w, h = 1024, 500
    img = Image.new('RGB', (w, h), TEAL)
    draw = ImageDraw.Draw(img)
    # Soft accent circles keep the brand look without busy art.
    draw.ellipse((700, -180, 1180, 300), fill=(0, 112, 118))
    draw.ellipse((780, 260, 1120, 600), fill=(0, 104, 110))
    tile = Image.new('RGBA', (150, 150), (0, 0, 0, 0))
    ImageDraw.Draw(tile).rounded_rectangle((0, 0, 149, 149), 34,
                                           fill=WHITE + (255,))
    m = mark(96)
    tile.alpha_composite(m, ((150 - m.width) // 2, (150 - m.height) // 2))
    img.paste(tile, (88, 120), tile)
    draw.text((270, 118), 'Uvilo', font=font(96, 'Bold'), fill=WHITE)
    draw.text((274, 238), 'Clinic management, simply done',
              font=font(40, 'Medium'), fill=(220, 241, 242))
    draw.text((90, 330),
              'Appointments · Records · Prescriptions · Billing · Patient app',
              font=font(28, 'Regular'), fill=(190, 228, 230))
    img.save(path('docs/store/assets/play-feature-graphic-1024x500.png'))


if __name__ == '__main__':
    ios_icons()
    ios_launch()
    android_icons()
    feature_graphic()
    print('icons written')
