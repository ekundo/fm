; Драйвер экрана: процессор пишет знаки прямо в видеопамять. Без блиттера,
; на любой машине; видно и на телевизоре. Встаёт в SCRDRV, входы - в
; layout.inc.
;
; Экран 80 x 25, знакоместо 6 x 10. Строка экрана r, строка знака y (0 -
; верх) - линия развёртки 0FFh - 10*r - y: сдвиг экрана после очистки
; консолью - FFh у обеих ОС. Колонка c - пары точек 3*c + 8 .. 3*c + 10
; (у обеих ОС слева 8 пустых пар). Левые точки знака (0, 2, 4) - план C000h,
; правые (1, 3, 5) - A000h.
;
; Восемь знаков c = 8g .. 8g+7 - ровно три байта плана, колонки 3g+1..3g+3.
; Строка знаков рисуется такими группами: биты знаков собираются в регистрах
; (GRPL - левые точки, GRPR - правые) и пишутся целыми байтами; читать
; байт экрана приходится только на краях строки. Шрифт - по страницам строк
; (FONT + y*256 + код, fm/tools/mkfont.py): строку знака достаёт MOV A,M.
; Байт шрифта: левые точки в разрядах 7..5, правые - в 4..2.

        INCLUDE layout.inc
        ORG  SCRDRV
        JMP  C_INIT
        JMP  C_PUTS
        JMP  C_FILL
        RET                     ; SC_SHOW: рисуем сразу
        NOP
        NOP
        JMP  PHIDE              ; SC_DONE
        JMP  C_SYS
        RET                     ; SC_BLNK: цвета - ядро через OS_COLR
        NOP
        NOP
        JMP  C_PTR
        RET                     ; SC_WAIT: кольца нет
        NOP
        NOP
        JMP  C_TEXT
        JMP  C_PUTN
        JMP  CLOCK

C_INIT: LXI  H,0FFFFh
        SHLD PNOC
        MVI  C,2                ; экран - чистый: очистка консолью; сдвиг FFh
        MVI  E,1Fh              ; ставим сами: на Векторе после прокрутки
        CALL BDOS               ; T-72 его при очистке не сбрасывает
        MVI  A,0FFh
        STA  SCRV
        JMP  OS_SSCR


; Экран системы: процессор рисует в той же видеопамяти, ядро вернёт его из
; подкачки само.
C_SYS:  CALL PHIDE
        ORI  1
        RET

; ---- строка ------------------------------------------------------------------
; HL - строка (КОИ-8, до 0), D - строка экрана, E - колонка, A - роль.
; Место строки - заливкой фона (FILLIN, по столбцам байтов); рамки ║ и │ -
; в той же заливке (их точки во всех 10 линиях одни), ═ - двумя линиями
; поверх (HRUNS). Остальные знаки, кроме пробелов (их в строке панели больше
; половины), - XOR-ом по фону, кодом своей позиции в байте (CH0..CH7, как у
; T-72 F931).
C_TEXT: MVI  B,1                ; только знаки, по чистому фону
        STA  CPROL
        MOV  A,B
        JMP  cpm
C_PUTS: MVI  B,1
C_PUTN: STA  CPROL              ; B - строк экрана
        XRA  A
cpm:    STA  TMODE
        MOV  A,B
        STA  PNR
        LDA  CPROL
        CALL PHIDR
        CALL ROLINV
        MOV  A,D
        STA  ROW
        MOV  A,E
        STA  COL0
        SHLD SPTR
        MOV  B,A                ; C = PP: 3*колонка + 8 - пара точек знака
        ADD  A
        ADD  B
        ADI  8
        MOV  C,A
        XRA  A
        STA  VFLG
        STA  HFLG
        MVI  B,0                ; длина
        LXI  H,GLIST+162        ; рамки ║ и │: код, PP - с конца GLIST вниз
        MVI  M,0                ; (знаков и рамок вместе - не больше 80)
        SHLD VLP
        LHLD SPTR
        LXI  D,GLIST            ; знаки к рисованию: код CP866, PP
