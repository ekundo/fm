; Накладка M_EDIT: встроенный редактор текста («4», своё у FM).
;
; Текст -- буфер с разрывом в рабочем буфере W0..W1 (12 КБ): до курсора --
; [W0, egs), после -- [ege, W1). Что не влезло -- в FM.EDT на доме FM
; (пользователь 0, произвольный доступ), кусками по 2 КБ в ячейках (ячейка k
; -- записи 16k..16k+15): начало текста -- стопка elsl (eln кусков, по
; порядку), продолжение за окном -- стопка eusl (eun, в обратном порядке).
; Ячейка подкачанного куска свободна снова (esl): усечь файл CP/M не умеет, а
; так FM.EDT не длиннее текста. Дальше -- непрочитанный хвост исходного файла
; (с записи esrec).
; ebal держит по обе стороны курсора до KEEP байт и разрыв не меньше 1 КБ.
; Исходный файл до записи не трогается: F2 пишет ИМЯ.$$$, стирает старый и
; переименовывает новый. Конец текста -- первый 1Ah или конец файла.
; Перевод строки -- 0Ah (0Dh перед ним не виден и стирается вместе с ним).

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  eedit              ; 0

ROWD    EQU  23
        INCLUDE ovui.inc

W0      EQU  WBUF
W1      EQU  WBUFEND
ERW     EQU  22                 ; строк текста на экране: 1..22
CHK     EQU  2048               ; кусок обмена с FM.EDT
KEEP    EQU  3072               ; столько держать по сторонам курсора
NSLOT   EQU  64                 ; ячеек FM.EDT (128 КБ)

eedit:  CALL CURREC             ; файл под курсором; строка пользователя -- нет
        RZ
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        RM
        PUSH H                  ; признаки -- как есть (вернуть после записи)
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
        LDA  eattr+8            ; только для чтения -- не правим
        ORA  A
        LXI  H,mro
        JM   emsgx
        LXI  D,esf
        MVI  C,15
        CALL BDOS
        CPI  0FFh
        RZ
        CALL essz0
        LDA  HOME               ; FM.EDT -- дом FM, пользователь 0, заново
        STA  eef
        LXI  H,tedt
        LXI  D,eef+1
        MVI  B,11
        CALL ecpy
        LXI  H,eef+12
        MVI  B,24
        CALL ezero
        CALL USER0
        LXI  D,eef
        MVI  C,19
        CALL BDOS
        LXI  D,eef
        MVI  C,22
        CALL BDOS
        CALL USERBK
        INR  A
        LXI  H,mdir
        JZ   emsgx
        LXI  H,W0
        SHLD egs
        LXI  H,W1
        SHLD ege
        LXI  H,esl              ; ячейки FM.EDT -- свободны
        MVI  B,NSLOT
        CALL ezero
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
        LXI  H,esh              ; копия экрана -- «ничего не выведено»
        LXI  B,ERW*80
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
        CALL BARDRW

; ==== главный цикл ==================================================================
eloop:  CALL ebal
        CALL eccol
        LDA  ewset              ; сдвиг по строке -- колонка запоминается
        ORA  A
        JZ   el1
        LHLD ecol
        SHLD ewant
el1:    CALL edraw
        MVI  A,1
        STA  erd
        STA  ewset
        MVI  A,2                ; мышь -- как над командной строкой: щелчок не
        CALL GETKM              ; ВК (вставил бы перевод строки)
        LXI  H,eloop
        PUSH H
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
        CPI  09h
        JZ   eins
        CPI  ' '
        RC
        JMP  eins

; ==== клавиши =======================================================================
kleft:  CALL gleft
        RC
        CPI  0Ah
        RNZ
        CALL pprev              ; через перевод строки -- и 0Dh перед ним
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
crup:   LDA  ecrow              ; строка курсора на экране -- выше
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

; ↖ -- начало текста, СТР -- конец: текст окна переносится через разрыв
; одной пересылкой (по знаку -- секунды на 27 КБ), номер строки -- по счёту 0Ah.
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
        JZ   kef1
        MOV  B,H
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
        LXI  H,W1
        SHLD ege
kef1:   CALL emore
        JZ   kef2
        CALL ebal
        CALL ealen
        MOV  A,H
        ORA  L
        JNZ  keof
kef2:   MVI  A,ERW-1
        STA  ecrow
        JMP  crx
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

; ПС: в начале строки -- в конец, иначе -- в начало.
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
        JMP  crdn

; ЗБ: знак перед курсором (перевод строки -- вместе с 0Dh).
kbs:    CALL ebof
        RZ
        LHLD egs
        DCX  H
        SHLD egs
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
        JMP  crup

