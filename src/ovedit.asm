; Накладка M_EDIT: встроенный редактор текста («4», своё у FM).
;
; Текст - буфер с разрывом в рабочем буфере W0..W1 (10 КБ, за ним - копия
; экрана): до курсора - [W0, egs), после - [ege, W1). Что не влезло - в FM.EDT на доме FM
; (пользователь 0, произвольный доступ), кусками по 2 КБ в ячейках (ячейка k
; - записи 16k..16k+15): начало текста - стопка elsl (eln кусков, по
; порядку), продолжение за окном - стопка eusl (eun, в обратном порядке).
; Ячейка подкачанного куска свободна снова (esl): усечь файл CP/M не умеет, а
; так FM.EDT не длиннее текста. Дальше - непрочитанный хвост исходного файла
; (с записи esrec).
; Кусок, который совпадает с исходным файлом, в FM.EDT не пишется: в стопке -
; 0FFh и место в исходном (3 байта). Совпадение - по областям правок (ivl):
; между ними текст - исходный со своим сдвигом. Так ↖/СТР по нетронутому
; тексту только читают исходный, а без правок до окна (после) - и не читают.
; ebal держит по обе стороны курсора до KEEP байт и разрыв не меньше 1 КБ.
; Исходный файл до записи не трогается: F2 пишет ИМЯ.$$$, стирает старый и
; переименовывает новый. Конец текста - первый 1Ah или конец файла.
; Перевод строки - 0Ah (0Dh перед ним не виден и стирается вместе с ним).

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  eedit              ; 0

ROWD    EQU  23
        INCLUDE ovui.inc

elb     EQU  HSHD+80            ; строка на вывод, 81 байт: до esh свободно 96
esh     EQU  WBUFEND-ERW*80     ; копия экрана - в конце рабочего буфера
W0      EQU  WBUF
W1      EQU  ESCR               ; за буфером - модуль M_ESCR, затем копия экрана
ERW     EQU  22                 ; строк текста на экране: 1..22
CHK     EQU  2048               ; кусок обмена с FM.EDT
KEEP    EQU  2048               ; столько держать по сторонам курсора: окно
                                ; не меньше 2*(KEEP+CHK) + 1 КБ, иначе ebal
                                ; гоняет кусок туда-обратно
NSLOT   EQU  64                 ; ячеек FM.EDT (128 КБ)
NI      EQU  8                  ; областей правок

eedit:  XRA  A                  ; не из hex
        STA  HXA
        STA  esbad              ; накладка могла остаться в окне с прошлого раза
eed2:   MVI  A,M_ESCR           ; сдвиг строк - модуль в хвосте буфера
        CALL OVLOAD
        JNZ  OVBAD              ; копии шапки и экрана - заново в ezall
        CALL CURREC             ; файл под курсором; строка пользователя - нет
        RZ
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        RM
        PUSH H                  ; признаки - как есть (вернуть после записи)
        LXI  D,eattr
        MVI  B,8
        CALL ecpy
        INX  H
        MVI  B,3
        CALL ecpy
        POP  H
        LXI  D,esf+1            ; ФУБ: имя без признаков
        MVI  B,8
        CALL ecpy7
        INX  H
        MVI  B,3
        CALL ecpy7
        LXI  H,esf+12
        MVI  B,24
        CALL ezero
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M                ; диск
        INR  A
        STA  esf
        INX  H
        MOV  E,M                ; пользователь
        MVI  C,32
        CALL BDOS
        LDA  eattr+8            ; только для чтения - не правим
        ORA  A
        LXI  H,mro
        JM   emsgx
        MVI  C,15
        CALL ebsf
        CPI  0FFh
        RZ
        CALL essz0
        LDA  HOME               ; FM.EDT - дом FM, пользователь 0, заново
        STA  eef
        LXI  H,tedt
        LXI  D,eef+1
        MVI  B,11
        CALL ecpy
        LXI  H,eef+12
        MVI  B,24
        CALL ezero
        CALL USER0
        MVI  C,19
        CALL ebef
        MVI  C,22
        CALL ebef
        CALL USERBK
        INR  A
        LXI  H,mdir
        JZ   emsgx
        LXI  H,W0
        SHLD egs
        LXI  H,W1
        SHLD ege
        LXI  H,esl              ; ячейки FM.EDT - свободны
        MVI  B,NSLOT
        CALL ezero
        LXI  H,dhi              ; правок нет: dhi = edd = 0, dlo = FFFFFFh;
        MVI  B,10               ; eslf = eldel = 0
        CALL ezero
        XRA  A
        STA  icnt
        MVI  A,0FFh
        STA  dlo
        STA  dlo+1
        STA  dlo+2
        LXI  H,0
        SHLD esrec
        SHLD ehoff
        SHLD ewant
        INX  H
        SHLD elnum
        XRA  A
        STA  eln
        STA  eun
        STA  eseof
        STA  emod
        STA  ecrow
        STA  emsgf
        MVI  A,2
        STA  erd
        MVI  A,1
        STA  ewset
        CALL emkhd
        CALL ezall
        LDA  HXA                ; из hex - курсор на его место
        ORA  A
        CNZ  ejump

; ==== главный цикл ==================================================================
eloop:  CALL ebal
        CALL eccol
        LDA  ewset              ; сдвиг по строке - колонка запоминается
        ORA  A
        JZ   el1
        LHLD ecol
        SHLD ewant
el1:    CALL edraw
        XRA  A
        STA  ehxf
        INR  A
        STA  erd
        STA  ewset
        MVI  A,4                ; мышь: левая - курсор в клетку щелчка (по
                                ; подписи - её клавиша), правая -
        CALL GETKM              ; ничего, колесо - стрелки
        CPI  0FEh               ; щелчок по подписи - её клавиша
        CZ   ebar
        LXI  H,eloop
        PUSH H
        CPI  0FEh
        JZ   kclick
        CPI  1Bh
        JZ   kesc
        CPI  08h
        JZ   kleft
        CPI  18h
        JZ   kright
        CPI  19h
        JZ   kup
        CPI  1Ah
        JZ   kdown
        CPI  00h
        JZ   kpgu
        CPI  03h
        JZ   kpgd
        CPI  01h
        JZ   esave
        CPI  02h
        JZ   kdell
        CPI  04h
        JZ   khex
        CPI  07h                ; СС+ЗБ (и УС+G) - знак под курсором
        JZ   kdel
        CPI  0Ch
        JZ   kbof
        CPI  1Fh
        JZ   keof
        CPI  0Ah
        JZ   kpsl
        CPI  0Dh
        JZ   kenter
        CPI  7Fh
        JZ   kbs
        CPI  5Fh                ; СС+ЗБ у T-72 - «_» (5Fh)
        JZ   kus
        CPI  09h
        JZ   eins
        CPI  ' '
        RC
        JMP  eins

; ==== клавиши =======================================================================
; F5 - hex (своё у FM). Правки: Y - записать, N - выбросить (hex - на файле
; с диска), АР2 - остаёмся. Место курсора в файле (eln*CHK + egs-W0) - в
; HXA+1, hex откроет файл на нём.
khex:   LDA  emod
        ORA  A
        JZ   khx1
        LXI  H,mhsav
        CALL emsg
        CALL oyn                ; A - клавиша, Z - Y
        PUSH PSW
        MVI  A,1
        STA  emsgf
        POP  PSW
        JZ   khx1
        CPI  1Bh
        RZ
        XRA  A
        STA  emod
khx1:   CALL eblen
        CALL tpos
        LXI  H,ta
        LXI  D,HXA+1
        MVI  B,3
        CALL ecpy
        MVI  A,1
        STA  ehxf
        LDA  emod
        ORA  A
        JNZ  esave              ; записалась - выход (eexit), нет - остаёмся
        POP  H                  ; мимо eloop
        JMP  eexit
; Из hex: курсор - на место HXA+1, пересылками, как СТР (по окну за раз).
; Строка курсора на экране - не ниже середины.
ejump:  CALL ebal
        CALL eblen
        CALL tpos
        LXI  H,HXA+1
        CALL ecptb
        LXI  H,tb
        LXI  D,ta
        CALL n3sub              ; tb = место - курсор
        JC   ej9
        CALL ealen              ; столько, сколько в окне за разрывом
        LDA  tb+2
        ORA  A
        JNZ  ej2
        XCHG
        LHLD tb
        CALL ecmp
        JC   ej2
        XCHG
ej2:    MOV  A,H
        ORA  L
        JZ   ej9
        CALL emvf
        JMP  ejump
ej9:    LHLD elnum
        DCX  H
        MOV  A,H
        ORA  A
        MVI  A,ERW/2
        JNZ  ej8
        CMP  L
        JC   ej8
        MOV  A,L
ej8:    STA  ecrow
        RET
; Щелчок левой: курсор - в клетку под указателем (за концом строки - в конец,
; ниже текста - на последнюю строку). Прежнюю клетку курсора - обычным знаком,
; строку курсора edraw выведет сама (erd = 1).
kclick: LXI  H,MSHIT
        MOV  A,M
        ORA  A
        MVI  A,0FEh             ; «Ч» с клавиатуры
        JZ   eins
        MVI  M,0
        LHLD MSCELL             ; L - колонка, H - строка экрана
        MOV  A,H
        DCR  A                  ; текст - строки экрана 1..ERW
        CPI  ERW
        RNC
        MOV  B,A
        MOV  C,L
        PUSH B
        CALL ecpos
        LXI  H,ecch
        MVI  A,R_NORM
        CALL SC_PUTS
        POP  B
        LHLD ehoff
        MOV  E,C
        MVI  D,0
        DAD  D
        SHLD ewant
kc1:    LDA  ecrow
        CMP  B
        JZ   kc3
        PUSH B
        JNC  kc2
        CALL kdn1
        POP  B
        JC   kc3
        LXI  H,ecrow
        INR  M
        JMP  kc1
kc2:    CALL kup1
        POP  B
        JC   kc3
        LXI  H,ecrow
        DCR  M
        JMP  kc1
kc3:    CALL ghome
        CALL gtocol
        MVI  A,1
        STA  erd
        RET

kleft:  CALL gleft
        RC
        CPI  0Ah
        RNZ
        CALL pprev              ; через перевод строки - и 0Dh перед ним
        CPI  0Dh
        CZ   gleft
        JMP  crup

kright: CALL gright
        RC
        CPI  0Dh
        JNZ  kr1
        CALL pnext
        CPI  0Ah
        RNZ
        CALL gright
kr1:    CPI  0Ah
        RNZ
        JMP  crdn

