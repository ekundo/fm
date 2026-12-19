#!/usr/bin/env python3
"""Словарь клеток консоли T-72 для детектора мусора (scrtext.garbage).

Гоняет на стенде программу, которая печатает знаки 20h-FFh консолью T-72, и
собирает все клетки 6 x 10 снимка (вместе с заставкой системы) в t72cells.bin.

    python3 stand/t72cells.py
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import scrtext  # noqa: E402

# 20h..FFh функцией 2, после каждых 64 знаков -- ВК ПС; потом -- стоять.
CHARS = bytes.fromhex('0620c5580e02cd0500c178e63ffe3fc22201c51e0d0e02cd05001e0a0e02cd0500c104c20201c32601')


def main():
    d = tempfile.mkdtemp(prefix='t72cells-')
    com = os.path.join(d, 'CHARS.COM')
    open(com, 'wb').write(CHARS)
    out = os.path.join(d, 'run')
    subprocess.run([sys.executable, os.path.join(HERE, 'run.py'), 't72', com, '--shot', '400',
                    '--out', out], check=True, stdout=subprocess.DEVNULL)
    png = [f for f in os.listdir(os.path.join(out, 'out')) if f.endswith('.png')][0]
    pix = scrtext.png(os.path.join(out, 'out', png))
    cells = {scrtext.cell(pix, r, c) for r in range(scrtext.ROWS) for c in range(scrtext.COLS)}
    open(scrtext.T72CELLS, 'wb').write(b''.join(sorted(cells)))
    print(len(cells), 'клеток ->', scrtext.T72CELLS)


if __name__ == '__main__':
    main()
