#!/usr/bin/env python3
"""Собрать выпуск FM: архив, дискету и квазидиск на каждую сборку T-72 и на RDS.

    python3 build.py
    python3 tools/release.py [каталог]

На дисках только сам FM, система и автозапуск; прочий софт (MEDIT, SID,
SYSGEN...) FM находит на A: и B:, например на дискете винчестера.

  fm-t72X.zip  каталог fm-t72X: файлы FM, FM.ZGR, os-t72X.rom, README.txt
  fm-t72X.fdd  загрузочная дискета: T-72 X на системных дорожках и в OS.COM,
               FM; автозапуск A:FM (INITIAL.SUB) ставит FM и OS.COM на C:
  fm-t72X.edd  квазидиск: OS.COM сборки X, FM, автозапуск INITIALC.SUB
  fm-rds.*     то же с RDS 3.10 (сборка одна на все оборудование). Автозапуск
               на дискете - AUTOEXEC.BAT с A:FM, на C: - AUTOEXEC.BAT с FM
               (на дискете он лежит как AUTOEXEC.C, см. FM.ZGR)

Описатель загрузочного сектора дискеты - с base/co-t72.fdd (tools/sysfdd.py).
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import zipfile

FM = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(FM, 'out')
VERSION = '1.0.7'                 # и в шапке doc/FM.HLP.txt
T72 = {
    'f': 'два НГМД и два квазидиска',
    'h': 'НЖМД и два квазидиска, без НГМД',
    'hx': 'все оборудование',
    'k': 'только квазидиски',
}
DIST = ['FM.COM', 'FM.OVL', 'FM.HLP', 'FM.MNU', 'FM.EXT']


VSDL = os.environ.get('V06X_SRC', os.path.expanduser('~/src/vector06c-co-t72/tools/vector06sdl'))
V06X = os.environ.get('V06X', os.path.join(VSDL, 'build', 'v06x'))


def run(*args):
    subprocess.run([sys.executable] + list(args), check=True, stdout=subprocess.DEVNULL)


def tool(name):
    return os.path.join(FM, 'tools', name)


def names(cmd, img):
    """Имена файлов образа: {'FM.COM', ...}."""
    r = subprocess.run([sys.executable] + cmd + ['list', img], check=True, capture_output=True, text=True).stdout
    return {re.sub(r'\s', '', m) for m in re.findall(r'(?m)^(?:\d+ +u\d+ )?([A-Z0-9]+ *\.[A-Z0-9]+)', r)}


def sub(path, *lines):
    t = ''.join(x + '\r\n' for x in lines).encode()
    with open(path, 'wb') as f:
        f.write(t + b'\x1a' * (128 - len(t)))
    return path


def readme(name, osrom, hw, rds):
    return '''File Manager (FM) %(ver)s - файловый менеджер для "Вектора-06Ц", сборка с %(osname)s
(%(hw)s)

  v06x --rom %(rom)s --fdd %(name)s.fdd --edd %(name)s.edd

FM повторяет CO (С. М. Шишатский, 1993) и работает под МикроДОС T-72 и
RDS 3.10 одним и тем же FM.COM. Справка - клавиша "1".

Файлы: FM.COM - сам менеджер, FM.OVL - его накладки (без них FM не
запускается), FM.HLP - справка, FM.MNU - меню по "2", FM.EXT - что
запускать по типу файла, FM.ZGR - что FM переносит на C: вслед за собой
при первом запуске с дискеты.

Установка: запустить FM с дискеты, он сам перенесет себя на C:
("FM D:" - на второй квазидиск D:). "FM /N" - без блиттера ComboLite.

%(name)s.fdd - загрузочная дискета: система, FM и автозапуск. При первом
запуске FM ставит себя, OS.COM и автозапуск на C:.
%(name)s.edd - готовый квазидиск: то же, что после установки. FM поднимается
сам (%(auto)s).

Другого софта на дисках нет. Программы, которые называют FM.MNU и FM.EXT
(MEDIT, SID, RUND, KOD, SYSGEN, GO), FM ищет сам на C:, A: и B:, они могут
лежать, например, на дискете НЖМД.

%(src)s

Проверено в эмуляторе v06x.

Ошибки: https://github.com/ekundo/fm-v06c/issues
''' % {'ver': VERSION, 'name': name, 'rom': osrom, 'hw': hw,
       'osname': 'RDS 3.10' if rds else 'МикроДОС T-72',
       'auto': 'AUTOEXEC.BAT' if rds else 'INITIALC.SUB',
       'src': ('''rds310.rom (она же OS.COM) - RDS 3.10 В. А. Вьюнова, модификация ImproverX
от 27.02.2026 (GPLv3), исходники: https://github.com/ImproverX/RDS''' if rds else
               '''%s (она же OS.COM) - МикроДОС T-72, сборка ImproverX от 17.09.2026
(GPLv3), исходники: https://github.com/ImproverX/MDOS_T-72
На более старых T-72 нет таблицы оборудования, и FM не видит винчестер.''' % osrom)}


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


def rdsboot(e, rom, work, kd):
    """Квазидиск с RDS в OS.COM проходит через неё один раз: RDS кладёт
    RDS.SYS в блоки 180-195 и COMMAND.SYS, и файлы FM туда уже не попадут.
    Её загрузчик RDS.COM (128 байт) убираем: он появится при запуске."""
    saved = os.path.join(work, 'rds.edd')
    subprocess.run([V06X, '--rom', rom, '--edd', e, '--novideo', '--nosound', '--max-frame', '900'],
                   cwd=work, env=dict(os.environ, V06X_EDD_SAVE=saved), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if not os.path.exists(saved) or not {'RDS.SYS', 'COMMAND.SYS'} <= names(kd, saved):
        sys.exit('%s: RDS не записала RDS.SYS и COMMAND.SYS (v06x: %s)' % (e, V06X))
    shutil.copy(saved, e)
    if 'RDS.COM' in names(kd, e):
        run(*kd, 'del', e, 'RDS.COM')


def main():
    ap = argparse.ArgumentParser(description='выпуск FM')
    ap.add_argument('dest', nargs='?', default=os.path.join(FM, 'release'))
    a = ap.parse_args()
    for n in DIST + ['FM.ZGR', 'FM.ZGR-RDS']:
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
    base = os.path.join(FM, 'base', 'co-t72.fdd')
    builds = [('fm-t72' + v, os.path.join('t72', 'os-t72%s.rom' % v), hw, False) for v, hw in T72.items()]
    builds.append(('fm-rds', 'rds310.rom', 'НГМД, НЖМД и два квазидиска', True))
    print('выпуск FM %s' % VERSION)
    for name, rom, hw, rds in builds:
        rom = os.path.join(FM, 'base', rom)
        fm = [(os.path.join(OUT, n), n) for n in DIST]
        zgr = (os.path.join(OUT, 'FM.ZGR-RDS' if rds else 'FM.ZGR'), 'FM.ZGR')
        # RDS с дискеты успевает создать на C: загрузчик RDS.COM и занять им первую
        # запись каталога, а там нужна OS.COM (см. ниже); при запуске создаст снова
        fa = sub(os.path.join(work, 'a.sub'), *(['ERA C:RDS.COM'] if rds else []), 'A:FM')
        fc = sub(os.path.join(work, 'c.sub'), 'FM')
        onc = 'AUTOEXEC.BAT' if rds else 'INITIALC.SUB'     # автозапуск на C:

        f = os.path.join(a.dest, name + '.fdd')
        if os.path.exists(f):
            os.remove(f)
        run(*fdd, 'create', f)
        run(tool('sysfdd.py'), f, rom, '--base', base)
        auto = [(fa, 'AUTOEXEC.BAT'), (fc, 'AUTOEXEC.C')] if rds else [(fa, 'INITIAL.SUB'), (fc, onc)]
        for p, n in [(rom, 'OS.COM')] + fm + [zgr] + auto:
            run(*fdd, 'put', f, p, n)
        run(tool('sysfdd.py'), f, rom, '--base', base, '--check')

        # OS.COM - первая запись каталога: старые загрузчики другую не найдут
        e = os.path.join(a.dest, name + '.edd')
        run(*kd, 'format', e)
        run(*kd, 'put', e, rom, 'OS.COM')
        if rds:
            rdsboot(e, rom, work, kd)
        for p, n in fm + [(fc, onc)]:
            run(*kd, 'put', e, p, n)

        kit = os.path.join(work, name)
        os.makedirs(kit)
        for p, n in fm + [zgr, (rom, os.path.basename(rom))]:
            shutil.copy(p, os.path.join(kit, n))
        with open(os.path.join(kit, 'README.txt'), 'wb') as fh:
            fh.write(readme(name, os.path.basename(rom), hw, rds).replace('\n', '\r\n').encode())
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
