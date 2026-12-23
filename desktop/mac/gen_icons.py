"""Mac 版のアイコンを作る (作ったものは git に入れてある。絵を替えたときだけ流す)。

  pip install fonttools pillow
  python desktop/mac/gen_icons.py

icons/shunti.icns          アプリのアイコン (desktop/windows/art/zori-chan.png から)
icons/mode_ja.pdf・_en.pdf  メニューバーの「あ」「A」(BIZ UDPGothic の字の形。色は macOS がメニューバーに合わせる)
"""
import os

from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.ttLib import TTFont
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(HERE, 'icons')
SIZE = 16   # メニューバーのアイコンの大きさ (pt)
GLYPH = 13  # 字の大きい方の辺


class PdfPen(BasePen):
    def __init__(self, glyphs, tr):
        super().__init__(glyphs)
        self.ops, self.tr = [], tr

    def _p(self, p):
        return '%.3f %.3f' % self.tr(p)

    def _moveTo(self, p):
        self.ops.append(self._p(p) + ' m')

    def _lineTo(self, p):
        self.ops.append(self._p(p) + ' l')

    def _curveToOne(self, a, b, c):
        self.ops.append(' '.join(map(self._p, (a, b, c))) + ' c')

    def _closePath(self):
        self.ops.append('h')


def write_pdf(path, body):
    objs = [
        b'<< /Type /Catalog /Pages 2 0 R >>',
        b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Contents 4 0 R /Resources << >> >>' % (SIZE, SIZE),
        b'<< /Length %d >>\nstream\n' % len(body) + body + b'\nendstream',
    ]
    out, offs = b'%PDF-1.4\n', []
    for i, o in enumerate(objs, 1):
        offs.append(len(out))
        out += b'%d 0 obj\n' % i + o + b'\nendobj\n'
    xref = len(out)
    out += b'xref\n0 %d\n0000000000 65535 f \n' % (len(objs) + 1)
    out += b''.join(b'%010d 00000 n \n' % o for o in offs)
    out += b'trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n' % (len(objs) + 1, xref)
    with open(path, 'wb') as f:
        f.write(out)


def main():
    os.makedirs(OUT, exist_ok=True)
    font = TTFont(os.path.join(ROOT, 'entry/src/main/resources/rawfile/font/BIZUDPGothic-Regular.ttf'))
    glyphs, cmap = font.getGlyphSet(), font.getBestCmap()
    for ch, name in (('あ', 'mode_ja.pdf'), ('A', 'mode_en.pdf')):
        g = glyphs[cmap[ord(ch)]]
        b = BoundsPen(glyphs)
        g.draw(b)
        x0, y0, x1, y1 = b.bounds
        s = GLYPH / max(x1 - x0, y1 - y0)
        pen = PdfPen(glyphs, lambda p: ((p[0] - (x0 + x1) / 2) * s + SIZE / 2, (p[1] - (y0 + y1) / 2) * s + SIZE / 2))
        g.draw(pen)
        write_pdf(os.path.join(OUT, name), ('0 g\n' + '\n'.join(pen.ops) + '\nf').encode())
    Image.open(os.path.join(ROOT, 'desktop/windows/art/zori-chan.png')).save(os.path.join(OUT, 'shunti.icns'))


if __name__ == '__main__':
    main()
