; Драйвер экрана: процессор пишет знаки прямо в видеопамять. Без блиттера,
; на любой машине; видно и на телевизоре. Встаёт в SCRDRV, входы -- в
; layout.inc.
;
; Экран 80 x 25, знакоместо 6 x 10. Строка экрана r, строка знака y (0 --
; верх) -- линия развёртки 0FFh - 10*r - y: сдвиг экрана после очистки
; консолью -- FFh у обеих ОС. Колонка c -- пары точек 3*c + 8 .. 3*c + 10
; (у обеих ОС слева 8 пустых пар). Левые точки знака (0, 2, 4) -- план C000h,
; правые (1, 3, 5) -- A000h.
;
; Восемь знаков c = 8g .. 8g+7 -- ровно три байта плана, колонки 3g+1..3g+3.
; Строка знаков рисуется такими группами: биты знаков собираются в регистрах
; (GRPL -- левые точки, GRPR -- правые) и пишутся целыми байтами; читать
; байт экрана приходится только на краях строки. Шрифт -- по страницам строк
; (FONT + y*256 + код, fm/tools/mkfont.py): строку знака достаёт MOV A,M.
; Байт шрифта: левые точки в разрядах 7..5, правые -- в 4..2.

        INCLUDE layout.inc
        ORG  SCRDRV
        JMP  C_INIT
        JMP  C_PUTS
        JMP  C_FILL
        JMP  C_SHOW
        JMP  C_DONE
        JMP  C_SYS
        RET                     ; SC_BLNK: цвета -- ядро через OS_COLR
        NOP
        NOP
        JMP  C_PTR
        RET                     ; SC_WAIT: кольца нет
        NOP
        NOP

C_INIT: MVI  C,2                ; экран -- чистый: очистка консолью; сдвиг FFh
        MVI  E,1Fh              ; ставим сами: на Векторе после прокрутки
        CALL BDOS               ; T-72 его при очистке не сбрасывает
        MVI  A,0FFh
        JMP  OS_SSCR

C_SHOW: RET
C_DONE: JMP  PHIDE

; Экран системы: процессор рисует в той же видеопамяти, ядро вернёт его из
; подкачки само.
C_SYS:  CALL PHIDE
        ORI  1
        RET

; ---- строка ------------------------------------------------------------------
; HL -- строка (КОИ-8, до 0), D -- строка экрана, E -- колонка, A -- роль.
C_PUTS: CALL PHIDE
        STA  CPROL
        CALL ROLINV
        MOV  A,D
        STA  ROW
        MOV  A,E
        STA  COL0
        PUSH H                  ; длина -> B, без хвоста пробелов -> C
        MVI  B,0
        MVI  C,0
cp1:    MOV  A,M
        ORA  A
        JZ   cp2
        INR  B
        INX  H
        CPI  ' '
        JZ   cp1
        MOV  C,B
        JMP  cp1
cp2:    POP  H
        MOV  A,B                ; хвост пробелов -- заливкой, как C_FILL: она
        SUB  C                  ; вчетверо быстрее знаков (строка списка
        STA  CPTL               ; НЖМД -- 5 знаков и 33 пробела)
        MOV  A,C
        STA  CPT
        MOV  B,C
        ORA  A
        JZ   cptl
        LDA  CPTL
        ORA  A
        JZ   cp2a
        LXI  D,cptl
        PUSH D
cp2a:   LDA  COL0               ; последняя колонка
        ADD  B
        DCR  A
        STA  COL1
        LDA  COL0               ; группы g0..g1
        RRC
        RRC
        RRC
        ANI  1Fh
        STA  G0
        MOV  C,A
        LDA  COL1
        RRC
        RRC
        RRC
        ANI  1Fh
        SUB  C
        INR  A
        STA  NG
        PUSH H                  ; коды: пробелы на все группы
        ADD  A
        ADD  A
        ADD  A
        MOV  C,A
        LXI  H,CODES
cp3:    MVI  M,' '
        INX  H
        DCR  C
        JNZ  cp3
        LDA  G0                 ; и знаки строки с COL0 - 8*g0, в CP866
        ADD  A
        ADD  A
        ADD  A
        MOV  C,A
        LDA  COL0
        SUB  C
        MOV  E,A
        MVI  D,0
        LXI  H,CODES
        DAD  D
        XCHG                    ; DE -- куда
        POP  H                  ; HL -- откуда
cp4:    MOV  A,M
        ORA  A
        JZ   cp6
        JP   cp5
        PUSH H
        ANI  7Fh
        MOV  C,A
        MVI  B,0
        LXI  H,KOI866
        DAD  B
        MOV  A,M
        POP  H
