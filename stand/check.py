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
import copy
import multiprocessing
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
FM = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import scrtext
import fsck  # noqa: E402
import run  # noqa: E402

READY = {'t72': 500, 'rds': 900}
SH = '\\001Left Shift'                      # СС нажать ...
SHU = '\\002Left Shift'                     # ... и отпустить


def ss(k):
    """СС+клавиша - одним заходом keytyper, как в check-funcs.sh."""
    return (SH, k, SHU)

# АР2 держат 40 кадров: RDS при обмене с НГМД опрашивает клавиши редко. Прочие - коротко, дольше 15 кадров - повтор
ESC40 = ('\\001Escape', '\\001Escape', '\\002Escape')

LINES = b'\r\n'.join(('%03d The quick brown fox jumps over lazy dog' % i).encode()
                     for i in range(1, 80)) + b'\r\n\x1a'
# пользователь 1 на дискетах 0001 и 0003, на 0002 его нет; U1 - перейти к нему
U1 = [(0, 'Down'), (20, 'Return')]
U1H = [(1, 'U1.TXT', b'x' * 300, 0, 1), (1, 'U3.TXT', b'x' * 300, 0, 3)]

LINES2 = LINES.replace(b'quick', b'QUICK')
A0B2 = [(0, 'Return'), (200, '3'), (5, '0'), (5, '0'), (5, '0'), (5, 'Return'), (300, 'Tab'), (40, '7'), (60, 'Left'),
        (30, 'Return'), (250, 'Return'), (200, '3'), (5, '0'), (5, '0'), (5, '2'), (5, 'Return'), (300, 'Tab'),
        (60, ss('5')), (60, 'Y')]
PRG = {**{'A%d.TXT' % i: b'x' * 9000 for i in range(3)}, **{'A%d.BAK' % i: b'x' * 9000 for i in range(3)}}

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


class Fill(dict):
    """Файл-заполнитель: {ОС: КБ} при FM.COM + FM.OVL + FM.HLP в 83 КБ; выросли - он меньше."""
    def __getitem__(self, osn):
        kb = sum(-(-os.path.getsize(os.path.join(FMDIR, n)) // 1024) for n in ('FM.COM', 'FM.OVL', 'FM.HLP'))
        return bytes((dict.__getitem__(self, osn) + 83 - kb) * 1024)


FILL = Fill(t72=20, rds=18)             # чтобы ИМЯ.$$$ не влез на C:
FILL2 = Fill(t72=56)                    # на C: меньше двух ячеек FM.EDT (2 КБ)
HLST = [(0, ss('7')), (60, 'Right'), (20, 'Right'), (20, 'Right'), (30, 'Return'), (60, 'Right'), (30, 'Return')]  # «НЖМД» - «Номер и метка»
PAUSE1 = [(0, ss('7')), (60, 'Right'), (30, 'Return')] + [(20, 'Down')] * 14 + [(20, 'Escape')]  # «Пауза» 01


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
                 args='', vblit=False, touch=(), strict=False, out=None, env=None, bfdd=False, vfd=False, rtc=None,
                 noblit=False, fblit=False, rds_first=False, swp_rds=False, clean_c=None, badsum=(), trap=None, neg=(), ptr=None,
                 aprep=None, bprep=None, hprep=None, gone=(), fault=None, kept=None, same=(), tail=False, hold=None, kdimg='', kdsaved=None, osfirst=False, dfiles=None, hbig=False, fg=(), pre=None, room=False, prec=False):
        if c:
            keys = [(0, 'Tab')] + [(max(g, 40) if i == 0 else g, k) for i, (g, k) in enumerate(keys)]
        self.name, self.keys, self.expect, self.absent = name, keys, expect, absent
        self.wait, self.files, self.os, self.hdd = wait, files or {}, os_, hdd
        # прогон до сценария с этими клавишами на той же карте платы (vfd), квазидиск потом - снова из образа
        self.pre = [(0, 'Tab')] + [(max(g, 40) if i == 0 else g, k) for i, (g, k) in enumerate(pre)] if pre else None
        self.junk = junk        # клетки «?» допустимы (указатель мыши и т. п.)
        self.blit = blit        # с --blit: свой expect (вывод блиттера другой по делу)
        self.kd2 = kd2                      # второй квазидиск D: (пустой; 'junk' - не размечен)
        self.on_a = on_a                    # FM - на дискете A:, запуск с A:
        self.afiles = afiles or {}          # {имя: (пользователь, байты)} - на A:
        self.rom = rom                      # свой образ T-72 (t72/<имя>)
        self.dirjunk = dirjunk              # на A: за концом каталога - E5 E5 и мусор
        self.prec = prec                    # C: - от прогона pre, а на карте места в меню нет
        self.c_home = c_home                # только с домом на C: (пути C: в файлах сценария)
        self.d_cmd = d_cmd                  # с on_d/on_a: запуск «D:FM»/«A:FM» с C:, а не «D:» и «FM»
        self.on_d = on_d                    # дом FM - D: (FM.* на втором квазидиске)
        self.args = args                    # параметры FM в команде запуска
        self.vblit = vblit                  # v06x с блиттером, а снимок - телевизора
        self.ptr = ptr                      # (x, y) мыши: стрелка ушла отсюда туда, где мышь (оба места пустые)
        self.touch = set(touch)             # --fsck: файлы, которые сценарий меняет («C:0:A.TXT»)
        if name.startswith(('edit-', 'hex-')):
            self.touch.add('C:0:A.TXT')
        self.strict = strict                # --fsck: изменение файла (не новый) - ошибка
        self.out = out or {}                # --fsck: {«C:0:A.TXT»: байты} - файл после прогона
        self.touch |= set(self.out)         # их содержимое сверяется байт в байт
        self.env = env or {}                # переменные v06x (V06X_FDD_WP=1 - дискета защищена)
        self.aprep, self.bprep, self.hprep, self.gone = aprep, bprep, hprep, gone   # правка образов до прогона; файлы, которых не должно остаться
        self.noblit = noblit                # не для --blit: v06x с платой без защиты дискеты
        self.neg = neg                      # [(строка, текст)] - негативом ровно этот кусок строки
        self.trap = trap                    # RDS: перехват ошибок диска в конце стоит (True) или снят (False)
        self.fault = fault                  # сбои дискеты A: - строка V06X_FDD_FAULT с подстановками:
                                            # {ИМЯ+n} - n-й КБ файла, {dir+n} - каталога, {free+n} -
                                            # свободного места («дорожка:сторона:сектор»), @n - кадр
                                            # клавиши n (с c=True ТАБ - нулевая)
        self.hold = hold                    # {ОС: сколько кадров держать клавиши} (RDS при обмене с НГМД опрашивает их редко)
        self.tail = tail                    # СС+3 с A:0000 на B:0002: в последнем КБ A: - свои байты; после
                                            # прогона дискета НЖМД 0002 (и её .fdd) равна A:, B: НГМД - прежняя
        self.fg = fg                        # с блиттером: [(текст, True - белым, False - цветом рамки)]
        self.room = room                    # на C: свободнее на 21 КБ (без CO.COM): большие файлы и их копии
        self.hbig = hbig                    # винт на 300 дискет: A.TXT на 1, 3 и 300 (012C)
        self.kdimg = kdimg                  # образы квазидисков в настройке платы (нужен vfd): «kd1,kd2[,маска
                                            # автозаписи]»; после прогона kdsaved - образ, равный диску
        self.dfiles = dfiles or {}          # {имя: байты} - на D: (с kd2=True)
        self.osfirst = osfirst              # OS.COM на C: - по-прежнему первая запись каталога
        self.kdsaved = kdsaved              # какой из них записан: 0, 1 или None
        self.same = same                    # места дискеты A: («free+3»), которые прогон менять не должен
        self.gone = gone                    # файлы, которых после прогона быть не должно («A:0:A.TXT»)
        self.kept = kept or {}              # {файл: байты} - цел после прогона (сверка без --fsck)
        if fault:
            self.noblit = True
        self.swp_rds = swp_rds              # FM.SWP лежит в памяти RDS (создан под T-72 до неё)
        self.clean_c = clean_c              # C: размечен заново ('empty', 'old' - см. run.py); после прогона
                                            # первая запись каталога - OS.COM (её ищет старый загрузчик)
        self.rds_first = rds_first          # RDS.SYS на C: заранее, как в выпуске
        self.badsum = badsum                # файлы C: с неверными суммами секторов
        self.fblit = fblit                  # всегда с блиттером, как при --blit
                                            # от записи, текст ОС кадр VGA не читает
        self.rtc = rtc                      # время платы (запрос TIME): «ЧЧ:ММ:СС» или none (нужен vfd)
        self.vfd = vfd                      # плата с виртуальным дисководом: карта fdd/ - дискеты
                                            # НЖМД (системные дорожки - с base/co-t72.fdd); после
                                            # прогона B: равна образу дискеты 0001 байт в байт
        self.bfdd = bfdd                    # второй дисковод B: с пустой дискетой; после прогона
                                            # B: должна совпасть с A: байт в байт (СС+3)


MNUL = ('E) Свой\r\nDIR\r\nL) По метке\r\n>ПРОВЕРКА:\r\nN) По номеру\r\n>0002:\r\nO) Оба\r\n>0003 GAMES:\r\n'
        'M) Переехала\r\n>0001 GAMES:ARCADE\r\nX) Нет\r\n>NOPE:\r\nY) За краем\r\n>0009:\r\nZ) Без файла\r\n>0002:NOFILE\r\n'
        'A) Дисковод\r\n>A:\r\nB) Большое\r\n>0002:BIG\r\n0) Возврат\r\n\x1a').encode('koi8-r')
_big = 'Q) В конец\r\n>КОНЕЦ\r\n0) Назад\r\n'.encode('koi8-r')
_end = '[КОНЕЦ]\r\nK) Последний\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r')
_big += b'; filler line\r\n' * ((54 * 128 - len(_big) - len(_end)) // 15)
_big += b';' * (54 * 128 - len(_big) - len(_end) - 2) + b'\r\n' + _end
# RAN.COM: создаёт пустой C:RAN.TXT - след, что программа выполнилась
RANC = bytes((0x11, 0x0B, 1, 0x0E, 22, 0xCD, 5, 0, 0xC9, 0, 0, 3)) + b'RAN     TXT' + bytes(24)
# SWAP.COM: C:FM.MNU долой, C:NEW.MNU - на его место
SWAPC = (bytes((0x11, 0x11, 1, 0x0E, 19, 0xCD, 5, 0, 0x11, 0x35, 1, 0x0E, 23, 0xCD, 5, 0, 0xC9)) +
         b'\3FM      MNU'.ljust(36, b'\0') + b'\3NEW     MNU'.ljust(16, b'\0') + b'\0FM      MNU'.ljust(20, b'\0'))
HLNK = [(0, '=', b'GAMES', 0, 3), (0, 'RAN.COM', RANC, 0, 3), (0, 'FM.MNU', '1) Первая\r\nDIR\r\nS) Ниже\r\n>SUB\r\n0) Назад\r\n\x1a'.encode('koi8-r'), 0, 1),
        (0, 'SUB.MNU', 'I) Внутри 1\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r'), 0, 1),
        (3, 'FM.MNU', 'U) Чужой пользователь\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r'), 0, 2),
        (0, 'FM.MNU', '2) Вторая\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r'), 0, 2),
        (0, 'BIG.MNU', _big, 0, 2),
        (0, 'FM.MNU', 'G) Игровая\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r'), 0, 3),
        (0, 'ARCADE.MNU', 'A) Аркада 01\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r'), 0, 3)]
MNU2 = ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\n0) Возврат\r\n'
        '[ГРАФИКА]\r\nP) Просмотр картинок\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')

def many(n):
    k = '123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'.ljust(n)
    return (''.join('%s) Пункт %02d\r\n>%s\r\n' % (c, i + 1, 'БУКВА' if c == 'Z' else 'КОНЕЦ') for i, c in enumerate(k)) + '0) Возврат\r\n'
            '[КОНЕЦ]\r\n1) Внутри\r\nDIR\r\n0) Назад\r\n[БУКВА]\r\n1) Буква\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')


MNUX, MNUX2 = many(62), many(70)
# курсор в меню: разделитель без команд, чужая ОС, две «D», программа со следом, 25 пунктов
MNUC = ('D) Каталог\r\nDIR\r\n-) ------\r\nG) Раздел\r\n>РАЗДЕЛ\r\nD) Вторая D\r\n>ДРУГОЙ\r\nL) Длинное\r\n>ДЛИННОЕ\r\n'
        'R) След\r\nRAN\r\n0) Возврат\r\n'
        '[РАЗДЕЛ]\r\nP) Первый\r\nDIR\r\nV) Глубже\r\n>ДРУГОЙ\r\n0) Назад\r\n[ДРУГОЙ]\r\nI) Внутри\r\nDIR\r\n0) Назад\r\n'
        '[ДЛИННОЕ]\r\n' + ''.join('%c) Пункт %02d\r\nDIR\r\n' % (65 + i, i + 1) for i in range(24)) +
        '0) Назад\r\n\x1a').encode('koi8-r')
MCF = {'A.TXT': LINES, 'FM.MNU': MNUC, 'RAN.COM': RANC}


def mc(t):
    """Пункт меню под курсором - негатив на всю ширину."""
    return t.ljust(38)

def OSNOW():
    """OS.COM из base/co-t72.edd - та, что на C: до сценария."""
    fa, _ = fsck.scan_any(os.path.join(FM, 'base', 'co-t72.edd'))
    return fa[(0, 'OS.COM')]


MNUK = ('K) C\r\n@KDSAVE\r\nD) D\r\n@KDSAVE D:\r\nX) A\r\n@KDSAVE A:\r\n'
        'O) RDS\r\n@BOOT RDS2.COM /S\r\nP) Без типа\r\n@BOOT c:rds2  /s\r\nT) Без образа\r\n@BOOT RDS2.COM\r\nU) Сама\r\n@BOOT OS.COM\r\nV) Сама\r\n@BOOT OS.COM /S\r\nW) Чужая опция\r\n@BOOT RDS2.COM /X\r\nY) RDS\r\n@BOOT RDS.COM /S\r\nA) С A:\r\n@BOOT a:sysa\r\nE) С D:\r\n@BOOT D:SYSD.COM\r\nG) Поиск\r\n@BOOT X:RDSX.COM\r\nF) Нет диска\r\n@BOOT E:SYSD.COM\r\nQ) Нет\r\n@BOOT NONE.COM\r\nR) Велик\r\n@BOOT BIG.COM\r\nS) Пусто\r\n@BOOT\r\n'
        'B) Пакет\r\nT72:E C:B.TXT\r\nRDS:ERA C:B.TXT\r\nT72:E C:FM.BAT\r\nRDS:ERA C:FM.BAT\r\nC:FM @KDSAVE\r\n'
        '0) Возврат\r\n\x1a').encode('koi8-r')

_R2 = random.Random(77)
def rb(n):
    return _R2.randbytes(n)