sc1:    MOV  A,M
        ORA  A
        JZ   sc9
        INX  H
        INR  B
        CPI  ' '
        JZ   sc8
        CPI  B_H
        JZ   sch
        CPI  B_V
        JZ   scv
        CPI  B_VS
        JZ   scv
        ORA  A
        JP   sc5
        PUSH H                  ; КОИ-8 80h-FFh -> CP866
        ANI  7Fh
        ADI  KOI866 & 0FFh      ; KOI866 = 0180h: страница одна
        MOV  L,A
        MVI  H,KOI866/256
        MOV  A,M
        POP  H
sc5:    STAX D
        INX  D
        MOV  A,C
        STAX D
        INX  D
sc8:    MOV  A,C
        ADI  3
        MOV  C,A
        JMP  sc1
sch:    PUSH PSW                ; ═: в обычном - линиями (HRUNS)
        LDA  TMODE
        ORA  A
        JZ   sch1
        POP  PSW
        MVI  A,0CDh             ; по чистому фону - знаком, CP866
        JMP  sc5
sch1:   POP  PSW
        STA  HFLG
        JMP  sc8
scv:    PUSH PSW                ; ║ и │: в обычном - в заливку (VLIST)
        LDA  TMODE
        ORA  A
        JZ   scv1
        POP  PSW
        JMP  sc5
scv1:   POP  PSW
        STA  VFLG
        PUSH H
        LHLD VLP
        DCX  H
        MOV  M,C
        DCX  H
        MOV  M,A
        SHLD VLP
        POP  H
        JMP  sc8
sc9:    STAX D
        MOV  A,B
        ORA  A
        RZ
        STA  SLEN
        LDA  TMODE
        ORA  A
        JNZ  rows
        LDA  SLEN
        MOV  C,A
        LXI  H,VZERO
        LDA  VFLG
        ORA  A
        JZ   cv4
        LDA  COL0               ; столбцы байтов строки - для рамок
        ADD  C
        DCR  A
        STA  COL1
        PUSH B
        CALL MASKS
        CALL VCLR
        LHLD VLP                ; рамки ║ и │ - в VBUF
cv1:    MOV  A,M
        ORA  A
        JZ   cv3
        INX  H
        MOV  E,A
        MOV  C,M
        INX  H
        PUSH H
        MVI  D,FONT/256         ; точки знака: FONT + код (КОИ = CP866 у ║ и │)
        LDAX D
        CALL VADD
        POP  H
        JMP  cv1
cv3:    POP  B
        LXI  H,VBUF
cv4:    SHLD VPTR
        LDA  ROW
        MOV  D,A
        LDA  COL0
        MOV  E,A
        LDA  SLEN
        MOV  C,A
        LDA  PNR
        MOV  B,A
        CALL FILLIN
rows:   LDA  PNR                ; знаки - в каждой строке
        STA  PNC
rw1:    LDA  HFLG
        ORA  A
        CNZ  HRUNS
        CALL LINE0
        CALL GLYPHS
        LXI  H,ROW
        INR  M
        LXI  H,PNC
        DCR  M
        JNZ  rw1
        RET
GLYPHS: CALL OS_WOFF            ; окно КД - долой на всю строку
        LXI  H,GLIST
cp3:    MOV  A,M
        ORA  A
        JZ   OS_WON
        INX  H
        MOV  C,A                ; C - код: шрифт - FONT + 256*линия + код
        MOV  B,M                ; B - PP
        INX  H
        SHLD GLP
        MOV  A,B
        ANI  7                  ; позиция в байте -> подпрограмма знака
        ADD  A
        MOV  E,A
        MVI  D,0
        LXI  H,CHTAB
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        MOV  A,B                ; столбец байтов - план C0
        RRC
        RRC
        RRC
        ANI  1Fh
        ADI  0C0h
        MOV  H,A
        LDA  LINE
        MOV  L,A
        XCHG                    ; HL - подпрограмма, DE - куда
        PCHL