kup:    XRA  A
        STA  ewset
        CALL kup1
        RC
        LDA  ecrow              ; курсор наверху - экран вниз на строку
        ORA  A
        MVI  B,2
        MVI  C,0
        JZ   esmrk2
        DCR  A                  ; иначе - только две строки: новая и прежняя
        STA  ecrow
epair3: STA  epair
        MVI  A,3
        STA  erd
        RET
esmrk2: CALL esmark             ; экран вниз: заново - строки 0 и 1
        XRA  A
epair4: STA  epair
        MVI  A,4
        STA  erd
        RET
crup:   LDA  ecrow              ; строка курсора на экране - выше
        ORA  A
        JZ   crx
        DCR  A
        STA  ecrow
crx:    MVI  A,2
        STA  erd
        RET

kdown:  XRA  A
        STA  ewset
        CALL kdn1
        RC
        LDA  ecrow              ; курсор внизу - экран вверх на строку
        CPI  ERW-1
        MVI  B,1
        MVI  C,0
        JZ   esmrk1
        INR  A                  ; иначе - только две строки: прежняя и новая
        STA  ecrow
        DCR  A
        JMP  epair3
esmrk1: CALL esmark             ; экран вверх: заново - строки 20 и 21
        MVI  A,ERW-2
        JMP  epair4
crdn:   LDA  ecrow
        CPI  ERW-1
        JNC  crx
        INR  A
        STA  ecrow
        JMP  crx

kpgu:   XRA  A
        STA  ewset
        MVI  B,ERW-1
kpu1:   PUSH B
        CALL kup1
        POP  B
        JC   crx
        DCR  B
        JNZ  kpu1
        JMP  crx

kpgd:   XRA  A
        STA  ewset
        MVI  B,ERW-1
kpd1:   PUSH B
        CALL kdn1
        POP  B
        JC   crx
        DCR  B
        JNZ  kpd1
        JMP  crx

; ↖ - начало текста, СТР - конец: текст окна переносится через разрыв
; одной пересылкой (по знаку - секунды на 27 КБ), номер строки - по счёту
; 0Ah. Где правок нет, kbv/kev ставят ссылки на исходный, не читая его; номер
; строки тогда - 1 или 0Ah исходного (счёт rfs) и правок (eldel) плюс 1.
kbof:   CALL eblen
        MOV  A,H
        ORA  L
        JZ   kbf1
        MOV  B,H
        MOV  C,L
        PUSH B
        LXI  H,W0
        CALL ecnlf
        LHLD elnum
        CALL esub
        SHLD elnum
        POP  B
        PUSH B
        LHLD ege
        XCHG
        LHLD egs
        CALL emvup
        POP  D
        LHLD ege
        CALL esub
        SHLD ege
        LXI  H,W0
        SHLD egs
kbf1:   LDA  eln
        ORA  A
        JZ   kbf2
        CALL kbv
        JNC  kbf2
        CALL ebal
        CALL eblen
        MOV  A,H
        ORA  L
        JNZ  kbof
kbf2:   XRA  A
        STA  ecrow
        JMP  crx
keof:   CALL ealen
        MOV  A,H
        ORA  L
        CNZ  emvf
        CALL emore
        JZ   kef2
        CALL kev
        JNC  kef2
        CALL ebal
        CALL ealen
        MOV  A,H
        ORA  L
        JNZ  keof
kef2:   MVI  A,ERW-1
        STA  ecrow
        JMP  crx
; HL байт после разрыва - перед ним, одной пересылкой; номер строки - по 0Ah.
emvf:   MOV  B,H
        MOV  C,L
        PUSH B
        LHLD ege
        CALL ecnlf
        LHLD elnum
        DAD  D
        SHLD elnum
        POP  B
        PUSH B
        LHLD egs
        XCHG
        LHLD ege
        CALL emvdn
        POP  D
        LHLD egs
        DAD  D
        SHLD egs
        LHLD ege
        DAD  D
        SHLD ege
        RET
; ↖ без пересылок: до конца окна правок нет. Окно - с конца целыми кусками
; в верхнюю стопку, остальное - ссылками туда же, в окно - начало исходного.
; Вход: текст окна - весь после разрыва. CY - нельзя.
kbv:    CALL ealen              ; ta = P + r, r = длина окна mod CHK
        MOV  A,H
        ANI  7
        MOV  H,A
        CALL tpos
        LXI  H,dlo
        LXI  D,ta
        CALL n3cmp
        RC
        CALL ealen              ; кусков: eun + окна + ta/CHK - не больше NSLOT
        MOV  A,H
        RRC
        RRC
        RRC
        ANI  1Fh
        MOV  B,A
        CALL tch
        RC
        ADD  B
        MOV  B,A
        LDA  eun
        ADD  B
        CPI  NSLOT+1
        CMC
        RC
        LXI  H,W1-CHK
        SHLD eptr
kv1:    LHLD ege
        XCHG
        LHLD eptr
        CALL ecmp
        JC   kv2
        CALL esub
        CALL tpos
        LHLD eptr
        XCHG
        LDA  eun
        MOV  C,A
        LXI  H,eusl
        CALL epush
        JC   kvf
        LXI  H,eun
        INR  M
        LHLD eptr
        LXI  D,-CHK
        DAD  D
        SHLD eptr
        JMP  kv1
kvf:    CALL kv3
        POP  H                  ; мимо kbof
        CALL crx
        JMP  ebf
kv2:    CALL kv3
        LXI  H,1
        SHLD elnum
        CALL ealen              ; X = P + r; до него - исходный, стопка не нужна
        CALL tpos
        LXI  H,elsl
        LDA  eln
        CALL efree
        XRA  A
        STA  eln
kv4:    LDA  ta+2               ; X >= CHK: [X-CHK, X) - ссылкой
        ORA  A
        JNZ  kv5
        LDA  ta+1
        CPI  CHK/256
        JC   kv6
kv5:    LDA  ta+1
        SUI  CHK/256
        STA  ta+1
        LDA  ta+2
        SBI  0
        STA  ta+2
        LDA  eun
        MOV  C,A
        LXI  H,eusl
        CALL epush
        LXI  H,eun
        INR  M
        JMP  kv4
kv6:    LHLD ta                 ; окно - [0, X) исходного
        MOV  B,H
        MOV  C,L
        XCHG
        LXI  H,W1
        CALL esub
        SHLD ege
        XCHG
        LXI  H,W0
        SHLD egs
        LXI  H,tb
        MVI  M,0
        INX  H
        MVI  M,0
        INX  H
        MVI  M,0
        LXI  H,tb
        CALL esgetn
        ORA  A
        RET
; Сдвиг строк текста на одну, f = C: B = 1 - вверх (f..20 <- f+1..21),
; 2 - вниз (f+1..21 <- f..20). Делает edf перед выводом.
esmark: MOV  A,B
        STA  escd
        MOV  A,C
        STA  escf
        RET
; Копия экрана (esh) сдвигается так же, как экран, поэтому заново
; выводятся только изменившиеся строки. Экран сдвигает модуль M_ESCR.
escroll: LXI H,escd
        MOV  A,M
        MVI  M,0
        ORA  A
        RZ
        STA  esdir
        LDA  escf
        MOV  C,A
        MVI  A,ERW-1
        SUB  C
        RZ
        RC
        MOV  B,A                ; n = 21-f строк
        PUSH B
        CALL m80
        SHLD escn
        LDA  esdir
        CPI  1
        JNZ  sq2
        LDA  escf               ; копия: [esh+80(f+1), +80n) -> на 80 выше
        INR  A
        CALL m80
        LXI  D,esh
        DAD  D
        PUSH H
        LXI  D,-80
        DAD  D
        XCHG
        LHLD escn
        MOV  B,H
        MOV  C,L
        POP  H
        CALL emvdn
        JMP  sq3
sq2:    LHLD escn               ; копия: строки f..20 -> f+1..21, с конца
        MOV  B,H
        MOV  C,L
        LXI  H,esh+80*(ERW-1)
        LXI  D,esh+80*ERW
        CALL emvup
sq3:    POP  B
        LDA  esdir
        JMP  ESCR
; HL = A * 80.
m80:    MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        MOV  D,H
        MOV  E,L
        DAD  H
        DAD  H
        DAD  D
        RET

; Остаток окна [ege, eptr+CHK) - к W1.
kv3:    LHLD eptr
        LXI  D,CHK
        DAD  D
        PUSH H
        XCHG
        LHLD ege
        XCHG
        CALL esub
        MOV  B,H
        MOV  C,L
        POP  H
        PUSH H
        LXI  D,W1
        CALL emvup
        POP  D
        LXI  H,W1
        CALL esub
        XCHG
        LHLD ege
        DAD  D
        SHLD ege
        RET
