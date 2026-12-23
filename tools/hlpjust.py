#!/usr/bin/env python3
"""Справка FM: абзацы - по ширине 78 с выравниванием по обоим краям.

Абзац начинается строкой с отступом 5 или 8 (или строкой с колонки 0 после
короткой строки), продолжается строками с колонки 0. Абзац из одной строки -
как есть. Пробелы внутри кавычек не растягиваются (там команды).
Одиночное «-» не начинает строку: оно приклеено к слову перед ним.
Последняя строка абзаца - влево. Как есть остаются: пустые строки, строки с
другим отступом (заголовки, таблицы параметров), строки с тремя пробелами
подряд внутри (таблица клавиш), строки после короткой (примеры меню).

  python3 tools/hlpjust.py doc/FM.HLP.txt      - выровненный текст на stdout
"""
import re
import sys

WIDTH = 78
NBSP = '\u00a0'
SHORT = 50          # строка короче - её конец ставил автор, а не перенос


def indent(s):
    return len(s) - len(s.lstrip(' '))


def verbatim(s):
    if not s.strip():
        return True
    if indent(s) not in (0, 5, 8):
        return True
    return re.search(r'\S {3,}\S', s) is not None


def paragraphs(lines):
    """Куски: ('v', строка) - как есть, ('p', отступ, слова) - абзац."""
    out, cur, prev = [], None, None
    for s in lines:
        s = s.rstrip()
        if verbatim(s):
            cur = None
            out.append(('v', s))
        else:
            joins = cur is not None and indent(s) == 0 and len(prev) >= SHORT
            if joins:
                cur[2].extend(s.split())
                cur[3] = None
            else:
                cur = ['p', indent(s), s.split(), s]
                out.append(cur)
        prev = s
    return out


def justify(words, width, line_no):
    """Слова - строкой ровно width (пробелы раздаются по очереди слева и
    справа, чтобы не было «рек»)."""
    words = [x for w in words for x in w.split(NBSP)]   # «слово -» тянется тоже
    if len(words) == 1:
        return words[0]
    q, ok = 0, []                       # промежутки вне кавычек
    for i, w in enumerate(words[:-1]):
        q += w.count('"')
        if q % 2 == 0:
            ok.append(i)
    if not ok:
        return ' '.join(words)
    extra = width - sum(map(len, words)) - (len(words) - 1)
    base, rest = divmod(extra, len(ok))
    # лишние пробелы - вразброс по всей строке, а не кучей с одного края
    wide = [ok[int((k + 0.5) * len(ok) / rest)] for k in range(rest)] if rest else []
    s = words[0]
    for i, w in enumerate(words[1:]):
        s += ' ' * (1 + (base + (i in wide) if i in ok else 0)) + w
    return s


def fill(ind, words, width=WIDTH):
    glued = []
    for w in words:                     # «слово -» - одно слово
        if w == '-' and glued:
            glued[-1] += NBSP + w
        else:
            glued.append(w)
    words = glued
    lines, line, n = [], [], 0
    first = True
    for w in words:
        room = width - (ind if first else 0)
        if line and n + 1 + len(w) > room:
            lines.append((first, line))
            first = False
            line, n = [w], len(w)
        else:
            n += (1 if line else 0) + len(w)
            line.append(w)
    lines.append((first, line))
    out = []
    for k, (f, ws) in enumerate(lines):
        pad = ' ' * ind if f else ''
        room = width - len(pad)
        if k == len(lines) - 1:
            out.append(pad + ' '.join(ws))
        else:
            out.append(pad + justify(ws, room, k))
    return [x.replace(NBSP, ' ') for x in out]


def run(text):
    out = []
    for p in paragraphs(text.split('\n')):
        if p[0] == 'v':
            out.append(p[1])
        elif p[3] is not None:
            out.append(p[3])
        else:
            out.extend(fill(p[1], p[2]))
    return '\n'.join(out)


if __name__ == '__main__':
    sys.stdout.write(run(open(sys.argv[1], encoding='utf-8').read()))
