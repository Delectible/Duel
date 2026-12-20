"""Mahjong tile glyphs: Chinese characters as path outlines for
lib/games/mahjong/ui/mahjong_glyphs.dart (no font shipped with the app).

The source font is Noto Serif TC, weight 900 (SIL Open Font License 1.1),
fetched as a subset from Google Fonts, e.g.
  https://fonts.googleapis.com/css2?family=Noto+Serif+TC:wght@900&text=一二三四五六七八九萬東南西北中發梅蘭菊竹春夏秋冬
Needs fontTools (pip install fonttools). Run:
  python3 tool/mahjong/glyphs.py NotoSerifTC.ttf > lib/games/mahjong/ui/mahjong_glyphs.dart
then dart format -l 110 that file.
"""
import sys
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.boundsPen import BoundsPen
font = TTFont(sys.argv[1])
gs = font.getGlyphSet()
cmap = font.getBestCmap()
upm = font['head'].unitsPerEm
S = 250 / upm  # grid of 250 per em
chars = '一二三四五六七八九萬東南西北中發梅蘭菊竹春夏秋冬'
out = []
total = 0
for ch in chars:
    name = cmap[ord(ch)]
    pen = RecordingPen(); gs[name].draw(pen)
    bp = BoundsPen(gs); gs[name].draw(bp)
    x0, y0, x1, y1 = bp.bounds
    def P(pt):
        x, y = pt
        return f"{round((x - x0) * S)} {round((y1 - y) * S)}"
    toks = []
    for op, args in pen.value:
        if op == 'moveTo': toks.append('M' + P(args[0]))
        elif op == 'lineTo': toks.append('L' + P(args[0]))
        elif op == 'qCurveTo':
            # TrueType implied on-curve points between consecutive off-curve points.
            pts = list(args)
            if pts[-1] is None: raise SystemExit('closed qcurve without on-point')
            offs, end = pts[:-1], pts[-1]
            for i, c in enumerate(offs):
                if i < len(offs) - 1:
                    n = offs[i + 1]
                    mid = ((c[0] + n[0]) / 2, (c[1] + n[1]) / 2)
                    toks.append('Q' + P(c) + ' ' + P(mid))
                else:
                    toks.append('Q' + P(c) + ' ' + P(end))
        elif op == 'curveTo':
            toks.append('C' + ' '.join(P(a) for a in args))
        elif op in ('closePath', 'endPath'): toks.append('Z')
        else: raise SystemExit(op)
    s = ''.join(toks)
    total += len(s)
    w, h = round((x1 - x0) * S), round((y1 - y0) * S)
    out.append(f"  '{ch}': ({w}, {h}, '{s}'),")
print('\n'.join(out))
print('// total', total, file=sys.stderr)
