#!/usr/bin/env python3
"""Текст экрана FM по снимку кадра v06x (PNG, --save-frame).

Снимок - то, что видно на экране, поэтому окно квазидиска поверх видеопамяти
не мешает. Геометрия процессорного драйвера (src/scr-cpu.asm): экран 80 x 25,
знакоместо 6 x 10, колонка c - пары точек 3c+8 .. 3c+10, то есть точки
6c+16 .. 6c+21 из 512; строка r - линии 10r .. 10r+9 сверху (сдвиг FFh).
В снимке 576 x 288 к этому добавлен бордюр: OX, OY ниже.

Шрифт - из FM.COM (FONT = 0200h, со смещения 100h файла): по страницам строк,
байт знака code, строки y - FONT + 256y + code; левые точки (0, 2, 4) - в
разрядах 7..5, правые (1, 3, 5) - в 4..2. Знак узнаётся прямо или в негативе,
точка - «яркая» (хоть один канал выше половины); не узнан - «\ufffd» (мусор). Коды шрифта -
CP866, на выходе - юникод.

    python3 scrtext.py кадр.png [FM.COM]
"""

import os
import struct
import sys
import zlib

ROWS, COLS = 25, 80
OX, OY = 32, 16


def png(path):
    d = open(path, 'rb').read()
    p, idat, hdr = 8, b'', None
    while p < len(d):
        n, = struct.unpack('>I', d[p:p + 4])
        t, body = d[p + 4:p + 8], d[p + 8:p + 8 + n]
        if t == b'IHDR':
            hdr = struct.unpack('>IIBBBBB', body)
        elif t == b'IDAT':
            idat += body
        p += 12 + n
    w, h, depth, ctype = hdr[:4]
    bpp = {2: 3, 6: 4}[ctype]
    assert depth == 8
    raw = zlib.decompress(idat)
    stride = w * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if pa <= pb and pa <= pc else b if pb <= pc else c
                line[x] = (line[x] + pr) & 255
        rows.append([max(line[x * bpp:x * bpp + 3]) > 127 for x in range(w)])
        prev = line
    return rows


def glyphs(fmcom):
    font = open(fmcom, 'rb').read()[0x100:0x100 + 2560]
    m = {}
    for code in range(255, -1, -1):          # меньший код - в приоритете
        g = bytes(font[y * 256 + code] & 0xFC for y in range(10))
        m[g] = code
    return m