cp5:    STAX D
        INX  H
        INX  D
        JMP  cp4
cp6:    LDA  NG                 ; конец кодов -- младший байт (CODES короче
        ADD  A                  ; 256: младший байт до конца не повторится)
        ADD  A
        ADD  A
        MOV  E,A
        MVI  D,0
        LXI  H,CODES
        DAD  D
        MOV  A,L
        STA  gle+1
        STA  gre+1
        CALL MASKS
        LDA  G0                 ; OUT[0] -- колонка байтов 3*g0 + 1
        MOV  C,A
        ADD  A
        ADD  C
        INR  A
        MOV  C,A
        LDA  BCA
        SUB  C
        STA  OFF
        CALL LINE0
        LXI  H,FONT             ; H -- страница строки 0 шрифта
        MOV  A,H
        STA  FPAGE
        MVI  A,10
        STA  YCNT
cp7:    LDA  FPAGE              ; B -- страница строки шрифта: LDAX B
        MOV  B,A
        LXI  H,OUTC             ; левые точки -- OUTC
        LXI  D,CODES
cp8:    CALL GRPL
        MOV  A,E
gle:    CPI  0
        JNZ  cp8
        LXI  H,OUTA             ; правые -- OUTA
        LXI  D,CODES
cp9:    CALL GRPR
        MOV  A,E
gre:    CPI  0
        JNZ  cp9
        CALL OS_WOFF            ; в видеопамять
        LDA  OFF
        MOV  E,A
        MVI  D,0
        LXI  H,OUTC
        DAD  D
        XCHG
        MVI  A,0C0h
        CALL WRPL
        LDA  OFF
        MOV  E,A
        MVI  D,0
        LXI  H,OUTA
        DAD  D
        XCHG
        MVI  A,0A0h
        CALL WRPL
        CALL OS_WON
        LXI  H,LINE             ; следующая линия, следующая строка шрифта
        DCR  M
        LXI  H,FPAGE
        INR  M
        LXI  H,YCNT
        DCR  M
        JNZ  cp7
        RET

; Группа из 8 кодов с DE (DE += 8), B -- страница строки шрифта: левые точки
; (разряды 7..5 байта шрифта) -- в три байта с HL (HL += 3). Байт копится в
; самой памяти (ORA M): регистров на него нет, C -- код знака, потом -- запас.
; Пробел (точек нет) -- без шрифта: в строке панели их больше половины.
GRPL:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls0
        MOV  C,A
        LDAX B
        ANI  0E0h
        MOV  M,A
        JMP  gls0a
gls0:    MVI  M,0
gls0a:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls1
        MOV  C,A
        LDAX B
        RRC
        RRC
        RRC
        ANI  1Ch
        ORA  M
        MOV  M,A
gls1:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls2
        MOV  C,A
        LDAX B
        RLC
        RLC
        MOV  C,A
        ANI  03h
        ORA  M
        MOV  M,A
        INX  H
        MOV  A,C
        ANI  80h
        MOV  M,A
        JMP  gls2a
gls2:    INX  H
        MVI  M,0
gls2a:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls3
        MOV  C,A
        LDAX B
        RRC
        ANI  70h
        ORA  M
        MOV  M,A
gls3:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls4
        MOV  C,A
        LDAX B
        RRC
        RRC
        RRC
        RRC
        ANI  0Eh
        ORA  M
        MOV  M,A
gls4:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls5
        MOV  C,A
        LDAX B
        RLC
        MOV  C,A
        ANI  01h
        ORA  M
        MOV  M,A
        INX  H
        MOV  A,C
        ANI  0C0h
        MOV  M,A
        JMP  gls5a
gls5:    INX  H
        MVI  M,0
gls5a:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls6
        MOV  C,A
        LDAX B
        RRC
        RRC
        ANI  38h
        ORA  M
        MOV  M,A
gls6:
        LDAX D
        INX  D
        CPI  ' '
        JZ   gls7
        MOV  C,A
        LDAX B
        RLC
        RLC
        RLC
        ANI  07h
        ORA  M
        MOV  M,A
gls7:
        INX  H
        RET

GRPR:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs0
        MOV  C,A
        LDAX B
        RLC
        RLC
        RLC
        ANI  0E0h
        MOV  M,A
        JMP  grs0a
grs0:    MVI  M,0
grs0a:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs1
        MOV  C,A
        LDAX B
        ANI  1Ch
        ORA  M
        MOV  M,A
