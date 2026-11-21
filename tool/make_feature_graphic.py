"""Builds the 1024x500 Google Play feature graphics from the app icon.

Usage: python tool/make_feature_graphic.py   (needs Pillow; Windows fonts)
"""
from PIL import Image, ImageDraw, ImageFont

BG = (14, 18, 20)
CYAN = (0, 229, 255)
OUT = 'fastlane/metadata/android/{}/images/featureGraphic.png'
TAGLINES = {
    'en-US': ['Which grandmaster', 'do you play like?'],
    'tr-TR': ['Hangi büyükusta', 'gibi oynuyorsun?'],
}

icon = Image.open('assets/icon/icon_full.png').convert('RGB')
glyph = icon.crop((212, 62, 812, 962)).resize((300, 450), Image.LANCZOS)
title_font = ImageFont.truetype('C:/Windows/Fonts/segoeuib.ttf', 92)
tag_font = ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf', 44)

for locale, lines in TAGLINES.items():
    img = Image.new('RGB', (1024, 500), BG)
    img.paste(glyph, (70, 25))
    d = ImageDraw.Draw(img)
    d.text((430, 110), 'Chess', font=title_font, fill=(255, 255, 255))
    d.text((430 + d.textlength('Chess', font=title_font), 110), 'DNA',
           font=title_font, fill=CYAN)
    d.rectangle([434, 238, 514, 242], fill=(255, 64, 129))
    for i, line in enumerate(lines):
        d.text((432, 268 + i * 58), line, font=tag_font, fill=(200, 208, 214))
    img.save(OUT.format(locale))