cpnx:   LHLD GLP                ; подпрограммы знака возвращаются сюда
        JMP  cp3
GLP:    .dw  0
CHTAB:  .dw  CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7

; VBUF (левые точки - 32 байта, правые - ещё 32) - ноль на столбцах BCA..,
; NB штук.
VCLR:   LXI  H,VBUF
        LDA  BCA
        MOV  E,A
        MVI  D,0
        DAD  D
        LXI  D,32
        LDA  NB
        MOV  B,A
        XRA  A
vc1:    MOV  M,A
        DAD  D
        MOV  M,A
        MOV  A,L
        SUI  32
        MOV  L,A
        MOV  A,H
        SBI  0
        MOV  H,A
        XRA  A
        INX  H
        DCR  B
        JNZ  vc1
        RET

; Знак-столбик с точками A (байт шрифта: левые - 7..5, правые - 4..2) на
; паре точек C - в VBUF: левые в первую половину, правые - во вторую.
VADD:   MOV  B,A
        ANI  0E0h
        LXI  H,VBUF
        CALL va1
        MOV  A,B
        RLC
        RLC
        RLC
        ANI  0E0h
        LXI  H,VBUF+32
va1:    PUSH B
        MOV  D,A                ; DE = точки << 8, сдвиг вправо на C & 7
        MVI  E,0
        MOV  A,C
        ANI  7
        JZ   va3
        MOV  B,A
va2:    ORA  A
        MOV  A,D
        RAR
        MOV  D,A
        MOV  A,E
        RAR
        MOV  E,A
        DCR  B
        JNZ  va2
va3:    MOV  A,C                ; столбец байтов
        RRC
        RRC
        RRC
        ANI  1Fh
        ADD  L
        MOV  L,A
        MOV  A,H
        ACI  0
        MOV  H,A
        MOV  A,M
        ORA  D
        MOV  M,A
        INX  H
        MOV  A,M
        ORA  E
        MOV  M,A
        POP  B
        RET

; Отрезки ═ строки SPTR: линии, где у ═ в шрифте точки (FCh - вся клетка),
; XOR-ом по маскам, как заливка.
HRUNS:  LHLD SPTR
        LDA  COL0
        STA  HCOL
        MOV  B,A
hr1:    MOV  A,M
        ORA  A
        JNZ  hr1a
        LDA  HCOL
        STA  COL0
        RET
hr1a:
        CPI  B_H
        JZ   hr2
        INX  H
        INR  B
        JMP  hr1
hr2:    MOV  A,B
        STA  COL0
hr3:    INX  H
        INR  B
        MOV  A,M
        CPI  B_H
        JZ   hr3
        PUSH H
        PUSH B
        MOV  A,B
        DCR  A
        STA  COL1
        CALL MASKS
        CALL LINE0
        MVI  C,0                ; линия знака
hr4:    MOV  A,C
        ADI  FONT/256
        MOV  H,A
        MVI  L,0CDh             ; ═ в CP866
        MOV  A,M
        ORA  A
        JZ   hr5
        LDA  LINE
        SUB  C
        MOV  L,A
        CALL OS_WOFF
        MVI  A,0C0h
        CALL hrl
        MVI  A,0A0h
        CALL hrl
        CALL OS_WON
hr5:    INR  C
        MOV  A,C
        CPI  10
        JC   hr4
        POP  B
        POP  H
        JMP  hr1
hrl:    MOV  B,A                ; одна линия L плана A: XOR по маскам
        LDA  BCA
        ADD  B
        MOV  H,A
        LDA  NB
        MOV  B,A
        DCR  B
        LDA  SMASK
        JZ   hrl3
        LDA  FMASK
        XRA  M
        MOV  M,A
        INR  H
        DCR  B
        JZ   hrl2
hrl1:   MOV  A,M
        CMA
        MOV  M,A
        INR  H
        DCR  B
        JNZ  hrl1
hrl2:   LDA  LMASK
hrl3:   XRA  M
        MOV  M,A
        RET

