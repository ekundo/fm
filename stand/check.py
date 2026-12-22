#!/usr/bin/env python3
"""Сценарии FM на стенде: клавиши, снимок кадра, текст экрана.

Каждый сценарий запускает FM под T-72 и/или RDS (stand/run.py), жмёт клавиши
и в конце снимает кадр. Текст экрана читает scrtext.py, проверка - есть ли
нужные строки (и нет ли запрещённых) в заданной строке экрана или где угодно.
Сравнение - после свёртки кириллицы и латиницы одного начертания.

Мерка объективная: строка на экране появляется, только если функция
отработала. «Не упал» сценарием не считается.

    python3 stand/check.py                  все сценарии, обе ОС
    python3 stand/check.py view help        только эти
    python3 stand/check.py --os t72         только T-72
    python3 stand/check.py --hdd X.hdd      свой образ винчестера (иначе - mkhdd())
    python3 stand/check.py -v               текст экрана у каждого
    python3 stand/check.py --keep DIR       каталоги прогонов - в DIR
    python3 stand/check.py --fsck           и диски после прогона (stand/fsck.py):
                                            целость каталогов, новые и изменённые
                                            файлы - копии прежних байт в байт

Время - в кадрах от готовности FM: T-72 - кадр 500, RDS - 900 (RDS
сначала грузит себя). Клавиши под RDS держатся по 6 кадров (--hold 6).
"""

import argparse
import os
import random
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
FM = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import scrtext
import fsck  # noqa: E402

READY = {'t72': 500, 'rds': 900}
SH = '\\001Left Shift'                      # СС нажать ...
SHU = '\\002Left Shift'                     # ... и отпустить


def ss(k):
    """СС+клавиша - одним заходом keytyper, как в check-funcs.sh."""
    return (SH, k, SHU)

LINES = b'\r\n'.join(('%03d The quick brown fox jumps over lazy dog' % i).encode()
                     for i in range(1, 80)) + b'\r\n\x1a'

LINES2 = LINES.replace(b'quick', b'QUICK')

LONG = b'\r\n'.join(('%04d The quick brown fox jumps over lazy dog' % i).encode()
                     for i in range(1, 921)) + b'\r\n\x1a'      # 44 КБ, три экстента

MID = b'\r\n'.join(('%04d The quick brown fox jumps over lazy dog' % i).encode()
                    for i in range(1, 601)) + b'\r\n\x1a'      # 27 КБ: в окно 12 КБ не влезает
MID400 = b'\r\n'.join(MID.split(b'\r\n')[:400]) + b'\r\n\x1a'   # 18 КБ: и запись влезает на C: RDS
# Порча при копировании (--fsck): случайные байты, размеры на границах записи
# и экстента (16 КБ = 128 записей). Имена A0..A3 - первые в панели C:.
_R = random.Random(5)
SZ = {'A0.DAT': b'', 'A1.DAT': _R.randbytes(128), 'A2.DAT': _R.randbytes(16384),
      'A3.DAT': _R.randbytes(16512)}

def hexat(a, digs):
    """hex-правка: СТР, адрес, ВК, цифры."""
    return [(50, 'F8')] + [(20, c) for c in '%X' % a] + \
        [(10, 'Return'), (60, digs[0])] + [(5, c) for c in digs[1:]]


def hexmany(b, n):
    b = bytearray(b)
    p = 0
    for i in range(n):
        b[p] = 0x41 if i == 0 else 0x42 + (i - 1) % 8
        p += 337
    return bytes(b)


FILL = {'t72': bytes(24 * 1024), 'rds': bytes(20 * 1024)}  # чтобы ИМЯ.$$$ не влез на C:
FILL2 = {'t72': bytes(63 * 1024)}                          # на C: меньше двух ячеек FM.EDT (2 КБ)


class S:
    """keys - [(пауза, клавиша), ...]; wait - кадров от последней клавиши до
    снимка; expect/absent - [(строка экрана или None, подстрока), ...];
    files - {имя: байты} на C:. Файлы сценариев зовутся A.*: в панели C:
    они первые под обеими ОС (A.TXT раньше AUTOEXEC.BAT), курсор уже на них.
    Без FM.SWP FM начинает на правой панели (A:), как CO с CO.PRM поставки;
    c=True - сначала ТАБ на левую (C:)."""

    def __init__(self, name, keys, expect, absent=(), wait=60, files=None,
                 os_=('t72', 'rds'), hdd=False, kd2=False, c=True, on_a=False, afiles=None, rom=None,
                 junk=False, blit=None, dirjunk=False, on_d=False, c_home=False, d_cmd=False,
                 args='', vblit=False, touch=(), strict=False, out=None, env=None, bfdd=False, vfd=False,
                 noblit=False):
        if c:
            keys = [(0, 'Tab')] + [(max(g, 40) if i == 0 else g, k) for i, (g, k) in enumerate(keys)]
        self.name, self.keys, self.expect, self.absent = name, keys, expect, absent
        self.wait, self.files, self.os, self.hdd = wait, files or {}, os_, hdd
        self.junk = junk        # клетки «?» допустимы (указатель мыши и т. п.)
        self.blit = blit        # с --blit: свой expect (вывод блиттера другой по делу)
        self.kd2 = kd2                      # второй квазидиск D: (пустой; 'junk' - не размечен)
        self.on_a = on_a                    # FM - на дискете A:, запуск с A:
        self.afiles = afiles or {}          # {имя: (пользователь, байты)} - на A:
        self.rom = rom                      # свой образ T-72 (t72/<имя>)
        self.dirjunk = dirjunk              # на A: за концом каталога - E5 E5 и мусор
        self.c_home = c_home                # только с домом на C: (пути C: в файлах сценария)
        self.d_cmd = d_cmd                  # с on_d/on_a: запуск «D:FM»/«A:FM» с C:, а не «D:» и «FM»
        self.on_d = on_d                    # дом FM - D: (FM.* на втором квазидиске)
        self.args = args                    # параметры FM в команде запуска
        self.vblit = vblit                  # v06x с блиттером, а снимок - телевизора
        self.touch = set(touch)             # --fsck: файлы, которые сценарий меняет («C:0:A.TXT»)
        if name.startswith(('edit-', 'hex-')):
            self.touch.add('C:0:A.TXT')
        self.strict = strict                # --fsck: изменение файла (не новый) - ошибка
        self.out = out or {}                # --fsck: {«C:0:A.TXT»: байты} - файл после прогона
        self.env = env or {}                # переменные v06x (V06X_FDD_WP=1 - дискета защищена)
        self.noblit = noblit                # не для --blit: v06x с платой без защиты дискеты
                                            # от записи, текст ОС кадр VGA не читает
        self.vfd = vfd                      # плата с виртуальным дисководом: карта fdd/ - дискеты
                                            # НЖМД (служебные дорожки - с base/co-t72.fdd); после
                                            # прогона B: равна образу дискеты 0001 байт в байт
        self.bfdd = bfdd                    # второй дисковод B: с пустой дискетой; после прогона
                                            # B: должна совпасть с A: байт в байт (СС+3)