; F5: знак под курсором.
kdel:   CALL eeof
        RZ
        LHLD ege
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
        INX  H
        SHLD ege
        CPI  0Ah
        JNZ  kdl1
        JMP  crx

; АР2: выход; правки не записаны -- вопрос.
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

; Знак A -- перед курсором. CY -- места нет.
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
ei1:    POP  B
        LHLD egs
        MOV  M,B
        INX  H
        SHLD egs
        MVI  A,1
        STA  emod
        ORA  A
        RET

; ==== движение курсора ==============================================================
; На знак влево: A -- знак, CY -- начало текста.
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
; На знак вправо: A -- знак, CY -- конец текста.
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
; Z -- курсор в начале текста (до того -- подкачка, если ОЗУ кончилось).
ebof:   LHLD egs
        LXI  D,W0
        CALL ecmp
        RNZ
        CALL ebal
        LHLD egs
        LXI  D,W0
        JMP  ecmp
; Z -- курсор в конце текста.
eeof:   LHLD ege
        LXI  D,W1
        CALL ecmp
        RNZ
        CALL ebal
        LHLD ege
        LXI  D,W1
        JMP  ecmp
; Знак перед курсором (в начале -- 0) и за ним (в конце -- 0).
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
; От начала строки -- вправо до колонки ewant (не дальше конца строки).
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
; На строку вверх (к колонке ewant). CY -- выше строк нет.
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
; На строку вниз. CY -- ниже строк нет.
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
        CALL eblen              ; разрыв мал -- отдать кусок большей стороны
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
; NZ -- за окном есть текст (в FM.EDT или в исходном файле).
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

; Начало окна -- в нижнюю область, сколько можно кусков (до курсора
; остаётся не меньше KEEP), пересылка -- одна. CY -- не вышло ни одного.
spb:    LXI  H,W0
        SHLD eptr
        XRA  A
        STA  ek
sb1:    LHLD eptr
        XCHG
        CALL eout
        JC   sb3
        LXI  H,eln
        MOV  E,M
        INR  M
        MVI  D,0
        LXI  H,elsl
        DAD  D
        MOV  M,A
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
; Конец окна -- в верхнюю область (так же, с конца). CY -- не вышло.
spa:    LXI  H,W1-CHK
        SHLD eptr
        XRA  A
        STA  ek
sa1:    LHLD eptr
        XCHG
        CALL eout
        JC   sa3
        LXI  H,eun
        MOV  E,M
        INR  M
        MVI  D,0
        LXI  H,eusl
        DAD  D
        MOV  M,A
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
; Последний кусок нижней области -- в начало окна.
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
; Последний кусок верхней области -- в конец окна.
rfa:    LXI  H,eun
        DCR  M
        CALL emkdn
        LDA  eun
        LXI  H,eusl
        LXI  D,W1-CHK
        JMP  ein
; Кусок исходного файла (до 1Ah) -- в конец окна.
rfs:    CALL emkdn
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
        LHLD eptr
        XCHG
        MVI  C,26
        CALL BDOS
        LHLD esrec
        SHLD esf+33
        XRA  A
        STA  esf+35
        LXI  D,esf
        MVI  C,33
        CALL BDOS
        ORA  A
        JNZ  rs8
        LHLD esrec
        INX  H
        SHLD esrec
        LHLD eptr
        MVI  B,128
rs2:    MOV  A,M
        CPI  1Ah
        JZ   rs7
        INX  H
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
rs7:    LDA  eptr               ; 1Ah -- конец текста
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
rs9:    LHLD ecnt               ; кусок неполный -- сдвинуть к W1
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
; Кусок с DE -- в свободную ячейку. A -- ячейка; CY -- ячеек или места нет.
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
eo2:    MVI  M,1
        PUSH H
        PUSH B
        MOV  A,B
        CALL er16
        MVI  A,34
        CALL echk
        POP  B
        POP  H
        MOV  A,B
        RZ
        MVI  M,0                ; не записалось -- ячейка свободна
        STC
        RET
; Кусок из ячейки стопки HL[A] -- в DE, ячейка -- свободна.
ein:    MOV  C,A
        MVI  B,0
        DAD  B
        MOV  A,M
        LXI  H,esl
        MOV  C,A
        DAD  B
        MVI  M,0
        CALL er16
        MVI  A,33
        JMP  echk
; HL = A * 16 (первая запись ячейки A).
er16:   MOV  L,A
        MVI  H,0
ex16:   DAD  H
        DAD  H
        DAD  H
        DAD  H
        RET
