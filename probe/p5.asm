; Проба 5 для FM: экран через блиттер ComboLite в 4 цвета.
;
; Кольцо команд -- 4 КБ в окне квазидиска A000-AFFF (страница 3, блок 0Ah),
; процессор пишет туда обычными записями. Режим холста 512. Палитра: цвет v
; (0..3) у левых точек -- ячейка v, у правых -- 4v; обе ставим одинаково.
; Знаки -- TEXT со встроенным шрифтом (r = FFh). Цвет в FILL и TEXT в режиме
; 512 -- пара: левая точка c & 3, правая c >> 2 & 3, сплошной цвет v -- v*5.
; PHASE (0103h): 1 -- блиттера нет, 2 -- нарисовано.

BDOS    EQU  0005h
WIN     EQU  23h
RING    EQU  0A000h             ; заголовок 16 байт, данные -- дальше
RDATA   EQU  RING+16

        ORG  100h
        JMP  START
PHASE:  .db  0

START:  LXI  SP,STACK
        CALL OSDET
        STA  OSID
        IN   3Fh                ; 0101 g m b o
        MOV  B,A
        ANI  0F0h
        CPI  50h
        JNZ  noblit
        MOV  A,B
        ANI  08h
        JNZ  blit
noblit: MVI  A,1
        STA  PHASE
        JMP  $

blit:   LXI  H,RING             ; заголовок: всё 0, курсора нет, режим 512
        MVI  B,16
bl1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  bl1
        MVI  A,0FFh
        STA  RING+9
        MVI  A,1
        STA  RING+12
        MVI  A,83h              ; страница 3
        OUT  3Fh
        MVI  A,9Ah              ; блок 0Ah -- INIT
        OUT  3Fh
bl2:    IN   3Fh                ; ящик забран?
        ANI  04h
        JNZ  bl2
        CALL PAL4
        LXI  H,0
        SHLD WPTR
; Кадр: фон, полоса, строки разными цветами.
        LXI  H,FILLS
        LXI  B,FILLE-FILLS
        CALL PUTCMD
        LXI  H,TXT0
        LXI  D,0000h            ; строка 0, колонка 0
        LXI  B,000Fh            ; знаки 0 (чёрные), фон 15 (белый)
        CALL TXTCMD
        LXI  H,TXT1
        LXI  D,0200h
        LXI  B,0F05h            ; белые по синему
        CALL TXTCMD
        LXI  H,TXT2
        LXI  D,0300h
        LXI  B,0A05h            ; жёлтые по синему
        CALL TXTCMD
        LXI  H,TXT3
        LXI  D,0400h
        LXI  B,0F05h
        CALL TXTCMD
        LXI  H,TXT4
        LXI  D,0500h
        LXI  B,000Ah            ; чёрные по жёлтому
        CALL TXTCMD
        LXI  H,SHOWC
        LXI  B,1
        CALL PUTCMD
        CALL WSHOW
        MVI  A,04h              ; слой включить (без двойного буфера)
        OUT  3Fh
        MVI  A,2
        STA  PHASE
        JMP  $

; Строка знаков: HL -- текст до нуля (КОИ-8), D -- строка экрана, E --
; колонка, B -- цвет знака, C -- цвет фона. Команда TEXT со встроенным шрифтом.
TXTCMD: PUSH H
        MOV  A,E                ; x = 6 * колонка + 16, в точках 512 (слева,
        ADD  A                  ; как у консолей, 16 точек пусто)
        ADD  E
        MOV  L,A
        MVI  H,0
        DAD  H                  ; HL = 6 * колонка
        PUSH B
        LXI  B,16
        DAD  B
        POP  B
        MOV  A,H
        ORA  A
        MVI  A,0
        JZ   tx1
        MVI  A,80h              ; x >= 256 -- флаг X_HI
tx1:    STA  TFLG
        MOV  A,L
        STA  TX
        MOV  A,D                ; y = FFh - 10 * строка
        ADD  A
        MOV  E,A
        ADD  A
        ADD  A
        ADD  E
        CMA
        STA  TY
        MOV  A,B
        STA  TFG
        MOV  A,C
        STA  TBG
        POP  H                  ; длина строки
        PUSH H
        MVI  B,0
tx2:    MOV  A,M
        ORA  A
        JZ   tx3
        INR  B
        INX  H
        JMP  tx2
tx3:    MOV  A,B
        STA  TN
        LXI  H,THDR
        LXI  B,11
        CALL PUTCMD
        POP  H                  ; знаки: КОИ-8 -> CP866
tx4:    MOV  A,M
        ORA  A
        RZ
        PUSH H
        ORA  A
        JP   tx5
        ANI  7Fh
        MOV  C,A
        MVI  B,0
        LXI  H,KOI866
        DAD  B
        MOV  A,M
tx5:    STA  TCH
        LXI  H,TCH
        LXI  B,1
        CALL PUTCMD
        POP  H
        INX  H
        JMP  tx4
THDR:   .db  08h, 0FFh          ; TEXT, встроенный шрифт
TX:     .db  0
TY:     .db  0
        .db  6, 6, 10           ; cw, adv, h
