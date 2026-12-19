#!/usr/bin/env python3
"""Собрать FM: out/FM.COM (ядро) и out/FM.OVL (драйверы и накладки).

Ядро -- src/core.asm. Модули FM.OVL собираются каждый под своё место в
памяти (ORG в самом модуле) и кладутся в FM.OVL по записям. Заголовок FM.OVL
(запись 0): 'FMOVL', метка сборки (2 байта), число модулей, затем по модулю
6 байт: номер, первая запись (2), записей (1), адрес загрузки (2). Метка
сборки -- одна на FM.COM и FM.OVL: ядро не возьмёт FM.OVL от другой сборки.
"""

import hashlib
import os
import subprocess
import sys

FM = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(FM, 'src')
OUT = os.path.join(FM, 'out')
ASM = os.path.join(FM, 'tools', 'asm8080.py')

# номер, исходник, место (адрес загрузки) и сколько там байт. Накладки (номер
# от 8) собираются после ядра и видят его имена: out/core.sym (имена ядра с
# заглавной буквы строками EQU). Свои метки у накладок -- со строчной буквы.
MODULES = [
    (1, 'os-t72.asm', 0x3400, 0x400),
    (2, 'os-rds.asm', 0x3400, 0x400),
    (3, 'scr-cpu.asm', 0x3800, 0x800),
    (4, 'scr-blit.asm', 0x3800, 0x800),
    (8, 'ovt1.asm', 0x4000, 0x2000),
    (9, 'ovt2.asm', 0x4000, 0x2000),
    (10, 'ovfile.asm', 0x4000, 0x2000),
    (11, 'ovview.asm', 0x4000, 0x2000),
    (12, 'ovset.asm', 0x4000, 0x2000),
    (13, 'ovmenu.asm', 0x4000, 0x2000),
    (14, 'ovhdd.asm', 0x4000, 0x2000),
    (15, 'ovkeys.asm', 0x4000, 0x2000),
]


def asm(src, out, defs=(), sym=None):
    cmd = [sys.executable, ASM, os.path.join(SRC, src), '-o', out,
           '-l', os.path.splitext(out)[0] + '.lst']
    if sym:
        cmd += ['-s', sym]
    for d in defs:
        cmd += ['-D', d]
    r = subprocess.run(cmd, cwd=SRC, capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stdout + r.stderr)


def main():
    os.makedirs(OUT, exist_ok=True)
    subprocess.run([sys.executable, os.path.join(FM, 'tools', 'mkfont.py')],
                   check=True, stdout=subprocess.DEVNULL)
    # метка сборки -- по исходникам (шрифт уже сгенерирован)
    h = hashlib.sha1()
    for f in sorted(os.listdir(SRC)):
        h.update(open(os.path.join(SRC, f), 'rb').read())
    bid = int.from_bytes(h.digest()[:2], 'little') or 1
    com = os.path.join(OUT, 'FM.COM')
    asm('core.asm', com, ['BLDIDV=%d' % bid], sym=os.path.join(OUT, 'core.sym'))
    core = open(com, 'rb').read()
    if 0x100 + len(core) > 0x3400:
        sys.exit('ядро: до %04Xh, а места до 3400h' % (0x100 + len(core)))
    mods = []
    for num, src, addr, room in MODULES:
        out = os.path.join(OUT, os.path.splitext(src)[0] + '.bin')
        asm(src, out)
        b = open(out, 'rb').read()
        if len(b) > room:
            sys.exit('%s: %d байт, а места %d' % (src, len(b), room))
        mods.append((num, addr, b))
    head = bytearray(b'FMOVL') + bid.to_bytes(2, 'little') + bytes([len(mods)])
    body = bytearray()
    rec = 1
    for num, addr, b in mods:
        n = (len(b) + 127) // 128
        head += bytes([num]) + rec.to_bytes(2, 'little') + bytes([n]) + addr.to_bytes(2, 'little')
        body += b + bytes(n * 128 - len(b))
        rec += n
    head += bytes(128 - len(head))
    open(os.path.join(OUT, 'FM.OVL'), 'wb').write(bytes(head) + bytes(body))
    hlp = open(os.path.join(FM, 'doc', 'FM.HLP.txt'), encoding='utf-8').read()
    hlp = hlp.replace('\n', '\r\n').encode('koi8-r') + b'\x1a'
    open(os.path.join(OUT, 'FM.HLP'), 'wb').write(hlp + b'\x1a' * (-len(hlp) % 128))
    print('FM.COM: %d байт (ядро до %04Xh), FM.OVL: %d модулей, %d записей, метка %04Xh'
          % (len(core), 0x100 + len(core), len(mods), rec, bid))


if __name__ == '__main__':
    main()
