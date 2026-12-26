#!/usr/bin/env python3
"""Загрузка сборок выпуска: с дискеты, винта и квазидиска, с винтом и без.

    python3 stand/boots.py КАТАЛОГ_ВЫПУСКА [сборка ...]

Каждый случай - включение Вектора с загрузочным ПЗУ; «ДА», если FM поднялся сам.
Если в системе сборки нет драйвера диска (NODRV) или так устроена сама система (OSWAY),
случай пропускается.
Случаи «установленный КД» берут C:, который только что записала установка.
"""
import os, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor as T

FM = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), '')
sys.path[:0] = [FM + 'stand', FM + 'tools']
import mkhdd
import scrtext

V = os.path.expanduser(os.environ.get('V06X', '~/src/vector06c-co-t72/tools/vector06sdl/.worktrees/blit/build/v06x'))
B26 = os.path.expanduser(os.environ.get('BOOT26', '~/work/bootrom/BOOTROM/BOOT26.epr'))
SEC = 512
NODRV = {('t72f', 'винт'), ('t72h', 'дискета'), ('t72k', 'винт'), ('t72k', 'дискета')}

# Так устроены сами системы: с винтом A: - его дискета 0001, автозапуск с НГМД
# не находится; RDS без НГМД и НЖМД спрашивает «ДИСК НЕ ГОТОВ». FM не ждём.
OSWAY = {(b, w) for b in ('t72hx', 'rds') for w in ('дискета, с винтом', 'дискета, старый винт, BOOT26')} | {
    ('rds', w) for w in ('КД, ничего', 'КД, ничего, старое ПЗУ', 'установленный КД, ничего')}


def py(*a):
    return subprocess.run([sys.executable, *a], capture_output=True, text=True).stdout


def hdd(p,fdd=None):
    img=bytearray(b'\xE5'*(mkhdd.total_sectors(5)*SEC)); img[mkhdd.COUNT:mkhdd.COUNT+2]=b'\5\0'
    if fdd:
        d=open(fdd,'rb').read(); img[mkhdd.HEAD*SEC:mkhdd.HEAD*SEC+len(d)]=d
    open(p,'wb').write(img)
#  имя: (дискета, винт, квазидиск, ПЗУ)
W={'дискета, BOOT26':('rel',None,'blank',B26),'дискета, старый винт, BOOT26':('rel','data','blank',B26),
   'дискета, без винта':('rel',None,'blank',None),'дискета, с винтом':('rel','data','blank',None),
   'винт':(None,'rel','blank',B26),'винт, пустая дискета':('blank','rel','blank',B26),
   'КД, ничего':(None,None,'rel',B26),'КД, дискета':('blank',None,'rel',B26),'КД, с винтом':(None,'data','rel',B26),
   'установленный КД, ничего':(None,None,'inst',B26),'установленный КД, винт':(None,'data','inst',B26),'установленный КД, дискета+винт':('rel','data','inst',B26),
   'КД, ничего, старое ПЗУ':(None,None,'rel',None)}
def nodrv(b, w):
    return (b, w.split(',')[0]) in NODRV or (b, w) in OSWAY
def job(a):
    b,w=a; f,h,k,rom=W[w]; d=B+b+'-'+str(list(W).index(w)); shutil.rmtree(d,ignore_errors=True); os.makedirs(d+'/out')
    fr=2600 if f!='rel' and h!='rel' else 3400; c=[V,'--novideo','--nosound','--autostart','--max-frame',str(fr+10),'--save-frame',str(fr)]
    if rom: c+=['--bootrom',rom]
    if f: shutil.copy(REL+'fm-%s.fdd'%b if f=='rel' else B+'blank.fdd',d+'/a.fdd'); c+=['--fdd','a.fdd']
    if h:
        if h=='rel': hdd(d+'/h.hdd',REL+'fm-%s.fdd'%b)
        else: shutil.copy(B+'data.hdd',d+'/h.hdd')
        c+=['--hdd','h.hdd']
    shutil.copy(REL+'fm-%s.edd'%b if k=='rel' else INST%b if k=='inst' else B+'blank.edd',d+'/e.edd'); c+=['--edd','e.edd']
    r=subprocess.run(c,cwd=d,env=dict(os.environ,V06X_EDD_SAVE=d+'/saved.edd'),capture_output=True,text=True); open(d+'/log','w').write(r.stdout+r.stderr)
    p=[x for x in os.listdir(d+'/out')]; 
    if not p: return b,w,False,'нет снимка',d
    p=d+'/out/'+p[0]
    t=scrtext.screen(p,FM+'out/FM.COM')[0]
    ok=t[1].count('═')>60
    l=[x.split()[2]+x.split()[3] for x in py(FM+'tools/kdimg.py','list',d+'/saved.edd').splitlines()]
    return b,w,ok,(t[0].strip() if ok else ' '.join(l)[:80]) + ('; первая '+l[0] if l else ''),p
if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    REL = os.path.join(os.path.abspath(sys.argv[1]), '')
    bs = sys.argv[2:] or ['t72f', 't72h', 't72hx', 't72k', 'rds']
    B = tempfile.mkdtemp(prefix='fmboots') + '/'
    INST = B + 'inst-%s.edd'
    py(FM + 'tools/kdimg.py', 'format', B + 'blank.edd')
    py(FM + 'tools/cpmimg.py', '--geom', 'fdd', 'create', B + 'blank.fdd')
    hdd(B + 'data.hdd')
    al = [(b, w) for b in bs for w in W if not nodrv(b, w)
          and not (b == 't72k' and W[w][2] == 'inst')]   # t72k ставить неоткуда
    first = [x for x in al if W[x[1]][2] != 'inst']
    bad = 0
    with T(int(os.environ.get('J', '8'))) as e:
        for part in (first, [x for x in al if x not in first]):
            for r in e.map(job, part):
                bad += not r[2]
                print(r[0].ljust(6), r[1].ljust(32), 'ДА' if r[2] else 'НЕТ ' + r[4], flush=True)
                if r[2] and W[r[1]][2] == 'blank':
                    shutil.copy(os.path.dirname(os.path.dirname(r[4])) + '/saved.edd', INST % r[0])
    print('всего %d, нет: %d' % (len(al), bad))
    if not bad:
        shutil.rmtree(B)
    sys.exit(bool(bad))
