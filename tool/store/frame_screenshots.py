"""Adds a caption above each raw store capture.

    flutter test test/visual/store_screenshots_test.dart \
      --dart-define=STORE_SCREENSHOTS=true
    python3 tool/store/frame_screenshots.py

Reads build/store-screens/<device>/*.png and writes the same pixel size to
docs/store/screenshots/<device>/. The app image is the real screen; only
the caption band is added, which both stores allow.
"""

import glob
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SRC = os.path.join(ROOT, 'build', 'store-screens')
OUT = os.path.join(ROOT, 'docs', 'store', 'screenshots')

TEAL = (0, 124, 131)
TEAL_DARK = (0, 96, 102)

CAPTIONS = {
    '01-my-day': ('Your clinic day,', 'on one screen'),
    '02-reception': ('Check patients in', 'without the queue chaos'),
    '03-consultation': ('Notes and prescriptions', 'in minutes'),
    '04-patient-record': ("Every patient's history", 'at a glance'),
    '05-patient-appointments': ('Patients book and track', 'their own visits'),
    '06-patient-bills': ('Clear bills patients', 'can pay online'),
    '07-hindi': ('English and 11', 'Indian languages'),
}


def font(size, weight='Bold'):
    for candidate in [
        f'/usr/share/fonts/opentype/inter/Inter-{weight}.otf',
        os.path.join(ROOT, 'assets/fonts/InterVariable.ttf'),
    ]:
        if os.path.exists(candidate):
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def frame(raw_path, out_path, caption):
    shot = Image.open(raw_path).convert('RGB')
    w, h = shot.size
    canvas = Image.new('RGB', (w, h), TEAL)
    draw = ImageDraw.Draw(canvas)
    # Gentle vertical gradient.
    for y in range(h):
        t = y / h
        c = tuple(round(TEAL[i] * (1 - t) + TEAL_DARK[i] * t) for i in range(3))
        draw.line([(0, y), (w, y)], fill=c)

    band = round(h * 0.17)
    size = round(min(w * 0.075, band * 0.30))
    f = font(size)
    y = round(band * 0.22)
    for line in caption:
        tw = draw.textlength(line, font=f)
        draw.text(((w - tw) / 2, y), line, font=f, fill=(255, 255, 255))
        y += round(size * 1.22)

    # The screen, scaled to sit under the caption, cut off at the bottom
    # edge like a phone rising from the frame.
    margin = round(w * 0.08)
    scale = (w - 2 * margin) / w
    sw, sh = round(w * scale), round(h * scale)
    small = shot.resize((sw, sh), Image.LANCZOS)
    radius = round(w * 0.045)
    mask = Image.new('L', (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw - 1, sh + radius), radius,
                                           fill=255)
    top = band + round(h * 0.01)
    shadow = Image.new('L', (w, h), 0)
    ImageDraw.Draw(shadow).rounded_rectangle(
        (margin, top + 12, margin + sw, h + radius), radius, fill=90)
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius // 2 or 1))
    canvas.paste((0, 60, 64), (0, 0), shadow)
    canvas.paste(small, (margin, top), mask)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    canvas.save(out_path, optimize=True)


def main():
    count = 0
    for device_dir in sorted(glob.glob(os.path.join(SRC, '*'))):
        device = os.path.basename(device_dir)
        for raw in sorted(glob.glob(os.path.join(device_dir, '*.png'))):
            name = os.path.splitext(os.path.basename(raw))[0]
            frame(raw, os.path.join(OUT, device, name + '.png'),
                  CAPTIONS.get(name, (name, '')))
            count += 1
    print(f'{count} screenshots framed into {OUT}')


if __name__ == '__main__':
    main()
