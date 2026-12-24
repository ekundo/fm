#!/usr/bin/env python3
"""Собрать выпуск FM: на каждую сборку T-72 архив, дискету и квазидиск.

    python3 build.py
    python3 tools/release.py [каталог] [--base каталог с co-t72*.fdd/.edd]

Основа образов - готовые рабочие диски выпуска CO под T-72
(github.com/ekundo/co-t72, Releases): в них уже стоят своя сборка T-72 на
системных дорожках дискеты и в OS.COM квазидиска, софт, на который ссылаются
FM.MNU и FM.EXT (MEDIT, SID, RUND, KOD, SYSGEN, GO, SAVE*.COM), и HDIR.
Выпуск меняет в них CO на FM и убирает то, что к FM не относится (VDE, ARC2):

  fm-t72X.zip  каталог fm-t72X: файлы FM, FM.ZGR, RDS.COM, os-t72X.rom,
               README.txt
  fm-t72X.fdd  загрузочная дискета: T-72 X на системных дорожках, FM с
               комплектом и RDS.COM; автозапуск A:FM ставит FM на C:
  fm-t72X.edd  квазидиск: OS.COM сборки X, FM, автозапуск FM под T-72
               (INITIALC.SUB) и под RDS (AUTOEXEC.BAT)

Основу можно скачать: gh release download v2.3.2 -R ekundo/co-t72 -p 'co-t72*'
-D work/co-t72-2.3.2 (каталог по умолчанию).
"""

import argparse
import os
import shutil
import subprocess
import sys
import zipfile

FM = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(FM, 'out')
VERSION = '1.0-rc9'               # и в шапке doc/FM.HLP.txt
BUILDS = {
    'f': 'два НГМД и два квазидиска',
    'h': 'НЖМД и два квазидиска, без НГМД',
    'hx': 'все оборудование',
    'k': 'только квазидиски',
}
DIST = ['FM.COM', 'FM.OVL', 'FM.HLP', 'FM.MNU', 'FM.EXT']
# не для FM: редактор VDE и архиватор ARC2 с показательным архивом
DROP = ['VDE.COM', 'VDE.QRF', 'VDE.DOC', 'VDE266.DOC', 'VDE266.QRF', 'ARC2.COM', 'DEMO.PK2']
CO = ['CO.COM', 'CO.HLP', 'CO.EXT', 'CO.MNU', 'CO.PRM', 'CO.HDD', 'CO.SCR', 'CO.ZGR']


VSDL = os.environ.get('V06X_SRC', os.path.expanduser('~/src/vector06c-co-t72/tools/vector06sdl'))
V06X = os.environ.get('V06X', os.path.join(VSDL, 'build', 'v06x'))


def run(*args):
    subprocess.run([sys.executable] + list(args), check=True, stdout=subprocess.DEVNULL)


def tool(name):
    return os.path.join(FM, 'tools', name)


def names(cmd, img):
    r = subprocess.run([sys.executable] + cmd + ['list', img], check=True, capture_output=True, text=True)
    return r.stdout.replace(' ', '')       # kdimg печатает «CO      .PRM»


def sub(path, text):
    with open(path, 'wb') as f:
        f.write(text.encode() + b'\r\n' + b'\x1a' * (128 - len(text) - 2))
    return path


def readme(v):
    return '''File Manager (FM) %s - файловый менеджер для "Вектора-06Ц", сборка для os-t72%s.rom
(%s)

  v06x --rom os-t72%s.rom --fdd fm-t72%s.fdd --edd fm-t72%s.edd

FM повторяет CO (С. М. Шишатский, 1993) и работает под МикроДОС T-72 и
RDS 3.10 одним и тем же FM.COM. Справка - клавиша "1".

Файлы: FM.COM - сам менеджер, FM.OVL - его накладки (без них FM не
запускается), FM.HLP - справка, FM.MNU - меню по "2", FM.EXT - что
запускать по типу файла, FM.ZGR - что FM переносит на C: вслед за собой
при первом запуске с дискеты.

Установка: запустить FM с дискеты, он сам перенесет себя на C:
("FM D:" - на второй квазидиск D:). "FM /N" - без блиттера ComboLite.

fm-t72%s.fdd - загрузочная дискета: на системных дорожках T-72, в каталоге
FM с комплектом, софт для FM.MNU и FM.EXT и RDS.COM - RDS 3.10, запуск
из T-72 командой RDS. fm-t72%s.edd - квазидиск с системой и FM, FM
поднимается сам и под T-72 (INITIALC.SUB), и под RDS (AUTOEXEC.BAT).

os-t72%s.rom - МикроДОС T-72, сборка ImproverX от 17.09.2026 (GPLv3).
На более старых T-72 нет таблицы оборудования, и FM не видит винчестер.

ЭТО БЕТА: программа новая и еще не обкатана. FM копирует, удаляет и
переписывает файлы и дискеты целиком, и ошибка в таком месте может
испортить данные. Прежде чем работать с FM на важных дисках, сделайте их
резервные копии: дискеты скопируйте, образы с винчестера ComboLite
перепишите на компьютер.

Проверено в эмуляторах. Копия дискеты через виртуальный дисковод
ComboLite на плате еще не проверялась.
''' % (VERSION, v, BUILDS[v], v, v, v, v, v, v)


