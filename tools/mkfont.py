#!/usr/bin/env python3
"""Шрифт FM: font/6x10.bdf -> src/font.inc.

misc-fixed 6x10 (общественное достояние, font/README.md) -- тот же, что у
программ платы ComboLite и встроенный у её блиттера (команда TEXT с r = FFh),
и раскладка та же: CP866, знак от базовой линии в 8 строках сверху, коды
00h-1Fh и 7Fh пустые, кроме стрелок на 18h-1Bh и 1Eh.

Режим 512 точек: позиция байта плана -- пара точек, левая из планов C000h и
E000h, правая из A000h и 8000h. Знак шириной 6 точек -- три пары. Строка знака
-- один байт: точки 0, 2, 4 (левые) в разрядах 7..5, точки 1, 3, 5 (правые) в
разрядах 4..2. FONT -- 256 знаков по 10 байт, строка 0 -- верхняя."""

import os

HERE = os.path.dirname(os.path.abspath(__file__))
FM = os.path.dirname(HERE)
BDF = os.path.join(FM, 'font', '6x10.bdf')
OUT = os.path.join(FM, 'src', 'font.inc')
CW, CH, BASE = 6, 10, 8

# Как в tools/mkfont.py платы: стрелки там, где у CP437, их нет в CP866.
CUSTOM = {
    0x18: ['000000', '001000', '011100', '101010', '001000', '001000', '001000', '001000', '000000', '000000'],
    0x19: ['000000', '001000', '001000', '001000', '001000', '101010', '011100', '001000', '000000', '000000'],
    0x1A: ['000000', '000000', '000000', '000100', '000110', '111111', '000110', '000100', '000000', '000000'],
    0x1B: ['000000', '000000', '000000', '001000', '011000', '111111', '011000', '001000', '000000', '000000'],
    0x1E: ['000000', '000000', '111110', '111000', '101100', '100110', '000011', '000001', '000000', '000000'],
    # Р/Л в просмотрщике: 0Eh и 0Fh консоль T-72 рисует (снято с CO под T-72).
    0x0E: ['000000', '000000', '000000', '001111', '001001', '001111', '001001', '001001', '001010', '011000'],
    0x0F: ['000000', '000000', '000000', '000100', '010101', '001110', '011011', '001110', '010101', '000100'],
    # Метка отмеченного файла у CO -- 7Fh, в шрифте T-72 это сплошной
    # прямоугольник 5 x 6 (строки 2..7).
    0x7F: ['000000', '000000', '011111', '011111', '011111', '011111', '011111', '011111', '000000', '000000'],
}


def load_bdf(path):
    glyphs, enc, bbx, rows, inbmp = {}, None, None, [], False
    for t in open(path, encoding='latin-1').read().split('\n'):
        if t.startswith('STARTCHAR'):
            enc, bbx, rows, inbmp = None, None, [], False
        elif t.startswith('ENCODING'):
            enc = int(t.split()[1])
        elif t.startswith('BBX'):
            bbx = list(map(int, t.split()[1:]))
        elif t == 'BITMAP':
            inbmp = True
        elif t.startswith('ENDCHAR'):
            if enc is not None and enc >= 0:
                glyphs[enc] = (bbx, rows)
            inbmp = False
        elif inbmp:
            rows.append(int(t, 16))
    return glyphs


def glyph(font, n):
    """Знак CP866 n -> 10 строк по 6 точек (0/1), слева направо."""
    if n in CUSTOM:
        return [[int(c) for c in row] for row in CUSTOM[n]]
    cell = [[0] * CW for _ in range(CH)]
    if n < 0x20 or n == 0x7F:
        return cell
    u = ord(bytes([n]).decode('cp866'))
    (w, h, xo, yo), rows = font.get(u, font[ord('?')])
    nb = (w + 7) // 8
    for r, v in enumerate(rows):
        y = BASE - (yo + h) + r
        for x in range(w):
            if v >> (nb * 8 - 1 - x) & 1 and 0 <= xo + x < CW and 0 <= y < CH:
                cell[y][xo + x] = 1
    return cell


def main():
    font = load_bdf(BDF)
    out = ['; Сделано tools/mkfont.py из font/6x10.bdf. Не править руками.',
           '; KOI866 (128 байт) и сразу за ним FONT (10 страниц по 256): ставить с 0180h,'
           '; тогда FONT -- 0200h, на границе страницы.']
    # Строки и имена файлов -- в КОИ-8 «Вектора», как у T-72: 80h-9Fh --
    # псевдографика (это CP866 C0h-DFh), A0h-FFh -- по таблице самой T-72
    # (ZzF780 в _F600h.asm; выверена в движке текстового режима CO, где «р» и
    # «Н» T-72 рисует латиницей). Это не KOI8-R: псевдографика и Ё, ё стоят по
    # другим местам.
    xl = [0xF0, 0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0x9A,
          0xB0, 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF,
          0xEE, 0xA0, 0xA1, 0xE6, 0xA4, 0xA5, 0xE4, 0xA3, 0xE5, 0xA8, 0xA9, 0xAA, 0xAB, 0xAC, 0xAD, 0xAE,
          0xAF, 0xEF, 0xE0, 0xE1, 0xE2, 0xE3, 0xA6, 0xA2, 0xEC, 0xEB, 0xA7, 0xE8, 0xED, 0xE9, 0xE7, 0xEA,
          0x9E, 0x80, 0x81, 0x96, 0x84, 0x85, 0x94, 0x83, 0x95, 0x88, 0x89, 0x8A, 0x8B, 0x8C, 0x8D, 0x8E,
          0x8F, 0x9F, 0x90, 0x91, 0x92, 0x93, 0x86, 0x82, 0x9C, 0x9B, 0x87, 0x98, 0x9D, 0x99, 0x97, 0xFF]
    tab = [k + 0x40 for k in range(0x80, 0xA0)] + xl
    out.append('KOI866:')
    for i in range(0, 128, 16):
        out.append('        .db %s' % ','.join('%03Xh' % v for v in tab[i:i + 16]))
    # Шрифт -- по страницам строк: строка y знака k -- байт FONT + y*256 + k.
    # Строку знака тогда достаёт одна команда (H -- страница строки, L --
    # код), так рисует sw/draw.inc платы. Байт: точки 0, 2, 4 в разрядах 7..5,
    # точки 1, 3, 5 в разрядах 4..2.
    rows = [[0] * 256 for _ in range(10)]
    for n in range(256):
        for y, row in enumerate(glyph(font, n)):
            rows[y][n] = (row[0] << 7 | row[2] << 6 | row[4] << 5 |
                          row[1] << 4 | row[3] << 3 | row[5] << 2)
    out.append('FONT:')
    for y in range(10):
        out.append('; строка %d' % y)
        for i in range(0, 256, 16):
            out.append('        .db %s' % ','.join('%03Xh' % v for v in rows[y][i:i + 16]))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, 'w', encoding='utf-8').write('\n'.join(out) + '\n')
    print('%s: 256 знаков, %d байт' % (OUT, 2560))


if __name__ == '__main__':
    main()
