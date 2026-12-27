#!/usr/bin/env python3
"""Стенд FM: прогнать программу под T-72 или RDS в v06x без окна.

    stand/run.py t72|rds ПРОГ.COM [--file ИМЯ=путь ...] [--keys КАДР:клавиша,...]
                    [--shot КАДР ...] [--max КАДР] [--out каталог] [--hdd образ]

Образ квазидиска - копия base/co-t72.edd: на нём рабочая T-72. Программа
кладётся на C: и запускается автоматически:
  t72 - INITIALC.SUB с её именем;
  rds - INITIALC.SUB = RDS, RDS.COM = base/rds310.rom (RDS забирает
         машину), AUTOEXEC.BAT RDS с именем программы.
Клавиши - имена SDL, как у keytyper (robotnik.chai). Снимки - PNG телевизора
в каталоге --out (по умолчанию - рабочий каталог во временном).
"""

import argparse
import os
import shlex
import shutil
import subprocess
import sys
import tempfile

FM = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = os.path.join(FM, 'base')
# v06x (github.com/svofski/vector06sdl): обычная сборка и сборка с блиттером ComboLite
VSDL = os.environ.get('V06X_SRC', os.path.expanduser('~/src/vector06c-co-t72/tools/vector06sdl'))
V06X = os.environ.get('V06X', os.path.join(VSDL, 'build', 'v06x'))
# v06x со сбоями дискеты (V06X_FDD_FAULT): исходник + stand/v06x-fault.patch, собран в work/v06x -
# для сценариев err-*
V06XF = os.path.join(FM, 'work', 'v06x', 'build', 'v06x')
if os.environ.get('V06X_FDD_FAULT'):
    if not os.path.exists(V06XF):
        sys.exit('нет %s: соберите v06x с stand/v06x-fault.patch' % V06XF)
    V06X = V06XF
V06X_BLIT = os.environ.get('V06X_BLIT', os.path.join(VSDL, '.worktrees', 'blit', 'build', 'v06x'))
ROBOT = os.path.join(VSDL, 'scripts', 'robotnik.chai')
ROM = os.path.join(BASE, 't72', 'os-t72f.rom')
RDS = os.path.join(BASE, 'rds310.rom')
KDIMG = os.path.join(FM, 'tools', 'kdimg.py')


def sub(text):
    b = text.replace('\n', '\r\n').encode('koi8-r') + b'\r\n'
    return b + b'\x1a' * (128 - len(b) % 128)


CPMIMG = os.path.join(os.path.dirname(KDIMG), 'cpmimg.py')


def kd(img, *args):
    subprocess.run([sys.executable, KDIMG] + list(args), check=True,
                   stdout=subprocess.DEVNULL)


def port0():
    """Библиотека, с которой несколько v06x работают разом (port0.c). Кэш - в work/."""
    src, out = os.path.join(FM, 'stand', 'port0.c'), os.path.join(FM, 'work', 'port0.dylib')
    if sys.platform != 'darwin':
        return None
    if not os.path.exists(out) or os.path.getmtime(out) < os.path.getmtime(src):
        os.makedirs(os.path.dirname(out), exist_ok=True)
        tmp = out + '.%d' % os.getpid()
        subprocess.run(['cc', '-dynamiclib', '-O1', '-o', tmp, src], check=True)
        os.replace(tmp, out)
    return out