grs1:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs2
        MOV  C,A
        LDAX B
        RRC
        RRC
        RRC
        MOV  C,A
        ANI  03h
        ORA  M
        MOV  M,A
        INX  H
        MOV  A,C
        ANI  80h
        MOV  M,A
        JMP  grs2a
grs2:    INX  H
        MVI  M,0
grs2a:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs3
        MOV  C,A
        LDAX B
        RLC
        RLC
        ANI  70h
        ORA  M
        MOV  M,A
grs3:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs4
        MOV  C,A
        LDAX B
        RRC
        ANI  0Eh
        ORA  M
        MOV  M,A
grs4:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs5
        MOV  C,A
        LDAX B
        RRC
        RRC
        RRC
        RRC
        MOV  C,A
        ANI  01h
        ORA  M
        MOV  M,A
        INX  H
        MOV  A,C
        ANI  0C0h
        MOV  M,A
        JMP  grs5a
grs5:    INX  H
        MVI  M,0
grs5a:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs6
        MOV  C,A
        LDAX B
        RLC
        ANI  38h
        ORA  M
        MOV  M,A
grs6:
        LDAX D
        INX  D
        CPI  ' '
        JZ   grs7
        MOV  C,A
        LDAX B
        RRC
        RRC
        ANI  07h
        ORA  M
        MOV  M,A
grs7:
        INX  H
        RET

; ---- прямоугольник --------------------------------------------------------------
; D, E -- угол, B -- строк, C -- колонок, A -- роль: залить фоном роли.
C_FILL: CALL PHIDE
        CALL ROLINV
        MOV  A,D
        STA  ROW
        MOV  A,E
        STA  COL0
        ADD  C
        DCR  A
        STA  COL1
        MOV  A,B
        STA  NROWS
        CALL MASKS
cf1:    CALL LINE0
        MVI  A,10
        STA  YCNT
cf2:    CALL OS_WOFF
        LXI  D,ZBUF
        MVI  A,0C0h
        CALL WRPL
        LXI  D,ZBUF
        MVI  A,0A0h
        CALL WRPL
        CALL OS_WON
        LXI  H,LINE
        DCR  M
        LXI  H,YCNT
        DCR  M
        JNZ  cf2
        LXI  H,ROW
        INR  M
        LXI  H,NROWS
        DCR  M
        JNZ  cf1
        RET

cptl:   LDA  CPTL
        ORA  A
        RZ
        MOV  C,A
        LDA  CPT
        MOV  B,A
        LDA  COL0
        ADD  B
        MOV  E,A
        LDA  ROW
        MOV  D,A
        MVI  B,1
        LDA  CPROL
        JMP  C_FILL
CPROL:  .db  0
CPT:    .db  0
CPTL:   .db  0

; ---- указатель мыши -----------------------------------------------------------
; Выворотка знакоместа (оба плана, все 10 линий); повторная -- гасит. Рисует
; поверх указателя только сам драйвер, поэтому любая отрисовка (C_PUTS,
; C_FILL, C_DONE, C_SYS) сначала его прячет; ядро покажет снова на следующем
; кадре опроса.
C_PTR:  ORA  A
        JZ   PHIDE
        LDA  PVIS
        ORA  A
        JZ   cpt1
        LHLD PCELL
        MOV  A,L
        CMP  E
        JNZ  cpt0
        MOV  A,H
        CMP  D
        RZ                      ; уже там
cpt0:   PUSH D
        CALL PXOR               ; со старого места
        POP  D
cpt1:   XCHG
        SHLD PCELL
        JMP  PXOR
PHIDE:  PUSH PSW                ; A -- роль у C_PUTS, C_FILL: цел
        LDA  PVIS
        ORA  A
        CNZ  PXOR
        POP  PSW
        RET
PXOR:   PUSH H
        PUSH D
        PUSH B
        LDA  PVIS
        XRI  1
        STA  PVIS
        LHLD PCELL              ; L -- колонка, H -- строка
        MOV  A,H                ; линия верха: 0FFh - 10*строка
        ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        CMA
        MOV  B,A
        MOV  A,L                ; p0 = 3*колонка + 8
        ADD  A
        ADD  L
        ADI  8
        MOV  C,A
        ANI  7
        MOV  H,A
        LXI  D,0E000h           ; маска: E000h >> (p0 & 7)
px1:    DCR  H
        JM   px2
        ORA  A
        MOV  A,D
        RAR
        MOV  D,A
        MOV  A,E
        RAR
        MOV  E,A
        JMP  px1
px2:    MOV  A,C
        RRC
        RRC
        RRC
        ANI  1Fh
        MOV  C,A                ; столбец байт
        CALL OS_WOFF
        MVI  A,0C0h
        CALL px3
        MVI  A,0A0h
        CALL px3
        CALL OS_WON
        POP  B
        POP  D
        POP  H
        RET
