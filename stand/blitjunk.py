#!/usr/bin/env python3
"""Детектор мусора по кадрам VGA блиттера: каждый кадр с самого старта.

Гоняет FM на стенде с блиттером (run.py --blit), снимает VGA каждые N кадров
и в каждом ищет мусор (scrtext.garbage): клетку, которая не знак FM и не
клетка консоли T-72, или горящую точку вне сетки 80 x 25. Так ловится и то,
что видно мгновение: память Вектора в цветах FM на старте, сдвиг экрана.

    python3 stand/blitjunk.py [--every 4] [--max 700] [--keys ...] [--pre ПРОГ.COM]

--pre -- программа, которая отработает до FM (например, сдвинет экран).
Код выхода 0 -- мусора нет.
"""
import argparse
import glob
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
FM = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import scrtext  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--every', type=int, default=4)
    ap.add_argument('--max', type=int, default=700)
    ap.add_argument('--keys', default='')
    ap.add_argument('--pre', help='программа до FM: она запускается сама, FM -- клавишами F M ВК')
    ap.add_argument('--scroll', help='HEX: до FM сдвинуть экран T-72 (FFAB и порт 3), как после прокрутки')
    ap.add_argument('--fm', default=os.path.join(FM, 'out'))
    ap.add_argument('--out')
    ap.add_argument('--from', dest='first', type=int,
                    help='проверять с этого кадра (по умолчанию: 100, с --pre -- 340, запуск FM)')
    ap.add_argument('--pointer', default=','.join('%d:%d'%(r,c) for r in (12,13,14) for c in (40,41,42,43)),
                    help='клетки указателя мыши (стоит в центре, пока мышь не двигали)')
    a = ap.parse_args()
    d = a.out or tempfile.mkdtemp(prefix='blitjunk-')
    fmcom = os.path.join(a.fm, 'FM.COM')
    files = ['--file', 'FM.OVL=' + os.path.join(a.fm, 'FM.OVL'), '--file', 'FM.HLP=' + os.path.join(a.fm, 'FM.HLP')]
    keys = a.keys
    if a.scroll:
        a.pre = os.path.join(d, 'SCR.COM')     # MVI A,n; STA FFAB; OUT 3; RET
        os.makedirs(d, exist_ok=True)
        open(a.pre, 'wb').write(bytes([0x3E, int(a.scroll, 16), 0x32, 0xAB, 0xFF, 0xD3, 0x03, 0xC9]))
    if a.pre:
        prog = a.pre
        files += ['--file', 'FM.COM=' + fmcom]
        keys = '300:F,320:M,340:Return' + (',' + keys if keys else '')
    else:
        prog = fmcom
    cmd = [sys.executable, os.path.join(HERE, 'run.py'), 't72', prog, '--blit', '--max', str(a.max),
           '--out', d, '--vga-every', str(a.every)] + files
    if keys:
        cmd += ['--keys', keys]
    subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    t72 = scrtext.t72cells()
    first = a.first if a.first is not None else (340 if a.pre else 100)
    ptr = {tuple(int(v) for v in rc.split(':')) for rc in a.pointer.split(',') if rc}
    frames = [f for f in sorted(glob.glob(os.path.join(d, 'vga', 'vga*.ppm')))
              if int(os.path.basename(f)[3:9]) >= first]
    if not frames:
        print('нет кадров VGA (v06x упал?):', d)
        return 2
    bad, base, drawn = 0, None, not a.pre
    for f in frames:
        pix = scrtext.ppm(f)
        text, _ = scrtext.screen(None, fmcom, pix=pix, t72=t72, ox=0, oy=0)
        if not drawn and scrtext.fold('1Помощь') in scrtext.fold(text[24]):
            drawn = True
        if not drawn:
            # экран T-72 после --pre (прокручен -- мимо сетки знаков): до первой
            # отрисовки FM кадр -- он же (курсор мигает) или пустой
            if base is None:
                base = pix
            diff = sum(p != q for r1, r2 in zip(pix, base) for p, q in zip(r1, r2))
            blank = len({v for row in pix for v in row}) == 1
            cells, edge = ([], 0) if diff <= 200 or blank else ([(0, 0)] * diff, 0)
        else:
            cells, edge = scrtext.garbage(text, pix, 0, 0)
        cells = [rc for rc in cells if rc not in ptr]
        if cells or edge:
            bad += 1
            if bad <= 5:
                print('%s: %d клеток не знаки, %d точек вне сетки' % (os.path.basename(f), len(cells), edge))
    print('кадров %d, с мусором %d; каталог %s' % (len(frames), bad, d if bad or a.out else '-'))
    if not bad and not a.out:
        import shutil
        shutil.rmtree(d, ignore_errors=True)
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