def rdsfiles(e, rom, rds, work, kd):
    """RDS 3.10 при каждом запуске пишет RDS.SYS на C: в блоки 180-195, даже
    если они заняты, - файл, лежавший там, портится (так ломалась FM.SWP:
    FM под RDS писал подкачку поверх RDS). Квазидиск выпуска поэтому
    проходит через RDS заранее: v06x загружает T-72, INITIALC.SUB запускает
    RDS, та кладёт RDS.SYS и COMMAND.SYS, и дальше T-72 эти блоки обходит.
    RDS.COM потом убирается: он есть на дискете и в архиве."""
    run(*kd, 'put', e, rds, 'RDS.COM')
    run(*kd, 'put', e, sub(os.path.join(work, 'initialc.sub'), 'RDS'), 'INITIALC.SUB')
    saved = os.path.join(work, 'rds.edd')
    env = dict(os.environ, V06X_EDD_SAVE=saved)
    subprocess.run([V06X, '--rom', rom, '--edd', e, '--novideo', '--nosound', '--max-frame', '1300'],
                   cwd=work, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    have = names(kd, saved) if os.path.exists(saved) else ''
    if 'RDS.SYS' not in have or 'COMMAND.SYS' not in have:
        sys.exit('%s: RDS не записала RDS.SYS и COMMAND.SYS (v06x: %s)' % (e, V06X))
    shutil.copy(saved, e)
    run(*kd, 'del', e, 'RDS.COM')
    run(*kd, 'del', e, 'INITIALC.SUB')


def main():
    ap = argparse.ArgumentParser(description='выпуск FM')
    ap.add_argument('dest', nargs='?', default=os.path.join(FM, 'release'))
    ap.add_argument('--base', default=os.path.join(FM, 'work', 'co-t72-2.3.2'))
    a = ap.parse_args()
    for n in DIST + ['FM.ZGR']:
        if not os.path.exists(os.path.join(OUT, n)):
            sys.exit('нет out/%s: сначала python3 build.py' % n)
    for p in ('src/ovset.asm', 'doc/FM.HLP.txt'):
        if 'File Manager ' + VERSION not in open(os.path.join(FM, p), encoding='utf-8').read():
            sys.exit('%s: нет «File Manager %s» - версия разошлась' % (p, VERSION))
    os.makedirs(a.dest, exist_ok=True)
    work = os.path.join(a.dest, '.build')
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work)
    fdd = [tool('cpmimg.py'), '--geom', 'fdd']
    kd = [tool('kdimg.py')]
    rds = os.path.join(FM, 'base', 'rds310.rom')
    print('выпуск FM %s' % VERSION)
    for v in BUILDS:
        name = 'fm-t72' + v
        rom = os.path.join(FM, 'base', 't72', 'os-t72%s.rom' % v)
        bf = os.path.join(a.base, 'co-t72%s.fdd' % v)
        be = os.path.join(a.base, 'co-t72%s.edd' % v)
        for p in (rom, bf, be):
            if not os.path.exists(p):
                sys.exit('нет %s' % p)

        # дискета: CO долой, FM с FM.ZGR и RDS.COM, автозапуск A:FM
        f = os.path.join(a.dest, name + '.fdd')
        shutil.copy(bf, f)
        have = names(fdd, f)
        for n in CO + DROP + ['INITIAL.SUB', 'INITIALC.SUB']:
            if n in have:
                run(*fdd, 'del', f, n)
        for n in DIST + ['FM.ZGR']:
            run(*fdd, 'put', f, os.path.join(OUT, n), n)
        run(*fdd, 'put', f, rds, 'RDS.COM')
        run(*fdd, 'put', f, sub(os.path.join(work, 'initial.sub'), 'A:FM'), 'INITIAL.SUB')
        run(*fdd, 'put', f, sub(os.path.join(work, 'initialc.sub'), 'FM'), 'INITIALC.SUB')
        run(tool('sysfdd.py'), f, rom, '--base', bf, '--check')

        # квазидиск: CO долой, FM, автозапуск FM
        e = os.path.join(a.dest, name + '.edd')
        shutil.copy(be, e)
        have = names(kd, e)
        for n in CO + DROP + ['INITIALC.SUB']:
            while n in have:
                run(*kd, 'del', e, n)
                have = names(kd, e)
        rdsfiles(e, rom, rds, work, kd)
        for n in DIST:
            run(*kd, 'put', e, os.path.join(OUT, n), n)
        run(*kd, 'put', e, sub(os.path.join(work, 'initialc.sub'), 'FM'), 'INITIALC.SUB')
        run(*kd, 'put', e, sub(os.path.join(work, 'autoexec.bat'), 'FM'), 'AUTOEXEC.BAT')   # то же для RDS

        # архив
        kit = os.path.join(work, name)
        os.makedirs(kit)
        for n in DIST + ['FM.ZGR']:
            shutil.copy(os.path.join(OUT, n), kit)
        shutil.copy(rds, os.path.join(kit, 'RDS.COM'))
        shutil.copy(rom, kit)
        with open(os.path.join(kit, 'README.txt'), 'wb') as fh:
            fh.write(readme(v).replace('\n', '\r\n').encode())
        z = os.path.join(a.dest, name + '.zip')
        with zipfile.ZipFile(z, 'w', zipfile.ZIP_DEFLATED) as zf:
            for n in sorted(os.listdir(kit)):
                zf.write(os.path.join(kit, n), os.path.join(name, n))
        print('  %s: zip %d, fdd %d, edd %d байт' % (name, os.path.getsize(z), os.path.getsize(f),
                                                    os.path.getsize(e)))
    shutil.rmtree(work)
    print('готово: %s' % a.dest)


if __name__ == '__main__':
    main()
