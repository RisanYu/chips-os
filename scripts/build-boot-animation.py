#!/usr/bin/env python3
"""Pack the static Revolution III boot screen for OpenHarmony's bootanimation
service (/system/etc/graphic/bootpic.zip).

The screen is the official Smartisan boot logo: a grey disc with the black
hammer glyph on pure black, centered, with no motion.  The logo is taken
verbatim from the Smartisan R1 firmware (system/media/bootanimation.zip,
part0/CM10_0000.png) and only scaled, so the glyph geometry is the vendor
original.

Frame size must be square: InitPicCoordinates() fits the decoded image into
a windowHeight x windowHeight rect centered on screen, so 1080x1080 keeps the
aspect ratio correct on a 1920x1080 panel.
"""
import json
import os
import sys
import zipfile

from PIL import Image

W = H = 1080
FPS = 30
# Vendor artwork: 400x600, disc bbox (86, 42)-(312, 268), disc grey #CCCCCC.
LOGO = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                    'scripts', 'assets', 'boot-logo-official.png')
LOGO_BOX = (86, 42, 313, 269)
DISC_RATIO = 226.0 / 600.0
OUT_DIR = os.environ.get('BOOTANIM_OUT',
                         r'E:/smartisan-duo-work/verify-x86/bootanim')
OUT_ZIP = os.path.join(OUT_DIR, 'bootpic.zip')


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    src = Image.open(LOGO).convert('RGB')
    disc = src.crop(LOGO_BOX)
    size = int(round(W * DISC_RATIO))
    disc = disc.resize((size, size), Image.LANCZOS)

    frame = Image.new('RGB', (W, H), (0, 0, 0))
    frame.paste(disc, ((W - size) // 2, (H - size) // 2))
    path = os.path.join(OUT_DIR, 'frame000.jpg')
    # JPEG decodes several times faster than PNG in Rosen's MakeFromEncoded.
    frame.save(path, 'JPEG', quality=94, optimize=True)

    with zipfile.ZipFile(OUT_ZIP, 'w', zipfile.ZIP_STORED) as z:
        z.writestr('config.json', json.dumps({'FrameRate': FPS}))
        z.write(path, 'frame000.jpg')

    print('frame:', W, 'x', H, 'disc:', size, 'px, zip:',
          OUT_ZIP, os.path.getsize(OUT_ZIP), 'bytes')


if __name__ == '__main__':
    sys.exit(main())