; Знак C в столбец байтов D (план C0), линии E..E-9; B, D, E, HL - портятся.
; Выход - на cpnx.
; Левые точки (разряды 7..5 шрифта) - план C0, правые (4..2) - A0; позиция
; 6 и 7 - на стыке двух байтов.

CH0:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch0a:   LDAX B
        ANI  0E0h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        ANI  0E0h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch0a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch0b:   LDAX B
        RLC
        RLC
        RLC
        ANI  0E0h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RLC
        RLC
        RLC
        ANI  0E0h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch0b
        JMP  cpnx
CH1:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch1a:   LDAX B
        RRC
        ANI  070h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RRC
        ANI  070h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch1a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch1b:   LDAX B
        RLC
        RLC
        ANI  070h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RLC
        RLC
        ANI  070h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch1b
        JMP  cpnx
CH2:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch2a:   LDAX B
        RRC
        RRC
        ANI  038h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RRC
        RRC
        ANI  038h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch2a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch2b:   LDAX B
        RLC
        ANI  038h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RLC
        ANI  038h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch2b
        JMP  cpnx
CH3:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch3a:   LDAX B
        RRC
        RRC
        RRC
        ANI  01Ch
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RRC
        RRC
        RRC
        ANI  01Ch
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch3a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch3b:   LDAX B
        ANI  01Ch
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        ANI  01Ch
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch3b
        JMP  cpnx
CH4:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch4a:   LDAX B
        RLC
        RLC
        RLC
        RLC
        ANI  00Eh
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RLC
        RLC
        RLC
        RLC
        ANI  00Eh
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch4a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch4b:   LDAX B
        RRC
        ANI  00Eh
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RRC
        ANI  00Eh
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch4b
        JMP  cpnx
CH5:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch5a:   LDAX B
        RLC
        RLC
        RLC
        ANI  007h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RLC
        RLC
        RLC
        ANI  007h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch5a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch5b:   LDAX B
        RRC
        RRC
        ANI  007h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        LDAX B
        RRC
        RRC
        ANI  007h
        XRA  M
        MOV  M,A
        INR  B
        DCR  L
        DCR  D
        JNZ  ch5b
        JMP  cpnx
CH6:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch6a:   LDAX B
        RLC
        RLC
        MOV  E,A
        ANI  003h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  080h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        LDAX B
        RLC
        RLC
        MOV  E,A
        ANI  003h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  080h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        DCR  D
        JNZ  ch6a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch6b:   LDAX B
        RRC
        RRC
        RRC
        MOV  E,A
        ANI  003h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  080h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        LDAX B
        RRC
        RRC
        RRC
        MOV  E,A
        ANI  003h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  080h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        DCR  D
        JNZ  ch6b
        JMP  cpnx
CH7:    XCHG
        PUSH H
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch7a:   LDAX B
        RLC
        MOV  E,A
        ANI  001h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  0C0h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        LDAX B
        RLC
        MOV  E,A
        ANI  001h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  0C0h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        DCR  D
        JNZ  ch7a
        POP  H
        MOV  A,H                ; правые точки - план A0
        SUI  20h
        MOV  H,A
        MVI  B,FONT/256
        MVI  D,5                ; по две линии
ch7b:   LDAX B
        RRC
        RRC
        RRC
        RRC
        MOV  E,A
        ANI  001h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  0C0h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        LDAX B
        RRC
        RRC
        RRC
        RRC
        MOV  E,A
        ANI  001h
        XRA  M
        MOV  M,A
        INR  H
        MOV  A,E
        ANI  0C0h
        XRA  M
        MOV  M,A
        DCR  H
        INR  B
        DCR  L
        DCR  D
        JNZ  ch7b
        JMP  cpnx

; ---- прямоугольник --------------------------------------------------------------
; D, E - угол, B - строк, C - колонок, A - роль: залить фоном роли.
C_FILL: CALL PHIDE
        CALL ROLINV
        LXI  H,VZERO
        SHLD VPTR