SCEN = [
    S('mouse-right', [(20, 'm:46:220:0'), (0, 'm:46:220:2'), (0, 'm:46:220:0')],
      [(3, '║CO      ·'), (22, '  1/ ')], blit=[(3, '■'), (22, '  1/ ')]),
    # курсор остаётся на отмеченном правой файле: «3» смотрит его
    S('mouse-right-stay', [(20, 'm:46:220:0'), (0, 'm:46:220:2'), (0, 'm:46:220:0'), (30, '3')],
      [(0, 'Просмотр  C:CO.EXT')], os_=('t72',)),
    S('mouse-right-stay2', [(20, 'm:46:220:0'), (0, 'm:46:220:2'), (0, 'm:46:220:0'), (30, '3')],
      [(0, 'Просмотр  C:CO.COM')], os_=('rds',), junk=True),
    S('mouse-bar', [(20, 'm:20:10:0'), (0, 'm:20:10:1'), (0, 'm:20:10:0')],
      [(24, 'F1Строк'), (1, 'Клавиши управления помощью')],
      blit=[(24, 'F2Шрифт'), (1, 'Клавиши управления помощью')], wait=150),
    S('mouse-bar7', [(20, 'm:325:10:0'), (0, 'm:325:10:1'), (0, 'm:325:10:0')], [(23, '"A"  "B"  "C"')], wait=150),
    S('dir-junk', [], [(0, 'Файлов  32'), (2, '║ARC2     COM│')], absent=[(None, 'user 3'), (None, 'user 7')],
      c=False, dirjunk=True),
    # записи каталога из нулей (0001_Boot платы): не файлы, пустых строк нет
    S('dir-zero', [], [(0, 'Файлов  32'), (2, '║ARC2     COM│')], absent=[(None, 'user 3'), (2, '║    ')],
      c=False, dirjunk='zero'),
    S('start', [], [(0, 'Диск  C'), (0, 'Диск  A'), (23, 'A>'), (24, '1Помощь'), (24, '9Настр.'), (24, '0Экран')],
      c=False),
    S('help', [(0, '1')], [(24, 'F1Строк'), (1, 'Клавиши управления помощью')], wait=120),
    # Помощь, когда панель у пользователя 1: FM.HLP - у пользователя 0
    S('help-u1', [(0, 'Return'), (150, '1')], [(24, 'F1Строк'), (1, 'Клавиши управления помощью')],
      c=False, afiles={'U1.TXT': (1, b'x' * 300)}, wait=150),
    S('view', [(0, '3')], [(0, 'Строка     1'), (1, '001 The quick'), (20, '020 The quick')],
      files={'A.TXT': LINES}, wait=120),
    # Ф4 - имя выделенного в строку (без типа, как CO 36C2), курсор ниже, СТР -
    # добавить имя с типом (CO 36C8)
    S('cl-f4str', [(0, 'Down'), (20, 'F4'), (30, 'Down'), (20, 'F8')], [(23, 'C>C:B C:CO.COM ')],
      files={'A.TXT': LINES, 'B.TXT': LINES}, wait=40, os_=('t72',)),
    S('cl-f4str-r', [(0, 'Down'), (20, 'F4'), (30, 'Down'), (20, 'F8')], [(23, 'C>C:AUTOEXEC C:B.TXT ')],
      files={'A.TXT': LINES, 'B.TXT': LINES}, wait=40, os_=('rds',)),
    S('view-f4', [(0, '3'), (120, 'F4'), (40, 'F4'), (40, 'F1')],
      [(0, 'Строка     2'), (1, '002 The quick'), (20, '021 The quick')],
      files={'A.TXT': LINES}, wait=40),
    # Поиск без находки: наверх - строка, где кончился текст (CO 2FD0)
    S('view-snf', [(0, '3'), (120, 'Right Alt'), (30, 'Q'), (10, 'Q'), (10, 'Return')],
      [(0, 'Строка    80')], absent=[(None, 'The quick')], files={'A.TXT': LINES}, wait=150),
    # Поиск через куски по 8 записей и с совпадением первого знака без
    # остального («0»), «ab» в «aab» не находится (без отката, как CO)
    S('view-find2', [(0, '3'), (120, 'Right Alt'), (50, '0'), (30, '9'), (30, '1'), (30, '3'), (30, 'space'),
                     (30, 'T'), (30, 'Return')],
      [(0, 'Строка   913'), (1, '0913 The quick')], files={'A.TXT': LONG}, wait=1100),
    S('view-aab', [(0, '3'), (120, 'Right Alt'), (50, 'A'), (30, 'B'), (30, 'Return')],
      [(0, 'Строка    31')], files={'A.TXT': b'\r\n'.join(b'AAB' if i == 25 else b'l%d' % i
                                                    for i in range(1, 31)) + b'\r\n\x1a'}, wait=150),
    S('view-find', [(0, '3'), (120, 'Right Alt'), (30, 'Z'), (10, 'Z'), (10, 'Return'),
                    (80, 'Escape'), (60, '3'), (120, 'Return')],
      [(0, 'Строка    30'), (1, 'line 30 ZZ')],
      files={'A.TXT': b'\r\n'.join(b'line %d' % i if i != 30 else b'line 30 ZZ'
                                   for i in range(1, 40)) + b'\r\n\x1a'},
      wait=120),
    S('view-wide', [(0, '3'), (120, 'F7')], [(0, 'A.TXT'), (1, '001 The quick brown fox jumps over lazy dog')],
      files={'A.TXT': LINES}, wait=120),
    # F5 - hex: адрес, 16 байт, знаки у правого края; СТР - к адресу; ПС - поиск
    # Ф2 в просмотре: наборы и «7 бит» (старший разряд долой, был СС+3 у CO);
    # включён - пункт «8 бит», просмотр с начала
    S('view-7bit', [(0, '3'), (120, 'F2'), (40, 'Right'), (20, 'Return')], [(1, 'ABCDEF 001 The quick')],
      files={'A.TXT': b'ABC' + bytes(c | 0x80 for c in b'DEF') + b' ' + LINES}, wait=100),
    S('view-7bitm', [(0, '3'), (120, 'F2'), (40, 'Right'), (20, 'Return'), (100, 'F2')], [(23, '8 бит')],
      absent=[(23, '7 бит')], files={'A.TXT': LINES}, wait=40),
    S('view-8bit', [(0, '3'), (120, 'F2')], [(23, 'R/L'), (23, 'K-8'), (23, '7 бит')], absent=[(1, 'ABCDEF')],
      files={'A.TXT': b'ABC' + bytes(c | 0x80 for c in b'DEF') + b' ' + LINES}, wait=40),
    S('view-hex', [(0, '3'), (120, 'F5')],
      [(0, 'Адрес 00000  Длина 00400'), (1, '00000     00 01 02 03 04 05 06 07  08'),
       (3, '00020     20 21 22 23 24 25 26 27  28'), (3, '2F       !"#$%&\'()*+,-./'), (24, 'F5Текст'), (24, 'CTPАдрес')],
      files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    S('view-hex-wide', [(0, '3'), (120, 'F5'), (100, 'F7')],
      [(1, '00000     00 01 02 03 04 05 06 07  08 09 0A 0B 0C 0D 0E 0F'), (5, '00040     40 41 42 43'), (5, '4F      @ABCDEFGHIJKLMNO')],
      files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    S('view-hex-addr', [(0, '3'), (120, 'F5'), (100, 'F8'), (60, '1'), (20, '2'), (20, 'A'), (20, 'Return')],
      [(0, 'Адрес 00120'), (1, '00120     20 21 22 23')], files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    S('view-hex-find', [(0, '3'), (120, 'F5'), (100, 'Right Alt'), (40, 'K'), (20, 'L'), (20, 'Return'),
                        (150, 'Return')],
      [(0, 'Адрес 00140'), (1, '00140     40 41 42 43')], files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    S('view-hex-find1', [(0, '3'), (120, 'F5'), (100, 'Right Alt'), (40, 'K'), (20, 'L'), (20, 'Return')],
      [(0, 'Адрес 00040')], files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    # большой файл: куски по 1 КБ, адрес за 64 КБ, поиск через границу куска
    S('view-hex-big', [(0, '3'), (120, 'F5'), (100, 'F8'), (60, '1'), (20, '0'), (20, 'A'), (20, '0'), (20, '0'),
                       (20, 'Return')],
      [(0, 'Адрес 10A00  Длина 11000'), (1, '10A00     0A 0A 0A 0A 0A 0A 0A 0A  0A')],
      files={'A.BIN': bytes((i >> 8) & 0xFF for i in range(0x11000))}, wait=200,
      os_=('t72',)),                    # 68 КБ и RDS.COM на стендовом C: не влезают
    S('view-hex-bigf', [(0, '3'), (120, 'F5'), (100, 'Right Alt'), (40, 'Q'), (20, 'Z'), (20, 'Return')],
      [(0, 'Адрес 08FF0'), (1, '08FF0     8F 8F 8F 8F 8F 8F 8F 8F  8F 8F 8F 8F 8F 8F 8F 51'), (2, '09000     5A 90')],
      files={'A.BIN': bytes(0x51 if i == 0x8FFF else 0x5A if i == 0x9000 else (i >> 8) & 0xFF
                            for i in range(0xA000))}, wait=600),
    S('view-hex-end', [(0, '3'), (120, 'F5')] + [(60, 'Down')] * 8,
      [(0, 'Адрес 003F0'), (1, '003F0     F0 F1 F2 F3 F4 F5 F6 F7  F8 F9 FA FB FC FD FE FF')], absent=[(2, '00400')],
      files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    S('view-hex-back', [(0, '3'), (120, 'Down'), (100, 'F5'), (100, 'F5')],
      [(0, 'Строка    22'), (1, '022 The quick'), (24, 'F5Hex')], files={'A.TXT': LINES}, wait=150),
    # «4» - свой редактор: шапка, текст, курсор; F2 пишет, просмотр видит правку
    S('edit-open', [(0, '4')],
      [(0, 'Правка  C:A.TXT'), (0, 'Строка     1  Колонка   1'), (1, '001 The quick'), (22, '022 The quick'),
       (24, 'F2Запись')], files={'A.TXT': LINES}, wait=150),
    S('edit-type', [(0, '4'), (150, 'X'), (20, 'Y'), (20, 'F2'), (200, '3')],
      [(1, 'XY001 The quick'), (2, '002 The quick')], files={'A.TXT': LINES}, out={'C:0:A.TXT': b'XY' + LINES},
      wait=150),
    S('edit-enter', [(0, '4'), (150, 'Down'), (20, 'Down'), (20, 'Return'), (20, 'F2'), (200, '3')],
      [(1, '001 The'), (2, '002 The'), (4, '003 The')], absent=[(3, 'The')], files={'A.TXT': LINES},
      out={'C:0:A.TXT': b'\r\n'.join(LINES.split(b'\r\n')[:2] + [b''] + LINES.split(b'\r\n')[2:])}, wait=150),
    S('edit-join', [(0, '4'), (150, 'Down'), (20, 'Backspace')],
      [(0, 'Строка     1  Колонка  44  *'), (1, 'lazy dog002 The quick'), (2, '003 The')],
      files={'A.TXT': LINES}, wait=60),
    S('edit-dline', [(0, '4'), (150, 'F3'), (40, 'F2'), (200, '3')],     # строки ниже выводятся ~25 кадров
      [(1, '002 The quick')], files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES.split(b'\r\n', 1)[1]}, wait=150),
    S('edit-del', [(0, '4'), (150, ss('Backspace')), (20, ss('Backspace')), (20, 'Right'), (20, 'Up'), (20, 'Down')],
      [(0, 'Строка     2  Колонка   2'), (1, '1 The quick')], files={'A.TXT': LINES}, wait=60),
    # F5 - hex-правка (накладка просмотра) на месте курсора, F5 там - назад
    S('hex-open', [(0, '4'), (150, 'Down'), (20, 'Down'), (20, 'Right'), (20, 'Right'), (20, 'Right'), (20, 'F5')],
      [(0, ' Hex  '), (0, 'Адрес 0005D'), (1, '00010     6F 77 6E 20'), (24, 'F2Запись'), (24, 'ТАБЗнаки')],
      files={'A.TXT': LINES}, wait=150),
    S('hex-back', [(0, '4'), (150, 'F5'), (150, 'Down'), (20, 'Right'), (20, 'Right'), (20, 'F5')],
      [(0, 'Строка     1  Колонка  18'), (1, '001 The quick')], absent=[(0, 'hex')],
      files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES}, wait=200),
    # цифры - в тетради, F2 - на место; назад в правку - курсор за байтом
    S('hex-type', [(0, '4'), (150, 'F5'), (150, '4'), (20, '1'), (20, 'Right'), (20, '2'), (20, 'F2'),
                   (100, 'F5')],
      [(0, 'Строка     1  Колонка   3'), (1, 'A21 The quick')], absent=[(0, 'hex')],
      files={'A.TXT': LINES}, out={'C:0:A.TXT': b'A2' + LINES[2:]}, wait=200),
    # ТАБ - знаки; АР2 с правками - вопрос, N - остаёмся, F2, АР2 - к панелям
    S('hex-char', [(0, '4'), (150, 'F5'), (150, 'Tab'), (20, 'Z'), (20, 'Y'), (20, 'Escape'), (40, 'N'),
                   (20, 'F2'), (100, 'Escape'), (100, '3')],
      [(1, 'ZY1 The quick')], absent=[(None, 'hex')],
      files={'A.TXT': LINES}, out={'C:0:A.TXT': b'ZY' + LINES[2:]}, wait=150),
    # АР2, Y - правки долой
    S('hex-quit', [(0, '4'), (150, 'F5'), (150, '4'), (20, '1'), (20, 'Escape'), (40, 'Y'), (100, '3')],
      [(1, '001 The quick')], files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES}, wait=150),
    # правка не записана: F5 - вопрос, Y - запись, потом hex на месте курсора
    S('hex-save', [(0, '4'), (150, 'X'), (20, 'F5'), (40, 'Y')],
      [(0, ' Hex  '), (0, 'Адрес 00001'), (1, '00000     58 30 30 31')],
      files={'A.TXT': LINES}, out={'C:0:A.TXT': b'X' + LINES}, wait=300),
    # правки в 12 записях подряд по страницам (F4 - курсор на 336 байт), запись F2
    S('hex-many', [(0, '4'), (150, 'F5'), (150, '4'), (10, '1')] +
      sum([[(10, 'F4'), (80, '4'), (20, chr(0x32 + i % 8))] for i in range(11)], []) +
      [(20, 'F2'), (200, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': MID}, out={'C:0:A.TXT': hexmany(MID, 12)}, wait=200),
    # цифры через 3 кадра - ни одна не теряется
    S('hex-fast', [(0, '4'), (150, 'F5'), (150, '4')] + [(3, c) for c in '1424344454647'] + [(20, 'F2'), (200, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': LINES}, out={'C:0:A.TXT': b'ABCDEFG' + LINES[7:]}, wait=200),
    # хранилище правок - 86 записей: 87-я - «Много правок», F2 пишет 86, потом и 87-ю
    S('hex-full', [(0, '4'), (150, 'F5'), (150, 'F1')] + sum([hexat(k * 128, '41') for k in range(87)], []) +
      [(60, 'F2')] + hexat(86 * 128, '41') + [(60, 'F2'), (100, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': MID},
      out={'C:0:A.TXT': bytes(0x41 if i % 128 == 0 and i < 87 * 128 else c for i, c in enumerate(MID))}, wait=200),
    S('hex-fullm', [(0, '4'), (150, 'F5'), (150, 'F1')] + sum([hexat(k * 128, '41') for k in range(87)], []),
      [(23, 'Много правок: запиши (F2)'), (0, '*')], files={'A.TXT': MID}, os_=('t72',), wait=20),
    # далеко: конец 27 КБ (СТР), hex там, назад - строка 601
    S('hex-far', [(0, '4'), (150, 'F8'), (150, 'F5'), (200, 'F5')],
      [(0, 'Строка   601  Колонка   1')], files={'A.TXT': MID}, out={'C:0:A.TXT': MID}, wait=600),
    S('hex-far2', [(0, '4'), (150, 'F8'), (150, 'F5')],
      [(0, 'Адрес 06BD0')], files={'A.TXT': MID}, wait=300),
    # щелчок по знаку 3 второй строки окна - курсор туда (адрес 13h)
    S('hex-click', [(0, '4'), (150, 'F5'), (150, 'm:100:100:0'), (20, 'm:419:230:0'), (0, 'm:419:230:1'),
                    (0, 'm:419:230:0'), (10, 'm:400:200:0')],
      [(0, 'Адрес 00013')], files={'A.TXT': LINES}, wait=80),
    S('edit-esc', [(0, '4'), (150, 'X'), (20, 'Escape'), (40, 'N')],
      [(0, 'Правка'), (1, 'X001 The')], files={'A.TXT': LINES}, wait=60),
    S('edit-esc2', [(0, '4'), (150, 'X'), (20, 'Escape'), (40, 'Y'), (150, '3')],
      [(1, '001 The quick')], absent=[(0, 'Правка')], files={'A.TXT': LINES}, wait=150),
    S('edit-end', [(0, '4'), (150, 'F8')],
      [(0, 'Строка    80  Колонка   1'), (21, '079 The quick')], files={'A.TXT': LINES}, wait=60),
    S('edit-col', [(0, '4'), (150, 'F8'), (20, 'Up'), (20, 'Right Alt'), (20, 'Up'), (20, 'F7'), (20, 'Right Alt')],
      [(0, 'Строка     1  Колонка  44')], files={'A.TXT': LINES}, wait=60),
    # мышь в редакторе: левая - курсор в клетку (за концом строки - в конец), правая - ничего
    S('edit-click', [(0, '4'), (130, 'm:100:100:0'), (20, 'm:47:150:0'), (0, 'm:47:150:1'), (0, 'm:47:150:0'), (10, 'm:400:20:0'), (20, 'Q')],
      [(10, '010 TQhe quick')], files={'A.TXT': LINES}, wait=60),
    # мышь осталась на клетке курсора: курсор виден (указатель там не рисуется,
    # иначе два негатива гасят друг друга); глазом - клетка (10,5) негативом
    S('edit-click-stay', [(0, '4'), (130, 'm:100:100:0'), (20, 'm:47:150:0'), (0, 'm:47:150:1'), (0, 'm:47:150:0')],
      [(0, 'Строка    10  Колонка   6'), (10, '010 The quick')], files={'A.TXT': LINES}, wait=60,
      blit=[(0, 'Строка    10  Колонка   6')]),   # с платой стрелка - в кадре, поверх строки
    # щелчок по подписи нижней строки - её клавиша: редактор F3 (колонка 21),
    # просмотр F5 (колонка 37), в hex - АР2 (колонка 75); мышь потом - прочь
    S('edit-mbar', [(0, '4'), (130, 'm:100:100:0'), (20, 'm:143:10:0'), (0, 'm:143:10:1'), (0, 'm:143:10:0'),
                    (10, 'm:400:200:0')],
      [(1, '002 The quick'), (0, 'Строка     1')], files={'A.TXT': LINES}, wait=60),
    # подписи «Hex» (колонка 39), «СС+ЗБУдЗн» (60) правки, «F5Текст» hex (28)
    S('edit-mhex', [(0, '4'), (130, 'm:100:100:0'), (20, 'm:251:10:0'), (0, 'm:251:10:1'), (0, 'm:251:10:0'),
                    (10, 'm:400:200:0')],
      [(0, ' Hex  '), (0, 'Адрес 00000')], files={'A.TXT': LINES}, wait=120),
    S('edit-mdel', [(0, '4'), (130, 'm:100:100:0'), (20, 'm:377:10:0'), (0, 'm:377:10:1'), (0, 'm:377:10:0'),
                    (10, 'm:400:200:0')],
      [(1, '01 The quick'), (0, 'Строка     1')], files={'A.TXT': LINES}, wait=60),
    S('hex-mbar', [(0, '4'), (130, 'F5'), (150, 'm:100:100:0'), (20, 'm:185:10:0'), (0, 'm:185:10:1'),
                   (0, 'm:185:10:0'), (10, 'm:400:200:0')],
      [(0, 'Правка'), (0, 'Строка     1  Колонка   1')], files={'A.TXT': LINES}, wait=150),
    S('view-mbar', [(0, '3'), (130, 'm:100:100:0'), (20, 'm:239:10:0'), (0, 'm:239:10:1'), (0, 'm:239:10:0'),
                    (10, 'm:400:200:0')],
      [(24, 'F5Текст'), (1, '00000     ')], files={'A.TXT': LINES}, wait=80),
    S('view-mbar-x', [(0, '3'), (130, 'F5'), (60, 'm:100:100:0'), (20, 'm:467:10:0'), (0, 'm:467:10:1'),
                      (0, 'm:467:10:0'), (10, 'm:400:200:0')],
      [(24, '1Помощь')], absent=[(None, 'Адрес 00000')], files={'A.TXT': LINES}, wait=80),
    S('edit-click-up', [(0, '4'), (130, 'F8'), (20, 'm:17:230:0'), (0, 'm:17:230:1'), (0, 'm:17:230:0'), (10, 'm:400:20:0'), (20, 'Z')],
      [(2, 'Z060 The quick')], files={'A.TXT': LINES}, wait=60),
    S('edit-click-eol', [(0, '4'), (130, 'm:100:100:0'), (20, 'm:437:220:0'), (0, 'm:437:220:1'), (0, 'm:437:220:0'), (20, 'Z')],
      [(3, 'lazy dogZ'), (0, 'Строка     3  Колонка  45')], files={'A.TXT': LINES}, wait=60),
    S('edit-rclick', [(0, '4'), (130, 'm:100:100:0'), (20, 'm:47:200:0'), (0, 'm:47:200:2'), (0, 'm:47:200:0')],
      [(0, 'Правка  C:A.TXT'), (0, 'Строка     1  Колонка   1')], files={'A.TXT': LINES}, wait=60),
    # 44 КБ: окно 12 КБ, остальное - в FM.EDT; правка в конце, в начале и в середине
    S('edit-long', [(0, '4'), (300, 'F8'), (400, 'Z'), (20, 'F7'), (400, 'A'), (20, 'F2'), (600, '4'),
                    (300, 'F8')],
      [(0, 'Строка   601  Колонка   2'), (21, '0600 The quick'), (22, 'Z')], files={'A.TXT': MID}, wait=500),
    # прокрутка сдвигом видеопамяти: вниз за край, вверх за край, ВК и F3 внизу
    S('edit-scroll', [(0, '4')] + [(150 if i == 0 else 25, 'Down') for i in range(26)],
      [(0, 'Строка    27'), (1, '006 The quick'), (21, '026 The quick'), (22, '027 The quick')],
      files={'A.TXT': LINES}, wait=60),
    S('edit-scroll2', [(0, '4')] + [(150 if i == 0 else 25, 'Down') for i in range(26)]
      + [(25, 'Up') for i in range(26)],
      [(0, 'Строка     1'), (1, '001 The quick'), (2, '002 The quick'), (22, '022 The quick')],
      files={'A.TXT': LINES}, wait=60),
    S('edit-scroll3', [(0, '4')] + [(150 if i == 0 else 25, 'Down') for i in range(21)]
      + [(12, 'Return'), (30, 'Q'), (30, 'Up'), (20, 'F3')],
      [(0, 'Строка    22'), (1, '002 The quick'), (21, 'Q022 The quick'), (22, '023 The quick')],
      files={'A.TXT': LINES}, wait=60),
    S('edit-long2', [(0, '4'), (300, 'F8'), (300, 'F7'), (300, 'A'), (20, 'F2'), (600, '3')],
      [(1, 'A0001 The quick')], files={'A.TXT': MID[:18000] + b'\r\n\x1a'}, wait=200),
    # места на ИМЯ.$$$ нет (C: занят B.DAT): сообщение, правка продолжается, исходный цел
    S('edit-savefull', [(0, '4'), (300, 'F8'), (300, 'F7'), (300, 'A'), (20, 'F2')],
      [(23, 'Нет места - файл не записан'), (1, 'A0001 The')], files={'A.TXT': MID, 'B.DAT': FILL}, wait=2000, c_home=True),
    S('edit-savefull2', [(0, '4'), (300, 'F8'), (300, 'F7'), (300, 'A'), (20, 'F2'), (600, 'Escape'),
                         (60, 'Y'), (200, '3')],
      [(1, '0001 The quick')], absent=[(1, 'A0001')], files={'A.TXT': MID, 'B.DAT': FILL}, wait=200, c_home=True),
    S('edit-mid', [(0, '4'), (300, 'F4')] + [(60, 'F4')] * 14 + [(60, 'M'), (20, 'F2'), (600, '3'), (300, 'F8'),
                   (60, '3'), (20, '1'), (20, '6'), (20, 'Return')],
      [(1, 'M0316 The quick'), (2, '0317 The quick')], files={'A.TXT': MID[:20000] + b'\r\n\x1a'}, wait=600),
    # ↖ и СТР без чтения (ссылки на исходный): повторный СТР, правка посередине,
    # перевод строки - номер строки в конце из счёта 0Ah; запись - целиком
    S('edit-jump', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F8')],
      [(0, 'Строка   601  Колонка   1'), (21, '0600 The quick')], files={'A.TXT': MID}, wait=60),
    S('edit-jump2', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F4'), (60, 'F4'), (60, 'Q'), (20, 'Return'),
                     (20, 'F8'), (300, 'F7'), (300, 'F8')],
      [(0, 'Строка   602  Колонка   1  *'), (21, '0600 The quick')], files={'A.TXT': MID}, wait=300),
    S('edit-jump3', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F4'), (60, 'F4'), (60, 'Q'), (20, 'Return'),
                     (20, 'F8'), (300, 'Z'), (20, 'F7'), (300, 'F2'), (600, '4'), (200, 'F8')],
      [(0, 'Строка   602  Колонка   2'), (20, '0599 The quick'), (21, '0600 The quick'), (22, 'Z')],
      files={'A.TXT': MID}, wait=300),
    S('edit-jump4', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F4'), (60, 'F4'), (60, 'Q'), (20, 'Return'),
                     (20, 'F2'), (600, '4'), (200, 'F4'), (60, 'F4')],
      [(0, 'Строка    43'), (1, 'Q'), (2, '0043 The quick')], absent=[(1, 'The')], files={'A.TXT': MID400}, wait=100),
    # места на FM.EDT нет (C: занят B.DAT): сообщение, текст не теряется.
    # Нетронутые куски идут ссылками на исходный, в FM.EDT - только правленый
    # (только T-72: RDS на стенде с 13 КБ свободных и сама не грузится)
    S('edit-full', [(0, '4'), (400, 'F8'), (300, 'Z'), (20, 'F1'), (60, 'F1'), (60, 'F1'), (60, 'Z'), (20, 'F7')],
      [(23, 'FM.EDT: нет места')], files={'A.TXT': MID, 'B.DAT': FILL2}, wait=30, os_=('t72',),
      junk=True, c_home=True),                      # снимок - посреди вывода строк
    S('edit-full2', [(0, '4'), (400, 'F8'), (300, 'Z'), (20, 'F1'), (60, 'F1'), (60, 'F1'), (60, 'Z'), (20, 'F7'),
                     (100, 'F8')],
      [(0, 'Строка   601  Колонка   2'), (21, '0600 The quick'), (22, 'Z')],
      files={'A.TXT': MID, 'B.DAT': FILL2}, wait=300, os_=('t72',), c_home=True),
    # MEDIT - на СС+4 (с дискеты A: стенда), «4» - свой редактор
    S('medit-ss4', [(0, ss('4'))], [(1, '~~~~~')], absent=[(0, 'Правка'), (0, 'Диск')],
      files={'A.TXT': LINES}, junk=True, wait=300, os_=('t72',)),   # под RDS снимок пуст: не разобрано
    # пустой файл: правка с нуля
    S('edit-empty', [(0, '4'), (150, 'H'), (20, 'I'), (20, 'Return'), (20, 'F2'), (200, '3')],
      [(1, 'HI')], files={'A.TXT': b''}, out={'C:0:A.TXT': b'HI\r\n'}, wait=150),
    # строка длиннее экрана: окно уезжает вправо за курсором
    S('edit-wide', [(0, '4'), (150, 'Right Alt')], [(0, 'Колонка 121'), (1, 'xyz')],
      files={'A.TXT': b'a' * 117 + b'xyz\r\n\x1a'}, wait=60),
    # мышь в редакторе: левый щелчок - курсор в клетку, а не ВК (строки целы)
    S('edit-mouse', [(0, '4'), (150, 'm:46:220:0'), (0, 'm:46:220:1'), (0, 'm:46:220:0')],
      [(0, 'Строка     3  Колонка   6'), (1, '001 The quick'), (2, '002 The quick'), (3, '003 The quick')],
      absent=[(0, '*')], files={'A.TXT': LINES}, junk=True, wait=60,
      blit=[(0, 'Строка     3  Колонка   6'), (1, '001 The quick'), (2, '002 The quick')]),
    S('drives', [(0, '7')], [(23, '"A"'), (23, '"B"'), (23, '"C"')], absent=[(23, '"D"')], c_home=True),
    # C: -> D: -> C: (быстрая запись на D:, быстрое чтение с D:), три экстента:
    # копия на D:, правая панель на D:, C:A.TXT стереть, D:A.TXT -> C:, СТР 900
    S('copy-dd', [(0, '5'), (100, 'D'), (40, 'Return'), (400, 'Tab'), (40, '7'), (60, 'Right'),
                  (30, 'Right'), (30, 'Right'), (40, 'Return'), (150, 'Tab'), (40, '8'), (60, 'Left'),
                  (40, 'Return'), (150, 'Tab'), (40, '5'), (100, 'C'), (40, 'Return'), (400, 'Tab'),
                  (40, '3'), (150, 'F8'), (60, '9'), (20, '0'), (20, '0'), (20, 'Return')],
      [(1, '0900 The quick'), (20, '0919 The quick')], files={'A.TXT': LONG}, kd2=True, wait=800),
    # Ровно 16 КБ (экстент полон, следующего нет) C: -> D: без дисковода: ф.15
    # на несуществующий экстент T-72 искала бы на A: - ошибка диска
    S('copy-16k', [(0, '5'), (100, 'D'), (40, 'Return'), (400, 'Tab'), (40, '7'), (60, 'Right'),
                   (30, 'Right'), (30, 'Right'), (40, 'Return'), (150, '3'), (150, 'F8'), (60, '3'), (20, '4'), (20, '8'), (20, 'Return')],
      [(1, '0348 The quick brown fox ju'), (2, '')], absent=[(None, 'Ошибка'), (None, 'БСВВ')],
      files={'A.TXT': LONG[:16384]}, kd2=True, os_=('t72',), rom='os-t72k.rom', wait=800),
    # FM только на дискете A:, запуск с A: - ставит себя на C: и работает оттуда
    S('install', [], [(23, 'A>'), (24, '1Помощь')], c=False, on_a=True, wait=500),
    # «A:FM» при текущем C: (INITIAL.SUB дискеты поставки): FM.OVL - на диске
    # из команды, как у CO (3E98), а не на текущем
    S('install-ac', [], [(0, 'Диск  C'), (23, 'A>'), (24, '1Помощь')], absent=[(None, 'FM.OVL')],
      c=False, on_a=True, d_cmd=True, wait=500),
    # FM.ZGR на A: - вслед за FM на C: переезжают файлы списка (как CO.ZGR):
    # строчные буквы и пробелы - ничего, нет на A: - мимо, после «.» - конец
    S('install-zgr', [(800, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'Диск  C'), (None, 'ZA1      COM'), (None, 'ZB2      COM')],
      absent=[(None, 'XYZ      COM'), (None, 'Диск  A')], c=False, on_a=True,
      files={'FM.ZGR': b'ZA1.COM\r\n\r\n  zb2.com\r\nNONE.COM\r\n.\r\nXYZ.COM\r\n\x1a',
             'ZA1.COM': b'S' * 300, 'ZB2.COM': b'K' * 3000}, afiles={'XYZ.COM': (0, b'X' * 200)}, wait=150),
    # файл списка не влез на C: - его долой, остальной список мимо, FM работает
    S('install-zgr-full', [(1500, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'Диск  C'), (None, 'ZA1      COM'), (24, '1Помощь')],
      absent=[(None, 'ZB2      COM'), (None, 'ZC3      COM')], c=False, on_a=True,
      files={'FM.ZGR': b'ZA1.COM\r\nZB2.COM\r\nZC3.COM\r\n\x1a',
             'ZA1.COM': b'S' * 300, 'ZB2.COM': bytes(100 * 1024), 'ZC3.COM': b'C' * 300}, wait=150,
      os_=('rds',)),                    # T-72 на полном диске пишет молча, без ошибки
    # D: не размечен (случайные байты): FM с A: ставится на C:, D: не трогает
    S('install-dj', [], [(23, 'A>'), (24, '1Помощь')], absent=[(None, 'D:FM')], c=False, on_a=True,
      kd2='junk', wait=500),
    # «FM D:» с A: - FM ставит себя на D: (и FM.MNU, которого там нет), дом D:
    S('install-d', [(450, '7'), (60, 'Right'), (30, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'Диск  D'), (None, 'FM       OVL'), (None, 'FM       MNU'), (None, 'FM       SWP')],
      c=False, on_a=True, kd2=True, args='D:', afiles={'FM.MNU': (0, b'0) X\r\n\x1a')}, wait=150, c_home=True),
    # «FM D:» с C:, где FM уже стоит, - копия на D:
    S('install-cd', [(300, '7'), (60, 'Right'), (30, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'Диск  D'), (None, 'FM       OVL'), (None, 'FM       SWP')], c=False, kd2=True, args='D:', wait=150),
    # «FM /N» с платой: блиттер есть, но FM рисует процессором (снимок телевизора)
    S('noblit', [], [(0, 'Диск  C'), (0, 'Диск  A'), (24, '1Помощь')], c=False, args='/N', vblit=True),
    # /N переживает перезапуск после команды (хвост 0080h тогда чужой)
    S('noblit-run', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, 'F3')], [(23, '>DIR'), (24, '1Помощь')],
      c=False, args='/N', vblit=True, wait=60),
    # дом D: из параметра переживает перезапуск: FM.SWP пишется на D:, C: пуст от FM
    S('install-d-run', [(300, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, '7'), (60, 'Right'), (30, 'Right'),
                        (30, 'Right'), (40, 'Return')],
      [(0, 'Диск  D'), (None, 'FM       SWP')], c=False, on_a=True, kd2=True, args='D:', wait=150, c_home=True),
    # выход «0» и снова FM: C:FM.COM системный - T-72 должна его найти
    S('rerun', [(0, '0'), (40, 'Y'), (150, 'F'), (20, 'M'), (20, 'Return')], [(24, '1Помощь')],
      os_=('t72',), wait=400),
    S('rerun-a', [(0, '0'), (40, 'Y'), (150, 'F'), (20, 'M'), (20, 'Return')], [(24, '1Помощь')],
      os_=('t72',), c=False, on_a=True, wait=500),
    # экран T-72 прокручен (сдвиг не FFh) - FM ставит свой, шапка в строке 0
    S('rerun-scr', [(0, '0'), (40, 'Y'), (150, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'),
                    (120, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (120, 'F'), (20, 'M'), (20, 'Return')],
      [(0, 'Диск  C'), (24, '1Помощь')], os_=('t72',), wait=500),
    S('rerun-hx', [(0, '0'), (40, 'Y'), (150, 'F'), (20, 'M'), (20, 'Return')], [(24, '1Помощь')],
      os_=('t72',), rom='os-t72hx.rom', wait=400),
    # команда с активной A: - RDS после своего CCP читал C: с дискеты A:
    S('ret-a', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return')], [(23, 'A>'), (0, 'Диск  C')],
      absent=[(None, '. user 1 dir'), (0, 'Файлов   4')], c=False, wait=900),
    # команда у пользователя 1: T-72 читала 0004h (10h) как диск «Q:» и висла
    S('ret-user', [(0, 'Return'), (150, 'D'), (20, 'I'), (20, 'R'), (20, 'Return')],
      [(23, '1A>'), (3, 'U1       TXT')], absent=[(None, 'Ошибка')], c=False, wait=900,
      afiles={'U1.TXT': (1, b'x' * 300)}),
    # СС+5 в самого себя (тот же диск, пользователь, имя) - файл цел
    S('copy-self', [(0, ss('5')), (60, 'A'), (10, '.'), (10, 'T'), (10, 'X'), (10, 'T'), (10, 'Return'),
                    (60, 'C'), (40, 'Return'), (250, '3')],
      [(1, '001 The quick')], files={'A.TXT': LINES}, wait=150),
    # «0» без дисковода (ПЗУ k): FM.SCR нет - гашение, без ошибки диска на A:
    # без дисководов и дискет НЖМД (ПЗУ без НГМД): «3» во втором наборе пустая,
    # СС+3 - «Дисководов нет»
    S('nofdd-ss3', [(0, 'Escape'), (40, ss('3'))], [(23, 'Дисководов нет'), (24, ' 3       4Medit'), (24, ' 7       8')],
      os_=('t72',), rom='os-t72k.rom', c=False, wait=60),
    # приёмник копии - диск, которого нет (D: без второго КД, B: без дисководов): копии нет
    S('copy-nod', [(0, ss('5')), (60, 'X'), (10, 'Return'), (60, 'D')], [(0, 'Диск  C')],
      absent=[(None, 'X        TXT'), (23, '=>')], files={'A.TXT': LINES}, wait=150, c_home=True),
    S('copy-nob', [(0, ss('5')), (60, 'X'), (10, 'Return'), (60, 'B')], [(0, 'Диск  C')],
      absent=[(None, 'X        TXT'), (23, '=>')], files={'A.TXT': LINES}, os_=('t72',), rom='os-t72k.rom', wait=150),
    S('blank-nofdd', [(0, '0')], [], absent=[(None, 'Ошибка'), (None, 'Диск')], os_=('t72',),
      rom='os-t72k.rom', c=False, wait=100),
    # Р/Л как у CO под T-72: 0Fh/0Eh рисуются (✱ ♫) и занимают место, регистр
    # переходит на следующую строку, в латинице C0-FF -> 40-7F
    S('view-rl', [(0, '3'), (150, 'F2'), (50, 'Left'), (20, 'Left'), (20, 'Left'), (20, 'Return')],
      [(1, '1 ·LAT'), (2, 'abc ABC'), (3, 'ABC · '), (3, 'БЦ'), (4, '·ABC')],
      blit=[(1, '1 *LAT'), (2, 'abc ABC'), (3, 'ABC ∙ '), (3, 'БЦ'), (4, '*ABC')],
      files={'A.TXT': b'line1 \x0fLAT\r\nabc ABC\r\n\xc1\xc2\xc3 \x0e abc\r\n\x0f\xc1\xc2\xc3\r\n\x1a'}, wait=150),
    # Ф2 в панелях: набранная команда остаётся (CO 27F5)
    S('f2-cmd', [(0, 'A'), (20, 'B'), (20, 'C'), (40, 'F2'), (80, 'Left'), (40, 'Return')],
      [(23, 'C>ABC')], wait=80),
    # «@TAPE», «@PRINT» в FM.MNU - запись на магнитофон и печать (были СС+6, СС+7 без НЖМД)
    S('menu-tape', [(0, '2'), (150, 'T')], [(23, 'По типу  С указанием')],
      files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()}, wait=100),
    S('menu-print', [(0, '2'), (150, 'P')], [(23, 'Прямой_вывод')],
      files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()}, wait=100),
    S('menu-tape-esc', [(0, '2'), (150, 'T'), (60, 'Escape')], [(0, 'Диск  A'), (24, '1Помощь')],
      absent=[(0, 'Меню пользователя')], files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()},
      junk=True, wait=60),
    S('menu-sid', [(0, '2'), (150, '9')], [(1, '~~~~~')], absent=[(0, 'Диск'), (0, 'Меню')], junk=True, os_=('t72',),
      files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()}, wait=300),
    S('menu-f1', [(0, '2'), (150, 'F1'), (150, 'F1')],
      [(0, 'Меню пользователя'), (2, 'E) Эхо')], absent=[(None, 'FM.BAT'), (None, 'FM      BAT'), (None, '?')],
      files={'FM.MNU': 'E) Эхо\r\nECHO !.!\r\n0) Возврат\r\n\x1a'.encode('koi8-r')}, wait=150),
    # вложенные меню: раздел [ИМЯ] в FM.MNU, нет - файл ИМЯ.MNU, «0» - выше
    S('menu-sec', [(0, '2'), (150, 'G')], [(0, 'Меню / ГРАФИКА'), (2, 'P) Просмотр картинок'), (3, 'V) Еще глубже')],
      absent=[(None, 'S) Файлом')], files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')}, wait=100),
    S('menu-deep', [(0, '2'), (150, 'G'), (100, 'V'), (100, '0')],
      [(0, 'Меню / ГРАФИКА'), (2, 'P) Просмотр картинок')], files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')},
      wait=100),
    S('menu-back', [(0, '2'), (150, 'G'), (100, 'V'), (100, '0'), (100, 'Escape')],
      [(0, 'Меню пользователя'), (2, 'G) Графика'), (3, 'S) Файлом')], files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')},
      wait=100),
    S('menu-file', [(0, '2'), (150, 'S')], [(0, 'Меню / SUB'), (2, 'D) Каталог')],
      files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r'),
             'SUB.MNU': 'D) Каталог\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r')}, wait=150),
    S('menu-file-back', [(0, '2'), (150, 'S'), (150, '0')], [(0, 'Меню пользователя'), (4, 'N) Нет')],
      files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r'),
             'SUB.MNU': 'D) Каталог\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r')}, wait=150),
    S('menu-f2', [(0, '2'), (150, 'G'), (100, 'F2'), (100, 'F2')], [(0, 'Меню / ГРАФИКА'), (2, 'P) Просмотр картинок'), (3, 'V) Еще глубже')],
      absent=[(None, 'S) Файлом')], files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')}, wait=100),
    S('menu-nf', [(0, '2'), (150, 'N')], [(23, 'NOPE'), (23, 'MNU не найден'), (0, 'Меню пользователя')],
      files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')}, wait=150),
    # история: команда, возврат, Ф3 - она же в строке (HIST в окне КД, подкачка)
    S('hist', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, 'F3')], [(23, '>DIR')],
      c=False, wait=60),
    # Ф3 по пустой истории: строка пуста - «3» снова просмотр, не знак в строку
    S('hist-empty', [(0, 'F3'), (40, '3')], [(0, 'Просмотр  C:A.TXT'), (1, '001 The quick')],
      files={'A.TXT': LINES}, wait=120),
    S('hist-2', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, 'E'), (20, 'R'), (20, 'A'),
                 (20, 'space'), (20, 'Q'), (20, 'period'), (20, 'Q'), (20, 'Return'), (900, 'F3'), (40, 'F3')],
      [(23, '>DIR')], absent=[(23, 'ERA')], c=False, wait=60),
    # пакет меню: две команды - FM.BAT на доме FM, после него FM снова
    S('menu-batch', [(0, '2'), (150, 'E')], [(24, '1Помощь'), (0, 'Диск  C')], absent=[(None, 'FM       BAT')], c_home=True,
      files={'FM.MNU': ('E) Пакет\r\nDIR\r\nT72:E C:FM.BAT\r\nRDS:ERA C:FM.BAT\r\nC:FM\r\n'
                        '0) Возврат\r\n\x1a').encode('koi8-r')}, wait=1500),
    # дом FM - D:: на C: ничего не ставится, перезапуск, история, помощь, копия
    S('d-menu-batch', [(0, '2'), (150, 'E')], [(24, '1Помощь'), (0, 'Диск  C')], absent=[(None, 'FM       BAT')],
      on_d=True, files={'FM.MNU': ('E) Пакет\r\nDIR\r\nT72:E D:FM.BAT\r\nRDS:ERA D:FM.BAT\r\nD:FM\r\n'
                                  '0) Возврат\r\n\x1a').encode('koi8-r')}, wait=1500),
    # «D:FM» с C:, на C: FM нет: дом D: (RDS - по ФУБ загрузки 004Ch)
    S('d-cmd', [(0, '1')], [(24, 'F1Строк'), (1, 'Клавиши управления помощью')],
      absent=[(None, 'не найден')], on_d=True, d_cmd=True, wait=150),
    S('d-start', [], [(0, 'Диск  C'), (24, '1Помощь')], absent=[(None, 'FM       OVL')],
      c=False, on_d=True),
    S('d-hist', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, 'F3')], [(23, '>DIR')],
      absent=[(None, 'FM       OVL')], c=False, on_d=True, wait=60),
    S('d-help', [(0, '1')], [(24, 'F1Строк'), (1, 'Клавиши управления помощью')], on_d=True, wait=120),
    S('d-copy', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A Файлов  33 '), (2, '║║A        TXT')],
      files={'A.TXT': LINES}, on_d=True, wait=250),
    S('drives-d', [(0, '7')], [(23, '"A"  "B"  "C"  "D"')], kd2=True),
    # «5» на D: - буква приёмника, ВК; правая панель - на D: (с «A» три шага),
    # «3» - копия читается
    S('copy-d', [(0, '5'), (100, 'D'), (40, 'Return'), (250, 'Tab'), (40, '7'), (60, 'Right'),
                 (30, 'Right'), (30, 'Right'), (40, 'Return'), (150, '3')],
      [(0, 'Просмотр  D:A.TXT'), (1, '001 The quick'), (20, '020 The quick')],
      files={'A.TXT': LINES}, kd2=True, wait=150),
    S('free', [(0, ss('/'))], [(23, 'Байт')]),
    S('tab', [(0, 'Tab')], [(23, 'C>')], c=False),
    # «5»: приёмник, затем пользователь - два ВК
    S('copy', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A Файлов  33 '), (2, '║║A        TXT')],
      files={'A.TXT': LINES}, wait=250),
    S('rename', [(0, '6'), (60, 'Z'), (10, 'Return')], [(None, 'Z        TXT')],
      absent=[(None, 'A        TXT')], files={'A.TXT': LINES}, wait=120),
    # «8»: меню «Удалять  Выйти  Удалить "BAK"», курсор на «Выйти»
    S('delete-menu', [(0, '8')], [(23, 'Удалять  Выйти  Удалить "BAK"')]),
    S('delete', [(0, '8'), (60, 'Left'), (40, 'Return')], [],
      absent=[(None, 'A        TXT')], files={'A.TXT': LINES}, wait=120),
    # «8» на защищённом и системном: имя без признаков, отступы как у CO 153F/156D
    S('del-ro', [(0, ss('2')), (120, 'Left'), (40, 'Left'), (40, 'Return'), (120, '8'), (60, 'Left'),
                 (40, 'Return')], [(23, ' Файл A       TXT  Защищен    Удалять? (Y/N)')],
      files={'A.TXT': LINES}, wait=80),
    # файл с признаками «только чтение» и «системный»: буквы с признаком в
    # старшем разряде - знаки КОИ-8 (t, x - «т», «ь»), у CO так же (снимок CO)
    S('attr-panel', [(0, ss('2')), (120, 'Left'), (40, 'Left'), (40, 'Return'), (120, ss('2')),
                     (120, 'Left'), (40, 'Return'), (120, 'Down')], [(2, 'A        тьT')],
      files={'A.TXT': LINES}, os_=('t72',), wait=120),
    # «4» на файле только для чтения: отказ, файл цел
    S('ro-edit', [(0, ss('2')), (120, 'Left'), (40, 'Left'), (40, 'Return'), (120, '4'), (60, 'X')],
      [], absent=[(0, 'Правка')], files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES}, wait=100),
    S('del-sys', [(0, ss('2')), (120, 'Left'), (40, 'Return'), (120, '8'), (60, 'Left'),
                  (40, 'Return')], [(23, ' Файл  A       TXT  Системный  Удалять? (Y/N)')],
      files={'A.TXT': LINES}, wait=80),
    # СС+8: стёртый A.TXT - в списке удалённых, «можно»
    # сообщение в строке 23: первая клавиша (тут - стрелка) только стирает
    # его, как ошибки CO; вторая уже двигает курсор, Ф4 - имя под ним
    S('msg-clr', [(0, ss('8')), (120, 'Down'), (60, 'F4')], [(24, '1Помощь'), (23, 'C>C:A  ')],
      absent=[(23, 'Удаленных')], files={'A.TXT': b'x\x1a'}, c_home=True),
    S('msg-clr2', [(0, ss('8')), (120, 'Down'), (60, 'Down'), (60, 'F4')], [(24, '1Помощь')],
      absent=[(23, 'Удаленных'), (23, 'A.TXT')], files={'A.TXT': b'x\x1a'}, c_home=True),
    S('msg-stay', [(0, ss('8'))], [(23, 'Удаленных файлов нет')], c_home=True),
    S('undel-list', [(0, '8'), (60, 'Left'), (40, 'Return'), (120, ss('8'))],
      [(1, 'Удаленные файлы'), (2, 'A       .TXT'), (2, 'можно'), (23, 'ВК - вернуть файл')],
      files={'A.TXT': LINES}, wait=150),
    # ВК возвращает файл байт в байт, АР2 - панель с ним
    S('undel', [(0, '8'), (60, 'Left'), (40, 'Return'), (120, ss('8')), (250, 'Return'), (100, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES}, touch=('C:0:A.TXT',),
      wait=150),
    # файл на два экстента (21 КБ): все записи каталога - обратно, байт в байт
    S('undel-big', [(0, '8'), (60, 'Left'), (40, 'Return'), (250, ss('8')), (250, 'Return'), (100, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': (LINES + LINES2) * 3}, out={'C:0:A.TXT': (LINES + LINES2) * 3},
      touch=('C:0:A.TXT',), wait=150),
    # после возврата БДОС знает, что блоки заняты: копия A1.TXT не ложится на A.TXT
    S('undel-copy', [(0, '8'), (60, 'Left'), (40, 'Return'), (120, ss('8')), (250, 'Return'), (100, 'Escape'), (150, 'Down'),
                     (20, ss('5')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return')],
      [(None, 'X        TXT'), (None, 'A        TXT')], files={'A.TXT': LINES, 'A1.TXT': LINES2},
      out={'C:0:A.TXT': LINES, 'C:0:X.TXT': LINES2}, touch=('C:0:A.TXT',), wait=300),
    # стёрты A.TXT и A1.TXT, копия A2.TXT (7 КБ) легла на блоки обоих: оставшийся
    # в каталоге стёртый - «занят», ВК его не возвращает
    S('undel-busy', [(0, '8'), (60, 'Left'), (40, 'Return'), (250, '8'), (60, 'Left'), (40, 'Return'),
                     (250, ss('5')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'),
                     (300, ss('8')), (250, 'Return')],
      [(2, 'занят')], absent=[(None, 'вернули')],
      files={'A.TXT': LINES, 'A1.TXT': LINES2, 'A2.TXT': LINES + LINES2}, wait=150),
    # СС+5: имя копии, ВК, буква приёмника (сразу - пользователь), ВК
    S('copy-c', [(0, ss('5')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return')],
      [(None, 'X        TXT'), (None, 'A        TXT')],
      files={'A.TXT': LINES}, wait=250),
    # FM.SWP стёрт из панели, его блоки забрала копия - вход в просмотр пишет
    # экран в подкачку прямо в квазидиск: копия должна остаться целой (--fsck).
    # FM после удаления строит карты заново: FM.SWP - новый, ~80 кадров
    S('swp-del', [(0, 'Down')] + [(10, 'Down')] * 8 + [(30, '8'), (60, 'Left'), (40, 'Return'), (400, 'Home'),
                  (30, ss('5')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'), (250, '3'), (150, 'Escape')],
      [(None, 'X        TXT'), (None, 'FM       SWP')], files={'A.TXT': LONG[:20000]}, os_=('t72',), wait=150, c_home=True),
    S('swp-del', [(0, 'Down')] + [(10, 'Down')] * 10 + [(30, '8'), (60, 'Left'), (40, 'Return'), (400, 'Home'),
                  (30, ss('5')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'), (250, '3'), (150, 'Escape')],
      [(None, 'X        TXT'), (None, 'FM       SWP')], files={'A.TXT': LONG[:20000]}, os_=('rds',), wait=150, c_home=True),
    # FM.OVL стёрт: FM выходит в систему с «нет FM.OVL» (не читает накладки
    # из чужих блоков, --fsck); копии нет. Текст ОС ложится на панели - junk
    S('ovl-del', [(0, 'Down')] + [(10, 'Down')] * 7 + [(30, '8'), (60, 'Left'), (40, 'Return'), (300, 'Home'),
                  (30, ss('5')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'), (250, '3'), (150, 'Escape')],
      [(None, 'Kб.')], absent=[(None, 'X        TXT')], files={'A.TXT': LONG[:30000]}, junk=True,
      os_=('t72',), wait=150, c_home=True, noblit=True),
    S('ovl-del', [(0, 'Down')] + [(10, 'Down')] * 9 + [(30, '8'), (60, 'Left'), (40, 'Return'), (300, 'Home'),
                  (30, ss('5')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'), (250, '3'), (150, 'Escape')],
      [(None, 'Kб.')], absent=[(None, 'X        TXT')], files={'A.TXT': LONG[:20000]}, junk=True,
      os_=('rds',), wait=150, c_home=True, noblit=True),
    # копия на границах размеров: C: -> D: (прямо, стеком), C: -> A: (БДОС),
    # A: -> C:, D: -> C:; каждая копия - байт в байт (--fsck)
    S('cpsz-cd', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'D'), (40, 'Return')],
      [(0, 'Диск  C')], files=SZ, kd2=True, wait=700),
    S('cpsz-ca', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(0, 'Диск  C')], files=SZ, wait=1500),
    S('cpsz-ac', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(0, 'Диск  A')], c=False, afiles={k: (0, v) for k, v in SZ.items()}, wait=1500),
    # C: -> D:, стереть на C: (отметки после копии остаются), D: -> C:
    # (D: читается напрямую); на C: меняется только A0..A3 (strict)
    S('cpsz-dc', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'D'), (40, 'Return'),
                  (500, '8'), (60, 'Left'), (40, 'Return'),
                  (300, 'Tab'), (40, '7'), (60, 'Right'), (30, 'Right'), (30, 'Right'), (40, 'Return'),
                  (200, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(2, '║A0       DAT'), (5, '║A3       DAT')], files=SZ, kd2=True, strict=True, wait=700),
    # на C: места меньше файла: «Диск полный», недописанной копии нет (--fsck:
    # она была бы «не копией»), прочие файлы целы
    S('cp-full', [(0, 'Down'), (10, 'Down'), (10, 'Down'), (30, '5'), (100, 'Return'), (60, 'Return')],
      [(23, 'Диск полный')], c=False,
      files={'B.DAT': {'t72': _R.randbytes(80 * 1024), 'rds': _R.randbytes(42 * 1024)}},
      afiles={k: (0, v) for k, v in SZ.items()}, wait=600, c_home=True),
    # замена: на A: свой A.TXT, «Y» - на A: копия с C: байт в байт
    S('cp-over', [(0, '5'), (100, 'Return'), (60, 'Return'), (100, 'Y')],
      [(0, 'A Файлов  33 ')], files={'A.TXT': LINES}, afiles={'A.TXT': (0, LONG)}, wait=300),
    # дискета защищена от записи (v06x с V06X_FDD_WP=1): FM спрашивает ВГ93 до
    # записи и говорит сам; без этого T-72 печатает поверх экрана «Ошибка БСВВ
    # ... Игнорировать (Y/N)?» на каждый сектор. Дискета не меняется (strict)
    S('wp-copy', [(0, '5'), (100, 'Return'), (60, 'Return')],
      [(23, 'Дискета защищена от записи'), (0, 'A Файлов  32 ')], absent=[(None, 'БСВВ')],
      files={'A.TXT': LINES}, env={'V06X_FDD_WP': '1'}, strict=True, wait=150, noblit=True),
    S('wp-del', [(0, '8')], [(23, 'Дискета защищена от записи'), (2, '║A0       TXT')], absent=[(None, 'Удалять')],
      c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=100, noblit=True),
    S('wp-ren', [(0, '6')], [(23, 'Дискета защищена от записи')], absent=[(None, 'Новое имя')],
      c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=100, noblit=True),
    S('wp-edit', [(0, '4'), (150, 'X'), (20, 'F2')], [(23, 'Дискета защищена от записи'), (1, 'X001 The')],
      absent=[(None, 'БСВВ')], c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=150, noblit=True),
    S('wp-hex', [(0, '4'), (150, 'F5'), (150, '4'), (20, '1'), (20, 'F2')],
      [(23, 'Дискета защищена от записи'), (0, ' Hex  ')],
      absent=[(None, 'БСВВ')], c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=150, noblit=True),
    # дискета НЖМД на A: - не дисковод: пишется, хоть дисковод и защищён
    S('wp-hdd', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A Файлов   2')],
      files={'A0.TXT': LINES}, hdd=True, env={'V06X_FDD_WP': '1'}, wait=250),
    # без защиты - как всегда
    S('wp-none', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A Файлов  33 ')],
      absent=[(None, 'защищена')], files={'A.TXT': LINES}, wait=250),
    # второй набор без НЖМД: «7» (поиск на винчестере) пустая, СС+7 - «Винчестера нет»
    S('bar2', [(0, 'Escape')], [(24, '3КДиск'), (24, '6Текст'), (24, ' 7       8Восст.'), (24, '9Файл')], absent=[(24, 'Запись'), (24, 'Просм7'), (24, 'Печать')]),
    S('ss7-nohd', [(0, ss('7'))], [(23, 'Винчестера нет'), (0, 'Диск  C')]),
    # СС+9 - новый файл (было СС+8); СС+3, СС+6 - пока ничего
    S('ss9-new', [(0, ss('9'))], [(23, 'Имя нового файла')], files={'A.TXT': LINES}, wait=60),
    # СС+6 (поиск текста) и АР2 на вопросе - назад к панели, первый набор клавиш
    S('ss36', [(0, ss('6')), (60, 'Escape'), (60, 'Down')], [(0, 'Диск  C'), (24, '1Помощь')],
      absent=[(23, 'текст -'), (23, 'По типу')], files={'A.TXT': LINES}, junk=True, wait=60),
    S('sysprm', [(0, '9')], [(23, 'Р.копир.  Диск"B"  Сорт.  Экран  Р.DIR')]),
    # «Экран» без блиттера - три поля, как CO; умолчания - CO.PRM поставки
    S('screen', [(0, '9'), (60, 'Right'), (30, 'Return')], [(23, 'Фон 00  Символы 38  Пауза 0F')], c=False,
      blit=[(23, 'Панели C0  Рамки F8  Символы FF  Фон 00  Пауза 0F')]),
    # (SDL «;» и «=» - клавиши «;» и «-» Вектора)
    # «+» - отметить по маске (без точки - любое расширение), «/» - отметки
    # наоборот, «=» - отметить файлы, которые есть на другой панели
    S('k-plus', [(0, ss(';')), (60, 'B'), (10, 'Return')],
      [(2, '║A        TXT'), (None, '║B       ·DAT'), (None, '║B       ·TXT'), (22, '  2/  8 ')], files={'A.TXT': LINES, 'B.TXT': LINES, 'B.DAT': LINES}, wait=60),
    S('k-inv', [(0, ss(';')), (60, 'B'), (10, 'Return'), (60, '/')],
      [(2, '║A       ·TXT'), (None, '║B        DAT'), (None, '║B        TXT'), (None, '║CO      ·COM')], files={'A.TXT': LINES, 'B.TXT': LINES, 'B.DAT': LINES}, wait=60),
    S('k-eq', [(0, ss('='))], [(2, '║A        TXT'), (None, '║CO      ·COM'), (None, '║CO      ·EXT'), (None, '║CO       HDD')],
      files={'A.TXT': LINES, 'B.TXT': LINES, 'B.DAT': LINES}, wait=60),
    # «-» - снять все отметки
    S('k-unmark', [(0, ss(';')), (60, 'B'), (10, 'Return'), (60, '=')], [(None, '║B        DAT'), (None, '║B        TXT')],
      absent=[(22, '/ ')], files={'A.TXT': LINES, 'B.TXT': LINES, 'B.DAT': LINES}, wait=60),
    # отметка (7Fh) видна и с блиттером: в его шрифте 7Fh пуст, FM ставит ■
    S('mark', [(0, 'Down'), (20, 'F8'), (20, 'F8')], [(2, '║A '), (3, '·'), (4, '·'), (22, '  2/ ')],
      blit=[(3, '■'), (4, '■'), (22, '  2/ ')], files={'A.TXT': LINES}),
    # винчестер (образ - mkhdd(): дискеты 1..3, A.TXT на 1 и 3, B.COM на 2)
    # список дискет - ВК на «..» (курсор на ней после старта); только A:/B:
    S('hdd-list', [(0, 'Return')], [(None, '0000│Дисковод'), (None, '0001│ПРОВЕРКА'),
                                   (24, '1Метка  2       3'), (24, '5Копия  6Поиск  7       8Очист.')],
      hdd=True, wait=150, c=False),
    # «..» на A: с дискетой НЖМД (затея владельца): первой строкой, ВК - список
    # дискет, как СС+7; файлов в счёте не прибавляет
    # B: на дискете винчестера за его концом (T-72 hx ставит 0005 при трёх) или
    # пустой дисковод: копия на B: - «Ошибка диска» до начала, а не вопрос ОС
    # на записи поверх экрана и зависание
    S('cp-nob', [(0, '7'), (60, 'Right'), (40, 'Return'), (200, 'Tab'), (40, '5'),
                 (100, 'Return'), (60, 'Return')],
      [(23, 'C>Ошибка диска'), (0, 'Диск  B Файлов   0')], hdd=True, c=False, wait=600,
      junk=True),   # T-72: её курсор (черта в строке 1, колонке 0) после чтения пустого B:
    S('cp-nob-fdd', [(0, '7'), (60, 'Right'), (40, 'Return'), (200, 'Tab'), (40, '5'),
                     (100, 'Return'), (60, 'Return')],
      [(23, 'C>Ошибка диска')], c=False, wait=600, junk=True),
    S('hdd-up', [], [(0, 'Диск  A Файлов   1'), (2, '║..          │')], hdd=True, c=False),
    # мышь в списке дискет: щелчок - курсор на строку (0003), двойной - открыть
    S('hdd-click', [(0, 'Return'), (200, 'm:340:203:0'), (0, 'm:340:203:1'), (0, 'm:340:203:0')],
      [(None, '0001│ПРОВЕРКА')], absent=[(None, 'A        TXT')], hdd=True, wait=100, c=False),
    S('hdd-click-go', [(0, 'Return'), (200, 'm:340:203:0'), (0, 'm:340:203:1'), (0, 'm:340:203:0'), (60, 'Return')],
      [(1, '0003'), (3, '║A        TXT')], hdd=True, wait=200, c=False),
    S('hdd-dbl', [(0, 'Return'), (200, 'm:340:203:0'), (0, 'm:340:203:1'), (-15, 'm:340:203:0'),
                  (-15, 'm:340:203:1'), (-15, 'm:340:203:0')],   # шаг стенда 20 кадров, окно - 25
      [(1, '0003'), (3, '║A        TXT')], hdd=True, wait=200, c=False),
    # выбор дискеты: сразу панель дискеты без мусора; снимок через 20 кадров. С блиттером
    # она ещё пустая, процессором каталог 0003 с 2026-12-20 успевает прочитаться
    S('hdd-empty', [(0, 'Return'), (200, 'm:340:203:0'), (0, 'm:340:203:1'), (-15, 'm:340:203:0'),
                    (-15, 'm:340:203:1'), (-15, 'm:340:203:0')],
      [(2, '║║')], absent=[(None, '0001│')], hdd=True, wait=0, c=False, junk=True),
    # «2» в списке без платы ComboLite (стенд): ничего, список на месте
    S('hdd-2', [(0, 'Return'), (150, 'Down'), (20, '2')], [(None, '0001│ПРОВЕРКА'), (24, '1Метка  2      ')],
      absent=[(None, 'ComboLite'), (23, 'Номер')], hdd=True, wait=100, c=False),
    # «1» - метка дискеты под курсором
    S('hdd-1', [(0, 'Return'), (150, 'Down'), (20, '1')], [(23, 'Метка дискеты - ')],
      absent=[(23, 'Номер')], hdd=True, wait=60, c=False),
    # «8» - очистить каталог дискеты под курсором (0001 на A:): с Y - пуста,
    # и панель A: при выходе перечитана; с N - как была
    S('hdd-clr', [(0, 'Return'), (150, '8'), (30, 'Y'), (100, 'Escape')],
      [(0, 'Диск  A Файлов   0')], absent=[(None, 'A        TXT')], hdd=True, wait=100, c=False),
    S('hdd-clrq', [(0, 'Return'), (150, '8')], [(23, 'Очистить дискету 0001? Все файлы на ней пропадут (Y/N)')],
      hdd=True, wait=30, c=False),
    S('hdd-clrn', [(0, 'Return'), (150, '8'), (30, 'N'), (100, 'Escape')],
      [(0, 'Диск  A Файлов   1'), (None, 'A        TXT')], hdd=True, wait=100, c=False),
    # «5» - копия: 0002 (B.COM) на 0001, что стоит на A:; панель A: - B.COM
    S('hdd-copy', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '1'), (10, 'Return'), (30, 'Y'), (1500, 'Escape')],
      [(0, 'Диск  A Файлов   1'), (None, 'B        COM')], absent=[(None, 'A        TXT')],
      hdd=True, wait=100, c=False),
    S('hdd-copyq', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '3'), (10, 'Return')],
      [(23, 'Дискета 0003 станет копией 0002, все на ней пропадет (Y/N)')], hdd=True, wait=30, c=False),
    S('hdd-copybad', [(0, 'Return'), (150, '5'), (30, '1'), (10, 'Return')],
      [(23, 'Нет такой дискеты')], hdd=True, wait=30, c=False),
    # «7» - новая дискета (плата, NEWDISK): в списке 0004 с меткой, ВК - она на A:
    # (ОС узнала новое число дискет без перезапуска)
    S('hdd-new', [(100, 'Return'), (150, '7'), (30, 'N'), (5, 'E'), (5, 'W'), (5, 'Return')],
      [(23, 'Новая дискета 0004'), (None, '0004│NEW'), (24, '7Новая')], hdd=True, vfd=True, wait=300, c=False),
    S('hdd-new-go', [(100, 'Return'), (150, '7'), (30, 'N'), (5, 'E'), (5, 'W'), (5, 'Return'), (300, 'Return')],
      [(0, 'Диск  A Файлов   0'), (1, '0004 NEW')], hdd=True, vfd=True, wait=300, c=False),
    # без платы «7» - пусто и ничего
    S('hdd-7', [(0, 'Return'), (150, '7')], [(None, '0001│ПРОВЕРКА'), (24, '7       8Очист.')],
      absent=[(23, 'Метка новой')], hdd=True, wait=60, c=False),
    # «6» - поиск файла по дискетам, как СС+6
    S('hdd-6', [(0, 'Return'), (150, '6')], [(23, 'Найти на НЖМД - ')], absent=[(None, '0000│Дисковод')],
      hdd=True, wait=60, c=False),
    # ТАБ в списке: список долой, курсор - на соседней панели (C:)
    S('hdd-tab', [(0, 'Return'), (150, 'Tab'), (60, 'Tab')], [(0, 'Диск  A'), (2, '║..          │')],
      absent=[(None, '0000│Дисковод')], hdd=True, wait=60, c=False),
    # щелчок по соседней панели в списке - как ТАБ
    S('hdd-tabm', [(0, 'Return'), (150, 'm:100:100:0'), (0, 'm:100:100:1'), (0, 'm:100:100:0')],
      [(23, 'C>')], absent=[(None, '0000│Дисковод')], hdd=True, wait=60, c=False),
    # номер дискеты набором в списке: цифры - в строке 23, ВК - сразу на диск
    # пустой дисковод B: без НЖМД - «Ошибка диска», строки «..» нет
    S('drv-empty', [(0, '7'), (60, 'Left'), (30, 'Return')], [(8, 'Ошибка диска'), (0, 'Диск  B Файлов   0')],
      absent=[(2, '..')], wait=150),
    # неразмеченная дискета НЖМД на B: - «Ошибка диска», но и «..»: дискету сменить можно
    S('hdd-errup', [(0, '7'), (60, 'Left'), (30, 'Return')], [(2, '║..          │'), (8, 'Ошибка диска')],
      hdd=True, wait=150),
    S('hdd-numl', [(0, 'Return'), (150, '0'), (10, '3')], [(23, 'Номер дискеты - 03'), (None, '0000│Дисковод')],
      hdd=True, c=False, wait=30),
    S('hdd-num', [(0, 'Return'), (150, '0'), (5, '0'), (5, '0'), (5, '3'), (5, 'Return')],
      [(1, '0003'), (0, 'Диск  A'), (3, '║A        TXT')], hdd=True, c=False, wait=150),
    # ЗБ стирает цифру, «6» после первой - в номер (не метка), лишние - мимо
    S('hdd-numbs', [(0, 'Return'), (150, '0'), (5, '6'), (5, 'Backspace'), (5, '2'), (5, '1'), (5, '1'), (5, '1')],
      [(23, 'Номер дискеты - 0211')], hdd=True, c=False, wait=30),
    # номер больше числа дискет - набор долой, список на месте
    S('hdd-numbig', [(0, 'Return'), (150, 'F'), (5, 'F'), (5, 'Return')], [(None, '0000│Дисковод')],
      absent=[(23, 'Номер')], hdd=True, c=False, wait=30),
    # одна дискета на двух буквах - обмен: B: 0002, потом на B: 0001 (она на A:) - A: получает 0002
    S('hdd-swap', [(0, '7'), (60, 'Left'), (30, 'Return'), (150, 'Return'), (200, '0'), (10, '2'), (10, 'Return'), (200, 'Return'),
                   (200, '0'), (10, '1'), (10, 'Return')], [(1, '═ 0001 ПРОВЕРКА ══╗╔'), (1, '═ 0002 ══╗'), (0, 'Диск  B'), (0, 'Диск  A')],
      hdd=True, wait=250),
    # СС+3: дискета 0001 с A: целиком на B: (0002): на B: - A.TXT и метка, B.COM нет
    S('dcopy', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '0'), (5, '2'), (10, 'Return'),
                (200, 'Tab'), (60, ss('3')), (60, 'Y')],
      [(23, 'Дискета скопирована'), (1, '═ 0002 ПРОВЕРКА ═')], absent=[(None, 'B        COM')],
      hdd=True, c=False, wait=1400),
    # СС+3 между двумя дисководами: A: на пустую B: дорожками BIOS, B: после -
    # байт в байт A: (вместе со служебными дорожками)
    S('dcopy-fdd', [(0, '7'), (60, 'Left'), (30, 'Return'), (150, 'Tab'), (40, ss('3')), (60, 'Y')],
      [(23, 'Дискета скопирована')], bfdd=True, wait=9000),
    # дисковод и дискета винчестера без ComboLite - копия без служебных
    # дорожек: 0001 с A: на пустую дискету дисковода B: (0000) - на B: A.TXT
    S('dcopy-mix', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '0'), (5, '0'),
                    (5, '0'), (5, '0'), (5, 'Return'), (200, 'Tab'), (60, ss('3')), (60, 'Y')],
      [(23, 'Дискета скопирована без служебных дорожек'), (3, '║A        TXT')], hdd=True, c=False,
      bfdd='blank', wait=6000),
    # обратно: пустая дискета дисковода B: на 0001 - на A: файлов нет
    S('dcopy-mix2', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '0'), (5, '0'),
                     (5, '0'), (5, '0'), (5, 'Return'), (200, ss('3')), (60, 'Y')],
      [(23, 'Дискета скопирована без служебных дорожек'), (0, 'Диск  A Файлов   0')], hdd=True, c=False,
      bfdd='blank', wait=6000),
    # с платой: дискета 0001 через виртуальный дисковод ComboLite на пустую B:
    # целиком, со служебными дорожками; B: = образ 0001 байт в байт
    S('dcopy-vfd', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '0'), (5, '0'),
                    (5, '0'), (5, '0'), (5, 'Return'), (200, 'Tab'), (60, ss('3')), (60, 'Y')],
      [(23, 'Дискета скопирована')], absent=[(23, 'без служебных')], hdd=True, c=False,
      bfdd='blank', vfd=True, wait=9000),
    # обратно: пустая B: на 0001 - образ 0001 стал пустым, как B:
    S('dcopy-vfd2', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '0'), (5, '0'),
                     (5, '0'), (5, '0'), (5, 'Return'), (200, ss('3')), (60, 'Y')],
      [(23, 'Дискета скопирована')], absent=[(23, 'без служебных')], hdd=True, c=False,
      bfdd='blank', vfd=True, wait=9000),
    # СС+3 с панели C: - отказ без вопроса
    S('dcopy-c', [(0, ss('3'))], [(23, 'Копия дискеты: на панелях A: и B:')], absent=[(23, 'Y/N')]),
    # АР2 посреди копии - стоп, «Копия прервана»; N на вопрос - ничего
    S('dcopy-esc', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '0'), (5, '2'), (10, 'Return'),
                    (200, 'Tab'), (60, ss('3')), (60, 'Y'), (200, 'Escape')],
      [(23, 'Копия прервана')], hdd=True, c=False, wait=150),
    S('dcopy-n', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '0'), (5, '2'), (10, 'Return'),
                  (200, 'Tab'), (60, ss('3')), (60, 'N')],
      [(None, 'B        COM')], absent=[(23, 'Копия'), (23, 'Y/N')], hdd=True, c=False, wait=60),
    # СС+6: поиск текста во всех файлах (нет отмеченных), регистр не важен,
    # текст на стыке порций чтения (8 КБ) тоже находится
    S('text-all', [(0, ss('6')), (40, 'n'), (5, 'e'), (5, 'E'), (5, 'd'), (5, 'l'), (5, 'e'), (5, 'Return')],
      [(23, 'Текст найден в файлах: 1'), (22, '  1/ ')], files={'A.TXT': LINES, 'B.TXT': b'.' * 9000,
                                                'N.TXT': b'.' * 8190 + b'NeEdLe' + b'.' * 100}, wait=1600),
    S('text-two', [(0, ss('6')), (40, 'Q'), (5, 'U'), (5, 'I'), (5, 'C'), (5, 'K'), (5, 'Return')],
      [(23, 'Текст найден в файлах: 2')], files={'A.TXT': LINES, 'B.TXT': b'.' * 9000, 'Q.TXT': LINES2},
      wait=1100),
    # отмечен только B.TXT - ищем в нём одном, не нашли - метка снята
    S('text-mark', [(0, 'Down'), (20, 'F8'), (20, ss('6')), (40, 'q'), (5, 'u'), (5, 'Return')],
      [(23, 'Текст не найден')], absent=[(22, '  1/ ')], files={'A.TXT': LINES, 'B.TXT': b'.' * 9000}, wait=200),
    S('text-esc', [(0, ss('6')), (40, 'Escape')], [], absent=[(23, 'текст')], wait=60),
    # копия на дискету НЖМД (A: = 0001, «..» в счёт не входит):
    # сверка дискет винчестера байт в байт (--fsck, «H1:»)
    S('hdd-cp', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(0, 'A Файлов   5')], files=SZ, hdd=True, strict=True, wait=900),
    S('hdd-bar', [(0, 'Escape')], [(24, '7Поиск'), (24, '9Файл')], absent=[(24, 'Запись'), (24, 'ПросК7'), (24, 'Hdd')], hdd=True),
    S('hdd-find', [(0, ss('7')), (60, 'A'), (20, 'Return')],
      [(23, 'Найдено 2'), (2, '0001│A       .TXT│ПРОВЕРКА'), (3, '0003│A       .TXT')], hdd=True, wait=200),
    # ВК на находке: панель C: уходит на A: с этой дискетой, курсор на файле
    S('hdd-find-go', [(0, ss('7')), (60, 'A'), (20, 'Return'), (200, 'Down'), (20, 'Return')],
      [(0, 'Диск  A'), (1, '0003'), (2, '║..'), (3, '║A        TXT'), (23, 'A>')], hdd=True, wait=200),
]


