#!/usr/bin/env python3
"""Проверка квазидиска после прогона: файловая система цела, чужие файлы те же.

Образ - как его хранит v06x (V06X_EDD_SAVE, 256 КБ, разметка T-72: tools/kdimg.py).
Проверяется:
  - контрольные суммы записей каталога и всех записей, занятых файлами
    (с неверной суммой БСВВ отдаёт ошибку диска);
  - блок занят двумя записями каталога, блок за краем диска или в каталоге;
  - экстенты файла: нет пропусков, все кроме последнего полные (128 записей),
    у полного - 16 блоков, у неполного - блоков ровно на его записи;
  - имя с непечатными знаками, пользователь больше 15.
Сравнение «до» и «после» (diff) - файлы целиком, по записям: какие исчезли,
появились, поменялись.

    python3 fsck.py после.edd [до.edd]
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'tools'))
import kdimg  # noqa: E402
import cpmimg  # noqa: E402

R, RPB, NB = kdimg.RECORD, kdimg.RECS_PER_BLOCK, kdimg.BLOCKS


def rec_ok(img, r):
    o = kdimg.rec_off(r)
    s = sum(img[o:o + R]) & 0xFF
    c = kdimg.CKS_BASE + r * 2
    return img[c] == s and img[c + 1] == s


def scan(img):
    """-> (файлы {(польз, имя): байты}, ошибки [str])."""
    err = []
    for r in range(kdimg.DIR_BLOCKS * RPB):
        if not rec_ok(img, r):
            err.append('каталог: сумма записи %d неверна' % r)
    ext = {}
    owner = {}
    for i, e, _ in kdimg.dir_entries(img):
        u = e[0]
        if u == 0xE5:
            continue
        nm = bytes(c & 0x7F for c in e[1:12])
        name = '%s.%s' % (nm[:8].decode('latin1').rstrip(), nm[8:].decode('latin1').rstrip())
        if u > 15:
            err.append('запись %d: пользователь %d (%r)' % (i, u, name))
            continue
        if any(c < 0x20 or c > 0x7E for c in nm):
            err.append('запись %d: имя с непечатными знаками %r' % (i, nm))
        xn = ((e[14] & 0x3F) << 5) | (e[12] & 0x1F)
        key = (u, name)
        if xn in ext.setdefault(key, {}):
            err.append('%d:%s: экстент %d дважды' % (u, name, xn))
        ext[key][xn] = (e[15], [b for b in e[16:32]])
        for b in e[16:32]:
            if not b:
                continue
            if b < kdimg.DIR_BLOCKS or b >= NB:
                err.append('%d:%s: блок %d вне области данных' % (u, name, b))
            elif b in owner:
                err.append('блок %d у двух: %s и %d:%s' % (b, owner[b], u, name))
            else:
                owner[b] = '%d:%s' % (u, name)
    files = {}
    for key, xs in ext.items():
        n = max(xs) + 1
        data = bytearray()
        for x in range(n):
            if x not in xs:
                err.append('%d:%s: нет экстента %d' % (key + (x,)))
                continue
            rc, blocks = xs[x]
            if x < n - 1 and rc != 128:
                err.append('%d:%s: экстент %d неполный (%d записей), а он не последний' % (key + (x, rc)))
            nb = sum(1 for b in blocks if b)
            want = (rc + RPB - 1) // RPB
            if nb != want or 0 in blocks[:nb]:
                err.append('%d:%s: экстент %d - блоков %d, а записей %d' % (key + (x, nb, rc)))
            recs = [b * RPB + s for b in blocks if b for s in range(RPB)][:rc]
            for r in recs:
                # RDS.SYS - сама RDS в дорожках 180-195, без сумм (её образ памяти)
                if not rec_ok(img, r) and key[1] != 'RDS.SYS':
                    err.append('%d:%s: сумма записи %d (блок %d) неверна' % (key + (r, r // RPB)))
                data += kdimg.read_rec(img, r)
        files[key] = bytes(data)
    return files, err


def scan_fdd(img, g=None):
    """Дискета (или дискета НЖМД): разметка cpmimg, сумм нет. -> (файлы, ошибки)."""
    g = g or cpmimg.FDD
    err, ext, owner = [], {}, {}
    rpb = g.block // R
    for i, e in cpmimg.live_entries(img, g):
        u = e[0]
        nm = bytes(c & 0x7F for c in e[1:12])
        name = '%s.%s' % (nm[:8].decode('latin1').rstrip(), nm[8:].decode('latin1').rstrip())
        if u > 15:
            err.append('запись %d: пользователь %d (%r)' % (i, u, name))
            continue
        if any(c < 0x20 or c > 0x7E for c in nm):
            err.append('запись %d: имя с непечатными знаками %r' % (i, nm))
        xn = ((e[14] & 0x3F) << 5) | (e[12] & 0x1F)
        key = (u, name)
        if xn in ext.setdefault(key, {}):
            err.append('%d:%s: экстент %d дважды' % (u, name, xn))
        bl = cpmimg.entry_blocks(e, g)
        ext[key][xn] = (e[15], bl)
        for b in bl:
            if b < g.dir_blocks or b >= g.blocks:
                err.append('%d:%s: блок %d вне области данных' % (u, name, b))
            elif b in owner:
                err.append('блок %d у двух: %s и %d:%s' % (b, owner[b], u, name))
            else:
                owner[b] = '%d:%s' % (u, name)
    files = {}
    for key, xs in ext.items():
        n = max(xs) + 1
        data = bytearray()
        for x in range(n):
            if x not in xs:
                err.append('%d:%s: нет экстента %d' % (key + (x,)))
                continue
            rc, bl = xs[x]
            if x < n - 1 and rc != 128:
                err.append('%d:%s: экстент %d неполный (%d записей), а он не последний' % (key + (x, rc)))
            if len(bl) != (rc + rpb - 1) // rpb:
                err.append('%d:%s: экстент %d - блоков %d, а записей %d' % (key + (x, len(bl), rc)))
            raw = b''.join(img[g.blk_off(b):g.blk_off(b) + g.block] for b in bl)
            data += raw[:rc * R]
        files[key] = bytes(data)
    return files, err


def scan_any(path):
    img = load(path)
    if len(img) <= 512 * 1024:
        return scan(img)
    return scan_fdd(img)


def hdd_disks(path):
    """Дискеты образа винчестера: [(номер, образ дискеты)]."""
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools'))
    import mkhdd
    img = load(path)
    out = []
    for n in range(1, mkhdd.read_count(img) + 1):
        o = mkhdd.data_lba(n) * 512
        out.append((n, img[o:o + cpmimg.HDD.size]))
    return out


def diff(before, after):
    out = []
    for k in sorted(set(before) | set(after)):
        a, b = before.get(k), after.get(k)
        n = '%d:%s' % k
        if a is None:
            out.append(('new', n, '%s: новый, %d записей' % (n, len(b) // R)))
        elif b is None:
            out.append(('gone', n, '%s: исчез' % n))
        elif a != b:
            first = next(i for i in range(min(len(a), len(b)) + 1)
                         if i >= len(a) or i >= len(b) or a[i] != b[i])
            out.append(('changed', n, '%s: другой (было %d записей, стало %d, первое отличие - байт %d)'
                        % (n, len(a) // R, len(b) // R, first)))
    return out


def load(path):
    return bytearray(open(path, 'rb').read())


if __name__ == '__main__':
    fa, ea = scan_any(sys.argv[1])
    for e in ea:
        print('ОШИБКА', e)
    if len(sys.argv) > 2:
        fb, eb = scan_any(sys.argv[2])
        for _, _, t in diff(fb, fa):
            print(t)
    print('файлов %d, ошибок %d' % (len(fa), len(ea)))
