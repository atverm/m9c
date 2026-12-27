"""jpgcheck.py make DIR [JPEG...] | check DIR

The oracle of jpg.sh: Pillow, whose JPEG decoder is libjpeg-turbo with
its defaults (the integer IDCT, fancy upsampling).

  make   writes DIR/NAME.jpg for each case, by Pillow's encoder: pictures
         with edges, gradients and noise, of many sizes (not multiples of
         8 or 16 among them), at three qualities, in 4:4:4, 4:2:2 and
         4:2:0 and in grey, some with restart markers; and a progressive
         one, which Jpg must refuse by name.  The JPEG files named after
         DIR are copied in too (the Blue Marble), as they are.
  check  decodes each DIR/NAME.jpg with Pillow and holds jpgout's
         DIR/NAME.out to it, byte for byte; a progressive case must say
         `refused' and name progressive.  A control, the first case's
         pixels with one byte changed, must be told apart.

It prints one line of counts and exits 1 on any difference.
"""
import os
import random
import shutil
import sys

from PIL import Image, features


def picture(w, h, seed):
    rnd = random.Random(seed)
    img = Image.new('RGB', (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            r = (x * 255) // max(w - 1, 1)
            g = (y * 255) // max(h - 1, 1)
            b = 255 if ((x // 5) + (y // 7)) % 2 else 0          # hard edges
            n = rnd.randint(-40, 40)                             # noise
            px[x, y] = (max(0, min(255, r + n)), max(0, min(255, g - n)), max(0, min(255, b + n // 2)))
    return img


def make(d, extra):
    os.makedirs(d, exist_ok=True)
    sizes = [(8, 8), (16, 16), (17, 13), (31, 33), (64, 48), (99, 75), (200, 113), (255, 129)]
    n = 0
    for i, (w, h) in enumerate(sizes):
        img = picture(w, h, i)
        for q in (15, 75, 95):
            for sub, tag in ((0, '444'), (1, '422'), (2, '420')):
                img.save(os.path.join(d, f'c{w}x{h}q{q}s{tag}.jpg'), quality=q, subsampling=sub)
                n += 1
            img.convert('L').save(os.path.join(d, f'g{w}x{h}q{q}.jpg'), quality=q)
            n += 1
        # restart markers, every 2 MCUs
        try:
            img.save(os.path.join(d, f'r{w}x{h}.jpg'), quality=80, subsampling=2, restart_marker_blocks=2)
            n += 1
        except TypeError:
            pass
    picture(40, 30, 99).save(os.path.join(d, 'progressive.jpg'), quality=80, progressive=True)
    for f in extra:
        shutil.copy(f, os.path.join(d, 'x-' + os.path.basename(f)))
    print(f'jpgcheck: made {n} cases, a progressive one and {len(extra)} given, by Pillow {Image.__version__}'
          f' (libjpeg-turbo {features.version("libjpeg_turbo")})')


def check(d):
    names = sorted(f[:-4] for f in os.listdir(d) if f.endswith('.jpg'))
    bad = 0
    pixels = 0
    first = None
    for name in names:
        out = open(os.path.join(d, name + '.out'), 'rb').read()
        if name == 'progressive':
            if not (out.startswith(b'refused') and b'progressive' in out):
                print(f'FAIL: {name}: not refused by name: {out[:80]!r}')
                bad += 1
            continue
        img = Image.open(os.path.join(d, name + '.jpg'))
        want = img.convert('RGB').tobytes()
        head = f'{img.size[0]} {img.size[1]}\n'.encode()
        if not out.startswith(head):
            print(f'FAIL: {name}: {out[:40]!r} for a picture of {img.size}')
            bad += 1
            continue
        got = out[len(head):]
        if got != want:
            k = next((i for i in range(min(len(got), len(want))) if got[i] != want[i]), min(len(got), len(want)))
            p = k // 3
            diff = sum(1 for a, b in zip(got, want) if a != b)
            print(f'FAIL: {name}: {diff} of {len(want)} bytes differ, the first at pixel ({p % img.size[0]}, {p // img.size[0]}):'
                  f' {tuple(got[3 * p:3 * p + 3])} for {tuple(want[3 * p:3 * p + 3])}')
            bad += 1
        else:
            pixels += len(want) // 3
            if first is None:
                first = (got, want)
    # the control: one byte changed must be told apart
    if first is None or bytes([first[0][0] ^ 1]) + first[0][1:] == first[1]:
        print('FAIL: the control, a byte changed, was not told apart: the comparison is blind')
        bad += 1
    print(f'jpgcheck: {len(names) - 1 - bad if bad == 0 else len(names) - 1} pictures, {pixels} pixels equal byte for byte'
          f' to Pillow; the progressive one refused by name; the control told apart' if bad == 0 else f'jpgcheck: {bad} failed')
    return bad


if __name__ == '__main__':
    if sys.argv[1] == 'make':
        make(sys.argv[2], sys.argv[3:])
    else:
        sys.exit(1 if check(sys.argv[2]) else 0)