def mkimg(tmp, name, data):
    p = os.path.join(tmp, name)
    open(p, 'wb').write(data)
    return p


def mkhdd(tmp):
    """Винчестер на три дискеты: A.TXT на 1 и 3, B.COM на 2, метка у 1."""
    mk = os.path.join(FM, 'tools', 'mkhdd.py')
    h = os.path.join(tmp, 'check.hdd')
    a = mkimg(tmp, 'A.TXT', LINES)
    b = mkimg(tmp, 'B.COM', b'\xc9' * 128)
    for args in (['create', h, '--disks', '3'], ['put', h, '1', a], ['put', h, '2', b],
                 ['put', h, '3', a], ['label', h, '1', 'ПРОВЕРКА']):
        subprocess.run([sys.executable, mk] + args, check=True, stdout=subprocess.DEVNULL)
    return h


def mkfdd(d, afiles, dirjunk=False):
    """Копия дискеты стенда с файлами afiles {имя: (пользователь, байты)}.
    dirjunk: за последней занятой записью - пустая (E5 E5) и мусор с
    пользователями 0, 3, 7 (как на старых дискетах: каталог не размечен)."""
    sys.path.insert(0, os.path.join(FM, 'tools'))
    import cpmimg
    f = os.path.join(d, 'a-own.fdd')
    shutil.copy(os.path.join(FM, 'base', 'co-t72.fdd'), f)
    if dirjunk:
        import random
        rnd = random.Random(1)
        img = bytearray(open(f, 'rb').read())
        g = cpmimg.FDD
        at = lambda i: g.data_start + i * 32
        i = max(k for k in range(g.dir_entries) if img[at(k)] != 0xE5) + 1
        if dirjunk == 'zero':            # как на 0001_Boot платы: записи из нулей
            for k in range(i, i + 4):
                img[at(k):at(k) + 32] = bytes(32)
            i += 4
        img[at(i):at(i) + 32] = b'\xe5' * 32
        for k, u in ((i + 1, 0), (i + 2, 3), (i + 3, 7), (i + 4, 0)):
            img[at(k)] = u
            img[at(k) + 1:at(k) + 32] = bytes(rnd.randrange(256) for _ in range(31))
        open(f, 'wb').write(img)
    for n, (u, data) in afiles.items():
        p = mkimg(d, n, data)
        subprocess.run([sys.executable, cpmimg.__file__, '--geom', 'fdd', 'put', f, p, n],
                       check=True, stdout=subprocess.DEVNULL)
        img = bytearray(open(f, 'rb').read())
        nm, ex = cpmimg.parse_name(n)
        key = (nm + ex).encode()
        g = cpmimg.FDD
        for i in range(g.dir_entries):
            o = g.data_start + i * 32
            if img[o] == 0 and bytes(c & 0x7f for c in img[o + 1:o + 12]) == key:
                img[o] = u
        open(f, 'wb').write(img)
    return f


