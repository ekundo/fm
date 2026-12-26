#!/usr/bin/env python3
"""Собрать FM: out/FM.COM (ядро) и out/FM.OVL (драйверы и накладки).

Ядро - src/core.asm. Модули FM.OVL собираются каждый под своё место в
памяти (ORG в самом модуле) и кладутся в FM.OVL по записям. Заголовок FM.OVL
(запись 0): 'FMOVL', метка сборки (2 байта), число модулей, затем по модулю
6 байт: номер, первая запись (2), записей (1), адрес загрузки (2). Метка
сборки - одна на FM.COM и FM.OVL: ядро не возьмёт FM.OVL от другой сборки.
"""

import hashlib
import os
import shutil
import subprocess
import sys

FM = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(FM, 'src')
OUT = os.path.join(FM, 'out')
ASM = os.path.join(FM, 'tools', 'asm8080.py')
sys.path.insert(0, os.path.join(FM, 'tools'))
import hlpjust                  # noqa: E402

# номер, исходник, место (адрес загрузки) и сколько там байт. Накладки (номер
# от 10) собираются после ядра и видят его имена: out/core.sym (имена ядра с
# заглавной буквы строками EQU). Свои метки у накладок - со строчной буквы.
# поставка: что FM ставит себе в дом (ovset.asm, finst) и что идёт на дискету
DIST = ['FM.COM', 'FM.OVL', 'FM.HLP', 'FM.MNU', 'FM.EXT']

MODULES = [
    (1, 'os-t72.asm', 0x3440, 0x2C0),
    (2, 'os-rds.asm', 0x3440, 0x2C0),
    (3, 'scr-cpu.asm', 0x3700, 0x900),
    (4, 'scr-blit.asm', 0x3700, 0x900),
    (10, 'ovfile.asm', 0x4000, 0x2000),
    (11, 'ovview.asm', 0x4000, 0x2000),
    (12, 'ovset.asm', 0x4000, 0x2000),
    (13, 'ovmenu.asm', 0x4000, 0x2000),
    (14, 'ovhdd.asm', 0x4000, 0x2000),
    (15, 'ovkeys.asm', 0x4000, 0x2000),
    (16, 'ovedit.asm', 0x4000, 0x2000),
    (17, 'ovdisk.asm', 0x4000, 0x2000),
    (20, 'ovkv.asm', 0x4000, 0x2000),
    (18, 'edscr.asm', 0x9400, 0x470),
    (19, 'ovsav.asm', 0x9400, 0x470),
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
    # метка сборки - по исходникам (шрифт уже сгенерирован)
    h = hashlib.sha1()
    for f in sorted(os.listdir(SRC)):
        h.update(open(os.path.join(SRC, f), 'rb').read())
    bid = int.from_bytes(h.digest()[:2], 'little') or 1
    com = os.path.join(OUT, 'FM.COM')
    asm('core.asm', com, ['BLDIDV=%d' % bid], sym=os.path.join(OUT, 'core.sym'))
    core = open(com, 'rb').read()
    lb = next(int(l.split()[2].rstrip('h'), 16) for l in open(os.path.join(OUT, 'core.sym'))
              if l.split()[:1] == ['LBUF'])
    if (lb & 0xFF) + 45 > 0xFF:         # DRAWHD1 сравнивает только младший байт
        sys.exit('ядро: LBUF %04Xh - шапка панели пересекает страницу' % lb)
    if 0x100 + len(core) > 0x3440:
        sys.exit('ядро: до %04Xh, а места до 3440h' % (0x100 + len(core)))
    mods = []
    for num, src, addr, room in MODULES:
        out = os.path.join(OUT, os.path.splitext(src)[0] + '.bin')
        asm(src, out, sym=os.path.join(OUT, 'scr-blit.sym') if src == 'scr-blit.asm' else None)
        if src == 'scr-blit.asm':
            # модулю edscr - только входы кольца (прочие имена - те же, что в core.sym)
            ls = open(os.path.join(OUT, 'scr-blit.sym')).read().splitlines()
            open(os.path.join(OUT, 'blit.sym'), 'w').write(
                '\n'.join(l for l in ls if l.split()[0] in ('RPUT', 'PUBL')) + '\n')
        b = open(out, 'rb').read()
        if src == 'os-t72.asm' and (b[0x54] != 0xCD or b[0x57:0x5A] != bytes([0x31, 0xBC, 0xE1])):
            sys.exit('os-t72.asm: CALL в TERR не на месте - TE3OP в layout.inc')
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
    # последний байт - блоков по 1 КБ в файле (OVOPEN: карта блоков)
    head += bytes(127 - len(head)) + bytes([(rec + 7) // 8])
    # карта OVBLK (core.asm) - 56 блоков по 1 КБ: файл длиннее читался бы через БДОС, медленно
    if rec > 448:
        sys.exit('FM.OVL: %d записей, а карта блоков - до 448' % rec)
    open(os.path.join(OUT, 'FM.OVL'), 'wb').write(bytes(head) + bytes(body))
    # текстовые файлы поставки: UTF-8 в doc/ -> КОИ-8, ВК ПС, 1Ah до записи
    for n in ('FM.HLP', 'FM.MNU', 'FM.EXT', 'FM.ZGR'):
        t = open(os.path.join(FM, 'doc', n + '.txt'), encoding='utf-8').read()
        if n == 'FM.HLP':               # абзацы - по обоим краям (tools/hlpjust.py)
            t = hlpjust.run(t)
        t = t.replace('\n', '\r\n').encode('koi8-r') + b'\x1a'
        open(os.path.join(OUT, n), 'wb').write(t + b'\x1a' * (-len(t) % 128))
    # дискета поставки: все файлы FM на дискете 800 КБ. Загрузочная: на
    # системных дорожках - T-72 hx (дисководы, НЖМД, два квазидиска; с
    # таблицей оборудования FFC9, без неё FM не видит НЖМД), описатель - с
    # подлинной дискеты base/co-t72.fdd (tools/sysfdd.py). RDS 3.10 - файлом
    # RDS.COM: запуск из T-72 командой RDS.
    fdd = os.path.join(OUT, 'fm.fdd')
    cpm = [sys.executable, os.path.join(FM, 'tools', 'cpmimg.py'), '--geom', 'fdd']
    if os.path.exists(fdd):
        os.remove(fdd)
    subprocess.run(cpm + ['create', fdd], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([sys.executable, os.path.join(FM, 'tools', 'sysfdd.py'), fdd,
                    os.path.join(FM, 'base', 't72', 'os-t72hx.rom'),
                    '--base', os.path.join(FM, 'base', 'co-t72.fdd')], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(cpm + ['put', fdd, os.path.join(FM, 'base', 'rds310.rom'), 'RDS.COM'],
                   check=True, stdout=subprocess.DEVNULL)
    # FM.ZGR - список, что FM переносит в дом с дискеты вслед за собой (как
    # CO.ZGR): на дискете поставки, сам в дом не переносится
    for n in DIST + ['FM.ZGR']:
        subprocess.run(cpm + ['put', fdd, os.path.join(OUT, n), n], check=True, stdout=subprocess.DEVNULL)
    print('FM.COM: %d байт (ядро до %04Xh), FM.OVL: %d модулей, %d записей, метка %04Xh'
          % (len(core), 0x100 + len(core), len(mods), rec, bid))


if __name__ == '__main__':
    main()