def cell(pix, r, c, ox=OX, oy=OY):
    if not isinstance(pix[0][0], bool):      # цвета (ppm): фон - частый цвет клетки
        from collections import Counter
        x0, y0 = ox + 6 * c + 16, oy + 10 * r
        bg = Counter(v for y in range(10) for v in pix[y0 + y][x0:x0 + 6]).most_common(1)[0][0]
        lit = {y0 + y: [v != bg for v in pix[y0 + y]] for y in range(10)}
        pix = [lit.get(y) for y in range(len(pix))]
    out = []
    for y in range(10):
        row = pix[oy + 10 * r + y]
        b = 0
        for k in range(6):
            if row[ox + 6 * c + 16 + k]:
                b |= 1 << (7 - k // 2 if k % 2 == 0 else 4 - k // 2)
        out.append(b)
    return bytes(out)


def ppm(path):
    """Кадр VGA (P6 512 x 256): цвета точек (числа). Горит точка - не цвета
    фона: у клетки знака - её самого частого цвета, вне сетки - кадра."""
    d = open(path, 'rb').read()
    parts, p = [], 0
    while len(parts) < 4:
        while d[p:p + 1].isspace():
            p += 1
        q = p
        while not d[q:q + 1].isspace():
            q += 1
        parts.append(d[p:q])
        p = q
    w, h = int(parts[1]), int(parts[2])
    px = d[p + 1:p + 1 + w * h * 3]
    return [[px[i] << 16 | px[i + 1] << 8 | px[i + 2] for i in range((y * w) * 3, (y * w + w) * 3, 3)]
            for y in range(h)]


T72CELLS = os.path.join(os.path.dirname(os.path.abspath(__file__)), 't72cells.bin')


def t72cells():
    """Клетки консоли T-72 (заставка и все знаки 20h-FFh, снимок t72cells.py)."""
    if not os.path.exists(T72CELLS):
        return set()
    d = open(T72CELLS, 'rb').read()
    return {d[i:i + 10] for i in range(0, len(d), 10)}


def screen(pngpath, fmcom, pix=None, t72=None, ox=OX, oy=OY):
    """25 строк текста и 25 строк маски: '#' - знак в негативе. Знак T-72,
    которого нет в шрифте FM, - '~', ничей - '?' (мусор)."""
    if pix is None:
        pix = png(pngpath)
    g = glyphs(fmcom)
    if t72 is None:
        t72 = t72cells()
    text, inv = [], []
    for r in range(ROWS):
        s, m = [], []
        for c in range(COLS):
            x = cell(pix, r, c, ox, oy)
            code, neg = g.get(x), False
            if code is None or code == 0xDB:     # сплошной - негатив пробела
                y = g.get(bytes(v ^ 0xFC for v in x))
                if y is not None:
                    code, neg = y, True
            if code is None:
                s.append('~' if x in t72 or bytes(v ^ 0xFC for v in x) in t72 else '\ufffd')
            elif code < 0x20 or code == 0x7F:
                s.append(' ' if code == 0 else '·')
            else:
                s.append(bytes([code]).decode('cp866'))
            m.append('#' if neg else '.')
        text.append(''.join(s).rstrip())
        inv.append(''.join(m))
    return text, inv


def margins(pix, ox, oy, skip=None):
    """Горящие точки картинки вне сетки 80 x 25: слева 16, справа 16, снизу 6.
    skip - (x0, y0, x1, y1) картинки 512 x 256, где точки не считаются (мышь)."""
    if not isinstance(pix[0][0], bool):      # цвета: поля - одного цвета (фон экрана)
        from collections import Counter
        edge = [pix[oy + y][ox + x] for y in range(256)
                for x in list(range(16)) + list(range(16 + 6 * COLS, 512))]
        bg = Counter(edge).most_common(1)[0][0]
        pix = [[v != bg for v in row] for row in pix]
    bad = 0
    for y in range(256):
        row = pix[oy + y]
        xs = list(range(16)) + list(range(16 + 6 * COLS, 512))
        if y >= 10 * ROWS:
            xs += list(range(16, 16 + 6 * COLS))
        if skip and skip[1] <= y <= skip[3]:
            xs = [x for x in xs if not skip[0] <= x <= skip[2]]
        bad += sum(row[ox + x] for x in xs)
    return bad


def pointer(x, y):
    """Прямоугольник стрелки мыши (картинка 512 x 256) по координатам мыши
    Вектора (y - снизу): стрелка 10 x 14 точек от острия вправо-вниз, с запасом."""
    py = 255 - y
    return (x - 2, py - 2, x + 13, py + 17)


def garbage(text, pix, ox=OX, oy=OY, skip=None):
    """Мусор на экране: клетки '?' (ни FM, ни T-72) и точки вне сетки. skip -
    прямоугольник стрелки мыши (pointer): клетки и точки под ним не считаются."""
    cells = [(r, c) for r, s in enumerate(text) for c, ch in enumerate(s) if ch == '\ufffd'
             and not (skip and 16 + 6 * c <= skip[2] and 16 + 6 * c + 5 >= skip[0]
                      and 10 * r <= skip[3] and 10 * r + 9 >= skip[1])]
    return cells, margins(pix, ox, oy, skip)


def decode(pngpath, fmcom):
    return screen(pngpath, fmcom)[0]


# Кириллица и латиница одного начертания: для сравнения - к латинице.
_FOLD = str.maketrans('АВЕКМНОРСТХаеорсух', 'ABEKMHOPCTXaeopcyx')


def fold(s):
    return s.translate(_FOLD)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    fmcom = sys.argv[2] if len(sys.argv) > 2 else os.path.join(here, '..', 'out', 'FM.COM')
    print('\n'.join(decode(sys.argv[1], fmcom)))


def bgmask(pix, r):
    """Строка r кадра VGA: '#' - фон клетки не тот, что у большинства (выбранное
    у блиттера - цветом, а не негативом)."""
    from collections import Counter
    bg = [Counter(v for y in range(10) for v in pix[10 * r + y][6 * c + 16:6 * c + 22]).most_common(1)[0][0]
          for c in range(COLS)]
    top = Counter(bg).most_common(1)[0][0]
    return ''.join('.' if b == top else '#' for b in bg)


if __name__ == '__main__':
    main()