def rdsbase():
    """base/co-t72.edd, через который уже прошла RDS: RDS.SYS в блоках
    180-195 (RDS пишет его туда при каждом запуске, поверх чужих файлов).
    Иначе файлы сценария, легшие в эти блоки, портятся. Кэш - в work/."""
    src = [os.path.join(BASE, 'co-t72.edd'), RDS, os.path.join(BASE, 't72', 'os-t72f.rom')]
    out = os.path.join(FM, 'work', 'stand-rds.edd')
    if os.path.exists(out) and all(os.path.getmtime(out) > os.path.getmtime(p) for p in src):
        return out
    sys.path.insert(0, os.path.join(FM, 'tools'))
    import release
    os.makedirs(os.path.dirname(out), exist_ok=True)
    w = tempfile.mkdtemp(prefix='fmrds-')
    e = os.path.join(w, 'e.edd')
    shutil.copy(src[0], e)
    release.rdsfiles(e, src[2], RDS, w, [KDIMG])
    tmp = out + '.%d' % os.getpid()
    shutil.copy(e, tmp)
    os.replace(tmp, out)
    shutil.rmtree(w, ignore_errors=True)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('os', choices=['t72', 'rds'])
    ap.add_argument('prog')
    ap.add_argument('--file', action='append', default=[])
    ap.add_argument('--keys', default='')
    ap.add_argument('--rds-first', action='store_true',
                    help='T-72 на квазидиске, где RDS уже была (её RDS.SYS в блоках 180-195 на месте)')
    ap.add_argument('--hold', type=int, default=0,
                    help='держать каждую клавишу N кадров (0 - как робот: 2 кадра)')
    ap.add_argument('--shot', type=int, action='append', default=[])
    ap.add_argument('--clean-c', choices=('empty', 'old'),
                    help='C: размечен заново: первая запись каталога свободна (empty) или занята прежним FM.COM, а OS.COM дальше (old)')
    ap.add_argument('--swp-rds', action='store_true',
                    help='на C: - FM.SWP, созданный под T-72 до RDS: последний блок-четвёрка в 192-195, в памяти RDS')
    ap.add_argument('--drop', action='append', default=[], metavar='ИМЯ', help='убрать файл с C: (место для больших файлов)')
    ap.add_argument('--cedd', help='свой образ C: вместо base/co-t72.edd (как есть, без чистки)')
    ap.add_argument('--badsum', action='append', default=[], metavar='ИМЯ',
                    help='файл на C: - с неверными суммами секторов (как RDS.SYS после RDS)')
    ap.add_argument('--max', type=int, default=0)
    ap.add_argument('--out')
    ap.add_argument('--hdd')
    ap.add_argument('--rom', help='образ T-72 (по умолчанию base/t72/os-t72f.rom; с НЖМД - os-t72hx.rom)')
    ap.add_argument('--combo', metavar='КАРТА', default='',
                    help='канал платы ComboLite (v06x из worktree blit, загрузка из ПЗУ); КАРТА - '
                    'папка с fdd/*.fdd для виртуального дисковода')
    ap.add_argument('--kdimg', default='', metavar='ИМЯ,ИМЯ',
                    help='с --combo: образы квазидисков 10h и 11h в настройке платы')
    ap.add_argument('--blit', action='store_true',
                    help='v06x с блиттером ComboLite (worktree blit): --combolite-vga --combolite-blit, '
                         'картинка VGA - в vga/ каждые 50 кадров')
    ap.add_argument('--vga-every', type=int, default=50, help='с --blit: кадр VGA каждые N кадров')
    ap.add_argument('--mouse', action='append', default=[],
                    help='КАДР:X:Y:КНОПКИ - мышь KTSerg (X 0..511, Y 0..255 снизу, 1 левая, 2 правая); '
                         'v06x из worktree blit')
    ap.add_argument('--v06x-arg', action='append', default=[])
    ap.add_argument('--afdd', help='свой образ дискеты A: вместо base/co-t72.fdd')
    ap.add_argument('--on-a', action='store_true',
                    help='программу и --file - на дискету A:, запуск «A:» и имя (установка FM на C:)')
    ap.add_argument('--on-d', action='store_true',
                    help='второй квазидиск D:: программу и --file - на него, запуск «D:» и имя')
    ap.add_argument('--args', default='', help='хвост команды запуска (параметры программы)')
    ap.add_argument('--d-cmd', action='store_true',
                    help='с --on-d или --on-a: запуск одной командой «D:ИМЯ» или «A:ИМЯ» с C:')
    ap.add_argument('--dump', action='append', default=[],
                    help='КАДР:АДРЕС:ДЛИНА - выгрузить память в dump-КАДР-АДРЕС.bin')
    ap.add_argument('--regs', type=int, action='append', default=[],
                    help='КАДР - записать pc, sp в regs-КАДР.bin')
    ap.add_argument('--phase', help='адрес байта фаз (0x103): печатать кадр каждой смены')
    a = ap.parse_args()

    d = a.out or tempfile.mkdtemp(prefix='fmstand-')
    os.makedirs(os.path.join(d, 'out'), exist_ok=True)
    edd = os.path.join(d, 'e.edd')
    shutil.copy(a.cedd or (rdsbase() if a.os == 'rds' or a.rds_first else os.path.join(BASE, 'co-t72.edd')), edd)
    shutil.copy(a.afdd or os.path.join(BASE, 'co-t72.fdd'), os.path.join(d, 'a.fdd'))
    # SAVEASM.COM - место под рост FM.OVL (на 2026-12-21 338 записей)
    for n in ('CO.SCR', 'RUND.COM', 'MEDIT.COM', 'MEDIT.HLP', 'VDE.COM', 'VDE.QRF',
              'DEMO.PK2', 'ARC2.COM', 'CO.HLP', 'SAVEASM.COM'):
        if a.cedd:
            break
        subprocess.run([sys.executable, KDIMG, 'del', edd, n],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if a.os == 'rds' or a.rds_first:    # RDS.COM занимает 14 КБ: место под большие файлы сценариев
        # и под распаковку RDS.SYS (LONG - 42 КБ; FM.OVL на 2026-12-22 - 346 записей)
        for n in ('KOD.COM', 'HDIR.COM', 'SAVEBAS.COM', 'SAVEDOS.COM', 'SID.COM'):
            subprocess.run([sys.executable, KDIMG, 'del', edd, n],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    name = os.path.splitext(os.path.basename(a.prog))[0].upper()
    afdd = os.path.join(d, 'a.fdd')
    dedd = os.path.join(d, 'd.edd')
    if a.on_d:
        subprocess.run([sys.executable, KDIMG, 'format', dedd], check=True, stdout=subprocess.DEVNULL)
    put = (lambda p, n: subprocess.run([sys.executable, CPMIMG, '--geom', 'fdd', 'put', afdd, p, n],
                                       check=True, stdout=subprocess.DEVNULL)) if a.on_a else \
          (lambda p, n: kd(dedd, 'put', dedd, p, n)) if a.on_d else \
          (lambda p, n: kd(edd, 'put', edd, p, n))
    if a.clean_c:
        junk = os.path.join(d, 'old.tmp')
        open(junk, 'wb').write(b'\xC9' * 3000)
        kd(edd, 'format', edd)
        kd(edd, 'put', edd, junk, 'FM.COM')
        if a.clean_c == 'old':
            kd(edd, 'put', edd, junk, 'OS.COM')
    for n in a.drop:
        kd(edd, 'del', edd, n)
    put(a.prog, name + '.COM')
    for f in a.file:
        n, p = f.split('=', 1)
        if a.on_d and not n.upper().startswith('FM.'):
            kd(edd, 'put', edd, p, n)   # файлы сценария - на C:, как всегда
        else:
            put(p, n)
    if a.args:
        name += ' ' + a.args
    if a.on_a:
        name = ('A:' if a.d_cmd else 'A:\n') + name
    if a.on_d:
        name = ('D:' if a.d_cmd else 'D:\n') + name
    tmp = os.path.join(d, 'sub.tmp')
    if a.os == 't72':
        open(tmp, 'wb').write(sub(name))
        kd(edd, 'put', edd, tmp, 'INITIALC.SUB')
    else:
        open(tmp, 'wb').write(sub(name))
        kd(edd, 'put', edd, tmp, 'AUTOEXEC.BAT')
        open(tmp, 'wb').write(sub('RDS'))
        kd(edd, 'put', edd, tmp, 'INITIALC.SUB')
        kd(edd, 'put', edd, RDS, 'RDS.COM')

    if a.clean_c == 'empty':
        kd(edd, 'del', edd, 'FM.COM')

    if a.swp_rds:
        open(tmp, 'wb').write(bytes(36 * 1024))
        kd(edd, 'put', edd, tmp, 'FM.SWP')
        sys.path.insert(0, os.path.dirname(KDIMG))
        import kdimg
        img = bytearray(open(edd, 'rb').read())
        for _, e, off in kdimg.find_entries(img, 'FM      ', 'SWP'):
            if e[12] == 2:              # состояние (запись 256) - в блок 194
                img[off + 16:off + 20] = bytes([194, 195, 192, 193])
                kdimg.refresh_dir_sector(img, off)
        open(edd, 'wb').write(img)

    if a.badsum:
        sys.path.insert(0, os.path.dirname(KDIMG))
        import kdimg
        img = bytearray(open(edd, 'rb').read())
        for n in a.badsum:
            if n.startswith('DIR'):         # DIR:n - запись n каталога
                r = int(n[4:] or 0)
                img[kdimg.CKS_BASE + r * 2] ^= 0x55
                img[kdimg.CKS_BASE + r * 2 + 1] ^= 0x55
                continue
            n, _, only = n.partition('+')   # ИМЯ+n - только запись n файла
            for _, e, _ in kdimg.find_entries(img, *kdimg.parse_name(n)):
                ex = e[12] * 128
                for j, r in enumerate([b * kdimg.RECS_PER_BLOCK + i for b in e[16:32] if b for i in range(kdimg.RECS_PER_BLOCK)]):
                    if only and ex + j != int(only):
                        continue
                    img[kdimg.CKS_BASE + r * 2] ^= 0x55
                    img[kdimg.CKS_BASE + r * 2 + 1] ^= 0x55
        open(edd, 'wb').write(img)

    keys = {}
    for k in filter(None, a.keys.split(',')):
        f, n = k.split(':', 1)
        keys.setdefault(int(f), []).append(n)
    # Фазы: при каждой смене байта - пара (фаза, кадр) в phases.bin (по 3
    # байта: фаза, кадр младший, старший). print не годится: v06x на выходе
    # падает, и буфер вывода теряется.
    chai = ['global ph = 0', 'global phv = VectorInt()', 'def framefunc(frameno) {']
    if a.phase:
        chai += ['    var p = read_memory(%d, 0)' % int(a.phase, 0),
                 '    if (p != ph) { ph = p; phv.push_back(p); phv.push_back(frameno %% 256); '
                 'phv.push_back(frameno / 256); write_file("%s", phv) }' % os.path.join(d, 'phases.bin')]
    for dmp in a.dump:
        f, ad, ln = dmp.split(':')
        fn = os.path.join(d, 'dump-%s-%s.bin' % (f, ad))
        chai.append('    if (frameno == %d) { var v = VectorInt(); for (var i = 0; i < %d; ++i) '
                    '{ v.push_back(read_memory(%d + i, 0)) } write_file("%s", v) }'
                    % (int(f), int(ln, 0), int(ad, 0), fn))
    for f in a.regs:
        fn = os.path.join(d, 'regs-%d.bin' % f)
        chai.append('    if (frameno == %d) { var v = VectorInt(); var p = read_register("pc"); var q = read_register("sp"); '
                    'v.push_back(p %% 256); v.push_back(p / 256); v.push_back(q %% 256); v.push_back(q / 256); '
                    'for (var i = 0; i < 160; ++i) { v.push_back(read_memory(q + i, 0)) } '
                    'write_file("%s", v) }' % (f, fn))
    for f, ns in sorted(keys.items()):
        if a.hold:
            seq = ', '.join(('"%s", 20' % n) if n[:1] in '\\' else
                            '"\\001%s", %d, "\\002%s", 20' % (n, a.hold, n) for n in ns)
        else:
            seq = ', '.join('"%s", 20' % n for n in ns)
        chai.append('    if (frameno == %d) { keytyper.types([%s]) }' % (f, seq))
    for m in a.mouse:
        f, x, y, b = (int(v, 0) for v in m.split(':'))
        chai.append('    if (frameno == %d) { mouse(%d, %d, %d) }' % (f, x, y, b))
    chai += ['    keytyper.onframe()', '}', 'add_callback("frame", framefunc)']
    open(os.path.join(d, 'k.chai'), 'w').write('\n'.join(chai) + '\n')

    if a.hdd and not a.rom and a.os == 't72':
        a.rom = os.path.join(BASE, 't72', 'os-t72hx.rom')
    mx = a.max or (max(a.shot) + 10 if a.shot else 3000)
    exe = V06X_BLIT if a.blit or a.mouse or a.combo else V06X
    cmd = [exe, '--rom', os.path.abspath(a.rom) if a.rom else ROM, '--fdd', 'a.fdd', '--edd', 'e.edd', '--novideo', '--nosound',
           '--script', ROBOT, '--script', 'k.chai', '--max-frame', str(mx)]
    if a.on_d:
        cmd += ['--edd', 'd.edd']
    if a.hdd:
        cmd += ['--hdd', a.hdd]
    if a.blit:
        os.makedirs(os.path.join(d, 'vga'), exist_ok=True)
        cmd += ['--combolite-vga', '--combolite-blit', '--vga-dump', 'vga', '--vga-dump-every', str(a.vga_every)]
    if a.combo:
        if a.kdimg:
            open(os.path.join(d, 'combolite.settings'), 'w').write(
                ''.join('%s=%s\n' % x for x in zip(('kd1', 'kd2', 'kd_save'), a.kdimg.split(','))))
        cmd += ['--combolite', '--combolite-boot', 'rom', '--combolite-sd', os.path.abspath(a.combo),
                '--combolite-settings', os.path.join(d, 'combolite.settings')]
    cmd += a.v06x_arg
    for s in a.shot:
        cmd += ['--save-frame', str(s)]
    # состояние дисков до прогона - для check.py --fsck (v06x пишет дискету и
    # винчестер на место, квазидиск - в V06X_EDD_SAVE)
    shutil.copy(os.path.join(d, 'a.fdd'), os.path.join(d, 'a.before'))
    if a.hdd:
        shutil.copy(a.hdd, os.path.join(d, 'h.before'))
    open(os.path.join(d, 'cmd'), 'w').write(' '.join(map(shlex.quote, cmd)) + '\n')
    env = dict(os.environ)
    if port0():
        env['DYLD_INSERT_LIBRARIES'] = port0()
    r = subprocess.run(cmd, cwd=d, stdout=open(os.path.join(d, 'log'), 'w'),
                       stderr=subprocess.STDOUT, env=env)
    if r.returncode:
        open(os.path.join(d, 'log'), 'a').write('v06x: код %d\n' % r.returncode)
    for s in a.shot:
        rb = os.path.splitext(os.path.basename(a.rom or ROM))[0]
        p = os.path.join(d, 'out', '%s_%d.png' % (rb, s))
        print(p if os.path.exists(p) else 'нет снимка %d' % s)
    pf = os.path.join(d, 'phases.bin')
    if os.path.exists(pf):
        b = open(pf, 'rb').read()
        prev = None
        for i in range(0, len(b) - 2, 3):
            f = b[i + 1] | b[i + 2] << 8
            print('фаза %d с кадра %d%s' % (b[i], f, '' if prev is None else ' (+%d)' % (f - prev)))
            prev = f
    print('каталог:', d, 'код v06x:', r.returncode)


if __name__ == '__main__':
    main()