; СТР без пересылок: исходный прочитан до конца, за окном правок нет. Окно -
; с начала целыми кусками в нижнюю стопку, дальше - ссылки, в окно - хвост
; исходного. Вход: текст окна - весь до разрыва. CY - нельзя.
kev:    LDA  eseof
        ORA  A
        STC
        RZ
        CALL eblen              ; ta = P' = P + длина окна без остатка
        MOV  A,H
        ANI  0F8h
        MOV  H,A
        MVI  L,0
        CALL tpos
        LXI  H,ta
        LXI  D,dhi
        CALL n3cmp
        RC
        LXI  H,esend            ; eend = конец текста = esend + edd
        LXI  D,eend
        MVI  B,3
        CALL ecpy
        LXI  H,eend
        LXI  D,edd
        CALL n3add
        LXI  H,eend             ; кусков: eln + окна + (eend - P')/CHK
        CALL ecptc
        LXI  H,tc
        LXI  D,ta
        CALL n3sub
        LXI  H,tc
        LXI  D,ta
        MVI  B,3
        CALL ecpy
        CALL tch
        RC
        MOV  B,A
        CALL eblen
        MOV  A,H
        RRC
        RRC
        RRC
        ANI  1Fh
        ADD  B
        MOV  B,A
        LDA  eln
        ADD  B
        CPI  NSLOT+1
        CMC
        RC
        LXI  H,W0
        SHLD eptr
kw1:    LHLD eptr
        LXI  D,CHK
        DAD  D
        XCHG
        LHLD egs
        CALL ecmp
        JC   kw2
        LXI  H,0
        CALL tpos
        LHLD eptr
        XCHG
        LDA  eln
        MOV  C,A
        LXI  H,elsl
        CALL epush
        JC   kwf
        LXI  H,eln
        INR  M
        LHLD eptr
        LXI  D,CHK
        DAD  D
        SHLD eptr
        JMP  kw1
kwf:    LHLD eptr               ; остаток [eptr, egs) - к W0
        XCHG
        LHLD egs
        CALL esub
        MOV  B,H
        MOV  C,L
        PUSH B
        LHLD eptr
        LXI  D,W0
        CALL emvdn
        POP  D
        LXI  H,W0
        DAD  D
        SHLD egs
        POP  H                  ; мимо keof
        CALL crx
        JMP  ebf
kw2:    LHLD eslf               ; строка - 0Ah исходного и правок плюс 1
        XCHG
        LHLD eldel
        DAD  D
        INX  H
        SHLD elnum
        LXI  H,eusl             ; дальше - исходный: верхняя стопка не нужна
        LDA  eun
        CALL efree
        XRA  A
        STA  eun
kw4:    LXI  H,0                ; X = eln*CHK; X + CHK <= eend - ссылкой
        CALL tpos
        LXI  H,ta
        CALL ecptb
        LXI  H,tb+1
        MOV  A,M
        ADI  CHK/256
        MOV  M,A
        INX  H
        MOV  A,M
        ACI  0
        MOV  M,A
        LXI  H,eend
        LXI  D,tb
        CALL n3cmp
        JC   kw5
        LDA  eln
        MOV  C,A
        LXI  H,elsl
        CALL epush
        LXI  H,eln
        INR  M
        JMP  kw4
kw5:    LXI  H,eend             ; окно - [X, eend) исходного с X - edd
        CALL ecptc
        LXI  H,tc
        LXI  D,ta
        CALL n3sub
        LXI  H,ta
        CALL ecptb
        LXI  H,tb
        LXI  D,edd
        CALL n3sub
        LHLD tc
        MOV  B,H
        MOV  C,L
        PUSH B
        LXI  H,tb
        LXI  D,W0
        CALL esgetn
        POP  D
        LXI  H,W0
        DAD  D
        SHLD egs
        LXI  H,W1
        SHLD ege
        ORA  A
        RET
; A = ta / CHK; CY - больше 255.
tch:    LDA  ta+2
        CPI  8
        CMC
        RC
        RRC
        RRC
        RRC
        MOV  C,A
        LDA  ta+1
        RRC
        RRC
        RRC
        ANI  1Fh
        ORA  C
        RET
; Ячейки FM.EDT A кусков стопки HL - свободны.
efree:  ORA  A
        RZ
        MOV  B,A
ef1:    MOV  A,M
        CPI  0FFh
        JZ   ef2
        PUSH H
        MOV  E,A
        MVI  D,0
        LXI  H,esl
        DAD  D
        MVI  M,0
        POP  H
ef2:    INX  H
        DCR  B
        JNZ  ef1
        RET

; DE = число 0Ah в BC байтах с HL.
ecnlf:  LXI  D,0
ecf1:   MOV  A,B
        ORA  C
        RZ
        MOV  A,M
        CPI  0Ah
        JNZ  ecf2
        INX  D
ecf2:   INX  H
        DCX  B
        JMP  ecf1

; ПС: в начале строки - в конец, иначе - в начало.
kpsl:   CALL ebof
        JZ   gend
        CALL pprev
        CPI  0Ah
        JZ   gend
        JMP  ghome

kenter: MVI  A,0Dh
        CALL eins
        RC
        MVI  A,0Ah
        CALL eins
        RC
        LHLD elnum
        INX  H
        SHLD elnum
        LDA  ecrow              ; строки ниже курсора - вниз; курсор внизу -
        CPI  ERW-1              ; весь экран вверх
        MVI  B,1
        MVI  C,0
        JZ   ken1
        INR  A
        MOV  C,A
        MVI  B,2
ken1:   CALL esmark
        JMP  crdn

; ЗБ: знак перед курсором (перевод строки - вместе с 0Dh).
kus:    IN   01h                ; «_» с СС - знак под курсором, без - знак
        ANI  20h
        JZ   kdel
        MVI  A,5Fh
        JMP  eins
kbs:    IN   01h                ; ЗБ с СС - знак под курсором
        ANI  20h
        JZ   kdel
        CALL ebof
        RZ
        LHLD egs
        DCX  H
        SHLD egs
        MOV  A,M
        CALL ddel
        MOV  B,M
        MVI  A,1
        STA  emod
        MOV  A,B
        CPI  0Ah
        RNZ
        LHLD elnum
        DCX  H
        SHLD elnum
        CALL pprev
        CPI  0Dh
        JNZ  crup
        LHLD egs
        DCX  H
        SHLD egs
        MOV  A,M
        CALL ddel
        JMP  crup

; F5: знак под курсором.
kdel:   CALL eeof
        RZ
        LHLD ege
        MOV  A,M
        CALL ddel
        MOV  B,M
        INX  H
        SHLD ege
        MVI  A,1
        STA  emod
        MOV  A,B
        CPI  0Ah
        JZ   crx
        CPI  0Dh
        RNZ
        CALL pnext
        CPI  0Ah
        JNZ  crx
        LHLD ege
        MOV  A,M
        CALL ddel
        INX  H
        SHLD ege
        JMP  crx

; F3: строка целиком.
kdell:  CALL ghome
        MVI  A,1
        STA  emod
kdl1:   CALL eeof
        JZ   crx
        LHLD ege
        MOV  A,M
        CALL ddel
        INX  H
        SHLD ege
        CPI  0Ah
        JNZ  kdl1
        LDA  ecrow              ; строки ниже - вверх
        MOV  C,A
        MVI  B,1
        CALL esmark
        JMP  crx

; АР2: выход; правки не записаны - вопрос.
kesc:   LDA  emod
        ORA  A
        JZ   kq
        LXI  H,mquit
        CALL emsg
        CALL oyn
        MVI  A,1
        STA  emsgf
        RNZ
kq:     POP  H                  ; мимо eloop
        JMP  eexit

; Знак A - перед курсором. CY - места нет.
eins:   MOV  B,A
        PUSH B
        CALL egap
        MOV  A,H
        ORA  L
        JNZ  ei1
        CALL ebal
        CALL egap
        MOV  A,H
        ORA  L
        POP  B
        STC
        RZ
        PUSH B
ei1:    MOV  A,B
        CALL dins
        POP  B
        LHLD egs
        MOV  M,B
        INX  H
        SHLD egs
        MVI  A,1
        STA  emod
        ORA  A
        RET

; ==== движение курсора ==============================================================
; На знак влево: A - знак, CY - начало текста.
gleft:  CALL ebof
        STC
        RZ
        LHLD egs
        DCX  H
        SHLD egs
        MOV  A,M
        LHLD ege
        DCX  H
        SHLD ege
        MOV  M,A
        CPI  0Ah
        JNZ  gl2
        LHLD elnum
        DCX  H
        SHLD elnum
gl2:    ORA  A
        RET
; На знак вправо: A - знак, CY - конец текста.
gright: CALL eeof
        STC
        RZ
        LHLD ege
        MOV  A,M
        INX  H
        SHLD ege
        LHLD egs
        MOV  M,A
        INX  H
        SHLD egs
        CPI  0Ah
        JNZ  gl2
        LHLD elnum
        INX  H
        SHLD elnum
        ORA  A
        RET
; Z - курсор в начале текста (до того - подкачка, если ОЗУ кончилось).
ebof:   LHLD egs
        LXI  D,W0
        CALL ecmp
        RNZ
        CALL ebal
        LHLD egs
        LXI  D,W0
        JMP  ecmp
; Z - курсор в конце текста.
eeof:   LHLD ege
        LXI  D,W1
        CALL ecmp
        RNZ
        CALL ebal
        LHLD ege
        LXI  D,W1
        JMP  ecmp
; Знак перед курсором (в начале - 0) и за ним (в конце - 0).
pprev:  LHLD egs
        LXI  D,W0
        CALL ecmp
        MVI  A,0
        RZ
        DCX  H
        MOV  A,M
        RET
pnext:  LHLD ege
        LXI  D,W1
        CALL ecmp
        MVI  A,0
        RZ
        MOV  A,M
        RET
; В начало строки.
ghome:  CALL ebof
        RZ
        CALL pprev
        CPI  0Ah
        RZ
        CALL gleft
        JMP  ghome
; В конец строки (перед 0Ah или парой 0Dh 0Ah).
gend:   CALL eeof
        RZ
        LHLD ege
        MOV  A,M
        CPI  0Ah
        RZ
        CPI  0Dh
        JNZ  gn1
        INX  H
        LXI  D,W1
        CALL ecmp
        JZ   gn1
        MOV  A,M
        CPI  0Ah
        RZ
gn1:    CALL gright
        JMP  gend
; От начала строки - вправо до колонки ewant (не дальше конца строки).
gtocol: LXI  H,0
        SHLD ecc
gt1:    CALL eeof
        RZ
        LHLD ege
        MOV  A,M
        CPI  0Ah
        RZ
        CPI  0Dh
        JNZ  gt3
        INX  H
        LXI  D,W1
        CALL ecmp
        MVI  A,0Dh
        JZ   gt3
        MOV  A,M
        CPI  0Ah
        RZ
        MVI  A,0Dh
gt3:    LHLD ecc
        CPI  09h
        JNZ  gt4
        MOV  A,L
        ORI  7
        MOV  L,A
gt4:    INX  H                  ; колонка за знаком
        XCHG
        LHLD ewant
        CALL ecmp
        RC                      ; знак уже за нужной колонкой
        XCHG
        SHLD ecc
        CALL gright
        JMP  gt1
; На строку вверх (к колонке ewant). CY - выше строк нет.
kup1:   CALL ghome
        CALL ebof
        STC
        RZ
        CALL gleft
        CALL pprev
        CPI  0Dh
        CZ   gleft
        CALL ghome
        CALL gtocol
        ORA  A
        RET
; На строку вниз. CY - ниже строк нет.
kdn1:   LHLD ege                ; есть ли перевод строки впереди
kn1:    LXI  D,W1
        CALL ecmp
        JZ   kn2
        MOV  A,M
        CPI  0Ah
        JZ   kn3
        INX  H
        JMP  kn1
kn2:    CALL emore              ; в ОЗУ нет: есть ли текст дальше
        STC
        RZ
kn3:    CALL gend
        CALL gright
        CPI  0Dh
        CZ   gright
        CALL gtocol
        ORA  A
        RET

; ==== обмен с FM.EDT и исходным файлом =============================================
; Держать разрыв не меньше 1 КБ и по KEEP байт с каждой стороны курсора, если
; текст там есть: отдать в FM.EDT дальний край, подкачать ближний кусок.
ebal:   CALL egap
        LXI  D,1024
        CALL ecmp
        JNC  eb2
        CALL eblen              ; разрыв мал - отдать кусок большей стороны
        PUSH H
        CALL ealen
        POP  D
        CALL ecmp
        JC   eb1
        CALL spa
        JC   ebf
        JMP  ebal
eb1:    CALL spb
        JC   ebf
        JMP  ebal
eb2:    LDA  eln                ; до курсора мало, а в FM.EDT есть
        ORA  A
        JZ   eb4
        CALL eblen
        LXI  D,KEEP
        CALL ecmp
        JNC  eb4
        CALL egap
        LXI  D,CHK+512
        CALL ecmp
        JNC  eb3
        CALL spa
        JC   ebf
eb3:    CALL rfb
        JMP  ebal
eb4:    CALL emore              ; после курсора мало, а текст дальше есть
        RZ
        CALL egap               ; место есть - читать дальше: 22 длинные строки
        LXI  D,CHK+1536         ; в KEEP не влезают (низ экрана был пуст)
        CALL ecmp
        JNC  eb5
        CALL ealen
        LXI  D,KEEP
        CALL ecmp
        RNC
        CALL egap
        LXI  D,CHK+512
        CALL ecmp
        JNC  eb5
        CALL spb
        JC   ebf
eb5:    LDA  eun
        ORA  A
        JZ   eb6
        CALL rfa
        JMP  ebal
eb6:    CALL rfs
        JMP  ebal
ebf:    LXI  H,mfull
        JMP  emsg
; NZ - за окном есть текст (в FM.EDT или в исходном файле).
emore:  LDA  eun
        ORA  A
        RNZ
        LDA  eseof
        XRI  1
        RET
egap:   LHLD egs                ; HL = ege - egs
        XCHG
        LHLD ege
        JMP  esub
eblen:  LXI  D,W0               ; HL = egs - W0
        LHLD egs
        JMP  esub
ealen:  LHLD ege                ; HL = W1 - ege
        XCHG
        LXI  H,W1
esub:   MOV  A,L                ; HL = HL - DE
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        RET

; Начало окна - в нижнюю область, сколько можно кусков (до курсора
; остаётся не меньше KEEP), пересылка - одна. CY - не вышло ни одного.
spb:    LXI  H,W0
        SHLD eptr
        XRA  A
        STA  ek
sb1:    LXI  H,0               ; кусок - с позиции eln*CHK
        CALL tpos
        LHLD eptr
        XCHG
        LDA  eln
        MOV  C,A
        LXI  H,elsl
        CALL epush
        JC   sb3
        LXI  H,eln
        INR  M
        LXI  H,ek
        INR  M
        LHLD eptr
        LXI  D,CHK
        DAD  D
        SHLD eptr
        XCHG
        LHLD egs
        CALL esub
        LXI  D,KEEP+CHK
        CALL ecmp
        JNC  sb1
sb3:    LDA  ek
        ORA  A
        STC
        RZ
        LHLD eptr               ; [eptr, egs) -> W0
        XCHG
        LHLD egs
        CALL esub
        MOV  B,H
        MOV  C,L
        LHLD eptr
        LXI  D,W0
        CALL emvdn
        LXI  D,W0               ; egs -= eptr - W0
        LHLD eptr
        CALL esub
        XCHG
        LHLD egs
        CALL esub
        SHLD egs
        ORA  A
        RET
; Конец окна - в верхнюю область (так же, с конца). CY - не вышло.
spa:    LXI  H,W1-CHK
        SHLD eptr
        XRA  A
        STA  ek
sa1:    LHLD ege                ; позиция: egs - W0 + eptr - ege
        XCHG
        LHLD eptr
        CALL esub
        XCHG
        LHLD egs
        DAD  D
        LXI  D,-W0
        DAD  D
        CALL tpos
        LHLD eptr
        XCHG
        LDA  eun
        MOV  C,A
        LXI  H,eusl
        CALL epush
        JC   sa3
        LXI  H,eun
        INR  M
        LXI  H,ek
        INR  M
        LHLD ege
        XCHG
        LHLD eptr
        CALL esub
        LXI  D,KEEP+CHK
        CALL ecmp
        JC   sa3
        LHLD eptr
        LXI  D,-CHK
        DAD  D
        SHLD eptr
        JMP  sa1
sa3:    LDA  ek
        ORA  A
        STC
        RZ
        LHLD ege                ; [ege, eptr) -> к W1
        XCHG
        LHLD eptr
        CALL esub
        MOV  B,H
        MOV  C,L
        LHLD eptr
        LXI  D,W1
        CALL emvup
        LHLD eptr               ; ege += W1 - eptr
        XCHG
        LXI  H,W1
        CALL esub
        XCHG
        LHLD ege
        DAD  D
        SHLD ege
        ORA  A
        RET
; Последний кусок нижней области - в начало окна.
rfb:    LXI  H,eln
        DCR  M
        CALL eblen              ; [W0, egs) -> выше на CHK
        MOV  B,H
        MOV  C,L
        LHLD egs
        PUSH H
        LXI  D,CHK
        DAD  D
        SHLD egs
        XCHG
        POP  H
        CALL emvup
        LDA  eln
        LXI  H,elsl
        LXI  D,W0
        JMP  ein
; Последний кусок верхней области - в конец окна.
rfa:    LXI  H,eun
        DCR  M
        CALL emkdn
        LDA  eun
        LXI  H,eusl
        LXI  D,W1-CHK
        JMP  ein
; Кусок исходного файла (до 1Ah) - в конец окна.
rfs:    CALL emkdn
        LHLD esrec
        SHLD esrc0
        LXI  H,W1-CHK
        SHLD eptr
        LXI  H,0
        SHLD ecnt
        MVI  B,16
rs1:    PUSH B
        LHLD essz               ; за концом файла не читать (ф.33 открыла бы
        XCHG                    ; следующий экстент, T-72 ищет его на A:)
        LHLD esrec
        CALL ecmp
        JNC  rs8
        LHLD esrec
        SHLD esr
        LHLD eptr
        XCHG
        CALL esrd
        JNZ  rs8
        LHLD esrec
        INX  H
        SHLD esrec
        LHLD eptr
        MVI  B,128
rs2:    MOV  A,M
        CPI  1Ah
        JZ   rs7
        CPI  0Ah                ; 0Ah исходного - в счёт строк
        JNZ  rs2a
        PUSH H
        LHLD eslf
        INX  H
        SHLD eslf
        POP  H
rs2a:   INX  H
        DCR  B
        JNZ  rs2
        SHLD eptr
        LHLD ecnt
        LXI  D,128
        DAD  D
        SHLD ecnt
        POP  B
        DCR  B
        JNZ  rs1
        LHLD essz
        XCHG
        LHLD esrec
        CALL ecmp
        JC   rs9
        JMP  rs8a
rs7:    LDA  eptr               ; 1Ah - конец текста
        MOV  B,A
        MOV  A,L
        SUB  B
        MOV  E,A
        MVI  D,0
        LHLD ecnt
        DAD  D
        SHLD ecnt
rs8:    POP  B
rs8a:   MVI  A,1
        STA  eseof
        LHLD esrc0              ; esend = esrc0*128 + ecnt - конец исходного
        MOV  A,H
        ORA  A
        RAR
        STA  esend+2
        MOV  A,L
        RAR
        STA  esend+1
        MVI  A,0
        RAR
        LHLD ecnt
        ADD  L
        STA  esend
        LDA  esend+1
        ADC  H
        STA  esend+1
        LDA  esend+2
        ACI  0
        STA  esend+2
rs9:    LHLD ecnt               ; кусок неполный - сдвинуть к W1
        LXI  D,CHK
        CALL ecmp
        RNC
        LHLD ecnt
        LXI  D,W1-CHK
        DAD  D
        PUSH H                  ; конец прочитанного
        LHLD ege
        XCHG
        POP  H
        PUSH H
        CALL esub
        MOV  B,H
        MOV  C,L
        POP  H
        LXI  D,W1
        CALL emvup
        LHLD ecnt               ; ege += CHK - n
        XCHG
        LXI  H,CHK
        CALL esub
        XCHG
        LHLD ege
        DAD  D
        SHLD ege
        RET
; [ege, W1) -> ниже на CHK.
emkdn:  CALL ealen
        MOV  B,H
        MOV  C,L
        LHLD ege
        PUSH H
        LXI  D,-CHK
        DAD  D
        SHLD ege
        XCHG
        POP  H
        JMP  emvdn
; Кусок с DE - в свободную ячейку. A - ячейка; CY - ячеек или места нет.
eout:   LXI  H,esl
        MVI  B,0
eo1:    MOV  A,M
        ORA  A
        JZ   eo2
        INX  H
        INR  B
        MOV  A,B
        CPI  NSLOT
        JC   eo1
        STC
        RET
eo2:    LDA  efull              ; места нет - новые ячейки не пробовать (у
        ORA  A                  ; T-72 каждая попытка - секунды), записанные
        JZ   eo3                ; раньше (ниже emaxs) - можно
        LDA  emaxs
        MOV  C,A
        MOV  A,B
        CMP  C
        CMC
        RC
eo3:    MVI  M,1
        PUSH H
        PUSH B
        MOV  A,B
        CALL er16
        MVI  A,34
        CALL echk
        POP  B
        POP  H
        JNZ  eo4
        LDA  emaxs              ; emaxs - выше всех записанных
        MOV  C,A
        MOV  A,B
        CMP  C
        JC   eo5
        INR  A
        STA  emaxs
eo5:    MOV  A,B
        ORA  A
        RET
eo4:    MVI  M,0                ; не записалось - ячейка свободна
        MVI  A,1
        STA  efull
        STC
        RET
; Кусок стопки HL[A] - в DE: из ячейки (она - свободна) или из исходного.
ein:    MOV  C,A
        MVI  B,0
        PUSH H
        DAD  B
        MOV  A,M
        POP  H
        CPI  0FFh
        JNZ  ein1
        CALL esrca
        JMP  esget
ein1:   LXI  H,esl
        MOV  C,A
        DAD  B
        MVI  M,0
        CALL er16
        MVI  A,33
        JMP  echk
; Кусок с DE (текст с позиции ta) - в стопку HL[C]: ссылкой на исходный,
; если там такой же, иначе - в ячейку FM.EDT. CY - места нет.
epush:  MOV  A,C                ; стопка полна
        CPI  NSLOT
        CMC
        RC
        PUSH H
        PUSH B
        PUSH D
        CALL eref
        POP  D
        POP  B
        POP  H
        JC   pu1
        PUSH H
        MVI  B,0
        DAD  B
        MVI  M,0FFh
        POP  H
        CALL esrca
        XCHG
        LXI  H,tb
        MVI  B,3
        CALL ecpy
        ORA  A
        RET
pu1:    PUSH H
        PUSH B
        CALL eout
        POP  B
        POP  H
        RC
        MVI  B,0
        DAD  B
        MOV  M,A
        ORA  A
        RET
; HL = HL + NSLOT + 3*C: место в исходном для куска C стопки HL.
esrca:  MVI  B,0
        DAD  B
        DAD  B
        DAD  B
        LXI  B,NSLOT
        DAD  B
        RET
; Кусок [ta, ta+CHK) - как в исходном? NC - да, tb - его место там. Не
; задевает ни одной области правок: все до него (hi <= ta) или после
; (lo >= ta+CHK); сдвиг - последней до него.
eref:   LXI  H,tb               ; сдвиг - 0
        MVI  B,3
        CALL ezero
        XRA  A
rf1:    STA  ij
        LXI  H,icnt
        CMP  M
        JNC  rf3
        CALL irec
        PUSH H
        INX  H
        INX  H
        INX  H
        XCHG
        LXI  H,ta
        CALL n3cmp              ; ta < hi - область не до куска
        POP  H
        JC   rf2
        LXI  D,6
        DAD  D
        CALL ecptb
        LDA  ij
        INR  A
        JMP  rf1
rf2:    PUSH H                  ; lo < ta+CHK - задевает
        LXI  H,ta
        CALL ecptc
        LXI  H,tc+1
        MOV  A,M
        ADI  CHK/256
        MOV  M,A
        INX  H
        MOV  A,M
        ACI  0
        MOV  M,A
        POP  H
        LXI  D,tc
        CALL n3cmp
        RC
rf3:    LXI  H,ta               ; tb = ta - сдвиг
        CALL ecptc
        LXI  H,tc
        LXI  D,tb
        CALL n3sub
        LXI  H,tc
        CALL ecptb
        ORA  A
        RET
; ta = eln*CHK + HL.
tpos:   XCHG
        LDA  eln
        MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        MOV  A,E
        STA  ta
        MOV  A,D
        ADD  L
        STA  ta+1
        MOV  A,H
        ACI  0
        STA  ta+2
        RET
; Правка в позиции курсора: dins - знак A вставлен, ddel - стёрт.
dins:   CALL dpush
        CPI  0Ah
        LXI  D,1
        CZ   lfadd
        CALL iget
        LXI  D,3                ; hi += 1
        DAD  D
        CALL n3inc
        MVI  A,1
        CALL iadj
        JMP  dpop
ddel:   CALL dpush
        CPI  0Ah
        LXI  D,-1
        CZ   lfadd
        CALL iget
        LXI  D,3                ; p < hi - стёрт правленый: hi -= 1
        DAD  D
        PUSH H
        XCHG
        LXI  H,ta
        CALL n3cmp
        POP  H
        CC   n3dec
        XRA  A
        CALL iadj
dpop:   POP  PSW
        POP  B
        POP  D
        POP  H
        RET
lfadd:  LHLD eldel
        DAD  D
        SHLD eldel
        RET
dpush:  XTHL                    ; HL, DE, BC, PSW - в стек под возврат
        PUSH D
        PUSH B
        PUSH PSW
        PCHL

; Области правок: ivl - до NI записей (lo, hi, d по 3 байта) по возрастанию.
; [lo, hi) - правленый текст (пустая - там только стёрто), d - позиция в
; тексте минус позиция в исходном за областью (до первой - 0). Между
; областями текст - исходный; там куски идут ссылками.
; HL = запись A.
irec:   MOV  L,A
        MVI  H,0
        MOV  E,L
        MOV  D,H
        DAD  H
        DAD  H
        DAD  H
        DAD  D
        LXI  D,ivl
        DAD  D
        RET
; ta = позиция курсора; ii - область, где она внутри или на краю (нет -
; новая пустая [ta, ta) со сдвигом предыдущей); HL - её запись.
iget:   LHLD egs
        LXI  D,-W0
        DAD  D
        CALL tpos
ig0:    XRA  A                  ; ii - первая с hi >= ta
ig1:    STA  ii
        LXI  H,icnt
        CMP  M
        JZ   ig2
        CALL irec
        PUSH H
        INX  H
        INX  H
        INX  H
        LXI  D,ta
        CALL n3cmp
        POP  H
        LDA  ii
        INR  A
        JC   ig1
        XCHG                    ; ta < lo - не внутри
        LXI  H,ta
        CALL n3cmp
        JC   ig2
        LDA  ii
        JMP  irec
ig2:    LDA  icnt
        CPI  NI
        JC   ig3
        CALL imerge             ; мест нет - слить две ближайшие
        JMP  ig0
ig3:    LDA  icnt               ; записи ii.. - выше на одну
        CALL irec
        PUSH H
        LDA  ii
        CALL irec
        XCHG
        POP  H
        PUSH H
        CALL esub
        MOV  B,H
        MOV  C,L
        POP  H
        LXI  D,9
        XCHG
        DAD  D
        XCHG
        CALL emvup
        LXI  H,icnt
        INR  M
        LDA  ii                 ; lo = hi = ta, d - предыдущей
        CALL irec
        PUSH H
        XCHG
        LXI  H,ta
        MVI  B,3
        CALL ecpy
        LXI  H,ta
        MVI  B,3
        CALL ecpy
        LDA  ii
        ORA  A
        JZ   ig4
        PUSH D
        DCR  A
        CALL irec
        LXI  D,6
        DAD  D
        POP  D
        MVI  B,3
        CALL ecpy
        POP  H
        RET
ig4:    XCHG
        MVI  B,3
        CALL ezero
        POP  H
        RET
; Сдвиг на правку (A = 1 - вставка, 0 - стёрт): d области ii и всё за ней;
; вплотную сошедшиеся - слить; dlo, dhi, edd - края и сдвиг за последней.
iadj:   STA  isgn
        LDA  ii
        CALL irec
        LXI  D,6
        DAD  D
        CALL ipm
        LDA  ii
ia1:    INR  A
        STA  ij
        LXI  H,icnt
        CMP  M
        JNC  ia3
        CALL irec
        CALL ipm
        CALL ipm
        CALL ipm
        LDA  ij
        JMP  ia1
ia3:    LDA  ii
        CALL itouch
        LDA  ii
        ORA  A
        JZ   ia4
        DCR  A
        CALL itouch
ia4:    XRA  A
        CALL irec
        LXI  D,dlo
        MVI  B,3
        CALL ecpy
        LDA  icnt
        DCR  A
        CALL irec
        INX  H
        INX  H
        INX  H
        LXI  D,dhi
        MVI  B,6
        JMP  ecpy
; (HL) += 1 или -= 1 (isgn); HL += 3.
ipm:    PUSH H
        LDA  isgn
        ORA  A
        JZ   ipm1
        CALL n3inc
        JMP  ipm2
ipm1:   CALL n3dec
ipm2:   POP  H
        INX  H
        INX  H
        INX  H
        RET
; Области A и A+1 вплотную (hi = lo) - слить.
itouch: STA  ik
        INR  A
        LXI  H,icnt
        CMP  M
        RNC
        CALL irec
        PUSH H
        LDA  ik
        CALL irec
        INX  H
        INX  H
        INX  H
        POP  D
        MVI  B,3
nq1:    LDAX D
        CMP  M
        RNZ
        INX  H
        INX  D
        DCR  B
        JNZ  nq1
        LDA  ik
        JMP  ijoin
; Слить две области с самым малым промежутком.
imerge: MVI  A,0FFh
        STA  tb
        STA  tb+1
        STA  tb+2
        XRA  A
        STA  ibest
im1:    STA  ik
        INR  A
        LXI  H,icnt
        CMP  M
        JNC  im3
        CALL irec
        CALL ecptc
        LDA  ik
        CALL irec
        INX  H
        INX  H
        INX  H
        XCHG
        LXI  H,tc
        CALL n3sub
        LXI  H,tc
        LXI  D,tb
        CALL n3cmp
        JNC  im2
        LXI  H,tc
        CALL ecptb
        LDA  ik
        STA  ibest
im2:    LDA  ik
        INR  A
        JMP  im1
im3:    LDA  ibest
; Слить области A и A+1: hi и d - от A+1, запись A+1 - долой.
ijoin:  STA  ik
        INR  A
        CALL irec
        INX  H
        INX  H
        INX  H
        PUSH H
        LDA  ik
        CALL irec
        INX  H
        INX  H
        INX  H
        XCHG
        POP  H
        MVI  B,6
        CALL ecpy
        LDA  icnt
        CALL irec
        PUSH H
        LDA  ik
        ADI  2
        CALL irec
        XCHG
        POP  H
        CALL esub               ; HL = байт за A+1
        MOV  B,H
        MOV  C,L
        LDA  ik
        ADI  2
        CALL irec
        PUSH H
        LDA  ik
        INR  A
        CALL irec
        XCHG
        POP  H
        CALL emvdn
        LXI  H,icnt
        DCR  M
        RET
; Трёхбайтовые числа (младший - первым).
n3cmp:  ORA  A                  ; CY - (HL) < (DE)
        MVI  B,3
nc1:    LDAX D
        MOV  C,A
        MOV  A,M
        SBB  C
        INX  H
        INX  D
        DCR  B
        JNZ  nc1
        RET
n3add:  ORA  A                  ; (HL) += (DE)
        MVI  B,3
na1:    LDAX D
        ADC  M
        MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  na1
        RET
n3sub:  ORA  A                  ; (HL) -= (DE)
        MVI  B,3
nb1:    LDAX D
        MOV  C,A
        MOV  A,M
        SBB  C
        MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  nb1
        RET
n3inc:  INR  M
        RNZ
        INX  H
        INR  M
        RNZ
        INX  H
        INR  M
        RET
n3dec:  MOV  A,M
        DCR  M
        ORA  A
        RNZ
        INX  H
        MOV  A,M
        DCR  M
        ORA  A
        RNZ
        INX  H
        DCR  M
        RET
; CHK (esgetn - BC) байт исходного с места (HL) (3 байта) - в DE или,
; если esnk, в новый файл. Целые записи - прямо на место, края - через ebuf.
esget:  LXI  B,CHK
esgetn: MOV  A,C
        STA  escnt
        MOV  A,B
        STA  escnt+1
        MOV  A,M
        ANI  7Fh
        STA  eso
        MOV  A,M                ; запись = место / 128
        RAL
        INX  H
        MOV  A,M
        RAL
        MOV  C,A
        INX  H
        MOV  A,M
        RAL
        MOV  B,A
        MOV  H,B
        MOV  L,C
        SHLD esr
        XCHG
        SHLD esdst
eg1:    LHLD escnt
        MOV  A,H
        ORA  L
        RZ
        LDA  esnk
        ORA  A
        JNZ  eg3
        LDA  eso
        ORA  A
        JNZ  eg3
        MOV  A,H
        ORA  A
        JNZ  eg2
        MOV  A,L
        CPI  128
        JC   eg3
eg2:    LHLD esdst              ; целая запись - прямо
        XCHG
        CALL esrd
        LHLD esdst
        LXI  D,128
        DAD  D
        SHLD esdst
        LHLD escnt
        LXI  D,-128
        DAD  D
        SHLD escnt
        JMP  eg1
eg3:    LXI  D,ebuf
        CALL esrd
        LDA  eso                ; C = min(128 - eso, escnt)
        CMA
        ADI  129
        MOV  C,A
        LHLD escnt
        MOV  A,H
        ORA  A
        JNZ  eg4
        MOV  A,L
        CMP  C
        JNC  eg4
        MOV  C,A
eg4:    MOV  A,L                ; escnt -= C
        SUB  C
        MOV  L,A
        MOV  A,H
        SBI  0
        MOV  H,A
        SHLD escnt
        LDA  eso
        MOV  E,A
        MVI  D,0
        LXI  H,ebuf
        DAD  D
        XRA  A
        STA  eso
        LDA  esnk
        ORA  A
        JNZ  eg6
        PUSH H
        LHLD esdst
        XCHG
        POP  H
eg5:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  C
        JNZ  eg5
        XCHG
        SHLD esdst
        JMP  eg1
eg6:    MOV  A,M
        CALL eputb
        INX  H
        DCR  C
        JNZ  eg6
        JMP  eg1
; Запись esr исходного - в DE, esr - дальше.
esrd:   MVI  C,26
        CALL BDOS
        LHLD esr
        SHLD esf+33
        XRA  A
        STA  esf+35
        MVI  C,33
        CALL ebsf
        LHLD esr
        INX  H
        SHLD esr
        CPI  0FFh               ; 1, 4 - конец файла; FFh - ошибка диска:
        JNZ  esrd1              ; файл прочитан не весь, записывать нельзя
        STA  esbad
esrd1:  ORA  A
        RET
esbad:  .db  0
; HL = A * 16 (первая запись ячейки A).
er16:   MOV  L,A
        MVI  H,0
ex16:   DAD  H
        DAD  H
        DAD  H
        DAD  H
        RET
; 16 записей FM.EDT с HL через DE: A - 33 чтение, 34 запись. NZ - ошибка.
echk:   STA  echfn
        MVI  B,16
ec1:    PUSH B
        PUSH H
        PUSH D
        LDA  echfn
        CALL efio
        POP  D
        POP  H
        POP  B
        RNZ
        INX  H
        PUSH H
        LXI  H,128
        DAD  D
        XCHG
        POP  H
        DCR  B
        JNZ  ec1
        RET
; Запись HL FM.EDT через DE: A - функция. NZ - ошибка.
efio:   PUSH PSW
        PUSH H
        MVI  C,26
        CALL BDOS
        POP  H
        SHLD eef+33
        XRA  A
        STA  eef+35
        CALL USER0
        POP  PSW
        MOV  C,A
        LXI  D,eef
        CALL BDOS
        CALL USERBK
        ORA  A
        RET
; Пересылки: emvdn - BC байт с HL в DE по возрастанию; emvup - BC байт,
; HL и DE - концы, по убыванию.
emvdn:  MOV  A,C                ; остаток BC mod 8 - по байту
        ANI  7
        JZ   emd2
emd1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCX  B
        MOV  A,C
        ANI  7
        JNZ  emd1
emd2:   MOV  A,B                ; дальше по 8
        ORA  C
        RZ
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,M
        STAX D
        INX  H
        INX  D
        MOV  A,C
        SUI  8
        MOV  C,A
        JNC  emd2
        DCR  B
        JMP  emd2
emvup:  MOV  A,C
        ANI  7
        JZ   emu2
emu1:   DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  B
        MOV  A,C
        ANI  7
        JNZ  emu1
emu2:   MOV  A,B
        ORA  C
        RZ
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        DCX  H
        DCX  D
        MOV  A,M
        STAX D
        MOV  A,C
        SUI  8
        MOV  C,A
        JNC  emu2
        DCR  B
        JMP  emu2

; Длина исходного файла в записях (как vsz просмотра).
essz0:  LDA  esf+15
        CPI  80h
        JNC  ez1
        MOV  L,A
        MVI  H,0
        SHLD essz
        RET
ez1:    MVI  C,35
        CALL ebsf
        LHLD esf+33
        SHLD essz
        RET

; ==== запись (F2) ===================================================================
; ИМЯ.$$$ на диске файла: нижняя область, окно, верхняя область (куски в
; обратном порядке), хвост исходного; потом старый - стереть, новый -
; переименовать, признаки - вернуть. Удалась - выход из редактора.
esave:  LDA  emod               ; правок нет - не писать: текст - только до 1Ah,
        ORA  A                  ; двоичный файл обрезался бы
        JZ   kq
        LDA  esf                ; дискета защищена - не писать (ovwp.inc)
        DCR  A
        CALL owpchk
        LXI  H,twprot
        JNZ  emsg
        LXI  H,msav
        CALL emsg
        LXI  H,esf
        LXI  D,eofc
        MVI  B,9
        CALL ecpy
        LXI  H,esf+9            ; сам файл ИМЯ.$$$ - новый ИМЯ.$$%: иначе
        MVI  C,3                ; стёр бы правимый (данные пропали бы)
        MVI  B,'%'
esq1:   MOV  A,M
        ANI  7Fh
        CPI  '$'
        JNZ  esq2
        INX  H
        DCR  C
        JNZ  esq1
        JMP  esq3
esq2:   MVI  B,'$'
esq3:   MVI  A,'$'
        STAX D
        INX  D
        STAX D
        INX  D
        MOV  A,B
        STAX D
        LXI  H,eofc+12
        MVI  B,24
        CALL ezero
        MVI  C,19
        CALL ebofc
        MVI  C,22
        CALL ebofc
        INR  A
        LXI  H,mdir
        JZ   emsg
        XRA  A
        STA  eoidx
        STA  eoerr
        MVI  C,0                ; нижняя стопка - по порядку
esv1:   LDA  eln
        CMP  C
        JZ   esv2
        PUSH B
        LXI  H,elsl
        CALL esent
        POP  B
        INR  C
        JMP  esv1
esv2:   LXI  H,W0               ; окно
        LHLD egs
        XCHG
        LXI  H,W0
        CALL eputr
        LHLD ege
        LXI  D,W1
        CALL eputr
        LDA  eun                ; верхняя - с конца
esv3:   ORA  A
        JZ   esv5
        DCR  A
        PUSH PSW
        MOV  C,A
        LXI  H,eusl
        CALL esent
        POP  PSW
        JMP  esv3
esv5:   LDA  eseof              ; хвост исходного
        ORA  A
        JNZ  esv8
        LHLD esrec
esv6:   PUSH H
        XCHG
        LHLD essz
        XCHG
        CALL ecmp
        JNC  esv7
        POP  H
        PUSH H
        SHLD esr
        LXI  D,ebuf
        CALL esrd
        JNZ  esv7
        LXI  H,ebuf
        MVI  B,128
esv6a:  MOV  A,M
        CPI  1Ah
        JZ   esv7
        CALL eputb
        INX  H
        DCR  B
        JNZ  esv6a
        POP  H
        INX  H
        JMP  esv6
esv7:   POP  H
esv8:   MVI  A,1Ah              ; конец текста, запись - до конца
        CALL eputb
esv9:   LDA  eoidx
        ORA  A
        JZ   esv10
        MVI  A,1Ah
        CALL eputb
        JMP  esv9
esv10:  MVI  C,16
        CALL ebofc
        INR  A
        JNZ  esv11
        INR  A
        STA  eoerr
esv11:  LDA  eoerr
        LXI  H,esbad
        ORA  M
        JZ   esv12
        MVI  C,19             ; не вышло - новый долой, правка дальше
        CALL ebofc
        LXI  H,mfull2
        LDA  esbad
        ORA  A
        JZ   emsg
        LXI  H,mbadr
        JMP  emsg
esv12:  XRA  A                  ; старый - стереть
        STA  esf+12
        MVI  C,19
        CALL ebsf
        LXI  H,esf+1            ; ИМЯ.$$$ -> ИМЯ.ТИП
        LXI  D,eofc+17
        MVI  B,11
        CALL ecpy
        XRA  A
        STA  eofc+12
        STA  eofc+16
        MVI  C,23
        CALL ebofc
        LXI  H,eattr            ; признаки - как были
        LXI  D,esf+1
        MVI  B,11
        CALL ecpy
        MVI  C,30
        CALL ebsf
        CALL edel               ; FM.EDT не нужен: в списке его быть не должно
        CALL CURGET
        PUSH PSW
        LDA  ACTIVE             ; каталог панели - заново; другой - тоже, если
        CALL DIRLOAD            ; там тот же диск и пользователь
        LDA  ACTIVE
        CALL PANPTR
        MOV  E,M
        INX  H
        MOV  D,M
        PUSH D
        LDA  ACTIVE
        XRI  1
        CALL PANPTR
        POP  D
        MOV  A,M
        CMP  E
        JNZ  esv13
        INX  H
        MOV  A,M
        CMP  D
        JNZ  esv13
        LDA  ACTIVE
        XRI  1
        CALL DIRLOAD
esv13:  POP  PSW                ; курсор - на прежнее место: файлы те же
        CALL SETCUR
        POP  H                  ; мимо eloop
        JMP  eexit
; Кусок стопки HL[C] - в новый файл.
esent:  MVI  B,0
        PUSH H
        DAD  B
        MOV  A,M
        POP  H
        CPI  0FFh
        JNZ  eslot
        CALL esrca
        MVI  A,1
        STA  esnk
        CALL esget
        XRA  A
        STA  esnk
        RET
; Ячейка A FM.EDT - в новый файл.
eslot:  CALL er16
        MVI  B,16
es1:    PUSH B
        PUSH H
        MVI  A,33
        LXI  D,ebuf
        CALL efio
        JZ   es2                ; FM.EDT не прочёлся - новый не годится,
        STA  eoerr              ; файл - как был (A - не 0)
es2:    CALL eprec
        POP  H
        INX  H
        POP  B
        DCR  B
        JNZ  es1
        RET
; Запись ebuf - в новый файл.
eprec:  LXI  H,ebuf
        LXI  D,ebuf+128
; [HL, DE) - в новый файл.
eputr:  CALL ecmp
        RNC
        MOV  A,M
        CALL eputb
        INX  H
        JMP  eputr
; Байт A - в новый файл (запись - по заполнении).
eputb:  PUSH H
        PUSH D
        PUSH B
        MOV  B,A
        LDA  eoidx
        MOV  E,A
        MVI  D,0
        LXI  H,eobuf
        DAD  D
        MOV  M,B
        INR  A
        STA  eoidx
        CPI  128
        CZ   eflush
        POP  B
        POP  D
        POP  H
        RET
eflush: XRA  A
        STA  eoidx
        LXI  D,eobuf
        MVI  C,26
        CALL BDOS
        MVI  C,21
        CALL ebofc
        ORA  A
        RZ
        STA  eoerr
        RET

; Выход: FM.EDT - долой, экран - панелям.
eexx:   LDA  eattr+8            ; правили, может быть, FM.EXT
        CPI  'E'
        JNZ  REDRAW
        LDA  SCKIND
        CPI  2
        CZ   SC_EXT
        JMP  REDRAW
eexit:  LXI  H,0FFFFh
        SHLD PNOC
        CALL ESCR+3             ; сдвиг экрана - снова FFh
        CALL edel
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        LDA  ehxf               ; F5 - в hex (накладка просмотра); там F5 -
        ORA  A                  ; назад сюда (HXA = 1, место - в HXA+1),
        JZ   eexx               ; АР2 - к панелям. Накладка правки после
        MVI  A,M_VIEW           ; неё - заново, её переменные - начальные
        MVI  B,5
        CALL OVLCALL
        LDA  HXA
        ORA  A
        JZ   REDRAW
        JMP  eed2

; ==== экран =========================================================================
; Колонка курсора -> ecol; ehoff - так, чтобы курсор был виден.
eccol:  CALL ecls
        LXI  B,0
ecc1:   XCHG
        LHLD egs
        XCHG
        CALL ecmp
        JZ   ecc9
        MOV  A,M
        INX  H
        CPI  09h
        JNZ  ecc2
        MOV  A,C
        ORI  7
        MOV  C,A
ecc2:   INX  B
        JMP  ecc1
ecc9:   MOV  H,B
        MOV  L,C
        SHLD ecol
eh1:    LHLD ehoff
        XCHG
        LHLD ecol
        CALL ecmp
        JNC  eh2
        LXI  H,-16
        DAD  D
        JMP  eh3
eh2:    LXI  H,80
        DAD  D
        XCHG
        LHLD ecol
        CALL ecmp
        RC
        LHLD ehoff
        LXI  D,16
        DAD  D
eh3:    SHLD ehoff
        MVI  A,2
        STA  erd
        JMP  eh1
; HL - начало строки курсора (в ОЗУ до курсора).
ecls:   LHLD egs
ecl1:   LXI  D,W0
        CALL ecmp
        RZ
        DCX  H
        MOV  A,M
        CPI  0Ah
        JNZ  ecl1
        INX  H
        RET

; Копии шапки (HSHD) и экрана (esh) - «ничего не выведено» (они подряд, в
; хвосте WBUF), строки 23 и 24.
ezall:  LXI  H,HSHD
        LXI  B,WBUFEND-HSHD
ei0:    MVI  M,0
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  ei0
        CALL CURHIDE
        CALL erow23
        LXI  H,tebar
        LXI  D,1800h
        JMP  BARDRW

; Перерисовка: erd = 2 - всё, 1 - строка курсора; шапка - всегда.
edraw:  CALL ehead
        LDA  emsgf              ; сообщение строки 23 - до следующей клавиши
        ORA  A
        JZ   ed0
        DCR  A
        STA  emsgf
        CZ   erow23
ed0:    CALL ecls
        LDA  erd
        CPI  2
        JZ   edf
        JNC  edp                ; 3 - строки epair и epair+1, 4 - сдвиг и они
        XRA  A                  ; экран не выводится - и сдвига не было
        STA  escd
        CALL erl
        LDA  ecrow
        CALL eprow
        JMP  ecur
edp:    CPI  4
        JZ   edp0
        XRA  A
        STA  escd
edp0:   PUSH H
        CALL escroll
        POP  H
        LDA  epair
        MOV  B,A
        LDA  ecrow
        CMP  B
        JZ   edp1
        DCX  H                  ; пара - с прежней строки выше курсора
        CALL ecl1
edp1:   CALL erl
        PUSH H
        LDA  epair
        CALL eprow
        POP  H
        CALL erl
        LDA  epair
        INR  A
        CALL eprow
        JMP  ecur
edf:    PUSH H                  ; HL - начало строки курсора (от ecls)
        CALL escroll
        POP  H
        LDA  ecrow              ; верх экрана - ecrow строк выше
        MOV  C,A
        MVI  B,0
edf1:   MOV  A,B
        CMP  C
        JZ   edf3
        LXI  D,W0
        CALL ecmp
        JZ   edf2
        DCX  H
edf1a:  LXI  D,W0
        CALL ecmp
        JZ   edf1b
        DCX  H
        MOV  A,M
        CPI  0Ah
        JNZ  edf1a
        INX  H
edf1b:  INR  B
        JMP  edf1
edf2:   MOV  A,B                ; выше текста нет - курсор выше на экране
        STA  ecrow
edf3:   MVI  C,0
edf4:   PUSH B
        CALL erl
        POP  B
        PUSH H
        PUSH B
        MOV  A,C
        CALL eprow
        POP  B
        POP  H
        INR  C
        MOV  A,C
        CPI  ERW
        JC   edf4
ecur:   LHLD ege                ; курсор - знак под ним негативом
        LXI  D,W1
        CALL ecmp
        MVI  A,' '
        JZ   ecu1
        MOV  A,M
        CPI  ' '
        JC   ecu0
        CPI  7Fh
        JNZ  ecu1
ecu0:   MVI  A,' '
ecu1:   STA  ecch
        CALL ecpos
        XCHG                    ; указатель мыши на этой клетке не рисуется
        SHLD PNOC
        XCHG
        PUSH D
        LXI  H,ecch
        MVI  A,R_CURS
        CALL SC_PUTS
        POP  D                  ; клетка курсора в копии - «не то», чтобы
        PUSH D                  ; потом вывелась заново
        DCR  D
        MOV  A,D
        CALL eshrow
        POP  D
        MVI  D,0
        DAD  D
        MVI  M,0
        JMP  SC_SHOW
; Клетка курсора на экране: D - строка, E - колонка.
ecpos:  LHLD ehoff
        XCHG
        LHLD ecol
        MOV  A,L
        SUB  E
        MOV  E,A
        LDA  ecrow
        INR  A
        MOV  D,A
        RET
; elb - в строку экрана A+1. Выводится только кусок, где elb отличается от
; копии экрана esh (вывод знака процессором дорог: строка целиком - 1/15 с).
eprow:  STA  eprr
        CALL eshrow
        XCHG                    ; DE - копия строки
        LXI  H,elb
        MVI  C,0
ep1:    LDAX D                  ; первый отличный знак
        CMP  M
        JNZ  ep2
        INX  H
        INX  D
        INR  C
        MOV  A,C
        CPI  80
        JC   ep1
        RET
ep2:    MOV  A,C
        STA  eprf
        LXI  H,79               ; последний отличный
        DAD  D
        MOV  A,L
        SUB  C
        MOV  L,A
        MOV  A,H
        SBI  0
        MOV  H,A
        XCHG                    ; DE - копия[79]
        LXI  H,elb+79
        MVI  B,79
ep3:    LDAX D
        CMP  M
        JNZ  ep4
        DCX  H
        DCX  D
        DCR  B
        JMP  ep3
ep4:    INX  H                  ; elb[последний+1] - 0 на время вывода
        MOV  A,M
        STA  eprs
        MVI  M,0
        SHLD eprp
        LDA  eprf               ; копия[первый..последний] = elb
        MOV  C,A
        MOV  A,B
        SUB  C
        INR  A
        MOV  B,A
        LDA  eprr
        CALL eshrow
        MVI  D,0
        MOV  E,C
        DAD  D
        PUSH H                  ; копия + первый
        LXI  H,elb
        DAD  D
        POP  D
        PUSH H                  ; elb + первый
ep5:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ep5
        POP  H
        LDA  eprr
        INR  A
        MOV  D,A
        LDA  eprf
        MOV  E,A
        MVI  A,R_NORM
        CALL SC_PUTS
        LHLD eprp
        LDA  eprs
        MOV  M,A
        RET
; HL = esh + 80 * A.
eshrow: MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        PUSH H
        DAD  H
        DAD  H
        POP  D
        DAD  D
        LXI  D,esh
        DAD  D
        RET
; Строка текста с HL - в elb (80 знаков с колонки ehoff); HL - начало
; следующей. Текст кончился - elb из пробелов.
erl:    PUSH H
        LXI  H,elb
        MVI  B,80
erl0:   MVI  M,' '
        INX  H
        DCR  B
        JNZ  erl0
        MVI  M,0
        LXI  H,0
        SHLD ecc
        POP  H
erl1:   CALL eskip
        RZ
        MOV  A,M
        INX  H
        CPI  0Ah
        RZ
        CPI  0Dh
        JNZ  erl3
        PUSH H                  ; 0Dh перед 0Ah не виден
        CALL eskip
        MOV  B,M
        POP  H
        JZ   erl2
        MOV  A,B
        CPI  0Ah
        JZ   erl1
erl2:   MVI  A,0Dh
erl3:   CPI  09h
        JNZ  erl5
erl4:   MVI  A,' '
        CALL eput
        LDA  ecc
        ANI  7
        JNZ  erl4
        JMP  erl1
erl5:   CPI  ' '
        JC   erl6
        CPI  7Fh
        JNZ  erl7
erl6:   MVI  A,'.'
erl7:   CALL eput
        JMP  erl1
; HL на разрыве - за него. Z - конец текста.
eskip:  XCHG
        LHLD egs
        XCHG
        CALL ecmp
        JNZ  esk1
        LHLD ege
esk1:   LXI  D,W1
        JMP  ecmp
; Знак A - в elb на место колонки ecc (если видна); ecc - дальше.
eput:   PUSH H
        PUSH PSW
        LHLD ehoff
        XCHG
        LHLD ecc
        INX  H
        SHLD ecc
        DCX  H
        CALL esub
        JC   ep9
        MOV  A,H
        ORA  A
        JNZ  ep9
        MOV  A,L
        CPI  80
        JNC  ep9
        LXI  D,elb
        DAD  D
        POP  PSW
        MOV  M,A
        POP  H
        RET
ep9:    POP  PSW
        POP  H
        RET

; Шапка (строка 0): имя, строка и колонка курсора, «*» - есть правки.
ehead:  LHLD elnum
        LXI  D,thln
        LXI  B,etp5
        CALL edec
        LHLD ecol
        INX  H
        LXI  D,1000
        CALL ecmp
        JC   ehd1
        LXI  H,999
ehd1:   LXI  D,thcl
        LXI  B,etp3
        CALL edec
        LDA  emod
        ORA  A
        MVI  A,' '
        JZ   ehd2
        MVI  A,'*'
ehd2:   STA  thmd
; Шапка - только изменившиеся знаки (от первого отличия от HSHD до
; последнего), сразу за лучом: драйвер заливает фон куска, потом рисует знаки,
; и вся строка из 80 знаков рисуется дольше кадра - луч застаёт её пустой.
        LXI  H,thd
        LXI  D,HSHD
        LXI  B,0
hdf1:   MOV  A,M
        ORA  A
        JZ   hdf3
        XCHG
        CMP  M
        MOV  M,A
        XCHG
        JZ   hdf2
        SHLD hdlst              ; последний отличный
        MOV  A,B
        ORA  C
        JNZ  hdf2
        MOV  B,H                ; первый
        MOV  C,L
hdf2:   INX  H
        INX  D
        JMP  hdf1
hdf3:   MOV  A,B
        ORA  C
        RZ
        LHLD hdlst
        INX  H
        MOV  A,M
        PUSH H
        PUSH PSW
        MVI  M,0
        MOV  A,C                ; колонка = первый - thd
        SUI  thd & 0FFh
        MOV  E,A
        MVI  D,0
        PUSH B
        CALL HSYNC
        POP  H
        MVI  A,R_HACT
        CALL SC_PUTS
        POP  PSW
        POP  H
        MOV  M,A
        RET
hdlst:  .dw  0
; Кадровое прерывание - за 7680 тактов до строки 0 экрана, строка - 192
; такта: ждём ~13000 (шапка - 10 строк), и до следующего прохода луча кусок
; шапки готов.
HSYNC:  LDA  SCKIND
        DCR  A
        RNZ
        EI
        HLT
        LXI  B,420              ; 32 такта на круг
hsy1:   DCX  B
        MOV  A,B
        ORA  C
        JNZ  hsy1
        RET
; Имя файла в шапку: «D:ИМЯ.ТИП» без пробелов.
emkhd:  LXI  H,thnm
        MVI  B,14
emk0:   MVI  M,' '
        INX  H
        DCR  B
        JNZ  emk0
        LXI  D,thnm
        LDA  esf
        ADI  'A'-1
        STAX D
        INX  D
        MVI  A,':'
        STAX D
        INX  D
        LXI  H,esf+1
        MVI  B,8
        CALL emkn
        LDA  esf+9
        CPI  ' '
        RZ
        MVI  A,'.'
        STAX D
        INX  D
        MVI  B,3
emkn:   MOV  A,M
        CPI  ' '
        JZ   emk2
        STAX D
        INX  D
emk2:   INX  H
        DCR  B
        JNZ  emkn
        RET
; Число HL - цифрами в DE.. по таблице степеней BC; ведущие нули -
; пробелами (кроме последней цифры).
edec:   SHLD enum
        XCHG
        SHLD edst
        PUSH H
        MOV  H,B
        MOV  L,C
        SHLD etab
ed1:    LHLD etab
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        SHLD etab
        MOV  A,D
        ORA  E
        JZ   ed5
        LHLD enum
        MVI  B,'0'
ed2:    MOV  A,L
        SUB  E
        MOV  C,A
        MOV  A,H
        SBB  D
        JC   ed3
        MOV  H,A
        MOV  L,C
        INR  B
        JMP  ed2
ed3:    SHLD enum
        LHLD edst
        MOV  M,B
        INX  H
        SHLD edst
        JMP  ed1
ed5:    LHLD edst
        DCX  H
        XCHG
        POP  H
ed6:    CALL ecmp
        RZ
        MOV  A,M
        CPI  '0'
        RNZ
        MVI  M,' '
        INX  H
        JMP  ed6
etp5:   .dw  10000,1000,100,10,1,0
etp3:   .dw  100,10,1,0

; Строка 23 - чисто.
erow23: LXI  D,1700h
        MVI  B,1
        MVI  C,80
        MVI  A,R_CMD
        JMP  SC_FILL
; Сообщение HL в строке 23 (до следующей клавиши).
emsg:   PUSH H
        CALL erow23
        MVI  A,1
        STA  ocx
        POP  H
        MVI  A,R_MSG
        CALL oputr
        CALL SC_SHOW
        MVI  A,2
        STA  emsgf
        RET
; Сообщение до входа в редактор: клавиша - и назад к панелям.
emsgx:  CALL emsg
        CALL GETKEY
        CALL DRAWCMD
        JMP  SC_SHOW

; FM.EDT - долой (дом FM, пользователь 0).
edel:   CALL USER0
        MVI  C,16
        CALL ebef
        XRA  A
        STA  eef+12
        MVI  C,19
        CALL ebef
        JMP  USERBK
; Частые вызовы - короче.
ebsf:   LXI  D,esf
        JMP  BDOS
ebofc:  LXI  D,eofc
        JMP  BDOS
ebef:   LXI  D,eef
        JMP  BDOS
ecptb:  LXI  D,tb
        MVI  B,3
        JMP  ecpy
ecptc:  LXI  D,tc
        MVI  B,3
        JMP  ecpy

        INCLUDE ovwp.inc
        INCLUDE ovbar.inc

; ==== мелочи ========================================================================
; HL : DE - CY: HL < DE, Z: равны.
ecmp:   MOV  A,H
        CMP  D
        RNZ
        MOV  A,L
        CMP  E
        RET
ecpy:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ecpy
        RET
ecpy7:  MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ecpy7
        RET
ezero:  MVI  M,0
        INX  H
        DCR  B
        JNZ  ezero
        RET

tedt:   .db  'FM      EDT'
mro:    .db  'Файл только для чтения',0
mdir:   .db  'Нет места в каталоге',0
mfull:  .db  'FM.EDT: нет места на рабочем диске',0
mbadr:  .db  'Файл не читается - не записан',0
mfull2: .db  'Нет места - файл не записан',0
msav:   .db  'Запись...',0
mquit:  .db  'Правки не записаны. Выйти? (Y/N) ',0
mhsav:  .db  'Правки не записаны. Записать? (Y - да, N - нет, АР2 - отмена) ',0
thd:    .db  ' Правка  '
thnm:   .db  'C:XXXXXXXX.XXX'
        .db  '                           '
        .db  'Строка '
thln:   .db  '00000'
        .db  '  Колонка '
thcl:   .db  '000'
        .db  '  '
thmd:   .db  ' '
        .db  '  ',0
ebar:   LXI  H,tebar
        LXI  D,tebk
        JMP  obar
tebk:   .db  00h,01h,02h,03h,04h,0Ah,07h,1Bh   ; клавиши подписей tebar
; СТР (конец текста) и ↖ (начало) - без подписей: места нет, есть в помощи.
tebar:  .db  1,'F1',2,'Лист',18h,' '
        .db  1,' F2',2,'Запись '
        .db  1,' F3',2,'УдСтр '
        .db  1,' F4',2,'Лист',19h,' '
        .db  1,' F5',2,'Hex '
        .db  1,' ПС',2,'Нач/кон '
        .db  1,' СС+ЗБ',2,'УдЗн '
        .db  1,' АР2',2,'Выход     '
        .db  0
ecch:   .db  0,0
ehxf:   .db  0                  ; выход - в hex
epair:  .db  0                  ; erd = 3: первая из двух строк
escd:   .db  0                  ; сдвиг экрана: 1 - вверх, 2 - вниз
escf:   .db  0
esdir:  .db  0
escn:   .dw  0
efull:  .db  0                  ; FM.EDT: места на диске нет
emaxs:  .db  0                  ; FM.EDT: ячейки ниже - уже записаны

egs:    .dw  0
ege:    .dw  0
eln:    .db  0
eun:    .db  0
ek:     .db  0
esrec:  .dw  0
essz:   .dw  0
eseof:  .db  0
emod:   .db  0
elnum:  .dw  1
ecrow:  .db  0
ehoff:  .dw  0
ewant:  .dw  0
ecol:   .dw  0
ecc:    .dw  0
erd:    .db  0
ewset:  .db  0
emsgf:  .db  0
eptr:   .dw  0
ecnt:   .dw  0
echfn:  .db  0
eoidx:  .db  0
eoerr:  .db  0
enum:   .dw  0
edst:   .dw  0
etab:   .dw  0
eattr:  .ds  11
esl:    .ds  NSLOT              ; ячейка FM.EDT занята
elsl:   .ds  NSLOT              ; ячейки нижней стопки (0FFh - ссылка)
        .ds  3*NSLOT            ; места ссылок в исходном
eusl:   .ds  NSLOT              ; ячейки верхней стопки
        .ds  3*NSLOT
dlo:    .ds  3                  ; область правок
dhi:    .ds  3                  ; dhi, edd, eslf, eldel - подряд: обнуляются вместе
edd:    .ds  3
eslf:   .dw  0                  ; 0Ah в прочитанном исходном
eldel:  .dw  0                  ; 0Ah вставлено минус стёрто
esrc0:  .dw  0
icnt:   .db  0
ii:     .db  0
ij:     .db  0
ik:     .db  0
ibest:  .db  0
isgn:   .db  0
ivl:    .ds  9*NI
esend:  .ds  3                  ; конец исходного (байт), если eseof
eend:   .ds  3
tc:     .ds  3
ta:     .ds  3
tb:     .ds  3
eso:    .ds  1
esr:    .ds  2
escnt:  .ds  2
esdst:  .ds  2
esnk:   .ds  1
esf:    .ds  36
eef:    .ds  36
eofc:   .ds  36
ebuf:   .ds  128
eobuf:  .ds  128
eprr:   .db  0
eprf:   .db  0
eprs:   .db  0
eprp:   .dw  0

        END