px3:    ADD  C
        MOV  H,A
        MOV  L,B
        MVI  A,10
px4:    PUSH PSW
        MOV  A,M
        XRA  D
        MOV  M,A
        INR  H
        MOV  A,M
        XRA  E
        MOV  M,A
        DCR  H
        DCR  L
        POP  PSW
        DCR  A
        JNZ  px4
        RET
PVIS:   .db  0
PCELL:  .dw  0

; ---- общее ---------------------------------------------------------------------
; Негатив роли A -- в INV (0 или FFh). Регистры, кроме A, целы.
ROLINV: PUSH H
        PUSH D
        MOV  E,A
        ADD  A
        ADD  E
        MOV  E,A
        MVI  D,0
        LXI  H,ROLES+2
        DAD  D
        MOV  A,M
        STA  INV
        POP  D
        POP  H
        RET

; LINE = 0FFh - 10 * ROW.
LINE0:  LDA  ROW
        ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        CMA
        STA  LINE
        RET

; Колонки байтов и маски краёв для колонок COL0..COL1: BCA -- первая, NB --
; сколько, FMASK, LMASK -- точки строки в первом и в последнем байте, SMASK --
; в единственном (если NB = 1).
MASKS:  LDA  COL0               ; p0 = 3*COL0 + 8
        MOV  B,A
        ADD  A
        ADD  B
        ADI  8
        MOV  B,A
        RRC
        RRC
        RRC
        ANI  1Fh
        STA  BCA
        MOV  A,B                ; FMASK = FFh >> (p0 & 7)
        ANI  7
        MOV  C,A
        MVI  A,0FFh
        CALL SHRA
        STA  FMASK
        LDA  COL1               ; p1 = 3*COL1 + 10
        MOV  B,A
        ADD  A
        ADD  B
        ADI  10
        MOV  B,A
        RRC
        RRC
        RRC
        ANI  1Fh
        MOV  D,A
        LDA  BCA
        CMA
        INR  A
        ADD  D
        INR  A
        STA  NB
        MOV  A,B                ; LMASK = не (FFh >> ((p1 & 7) + 1))
        ANI  7
        INR  A
        MOV  C,A
        MVI  A,0FFh
        CALL SHRA
        CMA
        STA  LMASK
        MOV  B,A
        LDA  FMASK
        ANA  B
        STA  SMASK
        RET
SHRA:   MOV  B,A                ; A >> C (логически)
sh1:    MOV  A,C
        ORA  A
        MOV  A,B
        RZ
        ORA  A
        RAR
        MOV  B,A
        DCR  C
        JMP  sh1

; Байты с DE -- в план A (старший байт адреса), колонки BCA.., линия LINE,
; NB штук; края -- по маскам, всё -- с негативом INV. Окно уже погашено.
WRPL:   MOV  B,A
        LDA  BCA
        ADD  B
        MOV  H,A
        LDA  LINE
        MOV  L,A
        LDA  NB
        MOV  B,A
        LDA  INV
        MOV  C,A
        LDAX D                  ; первый байт
        INX  D
        XRA  C
        DCR  B
        JNZ  wr1
        MOV  C,A
        LDA  SMASK              ; он же и последний
        JMP  RMW
wr1:    PUSH B
        MOV  C,A
        LDA  FMASK
        CALL RMW
        POP  B
        INR  H
        DCR  B                  ; середина -- целыми байтами
        JZ   wr3
wr2:    LDAX D
        INX  D
        XRA  C
        MOV  M,A
        INR  H
        DCR  B
        JNZ  wr2
wr3:    LDAX D                  ; последний
        XRA  C
        MOV  C,A
        LDA  LMASK
; Байт C -- в (HL) по маске A: остальные точки байта -- как были. DE цел.
RMW:    PUSH D
        MOV  D,A
        MOV  A,C
        ANA  D
        MOV  E,A
        MOV  A,D
        CMA
        ANA  M
        ORA  E
        MOV  M,A
        POP  D
        RET

INV:    .db  0
ROW:    .db  0
COL0:   .db  0
COL1:   .db  0
G0:     .db  0
NG:     .db  0
NROWS:  .db  0
BCA:    .db  0
NB:     .db  0
OFF:    .db  0
FMASK:  .db  0
LMASK:  .db  0
SMASK:  .db  0
LINE:   .db  0
YCNT:   .db  0
FPAGE:  .db  0
CODES:  .ds  88
OUTC:   .ds  33
OUTA:   .ds  33
ZBUF:   .ds  33
        END