def run1(sc, osn, fmcom, fmovl, fmhlp, hdd, keep, verbose, blit=False, on_d=False):
    d = tempfile.mkdtemp(prefix='fmchk-', dir=keep)
    t = READY[osn]
    keys, mice = [], []
    for gap, k in sc.keys:              # k - клавиша или кортеж: одним заходом
        t += gap                        # «m:x:y:кнопки» - мышь
        ks = k if isinstance(k, tuple) else (k,)
        keys += ['%d:%s' % (t, x) for x in ks if not x.startswith('m:')]
        mice += ['%d:%s' % (t, x[2:]) for x in ks if x.startswith('m:')]
        t += 20 * len(ks)
    shot = t + sc.wait
    cmd = [sys.executable, os.path.join(HERE, 'run.py'), osn, fmcom,
           '--file', 'FM.OVL=' + fmovl, '--file', 'FM.HLP=' + fmhlp, '--shot', str(shot), '--max', str(shot + 3),
           '--out', d]
    if keys:
        cmd += ['--keys', ','.join(keys)]
        cmd += os.environ.get('RUNX', '').split()      # отладка: RUNX="--dump КАДР:АДРЕС:ДЛИНА --regs КАДР"
    for m in mice:
        cmd += ['--mouse', m]
    if osn == 'rds':
        cmd += ['--hold', '6']
    if sc.vblit:
        blit = False
        cmd += ['--blit']
    if blit:                            # кадр VGA ровно в кадр снимка
        cmd += ['--blit', '--vga-every', str(shot)]
    if sc.args:
        cmd += ['--args', sc.args]
    if sc.hdd:
        h = os.path.join(d, 'h.hdd')
        shutil.copy(hdd, h)
        cmd += ['--hdd', h]
    if sc.on_a:
        cmd += ['--on-a']
        if sc.d_cmd:
            cmd += ['--d-cmd']
    elif on_d or sc.on_d:
        cmd += ['--on-d']
        if sc.d_cmd:
            cmd += ['--d-cmd']
    if sc.rom:
        cmd += ['--rom', os.path.join(FM, 'base', 't72', sc.rom)]
    if sc.afiles or sc.dirjunk:
        cmd += ['--afdd', mkfdd(d, sc.afiles, sc.dirjunk)]
    if sc.kd2 and not (on_d or sc.on_d):
        e2 = os.path.join(d, 'd.edd')
        if sc.kd2 == 'junk':
            with open(e2, 'wb') as f:
                f.write(random.Random(72).randbytes(262144))
        else:
            subprocess.run([sys.executable, os.path.join(FM, 'tools', 'kdimg.py'), 'format', e2],
                           check=True, stdout=subprocess.DEVNULL)
        cmd += ['--v06x-arg=--edd', '--v06x-arg=' + e2]
    if sc.bfdd:
        import cpmimg
        bf = os.path.join(d, 'b.fdd')
        subprocess.run([sys.executable, cpmimg.__file__, '--geom', 'fdd', 'create', bf],
                       check=True, stdout=subprocess.DEVNULL)
        cmd += ['--v06x-arg=--fdd', '--v06x-arg=' + bf]
    if sc.vfd:
        cmd += ['--combo', mksd(d, os.path.join(d, 'h.hdd'))]
    files = os.path.join(d, 'files')
    os.makedirs(files, exist_ok=True)
    for n, data in sc.files.items():
        if isinstance(data, dict):          # {ОС: байты}: у RDS на C: места меньше
            data = data[osn]
        cmd += ['--file', '%s=%s' % (n, mkimg(files, n, data))]
    env = dict(os.environ, V06X_EDD_SAVE=os.path.join(d, 'e.saved'), V06X_EDD_SAVE2=os.path.join(d, 'd.saved'))
    env.update(sc.env)
    subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
    if blit:
        v = os.path.join(d, 'vga', 'vga%06d.ppm' % shot)
        if not os.path.exists(v):
            return False, ['нет кадра VGA (v06x упал?)'], [], d
        pix, o = scrtext.ppm(v), (0, 0)
        text, inv = scrtext.screen(None, fmcom, pix=pix, t72=scrtext.t72cells(), ox=0, oy=0)
    else:
        png = [f for f in os.listdir(os.path.join(d, 'out')) if f.endswith('_%d.png' % shot)]
        if not png:
            return False, ['нет снимка (v06x упал?)'], [], d
        pix, o = scrtext.png(os.path.join(d, 'out', png[0])), ()
        text, inv = scrtext.screen(None, fmcom, pix=pix)
    ft = [scrtext.fold(s) for s in text]
    bad = []
    # стрелка мыши: где её оставил сценарий; с блиттером без мыши - посреди экрана
    skip = None
    if mice:
        mx, my = (int(v) for v in mice[-1].split(':')[1:3])
        skip = scrtext.pointer(mx, my)
    elif blit:
        skip = scrtext.pointer(256, 128)
    cells, edge = scrtext.garbage(text, pix, *o, skip=skip)
    if cells and not sc.junk:
        bad.append('мусор: %d клеток не знаки (первая - строка %d, колонка %d)' % ((len(cells),) + cells[0]))
    if edge:
        bad.append('мусор: %d точек вне сетки 80 x 25' % edge)
    for row, sub in (sc.blit if blit and sc.blit is not None else sc.expect):
        if blit:
            sub = sub.replace('·', '■')     # отметка файла у блиттера - квадрат
        f = scrtext.fold(sub)
        ok = f in ft[row] if row is not None else any(f in s for s in ft)
        if not ok:
            bad.append('нет «%s»%s' % (sub, '' if row is None else ' в строке %d' % row))
    for row, sub in sc.absent:
        f = scrtext.fold(sub)
        hit = f in ft[row] if row is not None else any(f in s for s in ft)
        if hit:
            bad.append('лишнее «%s»%s' % (sub, '' if row is None else ' в строке %d' % row))
    if sc.bfdd is True:
        ia = open(os.path.join(d, 'a.fdd'), 'rb').read()
        ib = open(os.path.join(d, 'b.fdd'), 'rb').read()
        if ia != ib:
            n = min(len(ia), len(ib))
            k = next((i for i in range(n) if ia[i] != ib[i]), n)
            bad.append('B: не равна A: (%d и %d байт, первое отличие - байт %d)' % (len(ia), len(ib), k))
    if sc.vfd and sc.bfdd:
        iv = open(os.path.join(d, 'sd', 'fdd', '0001_ПРОВЕРКА.fdd'), 'rb').read()
        ib = open(os.path.join(d, 'b.fdd'), 'rb').read()
        if iv != ib:
            n = min(len(iv), len(ib))
            k = next((i for i in range(n) if iv[i] != ib[i]), n)
            bad.append('B: не равна образу 0001 (%d и %d байт, первое отличие - байт %d)' % (len(ib), len(iv), k))
    return not bad, bad, text, d