; 16 записей FM.EDT с HL через DE: A -- 33 чтение, 34 запись. NZ -- ошибка.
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
; Запись HL FM.EDT через DE: A -- функция. NZ -- ошибка.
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
; Пересылки: emvdn -- BC байт с HL в DE по возрастанию; emvup -- BC байт,
; HL и DE -- концы, по убыванию.
emvdn:  MOV  A,C                ; остаток BC mod 8 -- по байту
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
ez1:    LXI  D,esf
        MVI  C,35
        CALL BDOS
        LHLD esf+33
        SHLD essz
        RET

; ==== запись (F2) ===================================================================
; ИМЯ.$$$ на диске файла: нижняя область, окно, верхняя область (куски в
; обратном порядке), хвост исходного; потом старый -- стереть, новый --
; переименовать, признаки -- вернуть. Удалась -- выход из редактора.
esave:  LXI  H,msav
        CALL emsg
        LXI  H,esf
        LXI  D,eofc
        MVI  B,9
        CALL ecpy
        MVI  A,'$'
        STAX D
        INX  D
        STAX D
        INX  D
        STAX D
        LXI  H,eofc+12
        MVI  B,24
        CALL ezero
        LXI  D,eofc
        MVI  C,19
        CALL BDOS
        LXI  D,eofc
        MVI  C,22
        CALL BDOS
        INR  A
        LXI  H,mdir
        JZ   emsg
        XRA  A
        STA  eoidx
        STA  eoerr
        LXI  H,elsl             ; нижняя стопка -- по порядку
        LDA  eln
esv1:   ORA  A
        JZ   esv2
        PUSH PSW
        MOV  A,M
        INX  H
        PUSH H
        CALL eslot
        POP  H
        POP  PSW
        DCR  A
        JMP  esv1
esv2:   LXI  H,W0               ; окно
        LHLD egs
        XCHG
        LXI  H,W0
        CALL eputr
        LHLD ege
        LXI  D,W1
        CALL eputr
        LDA  eun                ; верхняя -- с конца
esv3:   ORA  A
        JZ   esv5
        DCR  A
        PUSH PSW
        MOV  E,A
        MVI  D,0
        LXI  H,eusl
        DAD  D
        MOV  A,M
        CALL eslot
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
        LXI  D,ebuf
        MVI  C,26
        CALL BDOS
        POP  H
        PUSH H
        SHLD esf+33
        XRA  A
        STA  esf+35
        LXI  D,esf
        MVI  C,33
        CALL BDOS
        ORA  A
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
esv8:   MVI  A,1Ah              ; конец текста, запись -- до конца
        CALL eputb
esv9:   LDA  eoidx
        ORA  A
        JZ   esv10
        MVI  A,1Ah
        CALL eputb
        JMP  esv9
esv10:  LXI  D,eofc
        MVI  C,16
        CALL BDOS
        INR  A
        JNZ  esv11
        INR  A
        STA  eoerr
esv11:  LDA  eoerr
        ORA  A
        JZ   esv12
        LXI  D,eofc             ; не вышло -- новый долой, правка дальше
        MVI  C,19
        CALL BDOS
        LXI  H,mfull2
        JMP  emsg
esv12:  XRA  A                  ; старый -- стереть
        STA  esf+12
        LXI  D,esf
        MVI  C,19
        CALL BDOS
        LXI  H,esf+1            ; ИМЯ.$$$ -> ИМЯ.ТИП
        LXI  D,eofc+17
        MVI  B,11
        CALL ecpy
        XRA  A
        STA  eofc+12
        STA  eofc+16
        LXI  D,eofc
        MVI  C,23
        CALL BDOS
        LXI  H,eattr            ; признаки -- как были
        LXI  D,esf+1
        MVI  B,11
        CALL ecpy
        LXI  D,esf
        MVI  C,30
        CALL BDOS
        LDA  ACTIVE             ; каталог панели -- заново; другой -- тоже, если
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
esv13:
        POP  H                  ; мимо eloop
        JMP  eexit
; Ячейка A FM.EDT -- в новый файл.
eslot:  CALL er16
        MVI  B,16
es1:    PUSH B
        PUSH H
        MVI  A,33
        LXI  D,ebuf
        CALL efio
        CALL eprec
        POP  H
        INX  H
        POP  B
        DCR  B
        JNZ  es1
        RET
; Запись ebuf -- в новый файл.
eprec:  LXI  H,ebuf
        LXI  D,ebuf+128
; [HL, DE) -- в новый файл.
eputr:  CALL ecmp
        RNC
        MOV  A,M
        CALL eputb
        INX  H
        JMP  eputr
; Байт A -- в новый файл (запись -- по заполнении).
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
        LXI  D,eofc
        MVI  C,21
        CALL BDOS
        ORA  A
        RZ
        STA  eoerr
        RET