; Залить фоном INV (XOR рамок из VPTR: по столбцу байтов, левые - первые 32,
; правые - следующие): строки D.. (B штук), колонки E.. (C штук). Значение
; столбца байтов одно во всех строках - столбец идёт сразу на всю высоту:
; середина - записью (строк больше одной - PUSH-ами), края - по маскам.
; Поле - полосами до границы восьми знаков (три байта плана), обе половины
; точек каждой полосы сразу: иначе пока заливается левый план, правый ещё
; показывает половинки старых знаков - на миг мусор. Только для SC_FILL:
; строка знаков (cv4) после FILLIN рисует по его маскам всей строки.
FILLS:  MOV  A,E
        ANI  7
        CMA
        ADI  9                  ; A = 8 - E mod 8: до границы
        CMP  C
        JNC  FILLIN             ; остаток - последняя полоса
        PUSH D
        PUSH B
        PUSH PSW
        MOV  C,A
        CALL FILLIN
        POP  PSW
        POP  B
        POP  D
        MOV  H,A
        ADD  E
        MOV  E,A
        MOV  A,C
        SUB  H
        MOV  C,A
        JMP  FILLS
FILLIN: MOV  A,D
        STA  ROW
        MOV  A,E
        STA  COL0
        ADD  C
        DCR  A
        STA  COL1
        MOV  A,B
        STA  NROWS
        ADD  A                  ; пар линий: 5 * строк
        ADD  A
        ADD  B
        STA  NLIN
        CALL MASKS
        CALL LINE0
        CALL OS_WOFF
        LHLD VPTR
        MVI  A,0C0h
        CALL FPL
        LHLD VPTR
        LXI  D,32
        DAD  D
        MVI  A,0A0h
        CALL FPL
        JMP  OS_WON
FPL:    MOV  B,A                ; A - план, HL - его половина VPTR
        LDA  BCA
        MOV  E,A
        MVI  D,0
        DAD  D
        XCHG                    ; DE - точки рамок столбца
        ADD  B
        MOV  H,A
        LDA  LINE
        MOV  L,A
        LDA  INV
        MOV  C,A
        LDA  NB
        MOV  B,A
        DCR  B
        LDA  SMASK              ; один байт
        JZ   RMWV
        LDA  FMASK
        CALL RMWV
        INR  H
        INX  D
        DCR  B
        JZ   fp3
        LDA  NROWS
        DCR  A
        JNZ  fp4
fp2:    LDAX D                  ; середина, одна строка
        INX  D
        XRA  C
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        DCR  L
        MOV  M,A
        LDA  LINE
        MOV  L,A
        INR  H
        DCR  B
        JNZ  fp2
        JMP  fp3
fp4:    CALL FILLC              ; середина, строк много
        INR  H
        INX  D
        DCR  B
        JNZ  fp4
fp3:    LDA  LMASK
; NLIN линий столбца H с L: точки по маске A - фон C с рамками (DE),
; остальные - как были. Регистры, кроме A, целы.
RMWV:   PUSH B
        PUSH D
        CMA
        MOV  B,A
        LDAX D
        XRA  C
        MOV  C,A
        MOV  D,L
        LDA  NLIN
        MOV  E,A
rv1:    MOV  A,M                ; линий - чётно (10 на строку)
        XRA  C
        ANA  B
        XRA  C
        MOV  M,A
        DCR  L
        MOV  A,M
        XRA  C
        ANA  B
        XRA  C
        MOV  M,A
        DCR  L
        DCR  E
        JNZ  rv1
        MOV  L,D
        POP  D
        POP  B
        RET