def mksd(d, hdd):
    """Карта платы: fdd/NNNN_Метка.fdd - дискеты винчестера hdd целиком
    (служебные дорожки - с base/co-t72.fdd, дальше 1560 секторов дискеты)."""
    sys.path.insert(0, os.path.join(FM, 'tools'))
    import mkhdd
    sysf = open(os.path.join(FM, 'base', 'co-t72.fdd'), 'rb').read()[:8 * 5120]
    img = open(hdd, 'rb').read()
    fd = os.path.join(d, 'sd', 'fdd')
    os.makedirs(fd, exist_ok=True)
    for n in range(1, mkhdd.read_count(img) + 1):
        o = mkhdd.data_lba(n) * 512
        name = '%04d_ПРОВЕРКА.fdd' % n if n == 1 else '%04d.fdd' % n
        open(os.path.join(fd, name), 'wb').write(sysf + img[o:o + 156 * 5120])
    return os.path.join(d, 'sd')


# Файлы, которые FM меняет сам (подкачка, временный файл редактора).
# RDS при загрузке ставит себя сама: RDS.COM - загрузчик, RDS.SYS, COMMAND.SYS.
FS_OWN = {'0:FM.SWP', '0:FM.EDT', '0:RDS.COM', '0:RDS.SYS', '0:COMMAND.SYS'}


