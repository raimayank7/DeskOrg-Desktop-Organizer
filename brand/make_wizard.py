# Branded pictures for the DeskOrg Setup screens (Inno Setup): tall side picture (164x314 and 2x)
# and small corner picture (55x55 and 2x): dark Nivesh Sahayak navy, the DeskOrg icon, its name
# and "by Nivesh Sahayak". Idea copied from NS Windows Tools\_kit\make_wizard.py.
#   python -X utf8 brand/make_wizard.py        (run from the DeskOrg folder)
# Designed & Developed by: Nivesh Sahayak - https://www.niveshsahayak.in/
import os
from PIL import Image, ImageDraw, ImageFont
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here)
icon = Image.open(os.path.join(root, 'DeskOrgLogo.png')).convert('RGBA')
F = lambda n, sz: ImageFont.truetype(os.path.join(r'C:\Windows\Fonts', n), sz)
def tall(k):
    W, H = 164 * k, 314 * k
    im = Image.new('RGB', (W, H), (11, 16, 32)); g = ImageDraw.Draw(im)
    g.rectangle((0, H - 6 * k, W, H), fill=(47, 230, 200))
    ic = icon.resize((96 * k, 96 * k), Image.LANCZOS); im.paste(ic, ((W - ic.width) // 2, 40 * k), ic)
    y = 150 * k
    for txt, font, col, step in [('DeskOrg', F('seguisb.ttf', 20 * k), (234, 240, 255), 28), ('Desktop organizer', F('segoeui.ttf', 11 * k), (147, 160, 191), 20)]:
        tw = g.textlength(txt, font=font); g.text(((W - tw) / 2, y), txt, font=font, fill=col); y += step * k
    f = F('segoeui.ttf', 10 * k)
    for i, line in enumerate(['by Nivesh Sahayak', 'niveshsahayak.in']):
        tw = g.textlength(line, font=f); g.text(((W - tw) / 2, H - 52 * k + 14 * k * i), line, font=f, fill=(147, 160, 191))
    return im
def small(k):
    n = 55 * k; im = Image.new('RGB', (n, n), (11, 16, 32)); ic = icon.resize((n - 6 * k, n - 6 * k), Image.LANCZOS); im.paste(ic, (3 * k, 3 * k), ic); return im
tall(1).save(os.path.join(here, 'wiz-big.bmp')); tall(2).save(os.path.join(here, 'wiz-big2.bmp'))
small(1).save(os.path.join(here, 'wiz-small.bmp')); small(2).save(os.path.join(here, 'wiz-small2.bmp'))
print('saved wizard pictures')