BIG = rb(530 * 1024)                    # больше 512 КБ: экстент 32 - s2 = 1
MED = rb(150 * 1024)
OSN = bytes(range(128, 0, -1)) * 125      # другая система для «@BOOT», 15,6 КБ
OSF = bytes(range(1, 129)) * 128      # ровно 16 КБ
OSS = bytes(range(1, 129))            # короткая, как RDS.COM после RDS
OSB = OSNOW()
OSC = bytes(range(1, 129)) * 120         # OS.COM, 15 КБ
F1, F2, F3, F4 = rb(1280), rb(2560), rb(17000 // 128 * 128), rb(5000 // 128 * 128)
HB40 = bytes((i * 7 + (i >> 8)) & 255 for i in range(20 * 1024))   # два экстента
HBIG = bytes((i * 11 + (i >> 8)) & 255 for i in range(100 * 1024 + 300))   # семь
HA2, HA2B, HA3 = b'A2 1\r\n' * 100 + b'\x1a', b'A2 3\r\n' * 200 + b'\x1a', b'A3\r\n' * 900 + b'\x1a'
HHIT = [(0, None, b'', 0, 1), (0, None, b'', 0, 2), (0, None, b'', 0, 3), (0, 'A1.BIN', HB40, 0, 1), (0, 'A2.TXT', HA2, 0, 1), (0, 'A3.TXT', HA3, 0, 2), (0, 'A2.TXT', HA2B, 0, 3)]
FHITX = [(60, '9'), (60, 'A'), (10, ss("'")), (20, 'Return')]
FHIT = [(0, '9'), (60, 'A'), (10, ss("'")), (20, 'Return')]
KDM = [(0, '2'), (150, '8')]       # «Квазидиски» в FM.MNU поставки
KDF = {'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()}
CLR = (0, None, b'')
LEFT = 'Left'
KVPRE = [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return')]
SCEN = [
    # «вниз» держат 32 кадра: с паузой 0,3 с курсор доходит до последнего из 6 файлов, с паузой ОС - нет
    S('key-repeat', [(0, 'Down')], [(0, 'A: 6 файлов')], c=False, aprep=[CLR] + [(0, 'R%d.T' % i, F1) for i in range(1, 7)],
      neg=[(7, 'R6       T  ')], hold={'t72': 32, 'rds': 32}, wait=90),
    # файл 530 КБ A: -> B:, байт в байт
    S('file-big512', [(0, 'Tab'), (40, '7'), (60, 'Left'), (40, 'Return'), (200, 'Tab'), (40, '5'), (100, 'Return'), (60, 'Return'), (12000, 'Tab')],
      [(0, 'B: 1 файл')], c=False, bfdd='blank', aprep=[CLR, (0, 'A.DAT', BIG)], out={'B:0:A.DAT': BIG}, wait=200),
    # пробел вместо имени
    S('file-renspace', [(0, '6'), (60, 'Space'), (20, 'Return')], [(None, 'A        TXT')], files={'A.TXT': LINES}, wait=150),
    S('file-cpspace', [(0, ss('6')), (60, 'Space'), (20, 'Return'), (60, 'A'), (60, 'Return')], [(0, 'A: 32 файла')], files={'A.TXT': LINES}, gone=('A:0:.TXT',), wait=300),
    # обе панели на C:, признак поставлен слева, «8» справа
    S('file-attr2p', [(20, 'Tab'), (40, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return'), (150, ss('2')), (120, 'Left'), (40, 'Left'), (40, 'Return'),
                         (120, 'Tab'), (40, '8'), (60, 'Left'), (40, 'Return')], [(23, 'защищен')], files={'A.TXT': LINES}, wait=150),
    # тот же диск, пользователь 1: C:0 -> C:1
    S('file-u1c', [(20, 'Tab'), (40, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return'), (150, '5'), (100, 'Return'), (60, '1')],
      [(0, 'C: '), (None, 'user 1 dir')], files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES, 'C:1:A.TXT': LINES}, wait=300),
    # A: пользователь 1, одинаковые имена у 0 и 1: замена только своего
    S('file-u1over', [(0, '5'), (100, 'Return'), (60, '1'), (100, 'Y')], [], files={'A.TXT': LINES},
      aprep=[(0, 'A.TXT', F1), (1, 'A.TXT', F3, 3)], out={'A:0:A.TXT': F1, 'A:1:A.TXT': LINES}, wait=400),
    # пользователь 1 активен: удалить, переименовать - у 0 файл цел
    S('file-u1del', [(0, 'Return'), (150, 'Down'), (30, '8'), (60, 'Left'), (40, 'Return'), (200, 'Down'), (20, '3')], [], c=False, junk=True,
      aprep=[CLR, (0, 'A.TXT', F1), (0, 'B.TXT', F2), (1, 'A.TXT', F3), (1, 'B.TXT', F4)], out={'A:0:A.TXT': F1, 'A:0:B.TXT': F2, 'A:1:B.TXT': F4},
      gone=('A:1:A.TXT',), wait=2000),
    S('file-u1ren', [(0, 'Return'), (150, 'Down'), (30, '6'), (60, 'Q'), (20, 'Return'), (200, 'Down'), (20, '3')], [], c=False, junk=True,
      aprep=[CLR, (0, 'A.TXT', F1), (0, 'B.TXT', F2), (1, 'A.TXT', F3), (1, 'B.TXT', F4)],
      out={'A:0:A.TXT': F1, 'A:0:B.TXT': F2, 'A:1:B.TXT': F4, 'A:1:Q.TXT': F3}, gone=('A:1:A.TXT',), wait=2000),
    # каталог A: полон (осталось 2 записи), группа из четырёх
    S('file-dirfull', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')], [(23, '>Каталог заполнен   ')], files=SZ,
      aprep=[CLR] + [(5, 'F%d.X' % i, b'') for i in range(126)], out={'A:0:A0.DAT': SZ['A0.DAT'], 'A:0:A1.DAT': SZ['A1.DAT']}, wait=1500),
    # одна запись, файлу нужно две: копии нет
    S('file-dirfull2', [(0, 'Down'), (20, 'Down'), (20, 'Down'), (30, '5'), (100, 'Return'), (60, 'Return'), (900, 'Space'), (200, 'Tab'), (100, '7'), (60, 'Return')], [(0, 'A: 0 файлов')], files=SZ,
      aprep=[CLR] + [(5, 'F%d.X' % i, b'') for i in range(127)], gone=('A:0:A3.DAT',), wait=900),
    # и то же с заменой: прежний A3.DAT
    S('file-dirfull3', [(0, 'Down'), (20, 'Down'), (20, 'Down'), (30, '5'), (100, 'Return'), (60, 'Return'), (100, 'Y'), (900, 'Space')], [(0, 'A: ')], files=SZ,
      aprep=[CLR, (0, 'A3.DAT', F1)] + [(5, 'F%d.X' % i, b'') for i in range(127)], touch=('A:0:A3.DAT',), wait=900),
    # каталог C: (64 записи) полон - прямая запись, экстент кончается
    S('file-dirfullc', [(0, 'F8')] + [(10, 'F8')] * 47 + [(60, '5'), (100, 'Return'), (60, 'Return')], [(23, '>Каталог заполнен   ')], c=False,
      aprep=[CLR] + [(0, 'A%02d.X' % i, bytes([i]) * 128 if i < 24 else b'') for i in range(48)], wait=3000),
    # группа с заменой: нет, да, нет, да
    S('file-grpny', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return'), (150, 'N'), (150, 'Y'), (300, 'N'), (150, 'Y')],
      [(0, 'A: 4 файла'), (23, 'C>  ')], files={'A1.T': F1, 'A2.T': F2, 'A3.T': F3, 'A4.T': F4},
      aprep=[CLR, (0, 'A1.T', F4), (0, 'A2.T', F3), (0, 'A3.T', F2, 1), (0, 'A4.T', F1, 2)],
      out={'A:0:A1.T': F4, 'A:0:A2.T': F2, 'A:0:A3.T': F2, 'A:0:A4.T': F4}, wait=500),
    # переименование группы с совпадением имён
    S('file-renmask', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '6'), (60, 'Shift')][:1] + [(60, '.'), (20, 'B'), (20, 'Return'), (150, 'N'), (150, 'Y')],
      [(23, 'C>  ')], files={'A1.D': F1, 'A1.T': F2, 'A2.D': F3, 'A2.T': F4},
      out={'C:0:A1.B': F1, 'C:0:A1.T': F2, 'C:0:A2.B': F4}, gone=('C:0:A1.D', 'C:0:A2.D', 'C:0:A2.T'), wait=400),
    # СС+5 маской на тот же диск, с совпадением
    S('file-cpmask', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, ss('6')), (60, '.'), (20, 'B'), (20, 'Return'), (60, 'C'), (60, 'Return'), (150, 'N'), (250, 'Y')],
      [(23, 'C>  ')], files={'A1.D': F1, 'A1.T': F2, 'A2.D': F4, 'A2.T': F1 + F2},
      out={'C:0:A1.B': F1, 'C:0:A1.T': F2, 'C:0:A2.B': F1 + F2, 'C:0:A1.D': F1, 'C:0:A2.D': F4, 'C:0:A2.T': F1 + F2}, wait=400),
    # отмены на каждом шаге - ничего не меняется
    S('file-cancel', [(0, '5'), (100, 'Escape'), (60, '5'), (100, 'Return'), (60, 'Escape'), (60, ss('6')), (80, 'Escape'), (60, ss('6')), (80, 'X'),
                         (20, 'Return'), (60, 'Escape'), (60, '6'), (80, 'Escape'), (60, '6'), (80, 'X'), (30, 'Escape'), (60, '8'), (80, 'Return'), (60, '8'), (80, 'Escape')],
      [(2, 'A        TXT'), (23, 'C>  '), (24, '1Помощь')], files={'A.TXT': LINES}, strict=True, out={'C:0:A.TXT': LINES}, gone=('C:0:X.TXT', 'A:0:A.TXT', 'A:0:X.TXT'), wait=200),
    # A: -> D: впритык (234 КБ; у RDS через блоки 180-195), потом D: -> B:
    S('file-dmax', [(0, 'Tab'), (40, '7'), (60, 'Right'), (40, 'Return'), (200, 'Tab'), (40, '5'), (100, 'Return'), (60, 'Return'),
                       (5000, '7'), (60, 'Right'), (40, 'Return'), (300, 'Tab'), (40, '5'), (100, 'Return'), (60, 'Return'), (5000, 'Tab')],
      [(0, 'D: 1 файл, 0K')], c=False, kd2=True, bfdd='blank', aprep=[CLR, (0, 'A.DAT', BIG[:234 * 1024])],
      out={'D:0:A.DAT': BIG[:234 * 1024], 'B:0:A.DAT': BIG[:234 * 1024]}, wait=200),
    # на килобайт больше: заполнен, D: пуст
    # замена: новый не влезет и на место прежнего - прежний цел, группа дальше не идёт
    S('file-fullover', [(0, '5'), (100, 'Return'), (60, 'Return'), (100, 'Y')], [(23, 'Мало места - прежний файл не тронут')],
      files={'A.DAT': F1}, c=False, aprep=[CLR, (0, 'A.DAT', MED)], kept={'C:0:A.DAT': F1}, wait=400),
    # замена в тесноте: влезает только на место прежнего - заменить; свободно 4 КБ + 18 КБ прежнего,
    # а нужно 24 - нет (DSM систем на 2 блока больше образа в 82 цилиндра, их и считает)
    S('file-tightover', [(0, '5'), (100, 'Return'), (60, 'Return'), (100, 'Y')], [],
      files={'A.DAT': MED[:20 * 1024]}, aprep=[CLR, (0, 'A.DAT', F3), (0, 'Z.DAT', bytes(756 * 1024))],
      out={'A:0:A.DAT': MED[:20 * 1024]}, wait=900),
    S('file-tightover2', [(0, '5'), (100, 'Return'), (60, 'Return'), (100, 'Y')], [(23, 'Мало места - прежний файл не тронут')],
      files={'A.DAT': MED[:24 * 1024]}, aprep=[CLR, (0, 'A.DAT', F3), (0, 'Z.DAT', bytes(758 * 1024))],
      kept={'A:0:A.DAT': F3}, wait=900),
    S('file-dover', [(0, 'Tab'), (40, '7'), (60, 'Right'), (40, 'Return'), (200, 'Tab'), (40, '5'), (100, 'Return'), (60, 'Return'),
                       (5000, 'Space')],
      [(0, 'D: 0 файлов, 234K')], c=False, kd2=True, aprep=[CLR, (0, 'A.DAT', BIG[:235 * 1024])], gone=('D:0:A.DAT',), wait=300),
    # винчестер 0001 -> 0002, 530 КБ, потом меньшим поверх большего
    S('file-hh', [(0, '7'), (60, 'Left'), (30, 'Return'), (150, 'Return'), (200, '3'), (10, '2'), (10, 'Return'), (300, 'Tab'), (40, 'Down'),
                     (40, '5'), (100, 'Return'), (60, 'Return'), (9000, 'Tab')],
      [(1, '0002')], hdd=True, hprep=[(0, None, b'', 0, 1), (0, 'A.DAT', BIG, 0, 1), (3, 'A.DAT', F3, 0, 2)], out={'H2:0:A.DAT': BIG, 'H2:3:A.DAT': F3}, wait=200),
    # знаки имён
    S('file-chars', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')], [(0, 'C: ')], c=False,
      aprep=[CLR, (0, "!#$%&'().-@^", F1), (0, 'a_{}~.txt', F2), (0, 'ABCDEFGH', F3), (0, '0+1.`|/', F4)],
      out={"C:0:!#$%&'().-@^": F1, 'C:0:a_{}~.txt': F2, 'C:0:ABCDEFGH.': F3, 'C:0:0+1.`|/': F4}, wait=600),
    # то же на экстентах прямой записи: на C: одна запись каталога, файлу нужно две
    S('file-dirfullc2', [(0, 'F8')] + [(10, 'F8')] * 37 + [(60, '5'), (100, 'Return'), (60, 'Return')], [(23, 'заполнен')], c=False, os_=('t72',),
      aprep=[CLR] + [(0, 'A%02d.X' % i, bytes([i]) * 128) for i in range(36)] + [(0, 'B.X', F3), (0, 'C.X', F1)], gone=('C:0:B.X',), wait=3000),
    # признаки копии: R/O и SYS переходят, и замена с ними
    S('file-attrcp', [(0, 'F8')] + [(10, 'F8')] * 2 + [(30, '5'), (100, 'Return'), (60, 'Return'), (400, 'Tab'), (60, 'Home'), (60, '8'), (60, 'Left'), (40, 'Return')],
      [(23, 'A1.T (защищен)')], c=False, aprep=[CLR, (0, 'A1.T', F4, 1), (0, 'A2.T', F3, 2), (0, 'A3.T', F2, 3)],
      out={'C:0:A1.T': F4, 'C:0:A2.T': F3, 'C:0:A3.T': F2}, wait=100),
    # удаление группы: N на защищённом, Y на системном
    S('file-delny', [(0, 'F8')] + [(10, 'F8')] * 3 + [(60, '8'), (60, 'Left'), (40, 'Return'), (150, 'N'), (150, 'Y'), (300, 'Up'), (30, 'Down'), (30, '3')],
      [], c=False, junk=True, aprep=[CLR, (0, 'A1.T', F4, 1), (0, 'A2.T', F3, 2), (0, 'A3.T', F2), (0, 'A4.T', F1), (0, 'B.T', F1)],
      out={'A:0:A1.T': F4, 'A:0:B.T': F1}, gone=('A:0:A2.T', 'A:0:A3.T', 'A:0:A4.T'), wait=300),
    # АР2 посреди группы A: -> C:: текущий файл цел, дальше не идёт
    S('file-escgrp', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return'), (40, 'Escape')],
      [(24, '1Помощь'), (23, 'C>  ')][:1], c=False, aprep=[CLR, (0, 'A1.T', F3), (0, 'A2.T', F3), (0, 'A3.T', F3), (0, 'A4.T', F3)], gone=('C:0:A4.T',), wait=900),
    # источник не читается, у приёмника был свой файл
    # C: -> A: (0001), сразу СС+3 A: -> B: (0002), потом ещё файл на B:, удалить на B: старый
    S('file-dcopyseq', [(0, '5'), (100, 'Return'), (60, 'Return'), (300, '7'), (60, 'Left'), (30, 'Return'), (150, 'Return'), (200, '3'), (10, '2'), (10, 'Return'),
                    (300, 'Tab'), (60, ss('5')), (60, 'Y'), (1800, 'Tab'), (100, '7'), (60, 'Right'), (40, 'Return'), (200, 'Down'), (60, '5'), (100, 'B'), (60, 'Return'), (600, 'Tab'), (60, 'Down'), (60, 'Down'), (60, '3')],
      [], hdd=True, junk=True, files={'A.T': F1, 'A.U': F3}, hprep=[(0, None, b'', 0, 1), (0, 'Z.DAT', MED, 0, 1), (1, 'Y.DAT', F4, 0, 1), (0, 'W.DAT', F3, 0, 2), (0, 'V.DAT', MED, 0, 2)],
      out={'H1:0:Z.DAT': MED, 'H1:0:A.T': F1, 'H2:0:A.T': F1, 'H2:0:A.U': F3, 'H2:0:Z.DAT': MED, 'H2:1:Y.DAT': F4}, gone=('H2:0:W.DAT', 'H2:0:V.DAT'), wait=300),
    # то же на дисководах
    S('file-dcopyfd', [(0, 'Tab'), (40, '7'), (60, 'Left'), (40, 'Return'), (200, 'Tab'), (60, ss('5')), (60, 'Y'), (9000, 'Tab'), (100, 'Down'), (60, '8'), (60, 'Left'), (40, 'Return'), (300, 'Tab'),
                          (60, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return'), (200, '5'), (100, 'Return'), (60, 'Return'), (900, 'Tab')],
      [(0, 'B: 2 файла')], c=False, bfdd='blank', files={'A.T': F3}, aprep=[CLR, (0, 'X.DAT', F4), (0, 'Z.DAT', MED)], bprep=[(0, 'Q.DAT', MED)],
      out={'B:0:X.DAT': F4, 'B:0:A.T': F3, 'A:0:Z.DAT': MED}, gone=('B:0:Q.DAT', 'B:0:Z.DAT'), wait=300),
    # список дискет: «8» очистка 0001, она на A:; потом копия на A:
    S('file-clrcp', [(0, 'Return'), (260, '8'), (60, 'Y'), (300, 'Escape'), (300, 'Tab'), (60, '5'), (100, 'Return'), (60, 'Return'), (600, 'Tab')],
      [(0, 'A: 1 файл')], hdd=True, c=False, files={'A.T': F3}, out={'H1:0:A.T': F3}, gone=('H1:0:A.TXT',), wait=200),
    # список: «5» 0001 -> 0002, она стоит на B:, потом файл на B:
    S('file-hlcp', [(0, '7'), (60, 'Left'), (30, 'Return'), (150, 'Return'), (200, '3'), (10, '2'), (10, 'Return'), (300, 'Tab'), (100, 'Return'), (300, '5'), (100, '2'), (20, 'Return'), (60, 'Y'),
                       (1600, 'Escape'), (300, 'Tab'), (60, '7'), (60, 'Right'), (40, 'Return'), (200, '5'), (100, 'B'), (60, 'Return'), (600, 'Tab'), (60, 'Down'), (60, '3')],
      [], hdd=True, junk=True, files={'A.T': F3}, hprep=[(0, None, b'', 0, 1), (0, 'Z.DAT', MED, 0, 1), (0, 'V.DAT', MED, 0, 2)],
      out={'H2:0:Z.DAT': MED, 'H2:0:A.T': F3}, gone=('H2:0:V.DAT',), wait=300),
    # обе панели A:, СС+5 с A: на A: (дискета), пользователю 3, потом удаление у 0
    S('file-a2p', [(0, '7'), (60, 'Left'), (30, 'Left'), (40, 'Return'), (200, ss('6')), (80, 'Q'), (20, 'Return'), (60, 'A'), (60, 'Return'), (600, 'Home'), (60, '5'), (100, 'Return'), (60, '3'),
                      (600, 'Home'), (60, '8'), (60, 'Left'), (40, 'Return'), (400, 'Tab'), (100, 'Down'), (60, '3')], [], junk=True,
      aprep=[CLR, (0, 'A.T', F3), (0, 'B.T', F2)], out={'A:0:Q.T': F3, 'A:3:A.T': F3, 'A:0:B.T': F2}, wait=300),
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
    S('dir-junk', [], [(0, ' 32 файла,'), (2, '║ARC2     COM│')], absent=[(None, 'user 3'), (None, 'user 7')],
      c=False, dirjunk=True),
    # записи каталога из нулей (0001_Boot платы): не файлы, пустых строк нет
    S('dir-zero', [], [(0, ' 32 файла,'), (2, '║ARC2     COM│')], absent=[(None, 'user 3'), (2, '║    ')],
      c=False, dirjunk='zero'),
    S('start', [], [(0, 'C: '), (0, 'A: '), (23, 'A>'), (24, '1Помощь'), (24, '8Убрать 9       0Экран')],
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
    # Ф4/Ф1 подряд - сдвигом экрана: шапка и подсказка на месте
    S('view-lines', [(0, '3'), (150, 'F4')] + [(30, 'F4')] * 5 + [(30, 'F1')] * 3,
      [(0, 'Строка     4'), (1, '004 The quick'), (22, '025 The quick'), (24, 'F1')],
      junk=True, files={'A.TXT': LINES}, wait=100),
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
      room=True, files={'A.BIN': bytes((i >> 8) & 0xFF for i in range(0x11000))}, wait=200,
      os_=('t72',)),                    # 68 КБ и RDS.COM на стендовом C: не влезают
    S('view-hex-bigf', [(0, '3'), (120, 'F5'), (100, 'Right Alt'), (40, 'Q'), (20, 'Z'), (20, 'Return')],
      [(0, 'Адрес 08FF0'), (1, '08FF0     8F 8F 8F 8F 8F 8F 8F 8F  8F 8F 8F 8F 8F 8F 8F 51'), (2, '09000     5A 90')],
      files={'A.BIN': bytes(0x51 if i == 0x8FFF else 0x5A if i == 0x9000 else (i >> 8) & 0xFF
                            for i in range(0xA000))}, wait=600),
    S('view-hex-end', [(0, '3'), (120, 'F5')] + [(60, 'Down')] * 8,
      [(0, 'Адрес 003F0'), (1, '003F0     F0 F1 F2 F3 F4 F5 F6 F7  F8 F9 FA FB FC FD FE FF')], absent=[(2, '00400')],
      files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    # Ф4, Ф1 в hex - сдвигом экрана и одной новой строкой (и в узком виде, Ф7)
    S('view-hex-f4', [(0, '3'), (120, 'F5'), (100, 'F4'), (40, 'F4'), (40, 'F4'), (40, 'F1')],
      [(1, '00020     20 21 22 23 24 25 26 27  28'), (22, '00170     70 71 72 73 74 75 76 77  78'),
       (22, '7F      pqrstuvwxyz{|}~.')], files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    S('view-hex-f4w', [(0, '3'), (120, 'F5'), (100, 'F7'), (100, 'F4'), (40, 'F4'), (40, 'F4'), (40, 'F1')],
      [(1, '00020     20 21 22 23 24 25 26 27  28'), (22, '00170     70 71 72 73')],
      files={'A.BIN': bytes(range(256)) * 4}, wait=150),
    S('view-hex-back', [(0, '3'), (120, 'Down'), (100, 'F5'), (100, 'F5')],
      [(0, 'Строка    22'), (1, '022 The quick'), (24, 'F5Hex')], files={'A.TXT': LINES}, wait=150),
    # «4» - свой редактор: шапка, текст, курсор; F2 пишет, просмотр видит правку
    S('edit-open', [(0, '4')],
      [(0, 'Правка  C:A.TXT'), (0, 'Строка     1  Колонка   1'), (1, '001 The quick'), (22, '022 The quick'),
       (24, 'F2Запись')], files={'A.TXT': LINES}, wait=150),
    # правка самого ИМЯ.$$$: временный - ИМЯ.$$%, а не он сам (стирался файл)
    S('edit-dollar', [(0, '4'), (150, 'X'), (20, 'Y'), (20, 'F2'), (200, '3')],
      [(1, 'XY001 The quick'), (2, '002 The quick')], files={'A.$$$': LINES}, out={'C:0:A.$$$': b'XY' + LINES},
      wait=150),
    S('edit-type', [(0, '4'), (150, 'X'), (20, 'Y'), (20, 'F2'), (200, '3')],
      [(1, 'XY001 The quick'), (2, '002 The quick')], files={'A.TXT': LINES}, out={'C:0:A.TXT': b'XY' + LINES},
      wait=150),
    S('edit-enter', [(0, '4'), (150, 'Down'), (20, 'Down'), (20, 'Return'), (20, 'F2'), (200, '3')],
      [(1, '001 The'), (2, '002 The'), (4, '003 The')], absent=[(3, 'The')], files={'A.TXT': LINES},
      out={'C:0:A.TXT': b'\r\n'.join(LINES.split(b'\r\n')[:2] + [b''] + LINES.split(b'\r\n')[2:])}, wait=150),
    # курсор ниже последней строки - экран вверх (портом 3 без блиттера,
    # COPY с ним): строки, шапка, подвал на местах; назад - вниз
    S('edit-scroll', [(0, '4'), (150, 'Down')] + [(12, 'Down')] * 24,
      [(0, 'Строка    26'), (1, '005 The'), (21, '025 The'), (22, '026 The'), (24, 'F1')],
      junk=True, files={'A.TXT': LINES}, wait=160),
    S('edit-scroll-up', [(0, '4'), (150, 'Down')] + [(12, 'Down')] * 24 + [(12, 'Up')] * 25,
      [(0, 'Строка     1'), (1, '001 The'), (22, '022 The'), (24, 'F1')],
      junk=True, files={'A.TXT': LINES}, wait=160),
    S('edit-scroll-esc', [(0, '4'), (150, 'Down')] + [(12, 'Down')] * 24 + [(20, 'Escape')],
      [(0, 'C: '), (22, '╚═══'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=100),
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
    # курсор за край окна на строку - сдвиг экрана, строки - прежняя и новая
    S('hex-scrl-dn', [(0, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 21,
      [(1, '00010     6F 77 6E 20'), (22, '00160     7A 79 20')], files={'A.TXT': LINES}, wait=150),
    # указатель мыши на адресе строки 10: ход курсора и прокрутка его не портят
    S('hex-mptr', [(0, 'm:12:150:0'), (20, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 11,
      [(10, '00090     ')], files={'A.TXT': LINES}, wait=150),
    S('hex-mptr2', [(0, 'm:12:150:0'), (20, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 24
      + [(30, 'Up')] * 12, [(10, '000D0     ')], files={'A.TXT': LINES}, wait=150),
    S('hex-scrl-ud', [(20, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 24
      + [(30, 'Up')] * 12, [(10, '000D0     ')], files={'A.TXT': LINES}, wait=150),
    S('view-scrl25', [(0, '3'), (300, 'F4')] + [(30, 'F4')] * 24, [(1, '026 The quick')],
      files={'A.TXT': LINES}, wait=150),
    S('view-hex-f4x6', [(0, '3'), (150, 'F5'), (250, 'F4')] + [(30, 'F4')] * 5, [(1, '00060     ')],
      files={'A.TXT': LINES}, wait=150),
    S('hex-scrl-esc2', [(0, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 40 + [(30, 'Escape')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    S('view-hex-esc3', [(0, '3'), (150, 'F5'), (250, 'F4')] + [(30, 'F4')] * 15 + [(30, 'Escape')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    # выход после прокрутки по строке: сдвиг экрана - снова FFh, панели ровно
    S('hex-scrl-esc', [(0, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 23 + [(30, 'Up')] * 24
      + [(30, 'Escape')], [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    S('view-hex-esc', [(0, '3'), (150, 'F5'), (150, 'F4'), (30, 'F4'), (30, 'F4'), (30, 'F1'), (30, 'Escape')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    S('view-hex-esc2', [(0, '3'), (150, 'F5'), (150, 'F4'), (3, 'Escape')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    S('hex-scrl-up', [(0, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 21 + [(30, 'Up')] * 22,
      [(1, '00000'), (22, '00150')], files={'A.TXT': LINES}, wait=150),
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
    # выход с вопросом после прокрутки на строку: сдвиг экрана - снова FFh
    S('hex-quit-scrl', [(0, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 30 + [(30, '4'), (20, '1'),
                        (20, 'Escape'), (40, 'Y'), (150, 'Return')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    # заставка в прокрученном hex, потом выход
    S('hex-scr-esc', PAUSE1 + [(60, '4'), (150, 'F5'), (250, 'Down')] + [(30, 'Down')] * 30
      + [(700, 'Space'), (60, 'Down'), (60, 'Escape')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    # hex просмотра: F4 до конца и F1 обратно с автоповтором, выход
    # серии через 2-4 кадра - только T-72: под RDS стенд держит каждую
    # клавишу 6 кадров, и серия отстаёт от снимка на тысячи кадров
    S('view-hex-f4f1', [(0, '3'), (150, 'F5'), (250, 'F4')] + [(4, 'F4')] * 140 + [(4, 'F1')] * 140
      + [(400, 'Escape')], [(0, 'C: '), (2, '║A        BIN'), (24, '1Помощь')],
      files={'A.BIN': bytes(range(256)) * 8}, wait=300, os_=('t72',)),
    S('view-hex-f4f1f', [(0, '3'), (150, 'F5'), (250, 'F4')] + [(2, 'F4')] * 150 + [(2, 'F1')] * 150
      + [(1500, 'Escape')], [(0, 'C: '), (2, '║A        BIN'), (24, '1Помощь')],
      files={'A.BIN': bytes(range(256)) * 9}, wait=300, os_=('t72',)),
    S('view-hex-f4f1g', [(0, '3'), (150, 'F5'), (250, 'F4')] + [(2, 'F4')] * 47 + [(2, 'F1')] * 3
      + [(600, 'Escape')], [(0, 'C: '), (2, '║A        BIN'), (24, '1Помощь')],
      files={'A.BIN': bytes(range(256)) * 9}, wait=300),
    S('view-hex-f4f1a', [(0, 'Tab'), (60, '3'), (250, 'F5'), (300, 'F4')] + [(2, 'F4')] * 150 + [(2, 'F1')] * 150
      + [(900, 'Escape')], [(0, 'C: '), (2, '║AA       BIN'), (24, '1Помощь')],
      afiles={'AA.BIN': (0, bytes(range(256)) * 9)}, wait=400, os_=('t72',)),
    S('view-hex-f4f1s', [(0, '3'), (150, 'F5'), (250, 'F4')] + [(30, 'F4')] * 120 + [(30, 'F1')] * 120
      + [(60, 'Escape')], [(0, 'C: '), (2, '║A        BIN'), (24, '1Помощь')],
      files={'A.BIN': bytes(range(256)) * 8}, wait=200),
    S('view-scr-esc', PAUSE1 + [(60, '3'), (150, 'F5'), (250, 'F4')] + [(30, 'F4')] * 5
      + [(700, 'Space'), (60, 'Escape')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    S('sys-scr2', PAUSE1 + [(60, 'Space')], [], absent=[(0, 'C: '), (24, '1Помощь')], wait=700, junk='all'),
    S('sys-scr', PAUSE1 + [(60, 'Space')] + [(700, 'Space'), (60, 'Space')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=150),
    S('hexed-esc-view', [(0, '4'), (150, 'F5'), (250, 'Down')] + [(4, 'Down')] * 30
      + [(60, 'Escape'), (200, '3'), (200, 'Escape')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=200, junk='all'),
    S('hexed-esc-sys', [(0, '4'), (150, 'F5'), (250, 'Down')] + [(4, 'Down')] * 30
      + [(60, 'Escape'), (200, 'Space'), (200, 'Space')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=200, junk='all'),
    S('view-hex-edq', [(0, '3'), (150, 'F5'), (250, 'F4')] + [(30, 'F4')] * 12 + [(30, '4'), (20, '1'),
                       (20, 'Escape'), (40, 'Y'), (150, 'Return')],
      [(0, 'C: '), (2, '║A        TXT'), (24, '1Помощь')], files={'A.TXT': LINES}, wait=300),
    S('hex-quit', [(0, '4'), (150, 'F5'), (150, '4'), (20, '1'), (20, 'Escape'), (40, 'Y'), (100, '3')],
      [(1, '001 The quick')], files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES}, wait=150),
    # правка не записана: F5 - вопрос, Y - запись, потом hex на месте курсора
    S('hex-save', [(0, '4'), (150, 'X'), (20, 'F5'), (40, 'Y')],
      [(0, ' Hex  '), (0, 'Адрес 00001'), (1, '00000     58 30 30 31')],
      files={'A.TXT': LINES}, out={'C:0:A.TXT': b'X' + LINES}, wait=300),
    # то же на файле ниже FM.EDT в списке (после записи курсор - на нем же)
    S('hex-save-z', [(0, 'Down')] + [(10, 'Down')] * 30 + [(30, '4'), (150, 'X'), (20, 'F5'), (40, 'Y')],
      [(0, ' Hex  '), (0, 'C:ZZ.TXT'), (0, 'Адрес 00001'), (1, '00000     58 30 30 31')],
      files={'ZZ.TXT': LINES}, out={'C:0:ZZ.TXT': b'X' + LINES}, wait=300),
    # F5 с правкой: N - правка долой, hex - на файле с диска; АР2 - остаемся
    S('hex-save-n', [(0, '4'), (150, 'X'), (20, 'F5'), (40, 'N')],
      [(0, ' Hex  '), (1, '00000     30 30 31')],
      files={'A.TXT': LINES}, out={'C:0:A.TXT': LINES}, wait=300),
    S('hex-save-esc', [(0, '4'), (150, 'X'), (20, 'F5'), (40, 'Escape')],
      [(0, 'Правка  C:A.TXT'), (1, 'X001 The quick')], absent=[(0, 'Hex')], files={'A.TXT': LINES}, wait=100),
    S('hex-save-q', [(0, '4'), (150, 'X'), (20, 'F5')],
      [(23, 'Правки не записаны. Записать? (Y - да, N - нет, АР2 - отмена)')], files={'A.TXT': LINES}, wait=40),
    # после записи и выхода курсор панели - на записанном файле
    S('edit-save-cur', [(0, 'Down')] + [(10, 'Down')] * 30 + [(30, '4'), (150, 'X'), (20, 'F2'), (150, '3')],
      [(0, 'C:ZZ.TXT')], files={'ZZ.TXT': LINES}, out={'C:0:ZZ.TXT': b'X' + LINES}, wait=150),
    # правки в 12 записях подряд по страницам (F4 - курсор на 336 байт), запись F2
    S('hex-many', [(0, '4'), (150, 'F5'), (150, '4'), (10, '1')] +
      sum([[(10, 'F4'), (80, '4'), (20, chr(0x32 + i % 8))] for i in range(11)], []) +
      [(20, 'F2'), (200, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': MID}, out={'C:0:A.TXT': hexmany(MID, 12)}, wait=200),
    # цифры через 3 кадра - ни одна не теряется
    S('hex-fast', [(0, '4'), (150, 'F5'), (150, '4')] + [(3, c) for c in '1424344454647'] + [(20, 'F2'), (200, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': LINES}, out={'C:0:A.TXT': b'ABCDEFG' + LINES[7:]}, wait=200),
    # хранилище правок - 63 записи (до M_ESCR): 64-я - «Много правок», F2 пишет 63, потом и 64-ю
    S('hex-full', [(0, '4'), (150, 'F5'), (150, 'F1')] + sum([hexat(k * 128, '41') for k in range(64)], []) +
      [(60, 'F2')] + hexat(63 * 128, '41') + [(60, 'F2'), (100, 'Escape')],
      [(None, 'A        TXT')], files={'A.TXT': MID},
      out={'C:0:A.TXT': bytes(0x41 if i % 128 == 0 and i < 64 * 128 else c for i, c in enumerate(MID))}, wait=200),
    S('hex-fullm', [(0, '4'), (150, 'F5'), (150, 'F1')] + sum([hexat(k * 128, '41') for k in range(64)], []),
      [(23, 'Много правок: сохрани (F2)'), (0, '*')], files={'A.TXT': MID}, os_=('t72',), wait=20),
    # далеко: конец 27 КБ (СТР), hex там, назад - строка 601
    S('hex-far', [(0, '4'), (150, 'F8'), (250, 'F5'), (200, 'F5')],
      [(0, 'Строка   601  Колонка   1')], files={'A.TXT': MID}, out={'C:0:A.TXT': MID}, wait=600),
    S('hex-far2', [(0, '4'), (150, 'F8'), (250, 'F5')],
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
      [(0, 'Строка   601  Колонка   2'), (21, '0600 The quick'), (22, 'Z')], room=True, files={'A.TXT': MID}, wait=500),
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
      [(1, 'A0001 The quick')], files={'A.TXT': MID[:18000] + b'\r\n\x1a'}, room=True, wait=200),
    # места на ИМЯ.$$$ нет (C: занят B.DAT): сообщение, правка продолжается, исходный цел
    S('edit-savefull', [(0, '4'), (300, 'F8'), (300, 'F7'), (300, 'A'), (20, 'F2')],
      [(23, 'Нет места - файл не записан'), (1, 'A0001 The')], files={'A.TXT': MID, 'B.DAT': FILL}, wait=2000, c_home=True),
    S('edit-savefull2', [(0, '4'), (300, 'F8'), (300, 'F7'), (300, 'A'), (20, 'F2'), (600, 'Escape'),
                         (60, 'Y'), (200, '3')],
      [(1, '0001 The quick')], absent=[(1, 'A0001')], files={'A.TXT': MID, 'B.DAT': FILL}, wait=200, c_home=True),
    S('edit-mid', [(0, '4'), (300, 'F4')] + [(60, 'F4')] * 14 + [(60, 'M'), (20, 'F2'), (600, '3'), (300, 'F8'),
                   (60, '3'), (20, '1'), (20, '6'), (20, 'Return')],
      [(1, 'M0316 The quick'), (2, '0317 The quick')], files={'A.TXT': MID[:18000] + b'\r\n\x1a'}, room=True, wait=600),
    # ↖ и СТР без чтения (ссылки на исходный): повторный СТР, правка посередине,
    # перевод строки - номер строки в конце из счёта 0Ah; запись - целиком
    S('edit-jump', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F8')],
      [(0, 'Строка   601  Колонка   1'), (21, '0600 The quick')], files={'A.TXT': MID}, wait=60),
    S('edit-jump2', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F4'), (60, 'F4'), (60, 'Q'), (20, 'Return'),
                     (20, 'F8'), (300, 'F7'), (300, 'F8')],
      [(0, 'Строка   602  Колонка   1  *'), (21, '0600 The quick')], room=True, files={'A.TXT': MID}, wait=300),
    S('edit-jump3', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F4'), (60, 'F4'), (60, 'Q'), (20, 'Return'),
                     (20, 'F8'), (300, 'Z'), (20, 'F7'), (300, 'F2'), (600, '4'), (200, 'F8')],
      [(0, 'Строка   602  Колонка   2'), (20, '0599 The quick'), (21, '0600 The quick'), (22, 'Z')],
      room=True, files={'A.TXT': MID}, wait=300),
    S('edit-jump4', [(0, '4'), (300, 'F8'), (300, 'F7'), (60, 'F4'), (60, 'F4'), (60, 'Q'), (20, 'Return'),
                     (20, 'F2'), (600, '4'), (200, 'F4'), (60, 'F4')],
      [(0, 'Строка    43'), (1, 'Q'), (2, '0043 The quick')], absent=[(1, 'The')], files={'A.TXT': MID400}, room=True, wait=100),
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
    S('medit-ss4', [(0, ss('4'))], [(1, '~~~~~')], absent=[(0, 'Правка'), (0, 'свободно')],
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
    S('copy-dd', [(0, '5'), (100, 'D'), (40, 'Return'), (900, 'Tab'), (40, '7'), (60, 'Right'),
                  (30, 'Right'), (30, 'Right'), (40, 'Return'), (150, 'Tab'), (40, '8'), (60, 'Left'),
                  (40, 'Return'), (150, 'Tab'), (40, '5'), (100, 'C'), (40, 'Return'), (900, 'Tab'),
                  (40, '3'), (150, 'F8'), (60, '9'), (20, '0'), (20, '0'), (20, 'Return')],
      [(1, '0900 The quick'), (20, '0919 The quick')], files={'A.TXT': LONG}, kd2=True, room=True, wait=800),
    # Ровно 16 КБ (экстент полон, следующего нет) C: -> D: без дисковода: ф.15
    # на несуществующий экстент T-72 искала бы на A: - ошибка диска
    S('copy-16k', [(0, '5'), (100, 'D'), (40, 'Return'), (900, 'Tab'), (40, '7'), (60, 'Right'),
                   (30, 'Right'), (30, 'Right'), (40, 'Return'), (150, '3'), (150, 'F8'), (60, '3'), (20, '4'), (20, '8'), (20, 'Return')],
      [(1, '0348 The quick brown fox ju'), (2, '')], absent=[(None, 'Ошибка'), (None, 'БСВВ')],
      files={'A.TXT': LONG[:16384]}, kd2=True, os_=('t72',), rom='os-t72k.rom', wait=800),
    # FM только на дискете A:, запуск с A: - ставит себя на C: и работает оттуда
    S('install', [], [(23, 'A>'), (24, '1Помощь')], c=False, on_a=True, wait=900),
    # «A:FM» при текущем C: (INITIAL.SUB дискеты поставки): FM.OVL - на диске
    # из команды, как у CO (3E98), а не на текущем
    S('install-ac', [], [(0, 'C: '), (23, 'A>'), (24, '1Помощь')], absent=[(None, 'FM.OVL')],
      c=False, on_a=True, d_cmd=True, wait=900),
    # FM.ZGR на A: - вслед за FM на C: переезжают файлы списка (как CO.ZGR):
    # строчные буквы и пробелы - ничего, нет на A: - мимо, после «.» - конец
    S('install-zgr', [(800, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'C: '), (None, 'ZA1      COM'), (None, 'ZB2      COM')],
      absent=[(None, 'XYZ      COM'), (None, 'A: ')], c=False, on_a=True,
      files={'FM.ZGR': b'ZA1.COM\r\n\r\n  zb2.com\r\nNONE.COM\r\n.\r\nXYZ.COM\r\n\x1a',
             'ZA1.COM': b'S' * 300, 'ZB2.COM': b'K' * 3000}, afiles={'XYZ.COM': (0, b'X' * 200)}, wait=150),
    # «НОВОЕ=ИМЯ» в FM.ZGR (автозапуск RDS): файл с A: на C: - под другим именем, прочие - под своим
    S('install-zgr-as', [], [(23, 'A>'), (24, '1Помощь')], c=False, on_a=True,
      files={'FM.ZGR': b'ZA1.COM\r\nnew.bat = ZB2.C\r\nOLD.BAT=NONE.C\r\nZC3.COM\r\n.\r\n\x1a',
             'ZA1.COM': b'S' * 300, 'ZB2.C': b'K' * 300, 'ZC3.COM': b'U' * 300},
      kept={'C:0:ZA1.COM': b'S' * 300, 'C:0:NEW.BAT': b'K' * 300, 'C:0:ZC3.COM': b'U' * 300}, wait=900),
    # файл списка не влез на C: - его долой, остальной список мимо, FM работает;
    # список идёт с конца, как у CO: ZD4 - первым, до своих, ZA1 - уже мимо
    S('install-zgr-full', [(1500, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'C: '), (None, 'ZC3      COM'), (None, 'ZD4      COM'), (24, '1Помощь')],
      absent=[(None, 'ZB2      COM'), (None, 'ZA1      COM')], c=False, on_a=True,
      files={'FM.ZGR': b'ZA1.COM\r\nZB2.COM\r\nZC3.COM\r\nZD4.COM\r\n\x1a',
             'ZA1.COM': b'S' * 300, 'ZB2.COM': bytes(100 * 1024), 'ZC3.COM': b'C' * 300, 'ZD4.COM': b'D' * 300}, wait=150,
      os_=('rds',)),                    # T-72 на полном диске пишет молча, без ошибки
    # последний файл FM.ZGR (OS.COM) - первая запись каталога C:, иначе старый загрузчик в ПЗУ не грузит
    # с квазидиска; и поверх прежнего FM, занявшего эту запись
    S('install-os1-empty', [], [(23, 'A>'), (24, '1Помощь')], c=False, on_a=True, clean_c='empty', os_=('t72',),
      files={'FM.ZGR': b'ZA1.COM\r\nZA2.COM\r\nZA3.COM\r\nOS.COM', 'ZA1.COM': b'S' * 300, 'ZA2.COM': b'T' * 300, 'ZA3.COM': b'U' * 300, 'OS.COM': OSC},
      kept={'C:0:OS.COM': OSC, 'C:0:ZA1.COM': b'S' * 300}, wait=900),
    S('install-os1-old', [], [(23, 'A>'), (24, '1Помощь')], c=False, on_a=True, clean_c='old', os_=('t72',),
      files={'FM.ZGR': b'ZA1.COM\r\nZA2.COM\r\nZA3.COM\r\nOS.COM', 'ZA1.COM': b'S' * 300, 'ZA2.COM': b'T' * 300, 'ZA3.COM': b'U' * 300, 'OS.COM': OSC},
      kept={'C:0:OS.COM': OSC, 'C:0:ZA1.COM': b'S' * 300}, wait=900),
    # D: не размечен (случайные байты): FM с A: ставится на C:, D: не трогает
    S('install-dj', [], [(23, 'A>'), (24, '1Помощь')], absent=[(None, 'D:FM')], c=False, on_a=True,
      kd2='junk', wait=900),
    # «FM D:» с A: - FM ставит себя на D: (и FM.MNU, которого там нет), дом D:
    S('install-d', [(700, '7'), (60, 'Right'), (30, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'D: '), (None, 'FM       OVL'), (None, 'FM       MNU'), (None, 'FM       SWP')],
      c=False, on_a=True, kd2=True, args='D:', afiles={'FM.MNU': (0, b'0) X\r\n\x1a')}, wait=150, c_home=True),
    # «FM D:» с C:, где FM уже стоит, - копия на D:
    S('install-cd', [(700, '7'), (60, 'Right'), (30, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, 'D: '), (None, 'FM       OVL'), (None, 'FM       SWP')], c=False, kd2=True, args='D:', wait=150),
    # «FM /N» с платой: блиттер есть, но FM рисует процессором (снимок телевизора)
    S('noblit', [], [(0, 'C: '), (0, 'A: '), (24, '1Помощь')], c=False, args='/N', vblit=True),
    # /N переживает перезапуск после команды (хвост 0080h тогда чужой)
    S('noblit-run', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, 'F3')], [(23, '>DIR'), (24, '1Помощь')],
      c=False, args='/N', vblit=True, wait=60),
    # дом D: из параметра переживает перезапуск: FM.SWP пишется на D:, C: пуст от FM
    S('install-d-run', [(600, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, '7'), (60, 'Right'), (30, 'Right'),
                        (30, 'Right'), (40, 'Return')],
      [(0, 'D: '), (None, 'FM       SWP')], c=False, on_a=True, kd2=True, args='D:', wait=150, c_home=True),
    # FM.SWP создан под T-72 до RDS и попал в её блоки 180-195: FM делает его заново,
    # иначе выход портил RDS (чёрный экран); файлы и свободное место целы
    # (консоль RDS стенд не читает: система жива - значит FM из неё запускается снова)
    S('swp-rds', [(0, ss('0')), (80, 'Y'), (300, 'F'), (20, 'M'), (20, 'Return')], [(0, 'C: '), (24, '1Помощь')],
      files={'A.TXT': LINES}, swp_rds=True, os_=('rds',), wait=700, c_home=True),
    S('swp-rds-dir', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, 'F3')], [(23, '>DIR'), (24, '1Помощь')],
      files={'A.TXT': LINES}, swp_rds=True, os_=('rds',), wait=60, c_home=True),
    # FM из FM: выход - сразу в систему, в прежний FM не возвращаться; программа из второго - с возвратом
    S('nested', [(0, 'F'), (20, 'M'), (20, 'Return'), (700, ss('0')), (80, 'Y')], [],
      absent=[(24, '1Помощь'), (None, '╔'), (None, 'НГМД')], wait=600, junk=True),   # экран - системы
    S('nested-again', [(0, 'F'), (20, 'M'), (20, 'Return'), (700, ss('0')), (80, 'Y'), (400, 'F'), (20, 'M'), (20, 'Return')],
      [(24, '1Помощь'), (0, 'Диск C: ')], wait=600),
    S('nested-in', [(0, 'F'), (20, 'M'), (20, 'Return')], [(24, '1Помощь'), (0, 'Диск C: ')], wait=600),
    S('nested-run', [(0, 'F'), (20, 'M'), (20, 'Return'), (700, 'D'), (20, 'I'), (20, 'R'), (20, 'Return')],
      [(24, '1Помощь'), (0, 'Диск C: ')], wait=1200),
    # выход «0» и снова FM: C:FM.COM системный - T-72 должна его найти
    S('rerun', [(0, ss('0')), (60, 'Y'), (150, 'F'), (20, 'M'), (20, 'Return')], [(24, '1Помощь')],
      os_=('t72',), wait=400),
    S('rerun-a', [(0, ss('0')), (60, 'Y'), (150, 'F'), (20, 'M'), (20, 'Return')], [(24, '1Помощь')],
      os_=('t72',), c=False, on_a=True, wait=500),
    # FM -> выход -> RDS -> OS.COM -> T-72 с автозапуском FM: «РДС» по 000Bh осталось, но
    # система - T-72 (FM брал драйвер RDS, с блиттером экран был в чужих цветах)
    *[S('rds-t72' + x, [(0, 'Escape'), (60, '0'), (60, 'Y'), (180, 'R'), (20, 'D'), (20, 'S'), (20, 'Return'),
                        (940, 'O'), (20, 'S'), (20, 'Return'), (780, '5')], [(24, '1Помощь'), (23, 'C>C:=>A:')],
        files={'A.TXT': LINES, 'RDS.COM': open(os.path.join(FM, 'base', 'rds310.rom'), 'rb').read()},
        os_=('t72',), wait=100, fblit=b, junk=True, rds_first=True) for x, b in (('', False), ('-b', True))],
    # экран T-72 прокручен (сдвиг не FFh) - FM ставит свой, шапка в строке 0
    S('rerun-scr', [(0, ss('0')), (60, 'Y'), (150, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'),
                    (120, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (120, 'F'), (20, 'M'), (20, 'Return')],
      [(0, 'C: '), (24, '1Помощь')], os_=('t72',), wait=500),
    S('rerun-hx', [(0, ss('0')), (60, 'Y'), (150, 'F'), (20, 'M'), (20, 'Return')], [(24, '1Помощь')],
      os_=('t72',), rom='os-t72hx.rom', wait=400),
    # команда с активной A: - RDS после своего CCP читал C: с дискеты A:
    S('ret-a', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return')], [(23, 'A>'), (0, 'C: ')],
      absent=[(None, '. user 1 dir'), (0, ' 4 файла,')], c=False, wait=900),
    # команда у пользователя 1: T-72 читала 0004h (10h) как диск «Q:» и висла
    S('ret-user', [(0, 'Return'), (150, 'D'), (20, 'I'), (20, 'R'), (20, 'Return')],
      [(23, '1A>'), (3, 'U1       TXT')], absent=[(None, 'Ошибка')], c=False, wait=900,
      afiles={'U1.TXT': (1, b'x' * 300)}),
    # СС+5 в самого себя (тот же диск, пользователь, имя) - файл цел
    S('copy-self', [(0, ss('6')), (60, 'A'), (10, '.'), (10, 'T'), (10, 'X'), (10, 'T'), (10, 'Return'),
                    (60, 'C'), (40, 'Return'), (250, '3')],
      [(1, '001 The quick')], files={'A.TXT': LINES}, wait=150),
    # заставка («0»): сдвиг мыши - выход, панели снова (задача 1 fm-v06c);
    # мышь на месте - звёзды дальше
    S('scr-mouse', [(0, 'm:256:128:0'), (20, '0'), (200, 'm:200:100:0')], [(0, 'C: '), (24, '1Помощь')], wait=300),
    S('scr-still', [(0, 'm:256:128:0'), (20, '0'), (200, 'm:256:128:0')], [], absent=[(0, 'C: '), (24, '1Помощь')],
      wait=300, junk='all'),   # звёзды - не знаки
    S('scr-click', [(0, 'm:256:128:0'), (20, '0'), (200, 'm:256:128:1'), (30, 'm:256:128:0')], [(0, 'C: '), (24, '1Помощь')],
      wait=300),
    # цвета заставки - свои: небо 03 (красное), «Пауза» не задета
    # «Фон» 09 под T-72: ЭСК P - мимо ф. 2 (та разворачивала 09h в пробелы,
    # остаток последовательности печатался поверх панелей)
    S('scr-col09', [(0, ss('7')), (60, 'Right'), (30, 'Return')] + [(20, 'Left')] * 4 + [(20, 'Up')] * 9
      + [(20, 'Up'), (20, 'Down')] + [(20, 'Escape')],
      [(0, 'C: '), (24, '1Помощь')], wait=150, junk='all', os_=('t72',)),
    S('scr-color', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (30, 'Left'), (20, 'Up'), (20, 'Up'), (20, 'Up'), (20, 'Escape'),
                    (60, '0')], [], absent=[(0, 'C: ')], wait=200, junk='all', os_=('t72',)),
    S('scr-key', [(0, '0'), (200, 'Space')], [(0, 'C: '), (24, '1Помощь')], wait=200),
    # заставка в правке и просмотре: «Пауза» 0:10 - через 500 кадров; клавиша
    # съедается, экран - снова
    S('scr-edit', PAUSE1 + [(60, '4'), (700, 'Space')], [(1, '001 The quick'), (24, 'F1')],
      files={'A.TXT': LINES}, wait=150),
    S('scr-edit2', PAUSE1 + [(60, '4')], [], absent=[(1, '001 The quick'), (24, 'F1')],
      files={'A.TXT': LINES}, wait=700, junk='all'),
    S('scr-viewm', [(0, 'm:256:128:0')] + PAUSE1 + [(60, '3'), (700, 'm:200:100:0')], [(1, '001 The quick'), (24, '1')],
      files={'A.TXT': LINES}, wait=150),
    S('scr-editx', PAUSE1 + [(60, '4'), (700, 'X')], [(1, '001 The quick'), (24, 'F1')],
      files={'A.TXT': LINES}, wait=150),
    S('scr-view', PAUSE1 + [(60, '3'), (700, 'Space')], [(1, '001 The quick'), (24, '1')],
      files={'A.TXT': LINES}, wait=150),
    # заставка в вопросе («Удалить?»): клавиша съедается, вопрос - на месте
    S('scr-ask', PAUSE1 + [(60, '8'), (700, 'Space')], [(23, 'Удалить  Отмена')], wait=150),
    S('scr-ask2', PAUSE1 + [(60, '8')], [], absent=[(23, 'Удалить  Отмена')], wait=700, junk='all'),
    # и в меню «9»
    S('scr-menu', PAUSE1 + [(60, ss('7')), (700, 'Space')], [(23, 'Реж.коп.  Диск"B"  Сорт.')], wait=150),
    S('scr-menu2', PAUSE1 + [(60, ss('7'))], [], absent=[(23, 'Реж.коп.')], wait=700, junk='all'),
    # «0» без дисковода (ПЗУ k): заставка без ошибки диска на A:
    # без дисководов и дискет НЖМД (ПЗУ без НГМД): «3» во втором наборе пустая,
    # СС+3 - «НГМД не обнаружен»
    S('nofdd-ss3', [(0, 'Escape'), (40, ss('5'))], [(23, 'НГМД не обнаружен'), (24, '4Medit  5       6КсЗИ')],
      os_=('t72',), rom='os-t72k.rom', c=False, wait=60),
    # приёмник копии - диск, которого нет (D: без второго КД, B: без дисководов): копии нет
    S('copy-nod', [(0, ss('6')), (60, 'X'), (10, 'Return'), (60, 'D')], [(0, 'C: ')],
      absent=[(None, 'X        TXT'), (23, '=>')], files={'A.TXT': LINES}, wait=150, c_home=True),
    S('copy-nob', [(0, ss('6')), (60, 'X'), (10, 'Return'), (60, 'B')], [(0, 'C: ')],
      absent=[(None, 'X        TXT'), (23, '=>')], files={'A.TXT': LINES}, os_=('t72',), rom='os-t72k.rom', wait=150),
    S('blank-nofdd', [(0, '0')], [], absent=[(None, 'Ошибка'), (None, 'свободно')], os_=('t72',),
      rom='os-t72k.rom', c=False, wait=100, junk='all'),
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
    S('menu-print', [(0, '2'), (150, 'P')], [(23, 'Печать  Прямой вывод  В набор 8  В альт. код ГОСТа')],
      files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()}, wait=100),
    # «@KDSAVE [D:]»: квазидиск - в образ, назначенный ему в настройке платы (поле KD_SAVE - прежнее)
    S('kdsave', [(0, '2'), (150, 'K')], [(23, 'Квазидиск C: записан в образ KD1.edd'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', kdsaved=0, wait=300),
    S('kdsave-on', [(0, '2'), (150, 'K')], [(23, 'Квазидиск C: записан в образ KD1.edd')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd,3', kdsaved=0, wait=300),
    S('kdsave-d', [(0, '2'), (150, 'D')], [(23, 'Квазидиск D: записан в образ KD2.edd')], kd2=True,
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', kdsaved=1, wait=300),
    S('kdsave-noimg', [(0, '2'), (150, 'D')], [(23, 'Для D: образ не назначен')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,', wait=300),
    S('kdsave-bad', [(0, '2'), (150, 'X')], [(23, '@KDSAVE: диск - C: или D:')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,', wait=300),
    S('kdsave-nob', [(0, '2'), (150, 'K')], [(23, 'Нет платы с образами квазидисков')], noblit=True,
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, wait=300),
    # последней строкой пакета: сперва команды, потом «C:FM @KDSAVE» - в образе уже их итог
    S('kdsave-bat', [(0, '2'), (150, 'B')], [(23, 'Квазидиск C: записан в образ KD1.edd'), (24, '1Помощь')],
      files={'A.TXT': LINES, 'B.TXT': LINES, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', kdsaved=0,
      gone=('C:0:B.TXT',), wait=1500),
    # «@BOOT ИМЯ [/S]»: файл - на место C:OS.COM, в её же записи каталога; /S - и в образ
    S('boot', [(0, '2'), (150, 'O')], [(23, 'C:OS.COM заменена и записана в образ KD1.edd'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', kdsaved=0, osfirst=True,
      kept={'C:0:OS.COM': OSN, 'C:0:RDS2.COM': OSN}, wait=1200),
    S('boot-ext', [(0, '2'), (150, 'P')], [(23, 'C:OS.COM заменена (образа квазидиска нет)'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, noblit=True, osfirst=True, kept={'C:0:OS.COM': OSN}, wait=1200),
    S('boot-noimg', [(0, '2'), (150, 'O')], [(23, 'C:OS.COM заменена (образа квазидиска нет)'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg=',', osfirst=True, kept={'C:0:OS.COM': OSN}, wait=1200),
    S('boot-none', [(0, '2'), (150, 'Q')], [(23, '@BOOT: такого файла нет'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, osfirst=True, kept={'C:0:OS.COM': OSB}, wait=1200),
    S('boot-big', [(0, '2'), (150, 'R')], [(23, '@BOOT: файл больше 16 КБ'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK, 'BIG.COM': bytes(17000)}, osfirst=True, kept={'C:0:OS.COM': OSB}, wait=1200),
    S('boot-empty', [(0, '2'), (150, 'S')], [(23, '@BOOT: нужно имя файла и, если надо, /S'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, osfirst=True, kept={'C:0:OS.COM': OSB}, wait=1200),
    S('boot-nosave', [(0, '2'), (150, 'T')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', osfirst=True, kept={'C:0:OS.COM': OSN}, wait=1200),
    S('boot-same', [(0, '2'), (150, 'U')], [(23, '@BOOT: это и есть C:OS.COM'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, osfirst=True, kept={'C:0:OS.COM': OSB}, wait=1200),
    S('boot-same-s', [(0, '2'), (150, 'V')], [(23, 'Квазидиск C: записан в образ KD1.edd'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', kdsaved=0, osfirst=True, kept={'C:0:OS.COM': OSB}, wait=1200),
    S('boot-badopt', [(0, '2'), (150, 'W')], [(23, '@BOOT: нужно имя файла и, если надо, /S'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'RDS2.COM': OSN, 'FM.MNU': MNUK}, osfirst=True, kept={'C:0:OS.COM': OSB}, wait=1200),
    # Файл с другого диска; не читается - прежняя OS.COM цела
    S('boot-a', [(0, '2'), (150, 'A')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, afiles={'SYSA.COM': (0, OSF)}, kept={'C:0:OS.COM': OSF}),
    S('boot-a-bad', [(0, '2'), (150, 'A')], [(23, '@BOOT: файл не читается, OS.COM прежняя'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, afiles={'SYSA.COM': (0, OSF)}, fault='R:0:{SYSA.COM+14}', kept={'C:0:OS.COM': OSB}),
    S('boot-a-none', [(0, '2'), (150, 'A')], [(23, '@BOOT: такого файла нет'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, afiles={'A0.TXT': (0, LINES)}, kept={'C:0:OS.COM': OSB}),
    S('boot-a-empty', [(0, '2'), (150, 'A')], [(23, '@BOOT: диск не готов'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, afiles={'A0.TXT': (0, LINES)}, fault='E:0:@0', kept={'C:0:OS.COM': OSB}),
    S('boot-d', [(0, '2'), (150, 'E')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, kd2=True, dfiles={'SYSD.COM': OSF}, kept={'C:0:OS.COM': OSF}),
    S('boot-djunk', [(0, '2'), (150, 'E')], [(23, '@BOOT: '), (0, 'C: ')], absent=[(0, 'Меню'), (23, 'заменена')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, kd2='junk', kept={'C:0:OS.COM': OSB}),
    S('boot-nod', [(0, '2'), (150, 'E')], [(23, '@BOOT: диск не готов'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, kept={'C:0:OS.COM': OSB}),
    S('boot-e', [(0, '2'), (150, 'F')], [(23, '@BOOT: нужно имя файла и, если надо, /S'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1500, kept={'C:0:OS.COM': OSB}),
    # «X:» - по дискам C:, D:, A:, B:; берётся первый найденный, какой есть
    S('boot-x-c', [(0, '2'), (150, 'G')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK, 'RDSX.COM': OSN}, osfirst=True, wait=1800, afiles={'RDSX.COM': (0, OSF)}, kept={'C:0:OS.COM': OSN}),
    S('boot-x-a', [(0, '2'), (150, 'G')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1800, afiles={'RDSX.COM': (0, OSF)}, kept={'C:0:OS.COM': OSF}),
    S('boot-x-d', [(0, '2'), (150, 'G')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1800, kd2=True, dfiles={'RDSX.COM': OSN}, afiles={'RDSX.COM': (0, OSF)}, kept={'C:0:OS.COM': OSN}),
    S('boot-x-b', [(0, '2'), (150, 'G')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1800, bfdd='blank', bprep=[(0, 'RDSX.COM', OSN)], afiles={'A0.TXT': (0, LINES)}, kept={'C:0:OS.COM': OSN}),
    S('boot-x-none', [(0, '2'), (150, 'G')], [(23, '@BOOT: такого файла нет'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1800, afiles={'A0.TXT': (0, LINES)}, kept={'C:0:OS.COM': OSB}),
    S('boot-x-short', [(0, '2'), (150, 'G')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK, 'RDSX.COM': OSS}, osfirst=True, wait=1800, afiles={'RDSX.COM': (0, OSF)}, kept={'C:0:OS.COM': OSS}),
    S('boot-x-djunk', [(0, '2'), (150, 'G')], [(23, 'C:OS.COM заменена  '), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1800, kd2='junk', afiles={'RDSX.COM': (0, OSF)}, kept={'C:0:OS.COM': OSF}),
    S('boot-zero', [(0, '2'), (150, 'G')], [(23, '@BOOT: файл пустой'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK, 'RDSX.COM': b''}, osfirst=True, wait=1800, kept={'C:0:OS.COM': OSB}),
    # Короткий RDS.COM (128 байт, пускает RDS из RDS.SYS) - тоже система
    S('boot-rds', [(0, '2'), (150, 'Y')], [(23, 'C:OS.COM заменена и записана в образ KD1.edd'), (0, 'C: ')], absent=[(0, 'Меню')],
      files={'A.TXT': LINES, 'FM.MNU': MNUK}, osfirst=True, wait=1800, hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', kdsaved=0, os_=('rds',)),
    S('kdsave-arg', [], [(23, 'Квазидиск C: записан в образ KD1.edd'), (24, '1Помощь')], args='@KDSAVE', c=False,
      hdd=True, vfd=True, kdimg='KD1.edd,KD2.edd', kdsaved=0, wait=400),
    S('menu-tape-esc', [(0, '2'), (150, 'T'), (60, 'Escape')], [(0, 'A: '), (24, '1Помощь')],
      absent=[(0, 'Меню пользователя')], files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()},
      junk=True, wait=60),
    S('menu-sid', [(0, '2'), (150, '9')], [(1, '~~~~~')], absent=[(0, 'свободно'), (0, 'Меню')], junk=True, os_=('t72',),
      files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()}, wait=300),
    # «Квазидиски» из FM.MNU поставки: проверка ничего не меняет, формат стирает только свой диск
    S('menu-kd-chkc', KDM + [(100, '1')], [(0, 'C: '), (24, '1Помощь')], kd2=True, files=KDF, dfiles={'Z.TXT': LINES},
      kept={'C:0:A.TXT': LINES, 'D:0:Z.TXT': LINES}, wait=1200),
    S('menu-kd-chkd', KDM + [(100, '2')], [(0, 'C: '), (24, '1Помощь')], kd2=True, files=KDF, dfiles={'Z.TXT': LINES},
      kept={'C:0:A.TXT': LINES, 'D:0:Z.TXT': LINES}, wait=1200),
    S('menu-kd-fmtd', KDM + [(100, '4'), (100, 'Y')], [(0, 'C: '), (24, '1Помощь')], kd2=True, files=KDF, dfiles={'Z.TXT': LINES},
      kept={'C:0:A.TXT': LINES}, gone=('D:0:Z.TXT',), wait=1200),
    S('menu-kd-fmtc', KDM + [(100, '3'), (100, 'Y')], [], absent=[(24, '1Помощь')], junk=True, kd2=True, files=KDF, dfiles={'Z.TXT': LINES},
      kept={'D:0:Z.TXT': LINES}, gone=('C:0:A.TXT', 'C:0:FM.COM'), wait=1200),
    S('menu-kd-no', KDM + [(100, '3'), (100, '0'), (100, '4'), (100, '0')], [(0, 'Меню / КВАЗИДИСКИ'), (3, '1) Проверить C:')], kd2=True, files=KDF,
      dfiles={'Z.TXT': LINES}, kept={'C:0:A.TXT': LINES, 'D:0:Z.TXT': LINES}, wait=150),
    S('menu-f1', [(0, '2'), (150, 'F1'), (150, 'F1')],
      [(0, 'Меню пользователя'), (3, 'E) Эхо')], absent=[(None, 'FM.BAT'), (None, 'FM      BAT'), (None, '?')],
      files={'FM.MNU': 'E) Эхо\r\nECHO !.!\r\n0) Возврат\r\n\x1a'.encode('koi8-r')}, wait=150),
    # вложенные меню: раздел [ИМЯ] в FM.MNU, нет - файл ИМЯ.MNU, «0» - выше
    # меню - внутри рамки панели; щелчок по пункту - как его клавиша
    S('menu-frame', [(0, '2')], [(3, '║G) Графика'), (21, '║                                      ║')],
      files={'FM.MNU': MNU2}, wait=150),
    S('menu-mouse', [(0, '2'), (150, 'm:40:220:0'), (0, 'm:40:220:1'), (0, 'm:40:220:0')],
      [(0, 'Меню / ГРАФИКА'), (3, 'P) Просмотр картинок')], files={'FM.MNU': MNU2}, wait=150),
    # курсор в меню: курсор сразу в нём, ТАБ - соседняя панель, стрелки, ВК, вправо - в раздел, влево - из него
    *[S('menu-cur-' + n, [(0, '2'), (150, 'F1')] + [(40, c) for c in k], x, neg=g, files=MCF, wait=w, **kw)
      for n, k, x, g, w, kw in (
          ('tab', [], [(0, 'Меню пользователя')], [(3, mc('D) Каталог')), (5, None)], 60, {}),
          ('files', ['Down', 'Tab'], [(0, 'Меню пользователя'), (5, 'G) Раздел'), (23, 'A>')], [(2, 'ARC2     COM'), (5, None)], 60, {}),
          ('back', ['Down', 'Tab', 'Down', 'Tab'], [(0, 'Меню пользователя'), (23, 'C>')], [(5, mc('G) Раздел')), (3, None), (4, None)], 60, {}),
          ('esc-f', ['Tab', 'Escape'], [(0, 'C: '), (0, 'A: '), (23, 'A>')], [(2, 'ARC2     COM')], 100, {'absent': [(0, 'Меню')]}),
          ('skip', ['Down'], [], [(3, None), (4, None), (5, mc('G) Раздел'))], 60, {}),
          ('up', ['Down', 'Up'], [], [(3, mc('D) Каталог')), (5, None)], 60, {}),
          ('last', ['Down'] * 9, [], [(8, mc('R) След')), (7, None)], 60, {}),
          ('first', ['Up'] * 3, [(2, '0) Возврат')], [(2, mc('0) Возврат')), (3, None)], 60, {}),
          ('sub', ['Down', 'Return'], [(0, 'Меню / РАЗДЕЛ')], [(3, mc('P) Первый')), (5, None)], 80, {}),
          ('right', ['Down', 'Right', 'Down', 'Right'], [(0, 'Меню / ДРУГОЙ')], [(3, mc('I) Внутри'))], 80, {}),
          ('left', ['Down', 'Right', 'Down', 'Right', 'Left'], [(0, 'Меню / РАЗДЕЛ')], [(4, mc('V) Глубже')), (3, None)], 80, {}),
          ('left2', ['Down', 'Right', 'Down', 'Right', 'Left', 'Left'], [(0, 'Меню пользователя')], [(5, mc('G) Раздел')), (3, None)], 80, {}),
          ('left-top', ['Down', 'Left'], [(0, 'Меню пользователя')], [(5, mc('G) Раздел'))], 80, {}),
          ('right-run', ['Right'], [(0, 'Меню пользователя')], [(3, mc('D) Каталог'))], 400, {}),
          ('zero', ['Down', 'Right', 'Up', 'Return'], [(0, 'Меню пользователя')], [(5, mc('G) Раздел'))], 80, {}),
          ('dup', ['Down', 'Down', 'Return'], [(0, 'Меню / ДРУГОЙ')], [(3, mc('I) Внутри'))], 80, {}),
          ('key', ['G'], [(0, 'Меню / РАЗДЕЛ')], [(3, mc('P) Первый'))], 80, {}),
          ('esc', ['Down', 'Escape'], [(0, 'C: '), (24, '1Помощь')], [(2, 'A        TXT')], 100, {'absent': [(0, 'Меню')]}),
          ('exit', ['Up', 'Return'], [(0, 'C: '), (24, '1Помощь')], [(2, 'A        TXT')], 100, {'absent': [(0, 'Меню')]}),
          ('f2', ['Down', 'F2', 'Return'], [(0, 'Меню пользователя')], [(5, mc('G) Раздел')), (3, None)], 120, {}),
          ('f2tab', ['Down', 'F2', 'Return', 'Tab'], [(0, 'Меню пользователя')], [(5, None), (2, 'ARC2     COM')], 120, {}),
          ('scrl', ['L'] + ['Down'] * 21, [(0, 'Меню / ДЛИННОЕ'), (2, 'C) Пункт 03')], [(21, mc('V) Пункт 22')), (20, None)], 80, {}),
          ('scrl-up', ['L'] + ['Down'] * 22 + ['Up'] * 21, [(2, 'B) Пункт 02')], [(2, mc('B) Пункт 02')), (3, None)], 80, {}),
          ('scrl-end', ['L'] + ['Down'] * 30, [(21, 'X) Пункт 24')], [(21, mc('X) Пункт 24'))], 80, {}),
          ('run', ['Down'] * 4 + ['Return'], [(24, '1Помощь'), (0, 'C: '), (None, 'RAN      TXT')], [], 900, {'out': {'C:0:RAN.TXT': b''}}))],
    # файл для «!.!» - активной панели: до ТАБ той, что под меню, после - соседней
    *[S('menu-cur-arg' + n, [(0, '2'), (150, 'F1')] + k + [(40, 'E')], [(0, 'C: '), (24, '1Помощь')], c_home=True,
        files={'A.TXT': LINES, 'FM.MNU': 'E) Пакет\r\nDIR !.!\r\nC:FM\r\n0) Возврат\r\n\x1a'.encode('koi8-r')},
        kept={'C:0:FM.BAT': b'DIR %s\r\nC:FM\r\n'.replace(b'%s', x).ljust(128, b'\x1a')}, wait=1500)
      for n, k, x in (('', [], b'C:A.TXT'), ('2', [(40, 'Tab')], b'A:ARC2.COM'))],
    # СТР - сразу в главное меню; нижняя строка - своя, щелчки по ней; после выхода - панелей
    *[S('menu-bar-' + n, [(0, '2'), (150, 'F1')] + [(40, c) for c in k], x, neg=g, absent=ab, files=MCF, wait=100)
      for n, k, x, g, ab in (
          ('top', [], [(24, ' ' * 72 + '0Выход')], [(3, mc('D) Каталог'))], [(24, 'СТР'), (24, '1Помощь')]),
          ('files', ['Tab'], [(24, ' ' * 72 + '0Выход')], [(2, 'ARC2     COM')], [(24, 'СТР')]),
          ('sub', ['Down', 'Right'], [(24, ' ' * 64 + 'СТРМеню 0Назад')], [(3, mc('P) Первый'))], [(24, 'Выход')]),
          ('root', ['Down', 'Right', 'Down', 'Right', 'F8'], [(0, 'Меню пользователя'), (24, '0Выход')], [(5, mc('G) Раздел'))], [(24, 'СТР')]),
          ('root-f', ['G', 'V', 'Tab', 'F8'], [(0, 'Меню пользователя'), (24, '0Выход')], [(2, 'ARC2     COM')], [(24, 'СТР')]),
          ('root-top', ['Down', 'F8'], [(0, 'Меню пользователя')], [(5, mc('G) Раздел'))], []),
          ('f2', ['Down', 'F2', 'Return'], [(24, '0Выход')], [(5, mc('G) Раздел'))], [(24, '1Помощь')]),
          ('exit', ['Down', 'Right', 'Escape', 'Escape'], [(0, 'C: '), (24, '1Помощь')], [(2, 'A        TXT')], [(24, '0Выход')]))],
    *[S('menu-bar-m' + n, [(0, '2'), (150, 'G'), (60, 'V'), (60, 'm:%d:10:0' % x), (0, 'm:%d:10:1' % x), (0, 'm:%d:10:0' % x)],
        e, files=MCF, wait=150, junk=True)
      for n, x, e in (('str', 430, [(0, 'Меню пользователя')]),
                      ('0', 460, [(0, 'Меню / РАЗДЕЛ')]), ('none', 190, [(0, 'Меню / ДРУГОЙ'), (24, 'СТРМеню')]))],
    # место помнится после программы: раздел, пункт, курсор; закрыли сами - с начала
    *[S('menu-mem-' + n, [(0, '2'), (150, 'F1')] + k, x, neg=g, files=dict(MCF, **f), wait=150, **kw)
      for n, k, x, g, f, kw in (
          ('run', [(40, 'Down'), (40, 'Right'), (40, 'Down'), (40, 'Right'), (40, 'Return'), (900, '2')],
           [(0, 'Меню / ДРУГОЙ'), (24, '0Назад')], [(3, mc('I) Внутри'))], {}, {}),
          ('back', [(40, 'Down'), (40, 'Right'), (40, 'Down'), (40, 'Right'), (40, 'Return'), (900, '2'), (150, '0')],
           [(0, 'Меню / РАЗДЕЛ')], [(4, mc('V) Глубже'))], {}, {}),
          ('str', [(40, 'Down'), (40, 'Right'), (40, 'Down'), (40, 'Right'), (40, 'Return'), (900, '2'), (150, 'F8')],
           [(0, 'Меню пользователя')], [(5, mc('G) Раздел'))], {}, {}),
          ('files', [(40, 'Tab'), (40, 'G'), (60, 'P'), (900, '2')], [(0, 'Меню / РАЗДЕЛ'), (0, 'C: '), (23, 'A>')], [(3, mc('P) Первый'))], {}, {}),
          ('once', [(40, 'G'), (60, 'P'), (900, '2'), (150, '0'), (60, '0'), (100, '2')],
           [(0, 'Меню пользователя')], [(3, mc('D) Каталог'))], {}, {}),
          ('closed', [(40, 'G'), (60, '0'), (60, '0'), (100, '2')], [(0, 'Меню пользователя')], [(3, mc('D) Каталог'))], {}, {}),
          ('batch', [(40, 'G'), (60, 'P'), (1500, '2')], [(0, 'Меню / Р')], [(3, mc('P) Пакет'))],
           {'FM.MNU': ('G) Раздел\r\n>Р\r\n0) Возврат\r\n[Р]\r\nP) Пакет\r\nDIR\r\nT72:E C:FM.BAT\r\nRDS:ERA C:FM.BAT\r\nC:FM\r\n'
                       '0) Назад\r\n\x1a').encode('koi8-r')}, {'c_home': True}),
          # пункт стёр само меню раздела (файл) - главное меню
          ('gone', [(40, 'S'), (150, 'E'), (900, '2')], [(0, 'Меню пользователя')], [(3, mc('S) Файлом'))],
           {'FM.MNU': 'S) Файлом\r\n>SUB\r\n0) Возврат\r\n\x1a'.encode('koi8-r'),
            'SUB.MNU': 'E) Стереть\r\nT72:E C:SUB.MNU\r\nRDS:ERA C:SUB.MNU\r\n0) Назад\r\n\x1a'.encode('koi8-r')},
           {'gone': ('C:0:SUB.MNU',)}),
          # файл меню стал другим: раздела на прежнем месте нет
          ('edit', [(40, 'G'), (60, 'E'), (900, '2')], [(0, 'Меню пользователя'), (3, 'N) Новое')], [(3, mc('N) Новое'))],
           {'FM.MNU': ('G) Раздел\r\n>Р\r\n0) Возврат\r\n[Р]\r\nE) Подменить\r\nSWAP\r\n0) Назад\r\n\x1a').encode('koi8-r'),
            'SWAP.COM': SWAPC,
            'NEW.MNU': 'N) Новое\r\nDIR\r\n0) Возврат\r\n\x1a'.encode('koi8-r')}, {'c_home': True}))],
    # вызванная с клавиши команда и раздел - без курсора в меню; он встанет туда, откуда вошли
    S('menu-cur-hot', [(0, '2'), (150, 'G'), (80, '0')], [(0, 'Меню пользователя')],
      files=MCF, neg=[(5, mc('G) Раздел')), (3, None)], wait=60),
    # щелчок по пункту после стрелки в файлах: колонка - от панели меню
    S('menu-cur-mouse', [(0, '2'), (150, 'Tab'), (60, 'Down'), (60, 'm:40:200:0'), (0, 'm:40:200:1'), (0, 'm:40:200:0')],
      [(0, 'Меню / РАЗДЕЛ')], files=MCF, wait=150),
    S('menu-sec', [(0, '2'), (150, 'G')], [(0, 'Меню / ГРАФИКА'), (3, 'P) Просмотр картинок'), (4, 'V) Еще глубже')],
      absent=[(None, 'S) Файлом')], files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')}, wait=100),
    S('menu-deep', [(0, '2'), (150, 'G'), (100, 'V'), (100, '0')],
      [(0, 'Меню / ГРАФИКА'), (3, 'P) Просмотр картинок')], files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')},
      wait=100),
    S('menu-back', [(0, '2'), (150, 'G'), (100, 'V'), (100, '0'), (100, 'Escape')],
      [(0, 'Меню пользователя'), (3, 'G) Графика'), (4, 'S) Файлом')], files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r')},
      wait=100),
    S('menu-file', [(0, '2'), (150, 'S')], [(0, 'Меню / SUB'), (3, 'D) Каталог')],
      files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r'),
             'SUB.MNU': 'D) Каталог\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r')}, wait=150),
    S('menu-file-back', [(0, '2'), (150, 'S'), (150, '0')], [(0, 'Меню пользователя'), (5, 'N) Нет')],
      files={'FM.MNU': ('G) Графика\r\n>ГРАФИКА\r\nS) Файлом\r\n>SUB\r\nN) Нет\r\n>NOPE\r\n0) Возврат\r\n'
           '[ГРАФИКА]\r\nP) Просмотр картинок\r\nX:PICVIEW !.!\r\nV) Еще глубже\r\n>ВНУТРИ\r\n0) Назад\r\n'
           '[ВНУТРИ]\r\nI) Третий уровень\r\nDIR\r\n0) Назад\r\n\x1a').encode('koi8-r'),
             'SUB.MNU': 'D) Каталог\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r')}, wait=150),
    S('menu-f2', [(0, '2'), (150, 'G'), (100, 'F2'), (100, 'F2')], [(0, 'Меню / ГРАФИКА'), (3, 'P) Просмотр картинок'), (4, 'V) Еще глубже')],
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
    S('menu-batch', [(0, '2'), (150, 'E')], [(24, '1Помощь'), (0, 'C: ')], absent=[(None, 'FM       BAT')], c_home=True,
      files={'FM.MNU': ('E) Пакет\r\nDIR\r\nT72:E C:FM.BAT\r\nRDS:ERA C:FM.BAT\r\nC:FM\r\n'
                        '0) Возврат\r\n\x1a').encode('koi8-r')}, wait=1500),
    # в пакете - команды только своего пункта (1.0.7 дописывала и соседние)
    S('menu-batch-own', [(0, '2'), (150, 'E')], [(24, '1Помощь'), (0, 'C: ')], c_home=True,
      files={'FM.MNU': ('E) Пакет\r\nDIR\r\nC:FM\r\nR) Другой\r\nTWO\r\n0) Возврат\r\n\x1a').encode('koi8-r')},
      kept={'C:0:FM.BAT': b'DIR\r\nC:FM\r\n'.ljust(128, b'\x1a')}, wait=1500),
    # ссылка на меню другой дискеты НЖМД: метка, номер, номер с меткой (верный и нет); A: и B: те же
    *[S('menu-lnk-' + n, [(0, '2'), (150, k)], x, absent=[(None, 'E) Свой')] if f else [],
        hdd=True, hprep=HLNK, files={'FM.MNU': MNUL}, wait=250)
      for n, k, x, f in (
          ('lab', 'L', [(0, 'Меню / ПРОВЕРКА'), (3, '1) Первая')], 1),
          ('num', 'N', [(0, 'Меню / 0002'), (3, '2) Вторая')], 1),
          ('both', 'O', [(0, 'Меню / GAMES'), (3, 'G) Игровая')], 1),
          ('moved', 'M', [(0, 'Меню / ARCADE'), (3, 'A) Аркада 01')], 1),
          ('no', 'X', [(23, 'Дискета NOPE не найдена')], 0),
          ('over', 'Y', [(23, 'Дискета 0009 не найдена')], 0),
          ('nofile', 'Z', [(23, 'Файл NOFILE'), (23, 'MNU не найден')], 0))],
    # с дискеты - дальше: файл там же, раздел, и назад по «0» до своего меню
    S('menu-lnk-in', [(0, '2'), (150, 'L'), (250, 'S')], [(0, 'Меню / SUB'), (3, 'I) Внутри 1')], hdd=True, hprep=HLNK,
      files={'FM.MNU': MNUL, 'SUB.MNU': 'C) Чужой\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r')}, wait=250),
    S('menu-lnk-back1', [(0, '2'), (150, 'L'), (250, 'S'), (250, '0')], [(0, 'Меню / ПРОВЕРКА'), (3, '1) Первая')],
      hdd=True, hprep=HLNK, files={'FM.MNU': MNUL}, wait=250),
    S('menu-lnk-back2', [(0, '2'), (150, 'L'), (250, 'S'), (250, '0'), (250, '0')], [(0, 'Меню пользователя'), (3, 'E) Свой')],
      hdd=True, hprep=HLNK, files={'FM.MNU': MNUL}, wait=250),
    S('menu-lnk-err-back', [(0, '2'), (150, 'X'), (250, 'space')], [(0, 'Меню пользователя'), (3, 'E) Свой')],
      absent=[(23, 'Дискета')], hdd=True, hprep=HLNK, files={'FM.MNU': MNUL}, wait=250),
    S('menu-lnk-run', [(0, '2'), (150, 'L'), (250, '1')], [(24, '1Помощь'), (0, 'C: ')], hdd=True, hprep=HLNK,
      files={'FM.MNU': MNUL}, wait=900),
    S('menu-mem-hdd', [(0, '2'), (150, 'L'), (250, '1'), (900, '2')], [(0, 'Меню / ПРОВЕРКА'), (3, '1) Первая')], hdd=True, hprep=HLNK,
      files={'FM.MNU': MNUL}, wait=250),
    S('menu-lnk-f2', [(0, '2'), (150, 'L'), (250, 'F2'), (100, 'F2')], [(0, 'Меню / ПРОВЕРКА'), (3, '1) Первая')],
      hdd=True, hprep=HLNK, files={'FM.MNU': MNUL}, wait=150),
    # буква - обычный диск; без НЖМД дискеты нет
    S('menu-lnk-drv', [(0, '2'), (150, 'A')], [(0, 'Меню / A'), (3, 'D) На дисководе')], files={'FM.MNU': MNUL},
      afiles={'FM.MNU': (0, 'D) На дисководе\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r'))}, wait=400),
    S('menu-lnk-nohdd', [(0, '2'), (150, 'L')], [(23, 'Дискета ПРОВЕРКА не найдена')], files={'FM.MNU': MNUL}, wait=250),
    # полный размер: 54 записи, конец - в последней
    S('menu-lnk-big', [(0, '2'), (150, 'B'), (300, 'Q')], [(0, 'Меню / КОНЕЦ'), (3, 'K) Последний')], hdd=True, hprep=HLNK,
      files={'FM.MNU': MNUL}, wait=250),
    # «@HDD»: программа с дискеты - одной командой, без FM.BAT; FM вернулся и поставил
    # прежнюю дискету; пункт из одной «@HDD» - насовсем
    *[S('menu-hdd-' + n, [(0, '2'), (150, 'H')], x, hdd=True, hprep=HLNK, c_home=True,
        files={'FM.MNU': ('H) Пункт\r\n' + m + '0) Возврат\r\n\x1a').encode('koi8-r')}, wait=w, **kw)
      for n, m, x, w, kw in (
          ('run', '@HDD A:3\r\nA:RAN\r\n', [(1, '0001 ПРОВЕРКА'), (24, '1Помощь')], 1500,
           dict(kept={'C:0:RAN.TXT': b''}, gone=('C:0:FM.BAT',))),
          ('lab', '@HDD A:GAMES\r\nX:RAN\r\n', [(1, '0001 ПРОВЕРКА'), (24, '1Помощь')], 1500, dict(kept={'C:0:RAN.TXT': b''})),
          ('both', '@HDD A:0001 GAMES\r\nA:RAN\r\n', [(1, '0001 ПРОВЕРКА'), (24, '1Помощь')], 1500, dict(kept={'C:0:RAN.TXT': b''})),
          ('batch', '@HDD A:0003\r\nA:RAN\r\n@HDD A:2\r\nT72:E C:FM.BAT\r\nRDS:ERA C:FM.BAT\r\nC:FM\r\n',
           [(1, '0001 ПРОВЕРКА'), (24, '1Помощь')], 2000, dict(kept={'C:0:RAN.TXT': b''}, gone=('C:0:FM.BAT',))),
          ('only', '@HDD A:3\r\n', [(1, '0003 GAMES'), (0, 'A: '), (24, '1Помощь')], 300, {}),
          ('fdd', '@HDD A:0\r\n', [(1, '0000 НГМД'), (24, '1Помощь')], 400, {}),
          ('no', '@HDD A:NOPE\r\nA:RAN\r\n', [(23, 'Дискета NOPE не найдена'), (0, 'Меню пользователя')], 300,
           dict(gone=('C:0:RAN.TXT',))))],
    # 62 пункта и «0)»: за Z - без клавиш; пробел их не запускает, 63-й лишний не виден, «0» работает
    *[S('menu-many-' + n, [(0, '2')] + k, x, absent=ab, wait=w, **dict(dict(files={'FM.MNU': MNUX}), **kw))
      for n, k, x, ab, w, kw in (
          ('end', [(150, 'Down')] + [(15, 'Down')] * 62, [(0, 'Меню пользователя'), (21, mc(' ) Пункт 62'))], (), 100, {}),
          ('ent', [(150, 'Down')] + [(15, 'Down')] * 60 + [(40, 'Return')], [(0, 'Меню / КОНЕЦ'), (3, mc('1) Внутри'))], (), 150, {}),
          ('key', [(150, 'Z')], [(0, 'Меню / БУКВА')], (), 150, {}),
          ('mou', [(150, 'Down')] + [(15, 'Down')] * 62 + [(40, 'm:40:55:0'), (20, 'm:40:55:1'), (10, 'm:40:55:0')],
           [(0, 'Меню / КОНЕЦ'), (3, '1) Внутри')], (), 150, {}),
          ('spc', [(150, 'space')], [(0, 'Меню пользователя'), (3, mc('1) Пункт 01'))], [(0, 'КОНЕЦ')], 200, {}),
          ('over', [(150, '0')], [(24, '1Помощь')], [(0, 'Меню')], 100, dict(files={'FM.MNU': MNUX2})))],
    # «@FDD»: дискета НЖМД - в виртуальный дисковод платы: каталог, запуск файла, загрузка
    *[S('menu-fdd-' + n, [(0, '2'), (150, 'H')] + kw.pop('tailkeys', []), x, hprep=HLNK, c_home=True,
        files={'FM.MNU': ('H) Пункт\r\n' + m + '0) Возврат\r\n\x1a').encode('koi8-r')}, wait=w, **dict(dict(hdd=True, vfd=True), **kw))
      for n, m, x, w, kw in (
          ('cat', '@FDD A:3\r\n', [(1, ' 0000 GAMES '), (0, 'A: '), (None, 'RAN      COM'), (24, '1Помощь')], 500, {}),
          ('lab', '@FDD A:0001 GAMES\r\n', [(1, ' 0000 GAMES '), (0, 'A: '), (None, 'RAN      COM')], 500, {}),
          ('b', '@FDD B:GAMES\r\n', [(1, ' 0000 GAMES '), (0, 'B: '), (None, 'RAN      COM')], 500, {}),
          ('run', '@FDD A:0003 GAMES RAN.COM\r\n', [(1, ' 0000 GAMES '), (24, '1Помощь')], 1500,
           dict(kept={'C:0:RAN.TXT': b''}, gone=('C:0:FM.BAT',))),
          ('num', '@FDD A:3 RAN.COM\r\n', [(1, ' 0000 GAMES '), (24, '1Помощь')], 1500, dict(kept={'C:0:RAN.TXT': b''})),
          ('cmd', '@FDD A:3\r\nA:RAN\r\n', [(1, ' 0000 GAMES '), (24, '1Помощь')], 1500, dict(kept={'C:0:RAN.TXT': b''})),
          ('batch', '@FDD A:GAMES RAN.COM\r\nT72:E C:FM.BAT\r\nRDS:ERA C:FM.BAT\r\nC:FM\r\n',
           [(1, ' 0000 GAMES '), (24, '1Помощь')], 2000, dict(kept={'C:0:RAN.TXT': b''}, gone=('C:0:FM.BAT',))),
          ('out', '@FDD A:3\r\n@FDD A:0\r\n', [(1, ' 0000 НГМД '), (24, '1Помощь')], 700, {}),
          ('other', '@FDD A:3\r\n@FDD B:0\r\n', [(1, ' 0000 GAMES ')], 700, {}),
          ('boot', '@FDD A:0003 GAMES /B\r\n', [(24, '1Помощь')], 2500, {}),
          ('noboot', '@FDD A:3 /B\r\n', [(23, 'На дискете нет загрузчика')], 500, dict(vfd='noboot')),
          ('noboot2', '@FDD A:3 /B\r\n', [(1, ' 0000 GAMES '), (0, 'A: '), (24, '1Помощь')], 500,
           dict(vfd='noboot', tailkeys=[(500, 'Return')])),
          ('no', '@FDD A:NOPE RAN.COM\r\n', [(23, 'Дискета NOPE не найдена'), (0, 'Меню пользователя')], 400, dict(gone=('C:0:RAN.TXT',))),
          ('nocard', '@FDD A:3 RAN.COM\r\n', [(23, 'Нет платы с виртуальным НГМД'), (0, 'Меню пользователя')], 400,
           dict(vfd=False, gone=('C:0:RAN.TXT',))),
          ('mid', 'DIR\r\n@FDD A:3\r\n', [(23, '@FDD - только в начале пункта')], 400, dict(gone=('C:0:FM.BAT',))))],
    # раздел «ПРИМЕРЫ» из FM.MNU поставки: каждый пример делает то, что в подписи
    *[S('menu-ex-' + n, [(0, '2'), (150, 'N')] + [(150, c) for c in k], x, hdd=True, c_home=True,
        hprep=HLNK + [(0, 'GAME.COM', RANC, 0, 3), (0, 'ARCADE.MNU', '1) Аркада на A:\r\nDIR\r\n0) Назад\r\n\x1a'.encode('koi8-r'), 0, 1)],
        files={'A.TXT': LINES, 'FM.MNU': open(os.path.join(FM, 'out', 'FM.MNU'), 'rb').read()}, wait=w, **kw)
      for n, k, x, w, kw in (
          ('open', '', [(0, 'Меню / ПРИМЕРЫ'), (3, '1) Каталог дискеты 0001'), (9, '7) Ссылки на другие меню'), (10, '8) Дискета GAMES'), (2, '0) Назад')], 200, {}),
          ('vfd', '8', [(1, ' 0000 GAMES '), (0, 'A: ')], 500, dict(vfd=True)),
          ('dir', '1', [(1, '0001 ПРОВЕРКА'), (24, '1Помощь')], 1500, dict(gone=('C:0:FM.BAT',))),
          ('set', '2', [(1, '0002'), (0, 'A: '), (24, '1Помощь')], 300, {}),
          ('fdd', '3', [(1, '0000 НГМД'), (24, '1Помощь')], 400, {}),
          *[('game' + c, c, [(1, '0001 ПРОВЕРКА'), (24, '1Помощь')], 1500, dict(kept={'C:0:RAN.TXT': b''}, gone=('C:0:FM.BAT',)))
            for c in '456'],
          ('refs', '7', [(0, 'Меню / ССЫЛКИ'), (3, '1) Диск A:, FM.MNU'), (11, '9) ARCADE.MNU, поиск по дискам'), (2, '0) Назад')], 200, {}),
          *[('ref' + c, '7' + c, [(0, 'Меню / '), (3, x)], 350, {})
            for c, x in zip('123456789', ('1) Первая', '1) Аркада на A:', 'G) Игровая', 'A) Аркада 01', 'G) Игровая', 'A) Аркада 01',
                                          'G) Игровая', 'A) Аркада 01', '1) Аркада на A:'))])],
    # дискету, поставленную командой системы, FM на старте не меняет, хотя помнит свою (0002)
    S('hdd-own', [(0, 'Return'), (150, '3'), (5, '0'), (5, '0'), (5, '2'), (5, 'Return'), (250, '2'), (150, 'H')],
      [(1, '0003 GAMES'), (24, '1Помощь')], hdd=True, hprep=HLNK, c=False, wait=1300,
      files={'FM.MNU': 'H) Пункт\r\nT72:9 A:3\r\nRDS:HDD A:3\r\n0) Возврат\r\n\x1a'.encode('koi8-r')}),
    # свою (0002) после «@HDD» с программой - вернуть; дискета 0002 при этом на B: - обмен, и обе назад
    S('menu-hdd-own', [(0, 'Return'), (150, '3'), (5, '0'), (5, '0'), (5, '2'), (5, 'Return'), (250, '2'), (150, 'H')],
      [(1, '0002'), (24, '1Помощь')], absent=[(1, 'GAMES')], hdd=True, hprep=HLNK, c=False, wait=1500, kept={'C:0:RAN.TXT': b''},
      files={'FM.MNU': 'H) Пункт\r\n@HDD A:3\r\nA:RAN\r\n0) Возврат\r\n\x1a'.encode('koi8-r')}),
    S('menu-hdd-swap', [(0, 'Return'), (150, '3'), (5, '0'), (5, '0'), (5, '2'), (5, 'Return'), (250, '2'), (150, 'H')],
      [(1, '0002'), (24, '1Помощь')], absent=[(1, 'GAMES')], hdd=True, hprep=HLNK + [(0, 'RAN.COM', RANC, 0, 2)], c=False, wait=1500,
      kept={'C:0:RAN.TXT': b''},
      files={'FM.MNU': 'H) Пункт\r\n@HDD B:2\r\nB:RAN\r\n0) Возврат\r\n\x1a'.encode('koi8-r')}),
    # дом FM - D:: на C: ничего не ставится, перезапуск, история, помощь, копия
    S('d-menu-batch', [(0, '2'), (150, 'E')], [(24, '1Помощь'), (0, 'C: ')], absent=[(None, 'FM       BAT')],
      on_d=True, files={'FM.MNU': ('E) Пакет\r\nDIR\r\nT72:E D:FM.BAT\r\nRDS:ERA D:FM.BAT\r\nD:FM\r\n'
                                  '0) Возврат\r\n\x1a').encode('koi8-r')}, wait=1500),
    # «D:FM» с C:, на C: FM нет: дом D: (RDS - по ФУБ загрузки 004Ch)
    S('d-cmd', [(0, '1')], [(24, 'F1Строк'), (1, 'Клавиши управления помощью')],
      absent=[(None, 'не найден')], on_d=True, d_cmd=True, wait=150),
    S('d-start', [], [(0, 'C: '), (24, '1Помощь')], absent=[(None, 'FM       OVL')],
      c=False, on_d=True),
    S('d-hist', [(0, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (900, 'F3')], [(23, '>DIR')],
      absent=[(None, 'FM       OVL')], c=False, on_d=True, wait=60),
    S('d-help', [(0, '1')], [(24, 'F1Строк'), (1, 'Клавиши управления помощью')], on_d=True, wait=120),
    S('d-copy', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A: 33 файла,'), (2, '║║A        TXT')],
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
    S('copy', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A: 33 файла,'), (2, '║║A        TXT')],
      files={'A.TXT': LINES}, wait=250),
    # по ходу копии - номер из скольких, градусник всей копии, процент, имя
    S('copy-prog', [(0, '5'), (100, 'Return'), (60, 'Return')], [(23, 'Копия   1 из   1 C:=>A: A.TXT  '), (23, '%'), (23, '░ K-8')],
      absent=[(23, '  0%'), (23, '100%')], files={'A.TXT': MID + MID}, wait=170, os_=('t72',), touch=('A:0:A.TXT',)),
    S('copy-prog2', [(0, '5'), (100, 'Return'), (60, 'Return')], [(23, 'Копия   1 из   1 C:=>A: '), (23, '%')],
      files={'A.TXT': MID400}, wait=120, touch=('A:0:A.TXT',)),
    # мышь двигали посреди копии, поиска, копии дискеты - стрелка идёт за ней (стояла до конца)
    S('mouse-copy', [(20, 'm:446:60:0'), (20, 'F8'), (20, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return'), (150, 'm:446:120:0')],
      [(23, ' из   3 C:=>A: '), (23, '%')], room=True, files={'A.TXT': MID400, 'A1.TXT': MID400, 'A2.TXT': MID400}, wait=40,
      touch=('A:0:A.TXT', 'A:0:A1.TXT', 'A:0:A2.TXT'), ptr=(446, 60)),
    S('mouse-copy2', [(20, 'm:446:60:0'), (20, 'F8'), (20, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return'), (300, 'm:446:120:0')],
      [(23, ' из   3 C:=>A: '), (23, '%')], room=True, files={'A.TXT': MID400, 'A1.TXT': MID400, 'A2.TXT': MID400}, wait=40,
      touch=('A:0:A.TXT', 'A:0:A1.TXT', 'A:0:A2.TXT'), ptr=(446, 60)),
    S('mouse-copy3', [(20, 'm:446:60:0'), (20, 'F8'), (20, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return'), (450, 'm:446:120:0')],
      [(23, ' из   3 C:=>A: '), (23, '%')], room=True, files={'A.TXT': MID400, 'A1.TXT': MID400, 'A2.TXT': MID400}, wait=40,
      touch=('A:0:A.TXT', 'A:0:A1.TXT', 'A:0:A2.TXT'), ptr=(446, 60)),
    # вопрос посреди группы, на нём заставка: стрелка не попала в копию экрана
    S('mouse-ask', PAUSE1 + [(60, 'm:446:60:0'), (20, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return'), (900, 'Space'),
                             (100, 'm:446:120:0')],
      [(23, 'Заменить? (Y/N)'), (0, 'C: '), (24, '1Помощь')], files={'A.TXT': LINES, 'A1.TXT': LINES}, afiles={'A1.TXT': (0, LINES)},
      wait=40, touch=('A:0:A.TXT',), ptr=(446, 60)),
    S('mouse-ask2', PAUSE1 + [(60, 'm:446:60:0'), (20, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return')], [],
      absent=[(23, 'Заменить?')], files={'A.TXT': LINES, 'A1.TXT': LINES}, afiles={'A1.TXT': (0, LINES)},
      wait=900, junk='all', touch=('A:0:A.TXT',)),
    # выход и запуск программы после копии: на экране системы стрелки нет
    S('mouse-exit', [(20, 'm:446:60:0'), (20, '5'), (100, 'Return'), (60, 'Return'), (400, 'm:446:120:0'), (30, 'Escape'), (40, '0'), (60, 'Y')],
      [], absent=[(24, '1Помощь')], files={'A.TXT': LINES}, wait=200, touch=('A:0:A.TXT',), junk=True,
      neg=[(r, None) for r in range(4, 25)], noblit=True),
    S('mouse-text', [(20, 'm:446:60:0'), (20, ss('9')), (40, 'q'), (5, 'q'), (5, 'Return'), (60, 'm:446:120:0')],
      [(23, 'Поиск '), (23, ' АР2 - стоп  '), (23, '░ K-8')], files={'A.TXT': MID400}, wait=40, ptr=(446, 60)),
    S('mouse-dcopy', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '2'), (10, 'Return'),
                      (200, 'Tab'), (60, 'm:446:60:0'), (20, ss('5')), (60, 'Y'), (100, 'm:446:120:0')],
      [(23, '%')], hdd=True, c=False, wait=40, ptr=(446, 60)),
    # RDS.SYS после RDS - без сумм секторов, то есть нечитаемый: как любой битый файл
    # (T-72 спрашивала «Игнорировать?», с блиттером не видно - «зависал»)
    S('copy-rdssys', [(0, 'Down')] + [(20, 'Down')] * 13 + [(20, '5'), (100, 'Return'), (60, 'Return')],
      [(23, ' C>RDS.SYS - Файл не читается   ')], files={'RDS.SYS': MID400[:16256]}, badsum=['RDS.SYS'], os_=('t72',),
      wait=700, touch=('A:0:RDS.SYS',)),
    # под RDS - её собственный RDS.SYS (дорожки 180-195)
    S('copy-rdssys-r', [(0, 'Down')] + [(20, 'Down')] * 15 + [(20, '5'), (100, 'Return'), (60, 'Return')],
      [(23, ' C>RDS.SYS - Файл не читается   ')], files={'A.TXT': LINES}, os_=('rds',), wait=700, touch=('A:0:RDS.SYS',)),
    # RDS: ошибка диска - без её вопросов («ПРОДОЛЖИМ ?», «1-Повторить,2-Прервать ?» с JMP 0)
    S('copy-bad-r', [(0, '5'), (100, 'Return'), (60, 'Return')], [(23, ' C>A.TXT - Файл не читается   ')],
      files={'A.TXT': LINES}, badsum=['A.TXT'], os_=('rds',), wait=400, touch=('A:0:A.TXT',)),
    S('copy-bad2-r', [(0, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return'), (400, 'Return')],
      [(23, ' C>        ')], absent=[(23, 'и K-8'), (23, 'Копия')],
      files={'A.TXT': LINES, 'B.TXT': LINES}, badsum=['A.TXT'], os_=('rds',), wait=500,
      out={'A:0:B.TXT': LINES}, touch=('A:0:A.TXT',)),
    S('view-bad-r', [(0, '3'), (300, 'Escape')], [(0, 'C: '), (2, '║A        TXT')], files={'A.TXT': LINES},
      badsum=['A.TXT'], os_=('rds',), wait=150),
    S('edit-bad-r', [(0, '4'), (300, 'Escape')], [(0, 'C: '), (2, '║A        TXT')], files={'A.TXT': LINES},
      badsum=['A.TXT'], os_=('rds',), wait=150),
    # ==== err: сбои диска =====================================================
    # чтение: битый КБ в середине файла с A: на C: - хвоста нет, приёмника быть не должно
    S('err-cprd', [(0, '5'), (100, 'Return'), (60, 'Return')], [(23, 'A0.TXT - Файл не читается')], c=False,
      afiles={'A0.TXT': (0, MID)}, fault='R:0:{A0.TXT+5}', wait=900, kept={'A:0:A0.TXT': MID}),
    S('err-cprd2', [(0, '5'), (100, 'Return'), (60, 'Return'), (900, 'Return')], [(0, 'C: ')], c=False,
      absent=[(None, 'БСВВ'), (None, 'ОШИБКА')],
      afiles={'A0.TXT': (0, MID)}, fault='R:0:{A0.TXT+5}', wait=300, gone=('C:0:A0.TXT',), kept={'A:0:A0.TXT': MID}),
    # то же с квазидиска C: на A: - битая запись 40
    S('err-cpkd', [(0, '5'), (100, 'Return'), (60, 'Return'), (700, 'Return')], [(0, 'C: ')],
      files={'A.TXT': LINES}, badsum=['A.TXT+20'], wait=300, gone=('A:0:A.TXT',), kept={'C:0:A.TXT': LINES}),
    # запись: отказ сектора приёмника
    S('err-cpwr', [(0, '5'), (100, 'Return'), (60, 'Return')], [], files={'A.TXT': MID400},
      fault='W:0:{free+3}', wait=1200, junk=True),
    S('err-cpwr2', [(0, '5'), (100, 'Return'), (60, 'Return'), (1200, 'Return'), (200, 'Down')], [(0, 'C: ')], files={'A.TXT': MID400},
      fault='W:0:{free+3}', wait=300, gone=('A:0:A.TXT',), kept={'C:0:A.TXT': MID400}),
    # отказ последнего сектора файла: ошибка видна только при закрытии
    S('err-cplast', [(0, '5'), (100, 'Return'), (60, 'Return'), (900, 'Return')], [(0, 'C: ')], files={'A.TXT': LINES[:2400] + b'\x1a'},
      fault='W:0:{free+2}', wait=300, gone=('A:0:A.TXT',)),
    S('err-cplast0', [(0, '5'), (100, 'Return'), (60, 'Return')], [(23, 'Ошибка записи')], files={'A.TXT': LINES[:2400] + b'\x1a'},
      fault='W:0:{free+2}', wait=1200, absent=[(23, 'Копия')]),
    # сектор, который не записался, не должен лечь на другую дискету (сбой кончился на @5,
    # будто её сменили): после сообщения - C:, просмотр, снова A:
    S('err-stale', [(0, '5'), (100, 'Return'), (60, 'Return'), (1200, 'Return'), (400, 'Tab'), (60, '7'), (60, 'Return')],
      [(0, 'A: 32 файла')], files={'A.TXT': MID400}, fault='W:0:*:*:*:0:@5', wait=400, same=('free+3', 'dir+1')),
    S('err-staleb', [(0, '5'), (100, 'Return'), (60, 'Return'), (1200, 'Return'), (400, 'Tab'), (60, '7'), (60, 'Return')],
      [(0, 'A: 32 файла')], files={'A.TXT': MID400}, fault='W:0:{free+3}:0:@5', wait=400, same=('free+3',)),
    # группа: сбой в первом файле, второй копируется
    S('err-group', [(0, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return'), (900, 'Return')], [(0, 'C: ')], c=False,
      afiles={'A0.TXT': (0, MID), 'A1.TXT': (0, LINES)}, fault='R:0:{A0.TXT+5}', wait=900,
      gone=('C:0:A0.TXT',), kept={'C:0:A1.TXT': LINES}),
    # удаление и имя: каталог не пишется / не читается
    S('err-del', [(0, '8'), (100, 'Left'), (40, 'Return')], [], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='W:0:{dir+1}', wait=900, junk=True, kept={'A:0:A0.TXT': LINES}),
    S('err-ren', [(0, '6'), (60, 'Q'), (20, 'Q'), (20, 'Return')], [], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='W:0:{dir+1}', wait=900, junk=True, kept={'A:0:A0.TXT': LINES}),
    # копия под RDS/T-72 с C: на A:, когда каталог A: не читается: замены без вопроса быть не должно
    S('err-cpdirr', [(0, '5'), (100, 'Return'), (60, 'Return')], [], files={'A0.TXT': LINES},
      afiles={'A0.TXT': (0, LINES2)}, fault='R:0:{dir+1}:@1', wait=1500, junk=True, kept={'A:0:A0.TXT': LINES2}),
    # просмотр и поиск текста через битое место; выход и второй запуск
    S('err-text', [(0, ss('9')), (40, 'q'), (5, 'u'), (5, 'i'), (5, 'c'), (5, 'k'), (5, 'Return')],
      [(23, 'Текст найден в файлах')], c=False, afiles={'A0.TXT': (0, MID), 'A1.TXT': (0, LINES)}, fault='R:0:{A0.TXT+0}', wait=6000),
    S('err-view', [(0, '3'), (300, 'End'), (600, 'Escape'), (100, 'Tab'), (40, '3')], [(0, 'Просмотр  C:')], c=False,
      afiles={'A0.TXT': (0, MID)}, fault='R:0:{A0.TXT+14}', wait=200),
    S('err-again', [(0, '3'), (300, 'Escape'), (100, 'Escape'), (60, '0'), (60, 'Y'), (300, 'F'), (10, 'M'), (10, 'Return'),
                       (500, 'Tab')], [(0, 'C: '), (0, 'A: ')], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='R:0:{A0.TXT+0}', wait=200, trap=True, os_=('rds',)),
    S('err-again-t', [(0, '3'), (300, 'Escape'), (100, 'Escape'), (60, '0'), (60, 'Y'), (300, 'F'), (10, 'M'), (10, 'Return'),
                       (500, 'Tab')], [(0, 'C: '), (0, 'A: ')], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='R:0:{A0.TXT+0}', wait=200, os_=('t72',)),
    # программа из FM с возвратом, потом сбой: перехват стоит снова
    S('err-run', [(0, 'D'), (10, 'I'), (10, 'R'), (10, 'Return'), (700, 'Return'), (600, '3')], [(0, 'C: ')], c=False,
      afiles={'A0.TXT': (0, LINES)}, fault='R:0:{A0.TXT+0}:@5', wait=400),
    # дискету вынули: просмотр, потом клавиши работают
    S('err-ejview2', [(0, '3'), (500, 'Tab'), (60, '3')], [(0, 'Просмотр  C:')], c=False,
      afiles={'A0.TXT': (0, LINES)}, fault='E:0:@0', wait=300),
    # дискету вынули и вернули: панель снова читается
    S('err-ejback', [(0, '3'), (500, '7'), (100, 'Return'), (500, '3')], [(0, 'Просмотр  A:A0.TXT')], c=False,
      afiles={'A0.TXT': (0, LINES)}, fault='E:0:@0:@1', wait=300),
    # выход после сбоя записи: система не пишет сектор на дискету
    S('err-exit', [(0, '5'), (100, 'Return'), (60, 'Return'), (1200, 'Return'), (400, 'Escape'), (60, '0'), (60, 'Y'), (400, 'A'), (10, 'Shift+;'), (10, 'Return')],
      [], files={'A.TXT': MID400}, fault='W:0:{free+3}:0:@5', wait=600, junk=True, same=('free+3',)),
    # второй запуск FM: заплатка T-72 (ovhdd.asm tdpat) уже стоит, FM её узнаёт
    S('err-again2', [(0, 'Escape'), (60, '0'), (60, 'Y'), (300, 'F'), (10, 'M'), (10, 'Return'),
                    (900, 'Tab'), (100, '3'), (500, 'Tab'), (60, '3')], [(0, 'Просмотр  ')],
      afiles={'A0.TXT': (0, LINES)}, fault='E:0:@6', wait=300),
    S('err-ejcopy1', [(0, '5'), (100, 'Return'), (60, 'Return')], [(23, 'A0.TXT - Файл не читается')], c=False,
      afiles={'A0.TXT': (0, LINES)}, fault='E:0:@2', wait=600),
    S('err-ejcopy2', [(0, '5'), (100, 'Return'), (60, 'Return'), (600, 'Return'), (300, 'Tab'), (100, '3')], [(0, 'Просмотр  C:')], c=False,
      afiles={'A0.TXT': (0, LINES)}, fault='E:0:@2', wait=300),
    S('err-drvb', [(0, '7'), (60, 'Left'), (30, 'Return')], [(8, 'Ошибка диска'), (0, 'B: 0 файлов,')], wait=150),
    # отказ записи каталога
    S('err-cpdir', [(0, '5'), (100, 'Return'), (60, 'Return')], [], files={'A.TXT': LINES},
      fault='W:0:{dir+0},W:0:{dir+1},W:0:{dir+2},W:0:{dir+3}', wait=900, junk=True, gone=('A:0:A.TXT',)),
    # правка: битый сектор в середине, правка и запись - хвост не должен пропасть
    S('err-edrd', [(0, '4'), (300, 'X'), (20, 'F2')], [], c=False, afiles={'A0.TXT': (0, MID)},
      fault='R:0:{A0.TXT+14}', wait=1800, junk=True, kept={'A:0:A0.TXT': MID}),
    S('err-edrdc', [(0, '4'), (300, 'X'), (20, 'F2')], [], files={'A.TXT': MID400}, badsum=['A.TXT+100'],
      wait=900, junk=True, kept={'C:0:A.TXT': MID400}),
    S('err-edwr', [(0, '4'), (300, 'X'), (20, 'F2')], [], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='W:0:{free+1}', wait=900, junk=True, kept={'A:0:A0.TXT': LINES}),
    S('err-eddir', [(0, '4'), (300, 'X'), (20, 'F2')], [], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='W:0:{dir+0}:@1,W:0:{dir+1}:@1,W:0:{dir+2}:@1,W:0:{dir+3}:@1', wait=900, junk=True, kept={'A:0:A0.TXT': LINES}),
    # hex: запись не прошла - сказать
    S('err-hexwr', [(0, '4'), (300, 'F5'), (300, '4'), (20, '1'), (20, 'F2')], [(23, 'Ошибка записи')], c=False,
      afiles={'A0.TXT': (0, LINES)}, fault='W:0:{A0.TXT+0}', wait=600, kept={'A:0:A0.TXT': LINES}),
    # каталог: битый сектор, потом работа с другой панелью
    S('err-dir1', [(0, '7'), (60, 'Return'), (300, 'Tab'), (40, '3')], [(0, 'Просмотр  C:A.TXT')],
      files={'A.TXT': LINES}, fault='R:0:{dir+1}:@0', c=False, wait=300),
    S('err-dir0', [(0, '7'), (60, 'Return')], [(0, 'C: '), (0, 'A: 0 файлов')],
      files={'A.TXT': LINES}, fault='R:0:{dir+1}:@0', c=False, wait=300),
    S('err-dir2', [(0, 'Tab'), (40, '3'), (200, 'Escape'), (100, '7'), (60, 'Return')], [(0, 'C: '), (2, '║A        TXT')],
      files={'A.TXT': LINES}, fault='R:0:{dir+1}', c=False, wait=300, os_=('t72',)),
    # дискету вынули после старта
    S('err-ejview', [(0, '3')], [(23, '')], c=False, afiles={'A0.TXT': (0, LINES)}, fault='E:0:@0', wait=900, junk=True),
    S('err-ejmid', [(0, '5'), (100, 'Return'), (60, 'Return'), (1500, 'Return')], [(0, 'C: ')], files={'A.TXT': MID400},
      fault='E:0:1240', wait=900, kept={'C:0:A.TXT': MID400}),
    S('err-ejedit', [(0, '4'), (300, 'X'), (20, 'F2')], [], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='E:0:@1', wait=1500, junk=True, kept={'A:0:A0.TXT': LINES}),
    S('err-ejdel', [(0, '8'), (100, 'Left'), (40, 'Return')], [], c=False, afiles={'A0.TXT': (0, LINES)},
      fault='E:0:@1', wait=1500, junk=True, kept={'A:0:A0.TXT': LINES}),
    # защита включена посреди (после вопроса готовности)
    S('err-wpmid', [(0, '5'), (100, 'Return'), (60, 'Return'), (1500, 'Return')], [(0, 'C: ')], files={'A.TXT': MID400},
      fault='P:0:1240', wait=900, kept={'C:0:A.TXT': MID400}),
    # битый файл: ошибка диска у T-72 - без её вопроса, FM говорит сам, группа - дальше
    S('copy-bad', [(0, '5'), (100, 'Return'), (60, 'Return')], [(23, ' C>A.TXT - Файл не читается   ')],
      files={'A.TXT': LINES}, badsum=['A.TXT'], os_=('t72',), wait=400, touch=('A:0:A.TXT',)),
    S('copy-bad2', [(0, 'F8'), (20, 'F8'), (20, '5'), (100, 'Return'), (60, 'Return'), (400, 'Return')],
      [(0, 'A: 33 файла,'), (23, ' C>        ')], absent=[(23, 'и K-8'), (23, 'Копия')],
      files={'A.TXT': LINES, 'B.TXT': LINES}, badsum=['A.TXT'], os_=('t72',), wait=500,
      out={'A:0:B.TXT': LINES}, touch=('A:0:A.TXT',)),
    S('view-bad', [(0, '3'), (300, 'Escape')], [(0, 'C: '), (2, '║A        TXT')], files={'A.TXT': LINES},
      badsum=['A.TXT'], os_=('t72',), wait=150),
    S('edit-bad', [(0, '4'), (300, 'Escape')], [(0, 'C: '), (2, '║A        TXT')], files={'A.TXT': LINES},
      badsum=['A.TXT'], os_=('t72',), wait=150),
    S('rename', [(0, '6'), (60, 'Z'), (10, 'Return')], [(None, 'Z        TXT')],
      absent=[(None, 'A        TXT')], files={'A.TXT': LINES}, wait=120),
    # «8»: меню «Удалить  Отмена  Удалить "BAK"», курсор на «Отмена»
    S('delete-menu', [(0, '8')], [(23, 'Удалить  Отмена  Удалить "BAK"')]),
    S('delete', [(0, '8'), (60, 'Left'), (40, 'Return')], [],
      absent=[(None, 'A        TXT')], files={'A.TXT': LINES}, wait=120),
    # «8» на защищённом и системном: один вопрос, признаки в скобках
    S('del-ro', [(0, ss('2')), (120, 'Left'), (40, 'Left'), (40, 'Return'), (120, '8'), (60, 'Left'),
                 (40, 'Return')], [(23, 'C> Удалить файл A.TXT (защищен)? (Y/N)')],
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
                  (40, 'Return')], [(23, 'C> Удалить файл A.TXT (системный)? (Y/N)')],
      files={'A.TXT': LINES}, wait=80),
    S('del-rosys', [(0, ss('2')), (120, 'Left'), (40, 'Left'), (40, 'Return'), (120, ss('2')),
                    (120, 'Left'), (40, 'Return'), (120, '8'), (60, 'Left'), (40, 'Return')],
      [(23, 'C> Удалить файл A.TXT (защищен, системный)? (Y/N)')], files={'A.TXT': LINES}, os_=('t72',), wait=80),
    # СС+8: стёртый A.TXT - в списке удалённых, «можно»
    # сообщение в строке 23: клавиша (тут - стрелка) стирает его и сразу
    # делает своё (у CO первая только стирала): курсор уже ниже A.TXT
    S('msg-clr', [(0, ss('8')), (120, 'Down'), (60, 'F4')], [(24, '1Помощь'), (23, 'C>C:')],
      absent=[(23, 'Удаленных'), (23, 'C>C:A  ')], files={'A.TXT': b'x\x1a'}, c_home=True),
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
                     (20, ss('6')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return')],
      [(None, 'X        TXT'), (None, 'A        TXT')], files={'A.TXT': LINES, 'A1.TXT': LINES2},
      out={'C:0:A.TXT': LINES, 'C:0:X.TXT': LINES2}, touch=('C:0:A.TXT',), wait=300),
    # стёрты A.TXT и A1.TXT, копия A2.TXT (7 КБ) легла на блоки обоих: оставшийся
    # в каталоге стёртый - «занят», ВК его не возвращает
    S('undel-busy', [(0, '8'), (60, 'Left'), (40, 'Return'), (250, '8'), (60, 'Left'), (40, 'Return'),
                     (250, ss('6')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'),
                     (300, ss('8')), (250, 'Return')],
      [(2, 'занят')], absent=[(None, 'вернули')],
      files={'A.TXT': LINES, 'A1.TXT': LINES2, 'A2.TXT': LINES + LINES2}, wait=150),
    # СС+5: имя копии, ВК, буква приёмника (сразу - пользователь), ВК
    S('copy-c', [(0, ss('6')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return')],
      [(None, 'X        TXT'), (None, 'A        TXT')],
      files={'A.TXT': LINES}, wait=250),
    # FM.SWP удалить нельзя: FM пишет подкачку прямо в квазидиск по её
    # блокам, а их забрал бы следующий файл
    S('swp-del', [(0, 'Down')] + [(10, 'Down')] * 7 + [(30, '8'), (60, 'Left'), (40, 'Return')],
      [(23, 'FM.SWP и FM.OVL заняты FM - не тронуты'), (None, 'FM       SWP')], os_=('t72',), wait=100, c_home=True),
    S('swp-del', [(0, 'Down')] + [(10, 'Down')] * 9 + [(30, '8'), (60, 'Left'), (40, 'Return')],
      [(23, 'FM.SWP и FM.OVL заняты FM - не тронуты'), (None, 'FM       SWP')], os_=('rds',), wait=100, c_home=True),
    # FM.OVL стёрт: FM выходит в систему с «нет FM.OVL» (не читает накладки
    # из чужих блоков, --fsck); копии нет. Текст ОС ложится на панели - junk
    S('ovl-del', [(0, 'Down')] + [(10, 'Down')] * 7 + [(30, '8'), (60, 'Left'), (40, 'Return'), (300, 'Home'),
                  (30, ss('6')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'), (250, '3'), (150, 'Escape')],
      [(None, 'K свободно')], absent=[(None, 'X        TXT')], files={'A.TXT': LONG[:30000]}, junk=True,
      os_=('t72',), wait=150, c_home=True, noblit=True),
    S('ovl-del', [(0, 'Down')] + [(10, 'Down')] * 9 + [(30, '8'), (60, 'Left'), (40, 'Return'), (300, 'Home'),
                  (30, ss('6')), (60, 'X'), (10, 'Return'), (60, 'C'), (40, 'Return'), (250, '3'), (150, 'Escape')],
      [(None, 'K свободно')], absent=[(None, 'X        TXT')], files={'A.TXT': LONG[:20000]}, junk=True,
      os_=('rds',), wait=150, c_home=True, noblit=True),
    # копия на границах размеров: C: -> D: (прямо, стеком), C: -> A: (БДОС),
    # A: -> C:, D: -> C:; каждая копия - байт в байт (--fsck)
    S('cpsz-cd', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'D'), (40, 'Return')],
      [(0, 'C: ')], files=SZ, kd2=True, wait=700),
    S('cpsz-ca', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(0, 'C: ')], files=SZ, wait=1500),
    S('cpsz-ac', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(0, 'A: ')], c=False, afiles={k: (0, v) for k, v in SZ.items()}, wait=1500),
    # C: -> D:, стереть на C: (отметки после копии остаются), D: -> C:
    # (D: читается напрямую); на C: меняется только A0..A3 (strict)
    S('cpsz-dc', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'D'), (40, 'Return'),
                  (500, '8'), (60, 'Left'), (40, 'Return'),
                  (300, 'Tab'), (40, '7'), (60, 'Right'), (30, 'Right'), (30, 'Right'), (40, 'Return'),
                  (200, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(2, '║A0       DAT'), (5, '║A3       DAT')], files=SZ, kd2=True, strict=True, room=True, wait=700),
    # на C: места меньше файла: «Диск заполнен», недописанной копии нет (--fsck:
    # она была бы «не копией»), прочие файлы целы
    S('cp-full', [(0, 'Down'), (10, 'Down'), (10, 'Down'), (30, '5'), (100, 'Return'), (60, 'Return')],
      [(23, '>Диск заполнен   ')], c=False,
      files={'B.DAT': {'t72': _R.randbytes(64 * 1024), 'rds': _R.randbytes(27 * 1024)}},
      afiles={k: (0, v) for k, v in SZ.items()}, wait=600, c_home=True),
    # замена: на A: свой A.TXT, «Y» - на A: копия с C: байт в байт
    S('cp-over', [(0, '5'), (100, 'Return'), (60, 'Return'), (100, 'Y')],
      [(0, 'A: 33 файла,')], files={'A.TXT': LINES}, afiles={'A.TXT': (0, LONG)}, wait=300),
    # вопрос о замене - во всю строку; после ответа - снова шапка копии
    S('cp-overq', [(0, '5'), (100, 'Return'), (60, 'Return')],
      [(23, 'Файл A.TXT уже есть. Заменить? (Y/N)')], files={'A.TXT': LINES}, afiles={'A.TXT': (0, LONG)}, wait=100),
    # дискета защищена от записи (v06x с V06X_FDD_WP=1): FM спрашивает ВГ93 до
    # записи и говорит сам; без этого T-72 печатает поверх экрана «Ошибка БСВВ
    # ... Игнорировать (Y/N)?» на каждый сектор. Дискета не меняется (strict)
    S('wp-copy', [(0, '5'), (100, 'Return'), (60, 'Return')],
      [(23, 'Дискета защищена от записи'), (0, 'A: 32 файла,')], absent=[(None, 'БСВВ')],
      files={'A.TXT': LINES}, env={'V06X_FDD_WP': '1'}, strict=True, wait=150, noblit=True),
    S('wp-del', [(0, '8')], [(23, 'Дискета защищена от записи'), (2, '║A0       TXT')], absent=[(None, 'Удалить  Отмена')],
      c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=100, noblit=True),
    S('wp-ren', [(0, '6')], [(23, 'Дискета защищена от записи')], absent=[(None, 'Новое имя')],
      c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=100, noblit=True),
    S('wp-edit', [(0, '4'), (150, 'X'), (20, 'F2')], [(23, 'Дискета защищена от записи'), (1, 'X001 The')],
      absent=[(None, 'БСВВ')], c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=150, noblit=True),
    S('wp-hex', [(0, '4'), (150, 'F5'), (150, '4'), (20, '1'), (20, 'F2')],
      [(23, 'Дискета защищена от записи'), (0, ' Hex  ')],
      absent=[(None, 'БСВВ')], c=False, afiles={'A0.TXT': (0, LINES)}, env={'V06X_FDD_WP': '1'}, strict=True, wait=150, noblit=True),
    # дискета НЖМД на A: - не дисковод: пишется, хоть дисковод и защищён
    S('wp-hdd', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A: 2 файла,')],
      files={'A0.TXT': LINES}, hdd=True, env={'V06X_FDD_WP': '1'}, wait=250),
    # без защиты - как всегда
    S('wp-none', [(0, '5'), (100, 'Return'), (60, 'Return')], [(0, 'A: 33 файла,')],
      absent=[(None, 'защищена')], files={'A.TXT': LINES}, wait=250),
    # второй набор без НЖМД: «7» (поиск на винчестере) пустая, СС+7 - «НЖМД не обнаружен»
    S('bar2', [(0, 'Escape')], [(24, '3Файл   4Medit  5КДиск  6КсЗИ   7Настр. 8Восст. 9Текст  0Выход')], absent=[(24, 'Запись'), (24, 'Просм7'), (24, 'Печать')]),
    S('ss7-nohd', [(0, '9')], [(23, 'НЖМД не обнаружен'), (0, 'C: ')]),
    # СС+9 - новый файл (было СС+8); СС+3, СС+6 - пока ничего
    S('ss9-new', [(0, ss('3'))], [(23, 'Имя нового файла')], files={'A.TXT': LINES}, wait=60),
    # СС+6 (поиск текста) и АР2 на вопросе - назад к панели, первый набор клавиш
    S('ss36', [(0, ss('9')), (60, 'Escape'), (60, 'Down')], [(0, 'C: '), (24, '1Помощь')],
      absent=[(23, 'текст -'), (23, 'По типу')], files={'A.TXT': LINES}, junk=True, wait=60),
    S('sysprm', [(0, ss('7'))], [(23, 'Реж.коп.  Диск"B"  Сорт.  Экран  Скрытые  НЖМД')]),
    # «Экран» без блиттера - три поля, как CO; умолчания - CO.PRM поставки
    S('screen', [(0, ss('7')), (60, 'Right'), (30, 'Return')], [(23, 'Фон:00 Символы:38 Звезды:FF Небо:00 Пауза:02:30')], c=False,
      blit=[(23, 'Панели:C0 Рамки:F8 Символы:FF Фон:00 Звезды:FF Небо:00 Пауза:02:30')]),
    # мышь в «Экране»: щелчок по полю выбирает его (↑ - +1 ему), колесо над
    # полем - выбирает и меняет; от себя - +1 (разряды 15:8 кнопок - колесо)
    # 2:30, 45 шагов по 10 с - 10:00, дальше по минуте: 12:00, целиком перед «K-8»
    S('screen-long', [(0, ss('7')), (60, 'Right'), (30, 'Return')] + [(20, 'Up')] * 47, [(23, 'Пауза:12:00  ')], c=False, wait=120,
      blit=[(23, 'Небо:00 Пауза:12:00      K-8')]),
    # и обратно: 12:00, 11:00, 10:00, 9:50
    S('screen-long2', [(0, ss('7')), (60, 'Right'), (30, 'Return')] + [(20, 'Up')] * 47 + [(20, 'Down')] * 3, [(23, 'Пауза:09:50      ')],
      c=False, wait=120, neg=[(23, ' Пауза:09:50 ')]),
    # от «нет» вниз - самая длинная, 42:00; вверх - снова «нет»
    S('screen-max', [(0, ss('7')), (60, 'Right'), (30, 'Return')] + [(20, 'Down')] * 16, [(23, 'Пауза:42:00  ')], c=False, wait=120),
    S('screen-max2', [(0, ss('7')), (60, 'Right'), (30, 'Return')] + [(20, 'Down')] * 16 + [(20, 'Up')], [(23, 'Пауза:нет      ')],
      c=False, wait=120, neg=[(23, ' Пауза:нет ')]),
    # между полями один пробел, у выбранного он негативом с обеих сторон
    S('screen-neg', [(0, ss('7')), (60, 'Right'), (30, 'Return')], [], c=False, wait=120, neg=[(23, ' Пауза:02:30 ')]),
    S('screen-neg1', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'Left')], [(23, ' Небо:00 Пауза:02:30')], c=False, wait=120, neg=[(23, ' Небо:00 ')]),
    S('screen-neg2', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'Left'), (60, 'Left')], [(23, 'FF Небо:00 Пауза:02:30')], c=False, wait=120,
      neg=[(23, ' Звезды:FF ')]),
    S('screen-neg3', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'Left'), (60, 'Left'), (60, 'Right')], [(23, 'FF Небо:00 Пауза:02:30')], c=False,
      wait=120, neg=[(23, ' Небо:00 ')]),
    S('screen-neg4', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'Left'), (60, 'Right'), (60, 'Right')], [(23, 'Небо:00 Пауза:02:30')], c=False,
      wait=120, neg=[(23, ' Фон:00 ')], fblit=False, noblit=True),
    # после «Экрана» с блиттером у «K-8» оставался последний знак «Пауза:02:30»
    S('screen-exit', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'Up'), (60, 'Escape'), (60, 'Escape')],
      [(23, ' C>' + ' ' * 72 + ' K-8')]),
    S('screen-mclk', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'm:126:20:0'), (0, 'm:126:20:1'), (0, 'm:126:20:0'), (30, 'Up'), (30, 'm:250:200:0')],
      [(23, 'Фон:00 Символы:39 Звезды:FF Небо:00 Пауза:02:30')], c=False,
      blit=[(23, 'Панели:C0 Рамки:F9 Символы:FF Фон:00 Звезды:FF Небо:00 Пауза:02:30')]),
    S('screen-mwh', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'm:126:20:0'), (0, 'm:126:20:0x100'), (30, 'm:126:20:0x100'),
      (30, 'm:126:20:0xff00'), (30, 'm:250:200:0')], [(23, 'Фон:00 Символы:39 Звезды:FF Небо:00 Пауза:02:30')], c=False,
      blit=[(23, 'Панели:C0 Рамки:F9 Символы:FF Фон:00 Звезды:FF Небо:00 Пауза:02:30')]),
    S('screen-mwh2', [(0, ss('7')), (60, 'Right'), (30, 'Return'), (60, 'm:250:200:0'), (0, 'm:250:200:0x100')],
      [(23, 'Фон:00 Символы:38 Звезды:FF Небо:00 Пауза:02:40')], c=False,
      blit=[(23, 'Панели:C0 Рамки:F8 Символы:FF Фон:00 Звезды:FF Небо:00 Пауза:02:40')]),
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
    S('hdd-list', [(0, 'Return')], [(None, '0000│НГМД'), (None, '0001│ПРОВЕРКА'),
                                   (24, '1Метка  2       3Номер'), (24, '5Копия  6       7       8Очист. 9Поиск  0Выход')],
      hdd=True, wait=150, c=False),
    # «..» на A: с дискетой НЖМД (затея владельца): первой строкой, ВК - список
    # дискет, как СС+7; файлов в счёте не прибавляет
    # B: на дискете винчестера за его концом (T-72 hx ставит 0005 при трёх) или
    # пустой дисковод: копия на B: - «Ошибка диска» до начала, а не вопрос ОС
    # на записи поверх экрана и зависание
    S('cp-nob', [(0, '7'), (60, 'Right'), (40, 'Return'), (200, 'Tab'), (40, '5'),
                 (100, 'Return'), (60, 'Return')],
      [(23, 'C>Ошибка диска'), (0, 'B: 0 файлов,')], hdd=True, c=False, wait=600,
      junk=True),   # T-72: её курсор (черта в строке 1, колонке 0) после чтения пустого B:
    S('cp-nob-fdd', [(0, '7'), (60, 'Right'), (40, 'Return'), (200, 'Tab'), (40, '5'),
                     (100, 'Return'), (60, 'Return')],
      [(23, 'C>Ошибка диска')], c=False, wait=600),
    S('hdd-up', [], [(0, 'A: 1 файл,'), (2, '║..          │')], hdd=True, c=False),
    # каталог дискеты НЖМД FM читает мимо БДОС: у T-72 запись каталога ждёт в
    # буфере (E203h), без сброса панель показывала прежние имена
    S('hdd-ren', [(0, 'Down'), (40, '6'), (60, 'Z'), (10, 'Return')], [(0, 'A: 1 файл,'), (None, 'Z        TXT')],
      absent=[(None, 'A        TXT')], hdd=True, c=False, wait=300),
    S('hdd-del', [(0, 'Down'), (40, '8'), (60, 'Left'), (40, 'Return')], [(0, 'A: 0 файлов,')],
      absent=[(None, 'A        TXT')], hdd=True, c=False, wait=300),
    # пользователь панели при смене дискеты (issue 1): на новой у него пусто - к 0;
    # есть файлы, хотя бы скрытые, - остаётся; стёрли последний файл - остаётся
    # до смены диска или нового старта
    S('user-hdd', U1 + [(150, 'Home'), (20, 'Return'), (150, 'Down'), (20, 'Return')],
      [(1, '0002'), (0, ' A: 1 файл,'), (3, '║B        COM│'), (23, ' A>')],
      absent=[(None, 'user '), (23, '1A>'), (0, '1A:')], hdd=True, hprep=U1H, c=False, wait=200),
    S('user-hdd-num', U1 + [(150, 'Home'), (20, 'Return'), (150, '3'), (5, '0'), (5, '0'), (5, '2'), (5, 'Return')],
      [(1, '0002'), (0, ' A: 1 файл,'), (23, ' A>')], absent=[(None, 'user '), (23, '1A>')], hdd=True, hprep=U1H, c=False, wait=200),
    S('user-hdd-keep', U1 + [(150, 'Home'), (20, 'Return'), (150, 'Down'), (20, 'Down'), (20, 'Return')],
      [(1, '0003'), (0, '1A: 1 файл,'), (None, 'U3       TXT'), (None, 'user 0 dir'), (23, '1A>')],
      hdd=True, hprep=U1H, c=False, wait=200),
    S('user-hdd-hid', U1 + [(150, ss('7')), (60, 'Right'), (60, 'Right'), (30, 'Return'), (60, 'Right'), (30, 'Return'), (150, 'Home'), (20, 'Return'), (150, 'Down'), (20, 'Return')],
      [(1, '0002'), (0, '1A: 0+1'), (None, 'user 0 dir'), (23, '1A>')],
      hdd=True, hprep=U1H + [(1, 'HID.TXT', b'x' * 300, 2, 2)], c=False, wait=200),
    S('user-del', U1 + [(150, 'Down'), (20, 'Down'), (20, '8'), (60, 'Left'), (40, 'Return')],
      [(0, '1A: 0 файлов,'), (None, 'user 0 dir')], hdd=True, hprep=U1H, c=False, wait=300),
    S('user-del-7', U1 + [(150, 'Down'), (20, 'Down'), (20, '8'), (60, 'Left'), (40, 'Return'), (300, '7'), (60, 'Return')],
      [(0, ' A: 1 файл,'), (None, 'A        TXT'), (23, ' A>')], absent=[(None, 'user '), (23, '1A>')],
      hdd=True, hprep=U1H, c=False, wait=300),
    S('user-del-run', U1 + [(150, 'Down'), (20, 'Down'), (20, '8'), (60, 'Left'), (40, 'Return'), (300, 'D'), (20, 'I'), (20, 'R'), (20, 'Return')],
      [(0, ' A: 1 файл,'), (None, 'A        TXT'), (23, ' A>')], absent=[(None, 'user '), (23, '1A>')],
      hdd=True, hprep=U1H, c=False, wait=900),
    S('user-7', [(0, 'Return'), (150, '7'), (60, 'Right'), (30, 'Right'), (40, 'Return')],
      [(0, ' C: '), (23, ' C>')], absent=[(None, 'user '), (23, '1C>')], c=False, wait=200,
      afiles={'U1.TXT': (1, b'x' * 300)}),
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
      absent=[(23, 'Подключение'), (23, 'Не удалось'), (23, 'Номер')], hdd=True, wait=100, c=False),
    # «2» с платой: дискета - в НГМД, итог в строке 23 остается после панели
    S('hdd-2v', [(100, 'Return'), (150, '2')],
      [(23, 'Дискета 0001 подключена к НГМД'), (0, 'A: '), (1, ' 0000 ПРОВЕРКА ')], hdd=True, vfd=True, wait=300, c=False),
    # номер больше 256 (012C = 300): запрос платы VDISK
    S('hdd-2v300', [(100, 'Return')] + [(150, 'Right')] * 15 + [(150, '2')],
      [(23, 'Дискета 012C подключена к НГМД'), (0, 'A: 1 файл'), (1, ' 0000 ПРОВЕРКА '), (3, '║A        TXT')], hdd=True, vfd=True, hbig=True, wait=300, c=False),
    S('hdd-2v300r', [(100, 'Return')] + [(150, 'Right')] * 15 + [(150, '2'), (300, 'Tab'), (20, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'),
                  (900, 'F3')], [(1, ' 0000 ПРОВЕРКА ')], hdd=True, vfd=True, hbig=True, wait=300, c=False),
    # настройка «НЖМД»: в списке только номер и метка, и после выхода из FM
    S('hdd-lst', HLST + [(100, 'Return')], [(None, '0001│ПРОВЕРКА' + ' ' * 25 + '║'), (None, '0003│' + ' ' * 33 + '║')], hdd=True, wait=300, c=False),
    S('hdd-lst2', HLST + [(60, 'Tab'), (40, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (1200, 'Tab'), (100, 'Return')],
      [(None, '0001│ПРОВЕРКА' + ' ' * 25 + '║')], hdd=True, wait=300, c=False),
    S('hdd-lst1', HLST + [(60, ss('7')), (60, 'Right'), (20, 'Right'), (20, 'Right'), (30, 'Return'), (60, 'Left'), (30, 'Return'), (100, 'Return')],
      [(None, '0001│ПРОВЕРКА                │  1│')], hdd=True, wait=300, c=False),
    # с блиттером: тип есть в FM.EXT - белым, прочие - голубым; под курсором и после него
    S('ext-hl', [(0, 'Down'), (20, 'Down'), (20, 'Down'), (20, 'Down')], [], files={'FM.EXT': '@', 'A.TXT': b'1', 'B.XYZ': b'1', 'C.RET': b'1'},
      fg=[('A        TXT', True), ('B        XYZ', False), ('C        RET', True), ('FM       COM', True),
          ('FM       OVL', False), ('FM       SWP', False), ('FM       HLP', True)]),
    S('ext-hl-off', [(0, ss('7')), (60, 'Left'), (20, 'Left'), (20, 'Left'), (30, 'Return'), (60, 'Right'), (30, 'Return')], [],
      files={'FM.EXT': '@', 'B.XYZ': b'1'}, wait=150, fg=[('FM       COM', True), ('B        XYZ', True), ('FM       OVL', True)]),
    S('ext-hl-run', [(0, ss('7')), (60, 'Left'), (20, 'Left'), (20, 'Left'), (30, 'Return'), (60, 'Right'), (30, 'Return'),
                     (100, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'), (1200, 'F3')], [],
      files={'FM.EXT': '@', 'B.XYZ': b'1'}, wait=150, fg=[('FM       COM', True), ('B        XYZ', True)]),
    # свой FM.EXT: только он, в том числе после правки в редакторе
    S('ext-hl-own', [(0, 'Down')], [], files={'FM.EXT': b'XYZ:! \r\n\x1a', 'B.XYZ': b'1'},
      fg=[('B        XYZ', True), ('FM       COM', False)]),
    S('ext-hl-edit', [(0, 'Down')] + [(20, 'Down')] * 6 + [(40, '4'), (200, 'O'), (30, 'F2'), (300, 'Escape')], [],
      files={'FM.EXT': b'VL:! \r\n\x1a', 'B.XYZ': b'1'}, wait=250, os_=('t72',),
      fg=[('FM       OVL', True), ('B        XYZ', False), ('FM       COM', False)]),
    S('ext-hl-none', [(0, 'Down')], [], files={'FM.EXT': b'\x1a', 'B.XYZ': b'1'}, fg=[('B        XYZ', True), ('FM       COM', True)]),
    S('ext-hl-set', [(0, ss('7')), (60, 'Left'), (20, 'Left'), (20, 'Left'), (30, 'Return')], [],
      blit=[(23, 'Запускаемые файлы'), (23, 'Выделять цветом  Не выделять')]),
    S('set-hlst', [(0, ss('7')), (60, 'Right'), (20, 'Right'), (20, 'Right'), (30, 'Return')],
      [(23, 'Список НЖМД'), (23, 'С файлами и занятым местом  Номер и метка')]),
    # после перезапуска FM спрашивает у платы, что в виртуальном НГМД
    S('hdd-2vr', [(100, 'Return'), (150, '2'), (300, 'Tab'), (20, 'D'), (20, 'I'), (20, 'R'), (20, 'Return'),
                  (900, 'F3')], [(1, ' 0000 ПРОВЕРКА ')], hdd=True, vfd=True, wait=300, c=False),
    S('hdd-2v0', [(100, 'Return'), (150, 'Up'), (20, '2')],
      [(23, 'Подключен физический НГМД'), (0, 'A: '), (1, ' 0000 НГМД ')], hdd=True, vfd=True, wait=300, c=False),
    # «1» - метка дискеты под курсором
    S('hdd-1', [(0, 'Return'), (150, 'Down'), (20, '1')], [(23, 'Метка дискеты - ')],
      absent=[(23, 'Номер')], hdd=True, wait=60, c=False),
    # «8» - очистить каталог дискеты под курсором (0001 на A:): с Y - пуста,
    # и панель A: при выходе перечитана; с N - как была
    S('hdd-clr', [(0, 'Return'), (150, '8'), (30, 'Y'), (100, 'Escape')],
      [(0, 'A: 0 файлов,')], absent=[(None, 'A        TXT')], hdd=True, wait=100, c=False),
    S('hdd-clrq', [(0, 'Return'), (150, '8')], [(23, 'Очистить дискету 0001? Все данные на ней будут потеряны (Y/N)')],
      hdd=True, wait=30, c=False),
    S('hdd-clrn', [(0, 'Return'), (150, '8'), (30, 'N'), (100, 'Escape')],
      [(0, 'A: 1 файл,'), (None, 'A        TXT')], hdd=True, wait=100, c=False),
    # «5» - копия: 0002 (B.COM) на 0001, что стоит на A:; панель A: - B.COM
    S('hdd-copy', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '1'), (10, 'Return'), (30, 'Y'), (1500, 'Escape')],
      [(0, 'A: 1 файл,'), (None, 'B        COM')], absent=[(None, 'A        TXT')],
      hdd=True, wait=100, c=False),
    # после копии строка приемника в списке - с файлами источника
    S('hdd-copyl', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '1'), (10, 'Return'), (30, 'Y')],
      [(23, 'Дискета скопирована'), (3, '0001│                        │  1│  2K')], hdd=True, wait=1500, c=False),
    # клавиша после сообщения стирает его и делает свое (курсор - ниже)
    S('hdd-copyk', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '1'), (10, 'Return'), (30, 'Y'), (1500, 'Down')],
      [(5, '0003│')], absent=[(23, 'скопирована')], hdd=True, wait=30, c=False),
    # по ходу - процент сделанного
    S('hdd-copyp', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '1'), (10, 'Return'), (30, 'Y')],
      [(23, 'Копия 0002 на 0001, дорожка '), (23, ' из 157 '), (23, '%'), (23, '░ K-8')], absent=[(23, '  0%'), (23, '100%')], hdd=True, wait=300, c=False),
    # с блиттером: буфер копии не должен заходить на его кольцо (A000h) - иначе
    # копия стоит на 0%
    S('hdd-copy-b', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '1'), (10, 'Return'), (30, 'Y'), (1500, 'Escape')],
      [(0, 'A: 1 файл,'), (None, 'B        COM')], absent=[(None, 'A        TXT')],
      hdd=True, wait=100, c=False, fblit=True),
    S('hdd-copyq', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '3'), (10, 'Return')],
      [(23, 'Копировать 0002 на 0003? Данные на 0003 будут потеряны (Y/N)')], hdd=True, wait=30, c=False),
    # вопрос с ответом не лезет на индикатор раскладки (колонки 74 и дальше)
    S('hdd-copyq-n', [(0, 'Return'), (150, 'Down'), (20, '5'), (30, '3'), (10, 'Return'), (30, 'N')],
      [(23, 'К-8')], absent=[(23, 'No')], hdd=True, wait=30, c=False),
    S('hdd-copybad', [(0, 'Return'), (150, '5'), (30, '1'), (10, 'Return')],
      [(23, 'Нет такой дискеты')], hdd=True, wait=30, c=False),
    # и любое другое сообщение списка - клавишей долой
    S('hdd-msgk', [(0, 'Return'), (150, '5'), (30, '1'), (10, 'Return'), (30, 'Down')],
      [(23, 'K-8')], absent=[(23, 'Нет такой')], hdd=True, wait=30, c=False),
    # «7» - новая дискета (плата, NEWDISK): в списке 0004 с меткой, ВК - она на A:
    # (ОС узнала новое число дискет без перезапуска)
    S('hdd-new', [(100, 'Return'), (150, '7'), (30, 'N'), (5, 'E'), (5, 'W'), (5, 'Return')],
      [(23, 'Новая дискета 0004'), (None, '0004│NEW'), (24, '7Новая')], hdd=True, vfd=True, wait=300, c=False),
    S('hdd-new-go', [(100, 'Return'), (150, '7'), (30, 'N'), (5, 'E'), (5, 'W'), (5, 'Return'), (300, 'Return')],
      [(0, 'A: 0 файлов,'), (1, '0004 NEW')], hdd=True, vfd=True, wait=300, c=False),
    # без платы «7» - пусто и ничего
    S('hdd-7', [(0, 'Return'), (150, '7')], [(None, '0001│ПРОВЕРКА'), (24, '7       8Очист.')],
      absent=[(23, 'Метка новой')], hdd=True, wait=60, c=False),
    # «9» - поиск файла по дискетам, как «9» панелей; «6» - цифра номера
    S('hdd-6', [(0, 'Return'), (150, '6')], [(23, 'Номер дискеты - 6'), (None, '0000│НГМД')], hdd=True, wait=30, c=False),
    S('hdd-9', [(0, 'Return'), (150, '9')], [(23, 'Найти на НЖМД - ')], absent=[(None, '0000│НГМД')],
      hdd=True, wait=60, c=False),
    # ТАБ в списке: список долой, курсор - на соседней панели (C:)
    S('hdd-tab', [(0, 'Return'), (150, 'Tab'), (60, 'Tab')], [(0, 'A: '), (2, '║..          │')],
      absent=[(None, '0000│НГМД')], hdd=True, wait=60, c=False),
    # щелчок по соседней панели в списке - как ТАБ
    S('hdd-tabm', [(0, 'Return'), (150, 'm:100:100:0'), (0, 'm:100:100:1'), (0, 'm:100:100:0')],
      [(23, 'C>')], absent=[(None, '0000│НГМД')], hdd=True, wait=60, c=False),
    # номер дискеты набором в списке: цифры - в строке 23, ВК - сразу на диск
    # пустой дисковод B: без НЖМД - «Ошибка диска», строки «..» нет
    S('drv-empty', [(0, '7'), (60, 'Left'), (30, 'Return')], [(8, 'Ошибка диска'), (0, 'B: 0 файлов,')],
      absent=[(2, '..')], wait=150),
    # неразмеченная дискета НЖМД на B: - «Ошибка диска», но и «..»: дискету сменить можно
    S('hdd-errup', [(0, '7'), (60, 'Left'), (30, 'Return')], [(2, '║..          │'), (8, 'Ошибка диска')],
      hdd=True, wait=150),
    S('hdd-numl', [(0, 'Return'), (150, '3'), (10, '3')], [(23, 'Номер дискеты - 3'), (None, '0000│НГМД')],
      hdd=True, c=False, wait=30),
    S('hdd-num', [(0, 'Return'), (150, '3'), (5, '0'), (5, '0'), (5, '3'), (5, 'Return')],
      [(1, '0003'), (0, 'A: '), (3, '║A        TXT')], hdd=True, c=False, wait=150),
    # ЗБ стирает цифру, «9» после первой - в номер (не поиск), лишние - мимо
    S('hdd-numbs', [(0, 'Return'), (150, '3'), (5, '9'), (5, 'Backspace'), (5, '2'), (5, '1'), (5, '1'), (5, '1')],
      [(23, 'Номер дискеты - 2111')], hdd=True, c=False, wait=30),
    # «3» без цифр: ВК - набор долой, ЗБ - тоже; список на месте
    S('hdd-num0', [(0, 'Return'), (150, '3'), (20, 'Return')], [(None, '0000│НГМД')], absent=[(23, 'Номер')], hdd=True, c=False, wait=60),
    S('hdd-num0b', [(0, 'Return'), (150, '3'), (20, '0'), (20, 'Backspace'), (20, 'Backspace')], [(None, '0000│НГМД')], absent=[(23, 'Номер')], hdd=True, c=False, wait=60),
    # «0» - выход из FM с вопросом, как СС+0; «нет» - список на месте; и мышью по подписи
    S('hdd-0', [(0, 'Return'), (150, '0')], [(23, 'Выйти в DOS? (Y/N)'), (None, '0001│ПРОВЕРКА')], hdd=True, c=False, wait=60),
    S('hdd-0n', [(0, 'Return'), (150, '0'), (60, 'N'), (60, 'Down')], [(None, '0001│ПРОВЕРКА'), (24, '3Номер'), (23, 'A>')], absent=[(23, 'Выйти')], hdd=True, c=False, wait=60),
    S('hdd-0y', [(0, 'Return'), (150, '0'), (60, 'Y'), (200, 'F'), (20, 'M'), (20, 'Return')], [(0, 'A: '), (24, '1Помощь')], absent=[(None, '0000│НГМД')], hdd=True, c=False, wait=600),
    S('hdd-0m', [(0, 'Return'), (150, 'm:470:10:0'), (0, 'm:470:10:1'), (0, 'm:470:10:0')], [(23, 'Выйти в DOS? (Y/N)')], hdd=True, c=False, wait=60),
    S('hdd-3m', [(0, 'Return'), (150, 'm:133:10:0'), (0, 'm:133:10:1'), (0, 'm:133:10:0'), (30, '2')], [(23, 'Номер дискеты - 2')], hdd=True, c=False, wait=60),
    S('hdd-4m', [(0, 'Return'), (150, 'm:181:10:0'), (0, 'm:181:10:1'), (0, 'm:181:10:0')], [(None, '0000│НГМД')], absent=[(23, 'Номер')], hdd=True, c=False, wait=60),
    S('hdd-find0', [(0, '9'), (60, 'A'), (20, 'Return'), (200, '0')], [(23, 'Выйти в DOS? (Y/N)'), (2, '0001│A')], hdd=True, wait=60),
    # номер больше числа дискет - набор долой, список на месте
    S('hdd-numbig', [(0, 'Return'), (150, 'F'), (5, 'F'), (5, 'Return')], [(None, '0000│НГМД')],
      absent=[(23, 'Номер')], hdd=True, c=False, wait=30),
    # одна дискета на двух буквах - обмен: B: 0002, потом на B: 0001 (она на A:) - A: получает 0002
    S('hdd-swap', [(0, '7'), (60, 'Left'), (30, 'Return'), (150, 'Return'), (200, '3'), (10, '2'), (10, 'Return'), (200, 'Return'),
                   (200, '3'), (10, '1'), (10, 'Return')], [(1, '═ 0001 ПРОВЕРКА ══╗╔'), (1, '═ 0002 ══╗'), (0, 'B: '), (0, 'A: ')],
      hdd=True, wait=250),
    # СС+3: дискета 0001 с A: целиком на B: (0002): на B: - A.TXT и метка, B.COM нет
    S('dcopy', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '2'), (10, 'Return'),
                (200, 'Tab'), (60, ss('5')), (60, 'Y')],
      [(23, 'Дискета скопирована'), (1, '═ 0002 ПРОВЕРКА ═')], absent=[(None, 'B        COM')],
      hdd=True, c=False, wait=1400),
    # посреди копии: ход - дорожками, как у дисковода (было « Копия 24 из  66» - порции по 12 КБ)
    S('dcopy-prog', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '2'), (10, 'Return'),
                     (200, 'Tab'), (60, ss('5')), (60, 'Y')],
      [(23, 'Копия A:0001 на B:0002, дорожка '), (23, ' из 157 '), (23, '%'), (23, '░ K-8')], absent=[(23, '  0%'), (23, '100%')],
      hdd=True, c=False, wait=200),
    # СС+3 между двумя дисководами: A: на пустую B: дорожками BIOS, B: после -
    # байт в байт A: (вместе со системными дорожками)
    S('dcopy-fdd', [(0, '7'), (60, 'Left'), (30, 'Return'), (150, 'Tab'), (40, ss('5')), (60, 'Y')],
      [(23, 'Дискета скопирована')], bfdd=True, wait=9000),
    # дисковод и дискета винчестера без ComboLite - копия без системных
    # дорожек: 0001 с A: на пустую дискету дисковода B: (0000) - на B: A.TXT
    S('dcopy-mix', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '0'),
                    (5, '0'), (5, '0'), (5, 'Return'), (200, 'Tab'), (60, ss('5')), (60, 'Y')],
      [(23, 'Дискета скопирована без системных дорожек'), (3, '║A        TXT')], hdd=True, c=False,
      bfdd='blank', wait=6000),
    # обратно: пустая дискета дисковода B: на 0001 - на A: файлов нет
    S('dcopy-mix2', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '0'),
                     (5, '0'), (5, '0'), (5, 'Return'), (200, ss('5')), (60, 'Y')],
      [(23, 'Дискета скопирована без системных дорожек'), (0, 'A: 0 файлов,')], absent=[(1, 'ПРОВЕРКА')], hdd=True, c=False,
      bfdd='blank', wait=6000),
    # с платой: дискета 0001 через виртуальный дисковод ComboLite на пустую B:
    # целиком, со системными дорожками; B: = образ 0001 байт в байт
    S('dcopy-vfd', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '0'),
                    (5, '0'), (5, '0'), (5, 'Return'), (200, 'Tab'), (60, ss('5')), (60, 'Y')],
      [(23, 'Дискета скопирована')], absent=[(23, 'без системных')], hdd=True, c=False,
      bfdd='blank', vfd=True, wait=9000),
    # НГМД A: на дискету 012C (300) на B: - образ 012C равен дискете A:
    S('dcopy-vfd300', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '1'),
                       (5, '2'), (5, 'C'), (5, 'Return'), (200, 'Tab'), (60, 'Return'), (150, '3'), (5, '0'), (5, '0'),
                       (5, '0'), (5, 'Return'), (300, ss('5')), (60, 'Y')],
      [(23, 'Дискета скопирована  ')], hdd=True, c=False, bfdd='blank', vfd=True, hbig=True, wait=7000),
    # обратно: пустая B: на 0001 - образ 0001 стал пустым, как B:
    S('dcopy-vfd2', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '0'),
                     (5, '0'), (5, '0'), (5, 'Return'), (200, ss('5')), (60, 'Y')],
      [(23, 'Дискета скопирована')], absent=[(23, 'без системных'), (1, 'ПРОВЕРКА')], hdd=True, c=False,
      bfdd='blank', vfd=True, wait=9000),
    # в виртуальном НГМД до копии - 0002 на A: («2»), на A: потом 0001: после копии
    # 0001 -> B: в виртуальном НГМД снова 0002 на A: (0000 на A: - её B.COM)
    S('dcopy-vfdr', [(0, 'Return'), (200, 'Down'), (20, '2'), (400, 'Up'), (20, 'Return'), (300, 'Down'),
                     (100, 'Return'), (400, 'Tab'), (100, '7'), (100, 'Left'), (60, 'Return'), (200, 'Return'),
                     (150, '3'), (5, '0'), (5, '0'), (5, '0'), (5, 'Return'), (200, 'Tab'), (60, ss('5')), (60, 'Y'),
                     (9000, 'Up'), (20, 'Return'), (300, 'Up'), (20, 'Up'), (20, 'Return')],
      [(0, 'A: 1 файл,'), (3, '║║B        COM'), (1, '╗╔══════════════════════════════ 0000 ══╗')],
      hdd=True, c=False, bfdd='blank', vfd=True, wait=300, os_=('t72',)),
    # НГМД A: на дискету НЖМД 0002 на B: - без платы, с платой, с дискетой в НГМД B: (её не трогать)
    # метка 0001: прервано - снята, отказ в вопросе - цела
    S('dcopy-labstop', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '0'), (5, '0'), (5, '0'), (5, 'Return'), (200, ss('5')), (60, 'Y'), (700, ESC40)],
      [(1, ' 0001 '), (23, 'Копия прервана')], absent=[(1, 'ПРОВЕРКА'), (23, '░')], hdd=True, c=False, bfdd='blank', vfd=True, wait=400),
    S('dcopy-labno', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '0'), (5, '0'), (5, '0'), (5, 'Return'), (200, ss('5')), (60, 'N')],
      [(1, '0001 ПРОВЕРКА')], hdd=True, c=False, bfdd='blank', wait=200),
    S('dcopy-a0', A0B2, [(23, 'Дискета скопирована без системных дорожек'), (0, 'A: 32 файла'), (0, 'B: 32 файла')],
      hdd=True, c=False, tail=True, wait=4000),
    S('dcopy-a0v', A0B2, [(23, 'Дискета скопирована  '), (0, 'A: 32 файла'), (0, 'B: 32 файла')],
      hdd=True, c=False, tail=True, vfd=True, wait=7000),
    S('dcopy-a0b', A0B2, [(23, 'Дискета скопирована  '), (0, 'A: 32 файла'), (0, 'B: 32 файла')],
      hdd=True, c=False, tail=True, vfd=True, bfdd='blank', wait=7000),
    # часы платы (запрос TIME раз в 2 с): «ЧЧ:ММ» в строке 0 справа, шапка правой - 34 знака
    # шапка: не влезла в 34 колонки правой панели - без «Диск »
    S('hdr-fit', [], [(0, 'Диск A: 110 файлов, 352K свободно')], c=False, wait=300,
      afiles={'F%02d.T' % i: (0, b'x') for i in range(78)}),
    S('hdr-long', [(0, ss('7')), (60, 'Right'), (60, 'Right'), (30, 'Return'), (60, 'Right'), (30, 'Return')],
      [(0, ' A: 110+5 файлов, 342K свободно')], absent=[(0, 'Диск A')], c=False, wait=300,
      afiles={**{'F%02d.T' % i: (0, b'x') for i in range(78)}, **{'H%02d.T' % i: (0x100, b'x') for i in range(5)}}),
    # перехват ошибок диска RDS: стоит, пока FM работает, снят после выхода и запуска
    S('trap-on-r', [], [(0, 'Диск C: ')], os_=('rds',), trap=True),
    S('trap-off-r', [(0, 'Escape'), (60, '0'), (60, 'Y')], [], absent=[(0, 'Диск C: ')], os_=('rds',), wait=300, junk=True, trap=False),
    # параметры на плате (KV): первый прогон - DIR и выход, второй - с C: снова из образа
    S('kv-hist', [(100, 'F3')], [(23, 'C>DIR')], hdd=True, vfd=True, c=False, pre=KVPRE),
    S('kv-exit', [(100, 'F3')], [(23, 'C>DIR'), (0, 'Диск C:')], hdd=True, vfd=True, c=False,
      pre=KVPRE + [(900, '0'), (60, 'Return')]),
    # «9» - «Файлы» - «Не выделять»: сохраняется сразу, без выхода (ВВОД+БЛК)
    S('kv-set', [(100, 'Tab'), (60, 'Return')], [(None, '0001│ПРОВЕРКА' + ' ' * 25 + '║')], hdd=True, vfd=True, wait=300, c=False, pre=HLST),
    S('kv-ext', [], [], files={'FM.EXT': '@', 'B.XYZ': b'1'}, hdd=True, vfd=True, c=False, fblit=True, wait=150,
      fg=[('FM       COM', True), ('B        XYZ', True), ('FM       OVL', True)],
      pre=[(0, ss('7')), (60, 'Left'), (20, 'Left'), (20, 'Left'), (30, 'Return'), (60, 'Right'), (30, 'Return')]),
    # место в меню - тоже на плате: C: снова из образа, а «2» открывает раздел; закрыли
    # меню сами (плата забыла) - с начала
    S('kv-menu', [(100, '2')], [(0, 'Меню / РАЗДЕЛ')], neg=[(3, mc('P) Первый'))], files=MCF, hdd=True, vfd=True, c=False, wait=150,
      pre=[(0, '2'), (150, 'G'), (60, 'P')]),
    S('kv-menu-run', [(100, '2')], [(0, 'Меню / РАЗДЕЛ')], neg=[(3, mc('P) Первый'))], files=MCF, hdd=True, vfd=True, c=False, wait=150,
      pre=[(0, '2'), (150, 'G'), (60, 'P'), (900, '2'), (200, 'P')]),
    S('kv-menu-once', [(100, '2')], [(0, 'Меню пользователя')], neg=[(3, mc('D) Каталог'))], files=MCF, hdd=True, vfd=True, c=False, wait=150,
      pre=[(0, '2'), (150, 'G'), (60, 'P'), (900, '2'), (200, '0'), (60, '0')]),
    # место осталось в самом образе C: (сняли после запуска), а на карте его нет
    S('kv-menu-img', [(100, '2')], [(0, 'Меню пользователя')], neg=[(3, mc('D) Каталог'))], files=MCF, hdd=True, vfd=True, c=False, wait=150,
      pre=[(0, '2'), (150, 'G'), (60, 'P')], prec=True),
    S('kv-none', [(100, 'F3')], [(23, 'A>')], absent=[(23, 'DIR')], hdd=True, vfd=True, c=False),
    S('clock', [], [(0, ' 12:34'), (0, 'Диск A: 1 файл, 776K свободно')], hdd=True, vfd=True, rtc='12:34:56', c=False),
    S('clock-blit', [], [(0, ' 12:34'), (0, 'Диск A: 1 файл, 776K свободно')], hdd=True, vfd=True, rtc='12:34:56',
      c=False, fblit=True),
    # плата не знает времени (VS_NOTIME) - угол пуст
    S('clock-notime', [], [(0, 'A: 1 файл,')], absent=[(0, ':0')], hdd=True, vfd=True, rtc='none', c=False),
    # платы нет - часов нет
    S('clock-none', [], [(0, 'C: ')], absent=[(0, ':0')], c=False),
    # часы на месте и после экрана системы (пробел, клавиша)
    S('clock-sys', [(100, 'space'), (100, 'Return')], [(0, ' 12:34')], hdd=True, vfd=True, rtc='12:34:56',
      c=False, wait=200),
    # СС+3 с панели C: - отказ без вопроса
    S('dcopy-c', [(0, ss('5'))], [(23, 'Копия дискеты: на панелях A: и B:')], absent=[(23, 'Y/N')]),
    # АР2 посреди копии - стоп, «Копия прервана»; N на вопрос - ничего
    S('dcopy-esc', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '2'), (10, 'Return'),
                    (200, 'Tab'), (60, ss('5')), (60, 'Y'), (200, 'Escape')],
      [(23, 'Копия прервана')], hdd=True, c=False, wait=150),
    S('dcopy-n', [(0, 'Tab'), (40, '7'), (60, 'Left'), (30, 'Return'), (200, 'Return'), (150, '3'), (5, '2'), (10, 'Return'),
                  (200, 'Tab'), (60, ss('5')), (60, 'N')],
      [(None, 'B        COM')], absent=[(23, 'Копия'), (23, 'Y/N')], hdd=True, c=False, wait=60),
    # ход группы: номер, имя, процент и градусник; один файл - без хода
    S('prog-del', [(0, 'F8')] + [(10, 'F8')] * 4 + [(60, '8'), (60, 'Left'), (40, 'Return')],
      [(23, 'Удаление '), (23, ' из   5 '), (23, '% '), (23, '░ K-8')], files=PRG, wait=-6, os_=('t72',)),
    S('prog-ren', [(0, 'F8')] + [(10, 'F8')] * 4 + [(60, '6'), (60, '.'), (20, 'B'), (20, 'Return'), (150, 'N')],
      [(23, 'Переименование '), (23, ' из   5 '), (23, '░ K-8')], files=PRG, wait=-8, os_=('t72',)),
    S('prog-atr', [(0, 'F8')] + [(10, 'F8')] * 4 + [(40, 'Escape'), (60, '2'), (60, 'Return')],
      [(23, 'Атрибуты '), (23, ' из   5 '), (23, '░ K-8')], files=PRG, wait=-8, os_=('t72',)),
    S('prog-bak', [(0, '8'), (60, 'Right'), (40, 'Return')],
      [(23, 'Удаление '), (23, ' из   3 '), (23, '░ K-8')], files=PRG, wait=-6, os_=('t72',)),
    # вопрос посреди группы (защищённые): после ответа - вопрос о следующем, без следов хода
    S('prog-delro', [(0, 'F8')] + [(10, 'F8')] * 2 + [(20, ss('2')), (120, 'Left'), (40, 'Left'), (40, 'Return'), (150, '8'), (60, 'Left'),
                     (40, 'Return'), (100, 'N')],
      [(23, 'C> Удалить файл A0.TXT (защищен)? (Y/N)    ')], absent=[(23, '░'), (23, '%')], room=True, files=PRG, wait=80),
    # СС+6: поиск текста во всех файлах (нет отмеченных), регистр не важен,
    # текст на стыке порций чтения (8 КБ) тоже находится
    S('text-all', [(0, ss('9')), (40, 'n'), (5, 'e'), (5, 'E'), (5, 'd'), (5, 'l'), (5, 'e'), (5, 'Return')],
      [(23, 'Текст найден в файлах: 1'), (22, '  1/ ')], files={'A.TXT': LINES, 'B.TXT': b'.' * 9000,
                                                'N.TXT': b'.' * 8190 + b'NeEdLe' + b'.' * 100}, wait=1600),
    # битый файл поиск проходит мимо и идёт дальше, без вопроса системы
    S('text-bad', [(0, ss('9')), (40, 'q'), (5, 'u'), (5, 'i'), (5, 'c'), (5, 'k'), (5, 'Return')],
      [(23, 'Текст найден в файлах: 1')], files={'A.TXT': LINES, 'Q.TXT': LINES2}, badsum=['A.TXT'], wait=1100),
    S('text-two', [(0, ss('9')), (40, 'Q'), (5, 'U'), (5, 'I'), (5, 'C'), (5, 'K'), (5, 'Return')],
      [(23, 'Текст найден в файлах: 2')], files={'A.TXT': LINES, 'B.TXT': b'.' * 9000, 'Q.TXT': LINES2},
      wait=1500),
    # отмечен только B.TXT - ищем в нём одном, не нашли - метка снята
    S('text-mark', [(0, 'Down'), (20, 'F8'), (20, ss('9')), (40, 'q'), (5, 'u'), (5, 'Return')],
      [(23, 'Текст не найден')], absent=[(22, '  1/ ')], files={'A.TXT': LINES, 'B.TXT': b'.' * 9000}, wait=200),
    S('text-esc', [(0, ss('9')), (40, 'Escape')], [], absent=[(23, 'текст')], wait=60),
    # копия на дискету НЖМД (A: = 0001, «..» в счёт не входит):
    # сверка дискет винчестера байт в байт (--fsck, «H1:»)
    S('hdd-cp', [(0, 'F8')] + [(10, 'F8')] * 3 + [(30, '5'), (100, 'Return'), (60, 'Return')],
      [(0, 'A: 5 файлов,')], files=SZ, hdd=True, strict=True, wait=900),
    S('hdd-bar', [(0, 'Escape')], [(24, '7Настр.'), (24, '9Текст')], absent=[(24, 'Запись'), (24, 'ПросК7'), (24, 'Hdd')], hdd=True),
    # посреди поиска: текст слева, процент и градусник - у правого края
    S('hdd-bar1', [], [(24, '8Убрать 9Поиск  0Экран')], hdd=True),
    # щелчки по подписям: «9» без НЖМД, СС+7 настройки, СС+3 новый файл
    S('mouse-bar9', [(20, 'm:421:10:0'), (0, 'm:421:10:1'), (0, 'm:421:10:0')], [(23, 'НЖМД не обнаружен')]),
    S('mouse-bars7', [(0, 'Escape'), (60, 'm:325:10:0'), (0, 'm:325:10:1'), (0, 'm:325:10:0')], [(23, 'Реж.коп.  Диск"B"')]),
    S('mouse-bars3', [(0, 'Escape'), (60, 'm:133:10:0'), (0, 'm:133:10:1'), (0, 'm:133:10:0')], [(23, 'Имя нового файла')], files={'A.TXT': LINES}, wait=60),
    S('hdd-findp', [(0, '9'), (60, 'A'), (20, 'Return')],
      [(23, 'Поиск 000'), (23, ' АР2 - стоп  '), (23, '% '), (23, '░ K-8')], hdd=True, wait=-12, os_=('t72',)),
    S('hdd-find', [(0, '9'), (60, 'A'), (20, 'Return')],
      [(23, 'Найдено 2'), (2, '0001│A        TXT│ПРОВЕРКА'), (3, '0003│A        TXT')], absent=[(24, 'Метка'), (24, 'Номер'), (24, 'Очист')], hdd=True, wait=200),
    # «9» в находках - новый поиск; второй раз - другая маска
    S('hdd-find9', [(0, '9'), (60, 'A'), (20, 'Return'), (200, '9'), (60, 'B'), (20, 'Return')],
      [(23, 'Найдено 1'), (2, '0002│B        COM'), (24, '9Поиск  0Выход')], absent=[(None, '0001│A')], hdd=True, wait=200),
    # находки: отметка и действия (накладка M_HIT)
    S('hit-mark', FHIT + [(200, 'F8')], [(2, '0001│A1      ·BIN'), (3, '0001│A2       TXT'), (24, '5Копия  6       7       8Убрать 9Поиск  0Выход')], hdd=True, hprep=HHIT, wait=60),
    S('hit-all', FHIT + [(200, ss(';'))], [(2, '0001│A1      ·BIN'), (3, '0001│A2      ·TXT'), (4, '0002│A3      ·TXT'), (5, '0003│A2      ·TXT')], hdd=True, hprep=HHIT, wait=60),
    S('hit-none', FHIT + [(200, ss(';')), (60, '=')], [(2, '0001│A1       BIN'), (5, '0003│A2       TXT')], hdd=True, hprep=HHIT, wait=60),
    S('hit-copy1', FHIT + [(200, '5'), (60, 'C')], [(23, 'Скопировано 1 из 1'), (2, '0001│A1       BIN')], hdd=True, hprep=HHIT, aprep=None,
      out={'C:0:A1.BIN': HB40}, wait=600),
    # большой файл с дискеты, что не стоит ни на A:, ни на B:, - на дискету НЖМД на A:
    S('hit-copybig', [(0, 'Return'), (200, '3'), (5, '1'), (5, 'Return'), (300, 'Tab')] + FHITX + [(200, 'Down'), (20, 'Down'), (20, '5'), (60, 'A')],
      [(23, 'Скопировано 1 из 1'), (0, 'A: 3 файла'), (4, '0002│A3')], c=False, hdd=True, hprep=HHIT[:-2] + [(0, 'A3.TXT', HBIG, 0, 2)] + HHIT[-1:], out={'H1:0:A3.TXT': HBIG, 'H2:0:A3.TXT': HBIG}, wait=2500),
    S('hit-copyq', FHIT + [(200, '5')], [(23, 'Копировать A1.BIN на диск: A')], hdd=True, hprep=HHIT, wait=60),
    S('hit-copyn', FHIT + [(200, '5'), (60, 'Escape')], [(2, '0001│A1       BIN')], absent=[(23, 'Копировать')], hdd=True, hprep=HHIT, wait=60),
    # отмечены два A2.TXT: второй спрашивает о замене; Y - на диске он, N - первый
    S('hit-copyy', FHIT + [(200, ss(';')), (60, 'F8'), (60, '5'), (60, 'C'), (700, 'Y')], [(23, 'Скопировано 3 из 3'), (3, '0001│A2       TXT')], hdd=True, hprep=HHIT,
      out={'C:0:A2.TXT': HA2B, 'C:0:A3.TXT': HA3}, gone=('C:0:A1.BIN',), wait=600),
    S('hit-copyno', FHIT + [(200, ss(';')), (60, 'F8'), (60, '5'), (60, 'C'), (700, 'N')], [(23, 'Скопировано 2 из 3'), (3, '0001│A2       TXT'), (5, '0003│A2      ·TXT')], hdd=True, hprep=HHIT,
      out={'C:0:A2.TXT': HA2, 'C:0:A3.TXT': HA3}, wait=600),
    # на дискету НЖМД, что стоит на A: (0001): своя находка пропускается
    S('hit-copyself', [(0, 'Return'), (200, '3'), (5, '1'), (5, 'Return'), (300, 'Tab')] + FHITX + [(200, ss(';')), (60, '5'), (60, 'A'), (900, 'N')],
      [(23, 'Скопировано 1 из 4'), (0, 'A: 3 файла')], c=False, hdd=True, hprep=HHIT, out={'H1:0:A3.TXT': HA3, 'H1:0:A2.TXT': HA2, 'H1:0:A1.BIN': HB40}, wait=900),
    S('hit-del1', FHIT + [(200, 'Down'), (30, '8'), (60, 'Y')], [(23, 'Удалено 1 из 1'), (3, '0002│A3       TXT')], hdd=True, hprep=HHIT,
      gone=('H1:0:A2.TXT',), out={'H1:0:A1.BIN': HB40, 'H3:0:A2.TXT': HA2B}, wait=300),
    # мышью: «8Убрать» внизу
    S('hit-m8', FHIT + [(200, 'm:373:10:0'), (0, 'm:373:10:1'), (0, 'm:373:10:0')], [(23, 'Удалить A1.BIN? (Y/N)')], hdd=True, hprep=HHIT, wait=60),
    S('hit-deln', FHIT + [(200, ss(';')), (60, '8'), (60, 'N')], [(2, '0001│A1      ·BIN')], absent=[(23, 'Удал')], hdd=True, hprep=HHIT,
      out={'H1:0:A1.BIN': HB40, 'H3:0:A2.TXT': HA2B}, wait=200),
    # отмечены все: A3.TXT защищён - вопрос, N - цел и остаётся в списке
    S('hit-delall', FHIT + [(200, ss(';')), (60, '8'), (60, 'Y'), (300, 'N')], [(23, 'Удалено 3 из 4'), (2, '0002│A3      ·TXT')], absent=[(None, '0003│')], hdd=True,
      hprep=HHIT[:-2] + [(0, 'A3.TXT', HA3, 1, 2)] + HHIT[-1:], gone=('H1:0:A1.BIN', 'H1:0:A2.TXT', 'H3:0:A2.TXT'), out={'H2:0:A3.TXT': HA3}, wait=400),
    S('hit-delend', FHIT + [(200, ss(';')), (60, '8'), (60, 'Y')], [(0, 'C: '), (24, '1Помощь')], absent=[(None, '0002│')], hdd=True,
      hprep=HHIT, gone=('H1:0:A1.BIN', 'H1:0:A2.TXT', 'H2:0:A3.TXT', 'H3:0:A2.TXT'), wait=500),
    # дискета стоит на A: соседней панели - панель показывает, что осталось
    S('hit-delmnt', [(0, 'Return'), (200, '3'), (5, '1'), (5, 'Return'), (300, 'Tab')] + FHITX + [(200, '8'), (60, 'Y')], [(23, 'Удалено 1 из 1'), (0, 'A: 1 файл')],
      c=False, hdd=True, hprep=HHIT, gone=('H1:0:A1.BIN',), out={'H1:0:A2.TXT': HA2}, wait=500),
    S('hdd-find9e', [(0, '9'), (60, 'A'), (20, 'Return'), (200, '9'), (60, 'Escape')], [(0, 'C: '), (24, '1Помощь')], absent=[(None, '0001│A')], hdd=True, wait=60),
    # ВК на находке: панель C: уходит на A: с этой дискетой, курсор на файле
    S('hdd-find-go', [(0, '9'), (60, 'A'), (20, 'Return'), (200, 'Down'), (20, 'Return')],
      [(0, 'A: '), (1, '0003'), (2, '║..'), (3, '║A        TXT'), (23, 'A>')], hdd=True, wait=200),
]


# ---- панели, меню, строка команды ----
SCEN += [
    # без часов платы колонки 74-79 шапки никто не чистит после просмотра и правки
    S('ui-hdr-view', [(0, '3'), (150, 'Escape')], [(0, 'C: ')], absent=[(0, 'свободно   1')], files={'A.TXT': LINES}, wait=150),
    S('ui-hdr-edit', [(0, '4'), (150, 'Escape')], [(0, 'C: ')], absent=[(0, 'свободно   1')], files={'A.TXT': LINES}, wait=150),
    S('ui-hdr-menu', [(0, '2'), (150, 'Escape')], [(0, 'C: ')], files={'FM.MNU': '@'}, wait=150),
    # правая кнопка на строке «. user 1 dir» (не отмечается), потом СТР, СТР: две отметки
    S('ui-rmb-user', [(20, 'm:270:230:0'), (0, 'm:270:230:2'), (0, 'm:270:230:0'), (40, 'Down'), (40, 'F8'), (40, 'F8')],
      [(22, '  2/')], c=False, afiles={'U1.TXT': (1, b'x' * 300)}, wait=60),
    # FM.EXT: шесть «!.!» с длинным именем, программы нет - потом «2»
    S('ui-ext-long', [(0, 'Return'), (150, 'Space'), (60, '2')], [(None, 'Меню пользователя')],
      files={'A2345678.TXT': LINES, 'FM.MNU': '@',
             'FM.EXT': b'TXT:NOPROG !.! !.! !.! !.! !.! !.! !.!\r\n.\r\n\x1a'}, wait=150),
    # FM.MNU: пустая строка после подписи пункта
    # пункт без команд для этой ОС (и подпись-разделитель): FM остаётся на экране
    S('ui-mnu-os', [(0, '2'), (100, 'G'), (300, 'Escape'), (60, 'Tab')], [(0, 'C: '), (23, 'A>')], os_=('t72',),
      files={'A.TXT': LINES, 'FM.MNU': b'G) Rds\r\nRDS:DIR\r\n0) Back\r\n\x1a'}, wait=200),
    # НЖМД из трёх дискет, на B: - 0005: ошибка B: при поиске программы и при
    # чтении каталога оставляла курсор T-72 на рамке (строка 1, колонка 0)
    S('ui-cur-find', [(0, ss('4')), (500, 'space'), (60, 'Tab')], [(1, '╔════'), (23, 'A>')], hdd=True,
      files={'A.TXT': LINES}, wait=60),
    S('ui-cur-dir', [(0, '7'), (60, 'Right'), (30, 'Return')], [(1, '╔════'), (8, 'Ошибка диска')], hdd=True, c=False,
      files={'A.TXT': LINES}, wait=600),
    S('ui-cur-exit', [(0, 'Return')], [(1, '╔════'), (23, 'не найден')], hdd=True,
      files={'A.TXT': LINES, 'FM.EXT': b'TXT:QQ !.!\r\n.\r\n\x1a'}, wait=500),
    # меню строки 23 (omenu) портило байт кода ядра (CLDEL): «7», АР2, строка, ЗБ
    S('ui-omenu-7', [(0, '7'), (100, 'Escape'), (100, 'Q'), (30, 'X'), (30, 'Z'), (30, 'Left'), (30, 'Backspace')],
      [(23, 'C>QZ  ')], files={'A.TXT': LINES}, wait=100),
    S('ui-omenu-7d', [(0, '7'), (100, 'Escape'), (100, 'Q'), (30, 'X'), (30, 'Z'), (30, 'Left'), (30, 'Backspace')],
      [(23, 'C>QZ  ')], files={'A.TXT': LINES}, kd2=True, wait=100),
    S('ui-omenu-9', [(0, ss('7')), (100, 'Escape'), (100, 'Q'), (30, 'X'), (30, 'Z'), (30, 'Left'), (30, 'Backspace')],
      [(23, 'C>QZ  ')], files={'A.TXT': LINES}, wait=100),
    S('ui-omenu-8', [(0, '8'), (100, 'Escape'), (100, 'Q'), (30, 'X'), (30, 'Z'), (30, 'Left'), (30, 'Backspace')],
      [(23, 'C>QZ  ')], files={'A.TXT': LINES}, wait=100),
    S('ui-mnu-blank', [(0, '2')], [(3, 'G) First'), (4, 'H) Second')],
      files={'A.TXT': LINES, 'FM.MNU': b'G) First\r\n\r\nDIR\r\nH) Second\r\nDIR\r\n0) Back\r\n\x1a'}, wait=100),
]


# ---- редактор, hex, просмотр ----
def BIG(n):
    return b''.join(b'%05d The quick brown fox jumps over lazy dog\r\n' % i for i in range(n)) + b'\x1a'


def _at(p, n, t):
    b = bytearray(b'.' * n)
    b[p:p + len(t)] = t
    return bytes(b)


SCEN += [
    # битая запись посреди файла: запись правки не должна стереть исходный (хвост
    # текста за ней пропал бы): 10 - читается в окно, 100 - только при записи
    S('edit2-badrec', [(0, '4'), (200, 'X'), (30, 'F2')], [(0, 'Правка'), (23, 'не читается')], files={'A.TXT': LINES},
      badsum=['A.TXT+10'], strict=True, out={'C:0:A.TXT': LINES}, wait=400),
    S('edit2-badrec-tail', [(0, '4'), (200, 'X'), (30, 'F2')], [(0, 'Правка'), (23, 'не читается')], files={'A.TXT': MID400},
      badsum=['A.TXT+100'], strict=True, out={'C:0:A.TXT': MID400}, wait=600),
    S('edit2-badall', [(0, '4'), (200, 'X'), (30, 'F2')], [(0, 'Правка'), (23, 'не читается')], files={'A.TXT': LINES},
      badsum=['A.TXT'], strict=True, out={'C:0:A.TXT': LINES}, wait=400),
    # ↖ в hex-правке, окно и так на начале файла: курсор и адрес - на 00000
    S('hex2-home', [(0, '4'), (150, 'F5'), (200, 'Down'), (30, 'Down'), (30, 'F7')],
      [(0, 'Адрес 00000')], files={'A.TXT': LINES}, neg=[(1, '3')], wait=80),
    S('hex2-home-type', [(0, '4'), (150, 'F5'), (200, 'Down'), (30, 'F7'), (30, '4'), (30, '1'), (30, 'F2')],
      [(0, 'Адрес 00001')], files={'A.TXT': LINES}, out={'C:0:A.TXT': b'A' + LINES[1:]}, wait=150),
    # панели после правки: в строке 0 ничего от шапки редактора (колонки 74-79)
    S('edit2-hdr-esc', [(0, '4'), (150, 'Right'), (100, 'Escape')], [(0, 'C: ')], absent=[(0, '  2')], files={'A.TXT': LINES}, wait=300),
    S('edit2-hdr-save', [(0, '4'), (150, 'X'), (100, 'F2')], [(0, 'C: ')], absent=[(0, '*')], files={'A.TXT': LINES}, out={'C:0:A.TXT': b'X' + LINES}, wait=600),
    S('edit2-hdr-hex', [(0, '4'), (150, 'F5'), (200, '4'), (40, 'Escape'), (40, 'Y')], [(0, 'C: ')], absent=[(0, '*')], files={'A.TXT': LINES}, wait=300),
    S('view2-hdr', [(0, '3'), (200, 'Escape')], [(0, 'C: ')], absent=[(0, '  1')], files={'A.TXT': LINES}, wait=300),
    S('view2-hdr-sav', PAUSE1 + [(60, '3'), (900, 'space'), (100, 'Escape')], [(0, 'C: ')], absent=[(0, '  1')], files={'A.TXT': LINES}, wait=300),
    # поиск текста (СС+6): образец «AAB» на стыке порций по 8 КБ, в начале, в самом
    # конце, с повтором первого знака; A5 - нет (AA в конце порции, дальше XB)
    S('find2-text', [(0, ss('9')), (60, 'A'), (30, 'A'), (30, 'B'), (30, 'Return')],
      [(23, 'найден в файлах: 7'), (2, '║A1      ·'), (6, '║A5       '), (9, '║A8      ·')],
      room=True, files={'A1.TXT': _at(8190, 9000, b'AAB'), 'A2.TXT': _at(0, 256, b'aab'), 'A3.TXT': _at(16381, 16384, b'AAB'),
             'A4.TXT': _at(8189, 9000, b'AAAB'), 'A5.TXT': _at(8190, 9000, b'AAXB'), 'A6.TXT': _at(125, 128, b'aAb'),
             'A7.TXT': _at(200, 384, b'\x1aAAB'), 'A8.TXT': _at(8317, 8320, b'AAB'),
             'SAVEMON.COM': b''}, wait=2500,   # место: на полном C: RDS не выполняет AUTOEXEC.BAT
      blit=[(23, 'найден в файлах: 7')]),
    # F2 без правок на двоичном файле (1Ah внутри): файл не обрезается
    S('edit2-f2-bin', [(0, '4'), (200, 'F2')], [(0, 'C: ')], files={'A.TXT': b'ABC\x1a' + bytes(range(256)) * 8},
      strict=True, out={'C:0:A.TXT': b'ABC\x1a' + bytes(range(256)) * 8}, wait=300),
    # заставка в прокрученном редакторе: экран на месте, дальше прокрутка и правка
    S('sav2-edit', PAUSE1 + [(60, '4'), (200, 'Down')] + [(12, 'Down')] * 29 + [(900, 'space'), (60, 'Down'), (30, 'Down'), (30, 'Q')],
      [(0, 'Строка    33  Колонка   2  *'), (1, '012 The'), (21, '032 The'), (22, 'Q033 The'), (24, 'F1')], files={'A.TXT': LINES},
      wait=120),
    S('sav2-view', PAUSE1 + [(60, '3'), (200, 'F4')] + [(30, 'F4')] * 9 + [(900, 'space'), (60, 'F4'), (40, 'F4'), (40, 'F1')],
      [(0, 'Строка    12'), (1, '012 The'), (22, '033 The'), (24, 'F1')], files={'A.TXT': LINES}, wait=120),
    # 127 и 146 КБ на A:: правка в начале и в конце, запись
    S('edit2-big', [(0, '4'), (300, 'X'), (60, 'F8'), (2500, 'Z'), (60, 'F2')], [(0, 'A: ')], c=False,
      afiles={'AA.TXT': (0, BIG(2700))}, out={'A:0:AA.TXT': b'X' + BIG(2700)[:-1] + b'Z'}, wait=9000),
    S('edit2-big2', [(0, '4'), (300, 'X'), (60, 'F2')], [(0, 'A: ')], c=False,
      afiles={'AA.TXT': (0, BIG(3100))}, out={'A:0:AA.TXT': b'X' + BIG(3100)}, wait=9000),
    # строки по 160 и 200 знаков: 22 строки не влезали в окно текста - низ пустой
    S('edit2-wide', [(0, '4')], [(1, '0000 x'), (14, '0013 x'), (22, '0021 x')], wait=300,
      files={'A.TXT': b''.join(b'%04d ' % i + b'x' * 153 + b'\r\n' for i in range(150))}),
    # FM.OVL и FM.SWP самого FM редактором не переписывать
    # (F2 стирает файл и пишет новый; FM читает и пишет их прямо по прежним блокам)
    *[S('edit2-%s%s' % (nm, '' if o == 't72' else '-r'), [(0, 'Down')] + [(20, 'Down')] * (k - 1) + [(30, '4'), (150, 'F2'), (400, '3'), (1000, 'Escape')],
        [(23, 'C>'), (24, '1Помощь')], strict=True, wait=300, os_=(o,))
      for nm, o, k in (('ovl', 't72', 7), ('swp', 't72', 8), ('ovl', 'rds', 9), ('swp', 'rds', 10))],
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


def hdd300(h):
    """Винт h на три дискеты - на 300: каталоги новых пустые, 300-я - копия 1-й
    с меткой. Прочее - дыры в файле, на диске Мака места почти не берёт."""
    sys.path.insert(0, os.path.join(FM, 'tools'))
    import mkhdd
    with open(h, 'r+b') as f:
        f.seek(mkhdd.data_lba(1) * 512)
        d1 = f.read(1570 * 512)
        for n in range(4, 300):
            f.seek(mkhdd.data_lba(n) * 512)
            f.write(b'\xe5' * 4096)
            f.seek((mkhdd.data_lba(n) + mkhdd.LABSEC) * 512)
            f.write(b'\xe5' * 512)
        f.seek(mkhdd.data_lba(300) * 512)
        f.write(d1)
        f.truncate(mkhdd.total_sectors(300) * 512)
        f.seek(mkhdd.COUNT)
        f.write(bytes((300 & 255, 300 >> 8)))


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
                img[o] = u & 0xff
                if u & 0x100:            # признак «системный»
                    img[o + 10] |= 0x80
        open(f, 'wb').write(img)
    return f


def iput(img, g, user, name, data, attr=0, base=0):
    """Файл в образ дискеты: пользователь, признаки (1 - R/O, 2 - SYS)."""
    import cpmimg
    data = data + b'\x1a' * (-len(data) % 128)
    at = lambda i: base + g.data_start + i * 32
    used = set(range(g.dir_blocks))
    for i in range(g.dir_entries):
        if img[at(i)] != 0xE5:
            used |= set(cpmimg.entry_blocks(img[at(i):at(i) + 32], g))
    free = [b for b in range(g.dir_blocks, g.blocks) if b not in used]
    slots = [i for i in range(g.dir_entries) if img[at(i)] == 0xE5]
    nr, x = len(data) // 128, 0
    nm, ext = (name.split('.') + [''])[:2]
    e11 = bytearray((nm.ljust(8) + ext.ljust(3)).encode('latin1'))
    e11[8] |= 0x80 * (attr & 1)
    e11[9] |= 0x80 * (attr >> 1 & 1)
    while True:
        e = bytearray(32)
        e[0], e[1:12], e[12], e[14] = user, e11, x & 31, x >> 5
        e[15] = min(128, nr - x * 128)
        for k in range((e[15] + 15) // 16):
            b = free.pop(0)
            e[16 + 2 * k], e[17 + 2 * k] = b & 255, b >> 8
            c = data[(x * 128 + k * 16) * 128:][:2048].ljust(2048, b'\x1a')
            o = base + g.blk_off(b)
            img[o:o + 2048] = c
        o = at(slots.pop(0))
        img[o:o + 32] = e
        x += 1
        if x * 128 >= nr:
            return


def prep(path, items, geom):
    """items - [(пользователь, имя, байты[, признаки[, дискета]])]; None в имени - чистый каталог."""
    if not items:
        return
    sys.path.insert(0, os.path.join(FM, 'tools'))
    import cpmimg
    import mkhdd
    g = getattr(cpmimg, geom)
    img = bytearray(open(path, 'rb').read())
    for u, n, data, *r in items:
        attr, disk = (r + [0, 1])[:2] if len(r) < 2 else r
        base = mkhdd.data_lba(disk) * 512 if geom == 'HDD' else 0
        if n == '=':                     # метка дискеты
            o = base + mkhdd.LABSEC * 512
            img[o:o + 512] = (b'HDLB' + data.ljust(32)).ljust(512, b'\xe5')
        elif n is None:
            o = base + g.data_start
            img[o:o + g.dir_entries * 32] = b'\xe5' * (g.dir_entries * 32)
        else:
            iput(img, g, u, n, data, attr, base)
    open(path, 'wb').write(img)


def mkfault(t, img, fr):
    import cpmimg
    im, g = open(img, 'rb').read(), cpmimg.FDD
    ents = [im[g.data_start + i * 32:g.data_start + i * 32 + 32] for i in range(g.dir_entries)]
    live = [e for e in ents if e[0] < 32]
    used = set(range(2)) | {e[16 + j] | e[17 + j] << 8 for e in live for j in range(0, 16, 2)}
    free = [b for b in range(g.blocks) if b not in used]

    def sub(m):
        n, k = m.group(1).rsplit('+', 1)
        k = int(k)
        if n == 'dir':
            o = g.data_start + k * 1024
        else:
            if n == 'free':
                bl = free
            else:
                a, b = cpmimg.parse_name(n)
                bl = []
                for e in sorted((e for e in live if bytes(c & 0x7f for c in e[1:12]) == (a + b).encode()), key=lambda e: e[12]):
                    bl += [x for x in (e[16 + j] | e[17 + j] << 8 for j in range(0, 16, 2)) if x]
            o = g.blk_off(bl[k // 2]) + k % 2 * 1024
        n = o // 1024
        return '%d:%d:%d' % (n // 10, n // 5 % 2, n % 5 + 1)
    t = re.sub(r'\{([^}]+)\}', sub, t)
    return re.sub(r'@(\d+)', lambda m: str(fr[int(m.group(1))]), t)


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
    if sc.hold or osn == 'rds':
        cmd += ['--hold', str(sc.hold[osn] if sc.hold else 6)]
    if sc.swp_rds:
        cmd += ['--swp-rds']
    if sc.rds_first:
        cmd += ['--rds-first']
    fenv = {}
    if sc.fault:
        fr, tt = [], READY[osn]
        for gap, k in sc.keys:
            tt += gap
            fr.append(tt)
            tt += 20 * (len(k) if isinstance(k, tuple) else 1)
        af = mkfdd(d, sc.afiles, sc.dirjunk)
        fenv['V06X_FDD_FAULT'] = mkfault(sc.fault, af, fr)
        fenv['V06X_FDD_FAULT_LOG'] = '1'
    if sc.fblit:
        blit = True
    if sc.vblit:
        blit = False
        cmd += ['--blit']
    if blit:                            # кадр VGA ровно в кадр снимка
        cmd += ['--blit', '--vga-every', str(shot)]
    if (blit or sc.vblit) and mice and mice[-1].endswith(':0') and not sc.ptr:
        # стрелку блиттера - за правый край текста (строка 0, колонка 80):
        # иначе она остаётся на месте щелчка и закрывает проверяемые знаки
        mice.append('%d:496:255:0' % (shot - 10))
        cmd += ['--mouse', mice[-1]]
    if sc.args:
        cmd += ['--args', sc.args]
    for n in sc.badsum:
        cmd += ['--badsum', n]
    if sc.hdd:
        h = os.path.join(d, 'h.hdd')
        shutil.copy(hdd, h)
        if sc.hbig:
            hdd300(h)
        prep(h, sc.hprep, 'HDD')
        cmd += ['--hdd', h]
    if sc.room:
        cmd += ['--drop', 'CO.COM']
    if sc.clean_c:
        cmd += ['--clean-c', sc.clean_c]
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
    if sc.afiles or sc.dirjunk or sc.aprep or sc.tail:
        af = mkfdd(d, sc.afiles, sc.dirjunk)
        prep(af, sc.aprep, 'FDD')
        if sc.tail:                         # последний КБ T-72 держит в буфере НГМД
            with open(af, 'r+b') as f:
                f.seek(-1024, 2)
                f.write(bytes(range(1, 129)) * 8)
        cmd += ['--afdd', af]
    if sc.kd2 and not (on_d or sc.on_d):
        e2 = os.path.join(d, 'd.edd')
        if sc.kd2 == 'junk':
            with open(e2, 'wb') as f:
                f.write(random.Random(72).randbytes(262144))
        else:
            subprocess.run([sys.executable, os.path.join(FM, 'tools', 'kdimg.py'), 'format', e2],
                           check=True, stdout=subprocess.DEVNULL)
            for n, data in sc.dfiles.items():
                with open(os.path.join(d, 'dfile'), 'wb') as f:
                    f.write(data)
                subprocess.run([sys.executable, os.path.join(FM, 'tools', 'kdimg.py'), 'put', e2, os.path.join(d, 'dfile'), n],
                               check=True, stdout=subprocess.DEVNULL)
        cmd += ['--v06x-arg=--edd', '--v06x-arg=' + e2]
    if sc.bfdd:
        import cpmimg
        bf = os.path.join(d, 'b.fdd')
        subprocess.run([sys.executable, cpmimg.__file__, '--geom', 'fdd', 'create', bf],
                       check=True, stdout=subprocess.DEVNULL)
        prep(bf, sc.bprep, 'FDD')
        shutil.copy(bf, os.path.join(d, 'b.before'))
        cmd += ['--v06x-arg=--fdd', '--v06x-arg=' + bf]
    if sc.vfd:
        sd = mksd(d, os.path.join(d, 'h.hdd'), sc.vfd == 'noboot')
        if sc.pre:
            p = copy.copy(sc)
            p.keys, p.pre, p.wait, p.expect, p.absent, p.blit = sc.pre, None, 300, [], (), None
            pok, pbad, _, pd = run1(p, osn, fmcom, fmovl, fmhlp, hdd, d, False, blit, on_d)
            kv = os.path.join(pd, 'sd', 'kv')
            if os.path.isdir(kv):
                shutil.copytree(kv, os.path.join(sd, 'kv'))
            if sc.prec:
                m = os.path.join(sd, 'kv', 'file.manager', 'menu')
                if not os.path.exists(m):
                    return False, ['pre не записал место в меню на карту'], [], d
                os.remove(m)
                cmd += ['--cedd', os.path.join(pd, 'e.saved')]
        cmd += ['--combo', sd]
        if sc.kdimg:
            cmd += ['--kdimg', sc.kdimg]

    files = os.path.join(d, 'files')
    os.makedirs(files, exist_ok=True)
    for n, data in sc.files.items():
        if isinstance(data, dict):          # {ОС: байты}: у RDS на C: места меньше
            data = data[osn]
        if data == '@':                     # файл из проверяемой сборки
            data = open(os.path.join(FMDIR, n), 'rb').read()
        cmd += ['--file', '%s=%s' % (n, mkimg(files, n, data))]
    env = dict(os.environ, V06X_EDD_SAVE=os.path.join(d, 'e.saved'), V06X_EDD_SAVE2=os.path.join(d, 'd.saved'))
    env['COMBOLITE_TIME'] = sc.rtc or '12:00:00'   # время платы постоянное: снимки не плавают
    env.update(sc.env)
    env.update(fenv)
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
    if edge and sc.junk != 'all':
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
    for sub, white in sc.fg if blit else ():
        def ink(row, col):                  # цвет знака: самый частый после фона клетки
            from collections import Counter
            v = Counter(p for y in range(10) for p in pix[10 * row + y][16 + 6 * col:22 + 6 * col]).most_common(2)
            return v[1][0] if len(v) > 1 else None
        at = next(((i, t.find(scrtext.fold(sub))) for i, t in enumerate(ft) if scrtext.fold(sub) in t), None)
        if not at:
            bad.append('нет «%s»' % sub)
            continue
        got = {ink(at[0], at[1] + i) for i, ch in enumerate(sub) if ch != ' '}
        if len(got) != 1 or (got == {ink(1, 1)}) == white:
            bad.append('цвет «%s»: %s, рамка %06X' % (sub, ' '.join('%06X' % x for x in got), ink(1, 1)))
    for row, sub in sc.neg:
        got = [text[row][m.start():m.end()] for m in re.finditer('#+', scrtext.bgmask(pix, row) if blit else inv[row])]
        if [scrtext.fold(x) for x in got] != ([] if sub is None else [scrtext.fold(sub)]):
            bad.append('негатив в строке %d: %r' % (row, got))
    if sc.ptr:                          # точек стрелки (или негатива клетки) в прямоугольнике
        def dots(x, y):
            x0, y0, x1, y1 = scrtext.pointer(x, y)
            v = [pix[j + (0 if blit else scrtext.OY)][i + (0 if blit else scrtext.OX)]
                 for j in range(y0, y1) for i in range(x0, x1)]
            return len(v) - max(v.count(c) for c in set(v))
        was, now = dots(*sc.ptr), dots(mx, my)
        if was or not now:
            bad.append('стрелка мыши: на прежнем месте %d точек, на новом %d' % (was, now))
    if sc.trap is not None:             # страница резидента RDS - начало квазидиска, адрес = место в образе
        ie = open(os.path.join(d, 'e.saved'), 'rb').read()
        for ad, was in ((0xA0E5, 'e5cd48'), (0xB5AF, '3a3f00'), (0xB6DC, 'cd18ca')):
            on = ie[ad] == 0xC3 and ie[ad + 2] == 0xE0
            if on != sc.trap or (not on and ie[ad:ad + 3].hex() != was):
                bad.append('перехват RDS в %04X: %s' % (ad, ie[ad:ad + 3].hex()))
    if sc.osfirst:
        r = subprocess.run([sys.executable, os.path.join(FM, 'tools', 'kdimg.py'), 'list', os.path.join(d, 'e.saved')],
                           capture_output=True, text=True).stdout.splitlines()
        if not r or r[0].split()[:4] != ['0', 'u0', 'OS', '.COM']:
            bad.append('первая запись C: не OS.COM: %r' % (r[:1],))
    if sc.clean_c:
        r = subprocess.run([sys.executable, os.path.join(FM, 'tools', 'kdimg.py'), 'list', os.path.join(d, 'e.saved')],
                           capture_output=True, text=True).stdout.splitlines()
        if not r or r[0].split()[:4] != ['0', 'u0', 'OS', '.COM']:
            bad.append('первая запись C: не OS.COM: %r' % (r[:1],))
        r = [x.split()[2] for x in r if x.split()[2] in ('OS', 'ZA1', 'ZA2', 'ZA3', 'FM') and x.split()[3] == '.COM']
        if r != ['OS', 'ZA3', 'ZA2', 'ZA1', 'FM']:
            bad.append('порядок не «FM.ZGR с конца, потом FM»: %r' % r)
    if sc.kdimg:                        # образ записан весь; панель и подкачка после записи могли измениться
        bad += kdcheck(d, sc)
    for x in sc.same:
        ia, ib = (open(os.path.join(d, n), 'rb').read() for n in ('a.fdd', 'a.before'))
        t, h, n = (int(v) for v in mkfault('{%s}' % x, os.path.join(d, 'a.before'), []).split(':'))
        o = ((t * 2 + h) * 5 + n - 1) * 1024
        if ia[o:o + 1024] != ib[o:o + 1024]:
            bad.append('место %s дискеты записано: %r' % (x, ia[o:o + 24]))
    if sc.gone or sc.kept:
        have, bfs = {}, []
        for f, drv in (('e.saved', 'C'), ('d.saved', 'D'), ('a.fdd', 'A')):
            if drv == 'D' and sc.kd2 == 'junk':     # не размечен: проверять нечего
                continue
            f = os.path.join(d, f)
            if os.path.exists(f):
                fa, er = fsck.scan_any(f)
                bfs += ['%s: %s' % (drv, x) for x in er if not (sc.badsum and 'сумма' in x)]
                have.update({'%s:%d:%s' % (drv, u, n): v for (u, n), v in fa.items()})
        bad += ['ФС ' + x for x in bfs]
        for n in sc.gone:
            if n in have:
                bad.append('%s остался (%d байт)' % (n, len(have[n])))
        for n, w in sc.kept.items():
            g = have.get(n)
            if g is None:
                bad.append('%s пропал' % n)
            elif g.rstrip(b'\x1a') != w.rstrip(b'\x1a'):
                bad.append('%s испорчен (%d байт вместо %d)' % (n, len(g), len(w)))
    if sc.bfdd is True:
        ia = open(os.path.join(d, 'a.fdd'), 'rb').read()
        ib = open(os.path.join(d, 'b.fdd'), 'rb').read()
        if ia != ib:
            n = min(len(ia), len(ib))
            k = next((i for i in range(n) if ia[i] != ib[i]), n)
            bad.append('B: не равна A: (%d и %d байт, первое отличие - байт %d)' % (len(ia), len(ib), k))
    if sc.tail:
        import mkhdd
        ia = open(os.path.join(d, 'a.fdd'), 'rb').read()
        o = mkhdd.data_lba(2) * 512
        pairs = [('дискета НЖМД 0002', ia[40960:], open(os.path.join(d, 'h.hdd'), 'rb').read()[o:o + 156 * 5120])]
        if sc.vfd:
            pairs.append(('0002.fdd', ia, open(os.path.join(d, 'sd', 'fdd', '0002.fdd'), 'rb').read()))
        if sc.bfdd:
            pairs.append(('B: НГМД', *(open(os.path.join(d, n), 'rb').read() for n in ('b.before', 'b.fdd'))))
        for n, x, y in pairs:
            if x != y:
                k = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), min(len(x), len(y)))
                bad.append('%s: не то, первое отличие - байт %d' % (n, k))
    if sc.vfd and sc.bfdd and not sc.tail:
        iv, ib = 'sd/fdd/0001_ПРОВЕРКА.fdd', 'b.fdd'
        if sc.hbig:
            iv, ib = 'sd/fdd/012C.fdd', 'a.fdd'
        iv, ib = (open(os.path.join(d, f), 'rb').read() for f in (iv, ib))
        if iv != ib:
            n = min(len(iv), len(ib))
            k = next((i for i in range(n) if iv[i] != ib[i]), n)
            bad.append('копия не равна источнику (%d и %d байт, первое отличие - байт %d)' % (len(ib), len(iv), k))
    return not bad, bad, text, d


def kdcheck(d, sc):
    """Образы квазидисков на карте после «@KDSAVE»: назначенный - полный и с теми
    же файлами, что на диске, другой не тронут; поле «автозапись» - прежнее."""
    bad = []
    names = sc.kdimg.split(',')
    for n, (img, sv) in enumerate(zip(names, ('e.saved', 'd.saved'))):
        p = os.path.join(d, 'sd', img)
        want = sc.kdsaved == n
        if not img or os.path.exists(p) != want:
            if want:
                bad.append('образа %s нет' % img)
            elif img:
                bad.append('образ %s записан, хотя не просили' % img)
            continue
        if not want:
            continue
        if os.path.getsize(p) != 262144:
            bad.append('образ %s: %d байт' % (img, os.path.getsize(p)))
            continue
        (fa, ea), (fb, eb) = fsck.scan_any(p), fsck.scan_any(os.path.join(d, sv))
        bad += ['образ %s: %s' % (img, x) for x in ea]
        own = {(0, 'FM.SWP'), (0, 'RDS.SYS')}   # живут своей жизнью
        a, b = ({k: v for k, v in f.items() if k not in own} for f in (fa, fb))
        if a != b:
            bad.append('образ %s: файлы не те, что на диске: %s' % (img, sorted(k for k in set(a) | set(b) if a.get(k) != b.get(k))))
    st = open(os.path.join(d, 'combolite.settings')).read()
    was = names[2] if len(names) > 2 else '0'
    m = re.search(r'kd_save=(\d+)', st)
    if m and m.group(1) != was:
        bad.append('автозапись в настройке платы сменилась')
    return bad


def mksd(d, hdd, noboot=False):
    """Карта платы: fdd/NNNN_Метка.fdd - дискеты винчестера hdd целиком
    (системные дорожки - с base/co-t72.fdd, дальше 1560 секторов дискеты)."""
    sys.path.insert(0, os.path.join(FM, 'tools'))
    import mkhdd
    sysf = open(os.path.join(FM, 'base', 'co-t72.fdd'), 'rb').read()[:8 * 5120]
    if noboot:
        sysf = bytes(1024) + sysf[1024:]
    img = open(hdd, 'rb').read()
    big = mkhdd.read_count(img) > 9
    fd = os.path.join(d, 'sd', 'fdd')
    os.makedirs(fd, exist_ok=True)
    for n in range(1, mkhdd.read_count(img) + 1):
        o = mkhdd.data_lba(n) * 512
        name = '%04X_ПРОВЕРКА.fdd' % n if n == 1 else '%04X.fdd' % n
        if big and 3 < n < 300:             # данные с винта допишет эмулятор при подключении
            with open(os.path.join(fd, name), 'wb') as f:
                f.truncate(839680)
            continue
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
    for before, after, drv in (('e.edd', 'e.saved', 'C'), ('d.edd', 'd.saved', 'D'), ('a.before', 'a.fdd', 'A'), ('b.before', 'b.fdd', 'B')):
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
    for k in sc.gone:
        if k in after:
            bad.append('%s: файл остался' % k)
    # новый или изменённый файл - копия какого-то прежнего, байт в байт
    # (редактор свои файлы называет в touch)
    for drv, n, data in new:
        if data not in prior:
            bad.append('%s: %s - не копия ни одного прежнего файла' % (drv, n))
    return bad, info


def one(t):
    """Один сценарий под одной ОС -> (что напечатать, прошёл ли)."""
    n, osn, fmcom, fmovl, fmhlp, hdd, a = t
    sc = SCEN[n]
    ok, bad, text, d = run1(sc, osn, fmcom, fmovl, fmhlp, hdd, a.keep, a.v, a.blit, a.on_d)
    out = []
    if a.fsck:
        fbad, finfo = fscheck(d, sc)
        out += ['     ФС %s' % x for x in finfo]
        if fbad:
            ok = False
            bad += fbad
    out.append('%-4s %-12s %s' % (osn, sc.name, 'да' if ok else 'НЕТ: ' + '; '.join(bad)))
    if a.v or not ok:
        out += ['   %2d|%s' % (i, s) for i, s in enumerate(text)]
    if not a.keep:
        shutil.rmtree(d, ignore_errors=True)
    return '\n'.join(out), ok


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
    ap.add_argument('--jobs', type=int, default=6,
                    help='прогонов v06x разом (каждый - в своём каталоге, клавиши и снимки - по кадрам)')
    a = ap.parse_args()
    for n in a.names:                   # zsh не делит переменную на слова
        if ' ' in n:
            ap.error('имена сценариев одной строкой: «%s»' % n)

    # копия сборки: соседняя пересборка в out/ не должна менять прогон на ходу
    global FMDIR
    FMDIR = a.fm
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
    todo = []
    for n, sc in enumerate(SCEN):
        if a.names and sc.name not in a.names:
            continue
        for osn in sc.os:
            if a.os and osn != a.os:
                continue
            if sc.c_home and a.on_d:
                continue
            if sc.noblit and a.blit:
                continue
            todo.append((n, osn, fmcom, fmovl, fmhlp, hdd, a))
    run.port0()
    if any(t[1] == 'rds' for t in todo):
        run.rdsbase()                   # кэш - до разветвления
    # процессы - вилкой: SCEN и FMDIR у них те же. Печать - по порядку.
    with multiprocessing.get_context('fork').Pool(max(1, a.jobs)) as pool:
        for out, ok in pool.imap(one, todo):
            print(out, flush=True)
            fails += not ok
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