TFG:    .db  0
TBG:    .db  0
TFLG:   .db  0
TN:     .db  0
TCH:    .db  0
SHOWC:  .db  20h

; Палитра: ячейки v и 4v -- цвет v. Таблица PALT (16 байт) строится из
; COLORS, дальше -- по-своему у каждой ОС.
PAL4:   LXI  H,PALT
        MVI  C,0
pa1:    MOV  A,C                ; цвет: (C & 3) или (C >> 2), что ненулевое
        ANI  3
        JNZ  pa2
        MOV  A,C
        RRC
        RRC
        ANI  3
pa2:    PUSH H
        MOV  E,A
        MVI  D,0
        LXI  H,COLORS
        DAD  D
        MOV  A,M
        POP  H
        MOV  M,A
        INX  H
        INR  C
        MOV  A,C
        CPI  16
        JC   pa1
        LDA  OSID
        CPI  2
        JZ   palrds
; T-72: своя загрузка палитры (L_F600) берёт только фон и знак. На один кадр
; прерывание -- на свою PALIRQ: она в начале кадра, пока луч в бордюре, пишет
; 16 ячеек, как L_F600 (OUT 2 -- номер, OUT 0Ch -- цвет, дважды), ставит
; прерывание на обычное (L_F630) и уходит туда же. Загрузка T-72 этим и
; останавливается. Писать палитру вне начала кадра нельзя: номер ячейки тогда
; берётся из-под луча.
        LHLD 0039h              ; обычное прерывание T-72: если вектор -- на
        MOV  A,M                ; загрузке палитры (PUSH PSW, PUSH D, PUSH H),
        CPI  0F5h               ; то оно на 30h дальше (у сборок ImproverX
        JNZ  pt0                ; L_F600 стоит на F65C, L_F630 -- на F68C)
        INX  H
        MOV  A,M
        DCX  H
        CPI  0D5h
        JNZ  pt0
        LXI  D,30h
        DAD  D
pt0:    SHLD PLAIN
        DI
        LXI  H,PALIRQ
        SHLD 0039h
        EI
        HLT
        HLT
        RET
PALIRQ: PUSH PSW
        PUSH H
        PUSH B
        LXI  H,PALT+15
        MVI  C,15
pt1:    MOV  A,C
        OUT  02h
        MOV  A,M
        OUT  0Ch
        PUSH PSW
        POP  PSW
        PUSH PSW
        POP  PSW
        OUT  0Ch
        DCX  H
        DCR  C
        JP   pt1
        LHLD PLAIN
        SHLD 0039h
        POP  B
        POP  H
        POP  PSW
        PUSH H                  ; на обычное прерывание
        LHLD PLAIN
        XTHL
        RET
PLAIN:  .dw  0
; RDS: COLOR[16] блока данных дисплея (+4) и SETCOL (+3) -- её прерывание само
; грузит палитру, пока SETCOL не ноль (disp.asm, DYSP10).
palrds: DI
        MVI  A,20h
        OUT  10h
        LHLD 0A002h
        LXI  D,1Eh
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        LXI  H,4
        DAD  D
        XCHG                    ; DE -- COLOR
        LXI  H,PALT
        MVI  B,16
pr1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  pr1
        LXI  H,-17              ; SETCOL = COLOR - 1
        DAD  D
        MVI  M,80h
        MVI  A,WIN
        OUT  10h
        EI
        RET
PALT:   .ds  16
; Чёрный фон, тёмно-синий, жёлтый, белый (BBGGGRRR).
COLORS: .db  00h, 80h, 3Fh, 0FFh

; Переписать BC байт команд с HL в кольцо (без перехода через конец).
PUTCMD: PUSH H
        LHLD WPTR
        PUSH H
        DAD  B
        SHLD WPTR
        POP  H
        LXI  D,RDATA
        DAD  D
        XCHG                    ; DE -- куда
        POP  H                  ; HL -- откуда
pk1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  pk1
        RET

WSHOW:  LHLD WPTR
        SHLD RING               ; указатель записи -- ESP начнёт разбор
        RET

WPTR:   .dw  0

; Команды фона. FILL x, y, w, h, c: x -- пары точек, w -- колонки по 16
; точек, y -- строка памяти (вниз по экрану -- убывание), h = 0 -- 256.
FILLS:  .db  02h, 0, 0FFh, 32, 0, 5             ; весь экран -- синий
        .db  02h, 0, 0FFh, 32, 10, 15           ; строка 0 -- белая
FILLE:

TXT0:   .db  ' FM проба 5: блиттер, 4 цвета',0
TXT1:   .db  '╔══════════════════════════════════════╗',0
TXT2:   .db  '║ARC2     COM│SAVEBAS  COM│VDE      COM║',0
TXT3:   .db  '║CO       HLP│Курсор      │HDIR     COM║',0
TXT4:   .db  ' Негатив: жёлтый фон, чёрные знаки ',0

        INCLUDE common.inc

        .ds  128
STACK:
        END
