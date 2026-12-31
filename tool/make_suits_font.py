"""Прави assets/fonts/Suits.ttf – шрифт само с ♠ ♥ ♦ ♣.

Android рисува тези знаци като емоджита и не спазва цвета на текста. Формите са
начертани тук, затова шрифтът няма чужд лиценз.

    pip install fonttools
    python tool/make_suits_font.py
"""

from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.ttGlyphPen import TTGlyphPen

WIDTH = 760  # малко място преди буквата на картата
OUTPUT = Path(__file__).parent.parent / "assets/fonts/Suits.ttf"


def spade(pen):
    pen.moveTo((350, 730))
    pen.curveTo((270, 600), (50, 440), (50, 265))
    pen.curveTo((50, 150), (130, 90), (212, 90))
    pen.curveTo((268, 90), (308, 115), (330, 160))
    pen.curveTo((325, 90), (295, 25), (235, -10))
    pen.lineTo((465, -10))
    pen.curveTo((405, 25), (375, 90), (370, 160))
    pen.curveTo((392, 115), (432, 90), (488, 90))
    pen.curveTo((570, 90), (650, 150), (650, 265))
    pen.curveTo((650, 440), (430, 600), (350, 730))
    pen.closePath()


def heart(pen):
    pen.moveTo((350, -10))
    pen.curveTo((270, 120), (45, 280), (45, 495))
    pen.curveTo((45, 625), (135, 710), (228, 710))
    pen.curveTo((290, 710), (332, 670), (350, 605))
    pen.curveTo((368, 670), (410, 710), (472, 710))
    pen.curveTo((565, 710), (655, 625), (655, 495))
    pen.curveTo((655, 280), (430, 120), (350, -10))
    pen.closePath()


def diamond(pen):
    pen.moveTo((350, 735))
    pen.curveTo((420, 600), (510, 470), (605, 360))
    pen.curveTo((510, 250), (420, 120), (350, -15))
    pen.curveTo((280, 120), (190, 250), (95, 360))
    pen.curveTo((190, 470), (280, 600), (350, 735))
    pen.closePath()


def circle(pen, x, y, r):
    k = r * 0.5523
    pen.moveTo((x, y + r))
    pen.curveTo((x + k, y + r), (x + r, y + k), (x + r, y))
    pen.curveTo((x + r, y - k), (x + k, y - r), (x, y - r))
    pen.curveTo((x - k, y - r), (x - r, y - k), (x - r, y))
    pen.curveTo((x - r, y + k), (x - k, y + r), (x, y + r))
    pen.closePath()


def club(pen):
    circle(pen, 350, 560, 165)
    circle(pen, 195, 285, 165)
    circle(pen, 505, 285, 165)
    # Дръжката и средата между трите кръга.
    pen.moveTo((300, 460))
    pen.lineTo((400, 460))
    pen.curveTo((368, 380), (365, 340), (370, 270))
    pen.curveTo((372, 130), (400, 35), (465, -10))
    pen.lineTo((235, -10))
    pen.curveTo((300, 35), (328, 130), (330, 270))
    pen.curveTo((335, 340), (332, 380), (300, 460))
    pen.closePath()


SUITS = {"spade": (0x2660, spade), "club": (0x2663, club),
         "heart": (0x2665, heart), "diamond": (0x2666, diamond)}

glyphs = {".notdef": TTGlyphPen(None).glyph()}
for name, (_, draw) in SUITS.items():
    quadratic = TTGlyphPen(None)
    draw(Cu2QuPen(quadratic, max_err=0.5))
    glyphs[name] = quadratic.glyph()

font = FontBuilder(1000, isTTF=True)
font.setupGlyphOrder(list(glyphs))
font.setupCharacterMap({code: name for name, (code, _) in SUITS.items()})
font.setupGlyf(glyphs)
font.setupHorizontalMetrics(
    {name: (WIDTH, glyph.xMin if name != ".notdef" else 0)
     for name, glyph in glyphs.items()}
)
font.setupHorizontalHeader(ascent=930, descent=-240)
font.setupOS2(sTypoAscender=930, sTypoDescender=-240,
              usWinAscent=930, usWinDescent=240)
font.setupNameTable({"familyName": "Suits", "styleName": "Regular"})
font.setupPost()
OUTPUT.parent.mkdir(parents=True, exist_ok=True)
font.save(OUTPUT)
print(OUTPUT, OUTPUT.stat().st_size)