; Выход: FM.EDT -- долой, экран -- панелям.
eexit:  CALL USER0
        LXI  D,eef
        MVI  C,16
        CALL BDOS
        XRA  A
        STA  eef+12
        LXI  D,eef
        MVI  C,19
        CALL BDOS
        CALL USERBK
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        JMP  REDRAW

; ==== экран =========================================================================
; Колонка курсора -> ecol; ehoff -- так, чтобы курсор был виден.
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
; HL -- начало строки курсора (в ОЗУ до курсора).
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

; Перерисовка: erd = 2 -- всё, 1 -- строка курсора; шапка -- всегда.
edraw:  CALL ehead
        LDA  emsgf              ; сообщение строки 23 -- до следующей клавиши
        ORA  A
        JZ   ed0
        DCR  A
        STA  emsgf
        CZ   erow23
ed0:    CALL ecls
        LDA  erd
        CPI  2
        JZ   edf
        CALL erl
        LDA  ecrow
        CALL eprow
        JMP  ecur
edf:    LDA  ecrow              ; верх экрана -- ecrow строк выше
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
edf2:   MOV  A,B                ; выше текста нет -- курсор выше на экране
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
ecur:   LHLD ege                ; курсор -- знак под ним негативом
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
        LHLD ehoff
        XCHG
        LHLD ecol
        MOV  A,L
        SUB  E
        MOV  E,A
        LDA  ecrow
        INR  A
        MOV  D,A
        PUSH D
        LXI  H,ecch
        MVI  A,R_CURS
        CALL SC_PUTS
        POP  D                  ; клетка курсора в копии -- «не то», чтобы
        PUSH D                  ; потом вывелась заново
        DCR  D
        MOV  A,D
        CALL eshrow
        POP  D
        MVI  D,0
        DAD  D
        MVI  M,0
        JMP  SC_SHOW
; elb -- в строку экрана A+1. Выводится только кусок, где elb отличается от
; копии экрана esh (вывод знака процессором дорог: строка целиком -- 1/15 с).
eprow:  STA  eprr
        CALL eshrow
        XCHG                    ; DE -- копия строки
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
        XCHG                    ; DE -- копия[79]
        LXI  H,elb+79
        MVI  B,79
ep3:    LDAX D
        CMP  M
        JNZ  ep4
        DCX  H
        DCX  D
        DCR  B
        JMP  ep3
ep4:    INX  H                  ; elb[последний+1] -- 0 на время вывода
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
; Строка текста с HL -- в elb (80 знаков с колонки ehoff); HL -- начало
; следующей. Текст кончился -- elb из пробелов.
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
; HL на разрыве -- за него. Z -- конец текста.
eskip:  XCHG
        LHLD egs
        XCHG
        CALL ecmp
        JNZ  esk1
        LHLD ege
esk1:   LXI  D,W1
        JMP  ecmp
; Знак A -- в elb на место колонки ecc (если видна); ecc -- дальше.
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

; Шапка (строка 0): имя, строка и колонка курсора, «*» -- есть правки.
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
        LXI  H,thd
        LXI  D,0000h
        MVI  A,R_HACT
        JMP  SC_PUTS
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
; Число HL -- цифрами в DE.. по таблице степеней BC; ведущие нули --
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

; Строка 23 -- чисто.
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
; Сообщение до входа в редактор: клавиша -- и назад к панелям.
emsgx:  CALL emsg
        CALL GETKEY
        CALL DRAWCMD
        JMP  SC_SHOW

; ==== мелочи ========================================================================
; HL : DE -- CY: HL < DE, Z: равны.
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
mfull:  .db  'FM.EDT: нет места на диске FM',0
mfull2: .db  'Нет места -- файл не записан',0
msav:   .db  'Запись...',0
mquit:  .db  'Правки не записаны. Выйти? (Y/N) ',0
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
tebar:  .db  1,'F1',2,'Назад '
        .db  1,' F2',2,'Запись '
        .db  1,' F3',2,'УдСтр '
        .db  1,' F4',2,'Дальше '
        .db  1,' F5',2,'УдЗн '
        .db  1,' ПС',2,'Нач/кон '
        .db  1,' CTP',2,'Конец '
        .db  1,' АР2',2,'Выход     '
        .db  0
ecch:   .db  0,0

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
elsl:   .ds  NSLOT              ; ячейки нижней стопки
eusl:   .ds  NSLOT              ; ячейки верхней стопки
esf:    .ds  36
eef:    .ds  36
eofc:   .ds  36
ebuf:   .ds  128
eobuf:  .ds  128
elb:    .ds  81
eprr:   .db  0
eprf:   .db  0
eprs:   .db  0
eprp:   .dw  0
esh:    .ds  ERW*80

        END