; Столбец H с линии L вниз, NROWS строк: фон C с рамками (DE) - PUSH-ами
; (прерывания запрещены). Регистры целы. Строки через линию 0 (экран сдвинут
; портом 3: линии ..., 1, 0, FFh, ...) - по одной (RMWV, маска FFh): SP
; шагнул бы из линии 0 в линию FFh соседнего столбца.
FILLC:  LDA  NLIN               ; линий - 2 * NLIN; через 0 - если их больше L+1
        ADD  A
        DCR  A
        CMP  L                  ; (ровно до линии 0 - тоже по одной)
        MVI  A,0FFh
        JNC  RMWV
        LDAX D
        XRA  C
        PUSH B
        PUSH D
        PUSH H
        MOV  B,A
        MOV  C,A
        INX  H                  ; SP = адрес верхней линии + 1: PUSH пишет
        XCHG                    ; в SP-1 и SP-2
        LXI  H,0
        DAD  SP
        SHLD SPSAV
        XCHG
        SPHL
        LDA  NROWS
fc1:    PUSH B
        PUSH B
        PUSH B
        PUSH B
        PUSH B
        DCR  A
        JNZ  fc1
        LHLD SPSAV
        SPHL
        POP  H
        POP  D
        POP  B
        RET
SPSAV:  .dw  0
NLIN:   .db  0
VPTR:   .dw  0
SPTR:   .dw  0
SLEN:   .db  0
VZERO:  .ds  64
VBUF:   .ds  64
VFLG:   .db  0
TMODE:  .db  0
PNR:    .db  0
PNC:    .db  0
HCOL:   .db  0
VLP:    .dw  0
HFLG:   .db  0
GLIST:  .ds  163
CPROL:  .db  0
PP:     .db  0

; ---- указатель мыши -----------------------------------------------------------
; Выворотка знакоместа (оба плана, все 10 линий); повторная - гасит. Рисует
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
; На клетке курсора редактора (PNOC) указатель не рисуется: два негатива
; одной клетки гасят друг друга, и не видно ни курсора, ни указателя.
cpt1:   LHLD PNOC
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SUB  D
        ORA  L
        XCHG
        SHLD PCELL
        RZ
        JMP  PXOR
; Спрятать, если указатель в строках D .. D+B-1 (C_PUTN): мигание курсора
; командной строки иначе гасит его на кадр раз в 16 кадров.
PHIDR:  PUSH PSW
        LDA  PVIS
        ORA  A
        JZ   phr9
        LDA  PCELL+1
        SUB  D
        JC   phr9
        CMP  B
        CC   PXOR
phr9:   POP  PSW
        RET
PHIDE:  PUSH PSW                ; A - роль у C_PUTS, C_FILL: цел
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
        LHLD PCELL              ; L - колонка, H - строка
        MOV  A,H                ; линия верха: SCRV - 10*строка
        CALL LNR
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
; Негатив роли A - в INV (0 или FFh). Регистры, кроме A, целы.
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

; LINE = SCRV - 10 * ROW.
LINE0:  LDA  ROW
        CALL LNR
        STA  LINE
        RET
; A = SCRV - 10 * A: линия верха строки экрана A (SCRV - сдвиг экрана,
; FFh; редактор прокручивает экран портом 3 и сдвигает его). HL цел.
LNR:    ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        MOV  B,A
        LDA  SCRV
        SUB  B
        RET

; Колонки байтов и маски краёв для колонок COL0..COL1: BCA - первая, NB -
; сколько, FMASK, LMASK - точки строки в первом и в последнем байте, SMASK -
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
        MOV  E,A
        MVI  D,0
        LXI  H,SHTAB
        DAD  D
        MOV  A,M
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
        MOV  E,A
        MVI  D,0
        LXI  H,SHTAB+1
        DAD  D
        MOV  A,M
        CMA
        STA  LMASK
        MOV  B,A
        LDA  FMASK
        ANA  B
        STA  SMASK
        RET
SHTAB:  .db  0FFh,7Fh,3Fh,1Fh,0Fh,07h,03h,01h,0

INV:    .db  0
ROW:    .db  0
COL0:   .db  0
COL1:   .db  0
NROWS:  .db  0
BCA:    .db  0
NB:     .db  0
FMASK:  .db  0
LMASK:  .db  0
SMASK:  .db  0
LINE:   .db  0
        INCLUDE clock.inc

        END