def fscheck(d, sc):
    """Квазидиски после прогона: ошибки файловой системы и чужие файлы, которые
    поменялись (кроме FS_OWN и sc.touch). -> (ошибки, изменения)."""
    bad, info, new = [], [], []
    prior = set()                       # содержимое всех файлов до прогона
    pairs = []
    for before, after, drv in (('e.edd', 'e.saved', 'C'), ('d.edd', 'd.saved', 'D'), ('a.before', 'a.fdd', 'A')):
        a, b = os.path.join(d, after), os.path.join(d, before)
        if os.path.exists(a) and os.path.exists(b):
            pairs.append((drv, lambda a=a: fsck.scan_any(a), lambda b=b: fsck.scan_any(b)))
    h, hb = os.path.join(d, 'h.hdd'), os.path.join(d, 'h.before')
    if os.path.exists(h) and os.path.exists(hb):      # дискеты винчестера - «H1:», «H2:» ...
        for (n, ia), (_, ib) in zip(fsck.hdd_disks(h), fsck.hdd_disks(hb)):
            if ia != ib:
                pairs.append(('H%d' % n, lambda ia=ia: fsck.scan_fdd(ia, fsck.cpmimg.HDD),
                              lambda ib=ib: fsck.scan_fdd(ib, fsck.cpmimg.HDD)))
            else:
                prior.update(fsck.scan_fdd(ib, fsck.cpmimg.HDD)[0].values())
    after = {}
    for drv, sa, sb in pairs:
        fa, ea = sa()
        fb, eb = sb()
        after.update({'%s:%d:%s' % (drv, u, n): v for (u, n), v in fa.items()})
        prior |= set(fb.values())
        bad += ['%s: %s' % (drv, e) for e in ea if e not in eb]     # мусор сценария был и до
        for kind, n, t in fsck.diff(fb, fa):
            if n in FS_OWN or '%s:%s' % (drv, n) in sc.touch:
                continue
            info.append('%s: %s' % (drv, t))
            if sc.strict and kind == 'changed':
                bad.append('%s: %s' % (drv, t))
            if kind in ('new', 'changed'):
                new.append((drv, n, fa[tuple([int(n.split(':')[0]), n.split(':', 1)[1]])]))
    # файлы, которые сценарий пишет сам (редактор): байт в байт, без хвоста ^Z
    for k, want in sc.out.items():
        got = after.get(k)
        if got is None:
            bad.append('%s: нет файла' % k)
        elif got.rstrip(b'\x1a') != want.rstrip(b'\x1a'):
            i = next((j for j in range(min(len(got), len(want))) if got[j] != want[j]), min(len(got), len(want)))
            bad.append('%s: не то содержимое (байт %d: %r вместо %r)' % (k, i, got[i:i + 12], want[i:i + 12]))
    # новый или изменённый файл - копия какого-то прежнего, байт в байт
    # (редактор свои файлы называет в touch)
    for drv, n, data in new:
        if data not in prior:
            bad.append('%s: %s - не копия ни одного прежнего файла' % (drv, n))
    return bad, info


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('names', nargs='*')
    ap.add_argument('--os', choices=['t72', 'rds'])
    ap.add_argument('--hdd')
    ap.add_argument('--fm', default=os.path.join(FM, 'out'), help='каталог с FM.COM и FM.OVL')
    ap.add_argument('--keep')
    ap.add_argument('-v', action='store_true')
    ap.add_argument('--blit', action='store_true', help='с блиттером ComboLite: текст и мусор - по кадру VGA')
    ap.add_argument('--on-d', action='store_true', help='дом FM - второй квазидиск D:')
    ap.add_argument('--fsck', action='store_true',
                    help='после прогона - квазидиски: файловая система цела, чужие файлы те же')
    a = ap.parse_args()

    # копия сборки: соседняя пересборка в out/ не должна менять прогон на ходу
    tmp = tempfile.mkdtemp(prefix='fmchk-bin-')
    fmcom = shutil.copy(os.path.join(a.fm, 'FM.COM'), tmp)
    fmovl = shutil.copy(os.path.join(a.fm, 'FM.OVL'), tmp)
    fmhlp = shutil.copy(os.path.join(a.fm, 'FM.HLP'), tmp)
    if a.keep:
        os.makedirs(a.keep, exist_ok=True)

    hdd = a.hdd
    if not hdd and any(sc.hdd for sc in SCEN):
        hdd = mkhdd(tmp)
    fails = 0
    for sc in SCEN:
        if a.names and sc.name not in a.names:
            continue
        for osn in sc.os:
            if a.os and osn != a.os:
                continue
            if sc.c_home and a.on_d:
                continue
            if sc.noblit and a.blit:
                continue
            ok, bad, text, d = run1(sc, osn, fmcom, fmovl, fmhlp, hdd, a.keep, a.v, a.blit, a.on_d)
            if a.fsck:
                fbad, finfo = fscheck(d, sc)
                for t in finfo:
                    print('     ФС %s' % t)
                if fbad:
                    ok = False
                    bad += fbad
            print('%-4s %-12s %s' % (osn, sc.name, 'да' if ok else 'НЕТ: ' + '; '.join(bad)))
            if a.v or not ok:
                for i, s in enumerate(text):
                    print('   %2d|%s' % (i, s))
            fails += not ok
            if not a.keep:
                shutil.rmtree(d, ignore_errors=True)
    # блиттер: мусор в каждом кадре VGA - на старте и после прокрутки T-72
    # blit-space: пробел туда и обратно, каждый кадр (мусор держался один кадр)
    for name, extra in (('blit-junk', ['--max', '500']), ('blit-scroll', ['--max', '800', '--scroll', '87']),
                        ('blit-space', ['--max', '760', '--every', '1', '--from', '590',
                                        '--keys', '600:Space,680:Space'])):
        if (a.names and name not in a.names) or a.os == 'rds' or a.on_d:
            continue
        for _ in range(3):                      # v06x иногда падает - ещё раз
            r = subprocess.run([sys.executable, os.path.join(HERE, 'blitjunk.py'), '--fm', tmp,
                                '--every', '10'] + extra, capture_output=True, text=True)
            if r.returncode != 2:
                break
        ok = r.returncode == 0
        print('%-4s %-12s %s' % ('t72', name, 'да' if ok else 'НЕТ: ' + r.stdout.strip().replace('\n', '; ')))
        fails += not ok
    # blit-sys: с блиттером пробел - экран системы виден в её цветах, не чёрный
    # (fm-nc4: RDS брала «цвета системы» из палитры, которую FM уже погасил)
    for osn in ('t72', 'rds'):
        if (a.names and 'blit-sys' not in a.names) or (a.os and a.os != osn) or a.on_d:
            continue
        lit = None
        for _ in range(3):
            d = tempfile.mkdtemp(prefix='fmsys-')
            subprocess.run([sys.executable, os.path.join(HERE, 'run.py'), osn, os.path.join(tmp, 'FM.COM'),
                            '--file', 'FM.OVL=' + os.path.join(tmp, 'FM.OVL'),
                            '--file', 'FM.HLP=' + os.path.join(tmp, 'FM.HLP'), '--blit', '--vga-every', '20',
                            '--keys', '560:Space', '--max', '642', '--out', d],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            f = os.path.join(d, 'vga', 'vga000640.ppm')
            if os.path.exists(f):
                px = open(f, 'rb').read()
                px = px[px.index(b'255\n') + 4:]
                lit = sum(1 for k in range(0, len(px), 3) if px[k] | px[k + 1] | px[k + 2])
            shutil.rmtree(d, ignore_errors=True)
            if lit is not None:
                break
        ok = bool(lit and lit > 1000)
        print('%-4s %-12s %s' % (osn, 'blit-sys', 'да' if ok else 'НЕТ: экран системы чёрный (%s точек)' % lit))
        fails += not ok
    shutil.rmtree(tmp, ignore_errors=True)
    print('не прошло: %d' % fails if fails else 'всё прошло')
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
