; Общее для проб FM: узнать ОС, клавиатура мимо БДОС, вывод знаков своим
; шрифтом в видеопамять. Подключать после кода пробы; нужен WIN EQU 23h.

; ---- ОС ---------------------------------------------------------------
; A = 1 -- T-72, 2 -- RDS, 0 -- не знаю.
OSDET:  LXI  H,000Bh            ; RDS: «РДС» в КОИ-8 по 000Bh
        MOV  A,M
        CPI  0F2h
        JNZ  od1
        INX  H
        MOV  A,M
        CPI  0E4h
        JNZ  od1
        INX  H
        MOV  A,M
        CPI  0F3h
        MVI  A,2
        RZ
od1:    LXI  H,0000h            ; T-72: LXI H,C003 по 0000, таблица JMP по F800
        MOV  A,M
        CPI  21h
        JNZ  od0
        INX  H
        MOV  A,M
        CPI  03h
        JNZ  od0
        INX  H
        MOV  A,M
        CPI  0C0h
        JNZ  od0
        LDA  0F800h
        CPI  0C3h
        MVI  A,1
        RZ
od0:    XRA  A
        RET

; ---- клавиатура мимо БДОС ----------------------------------------------
; A = код клавиши или FFh -- нет.
KEY:    LDA  OSID
        CPI  2
        JZ   krds
        XRA  A                  ; T-72: курсор не мигать (FFC6)
        STA  0FFC6h
        JMP  0F81Bh             ; опрос без ожидания: FFh -- нет
; RDS: кольцо клавиатуры прямо в блоке данных дисплея (disp.asm: KEYCNT +1Fh,
; KEYPNT +21h, KEYBUF +22h, 8 байт), как INKEY. Опрос через BIOS (TSKEY)
; рисовал бы курсор консоли XOR-ом поверх нашей картинки. Блок -- в странице
; резидента (порт 10h = 20h), указатель на него -- по [A002h] + 1Eh.
krds:   DI
        MVI  A,20h
        OUT  10h
        LHLD 0A002h             ; адрес BIOS дисплея
        LXI  D,1Eh
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M                ; DE -- блок данных
        LXI  H,1Fh
        DAD  D                  ; KEYCNT
        MOV  A,M
        ORA  A
        MVI  B,0FFh
        JZ   kr1
        DCR  M
        INX  H
        INX  H                  ; KEYPNT
        MOV  A,M
        MOV  C,A
        INR  A
        ANI  7
        MOV  M,A
        INX  H                  ; KEYBUF
        MVI  B,0
        DAD  B
        MOV  B,M
kr1:    MVI  A,WIN
        OUT  10h
        MOV  A,B
        EI
        RET

HEXD:   ANI  0Fh
        ADI  90h
        DAA
        ACI  40h
        DAA
        RET
HBUF:   .db  '00 ',0

; ---- вывод ---------------------------------------------------------------
; Строка с HL до нуля с (D -- строка экрана, E -- колонка), A = 0 / FFh --
; позитив / негатив. Знаки -- в КОИ-8.
PUTS:   STA  INV
ps1:    MOV  A,M
        ORA  A
        RZ
        PUSH H
        PUSH D
        CALL PUTC
        POP  D
        POP  H
        INX  H
        INR  E
        JMP  ps1

; Знак A в (D, E).
PUTC:   ORA  A                  ; КОИ-8 -> CP866
        JP   pc1
        ANI  7Fh
        MOV  C,A
        MVI  B,0
        LXI  H,KOI866
        DAD  B
        MOV  A,M
pc1:    MOV  L,A                ; HL = FONT + A*10
        MVI  H,0
        DAD  H
        MOV  B,H
        MOV  C,L
        DAD  H
        DAD  H
        DAD  B
        LXI  B,FONT
        DAD  B
        SHLD GPTR
        MOV  A,D                ; верхняя линия: FFh - 10*строка
        ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        CMA
        STA  GLINE
        MOV  A,E                ; позиция пары: 3*колонка + 8
        ADD  A
        ADD  E
        ADI  8
        MOV  B,A
        ANI  7
        STA  GSH                ; сдвиг в байте
        MOV  A,B
        RRC
        RRC
        RRC
        ANI  1Fh
        STA  GCOL               ; колонка байтов
        DI
        XRA  A                  ; окно долой: под ним экран
        OUT  10h
        LDA  OSID
        CPI  2
        JNZ  pc2
        XRA  A                  ; RDS: копия порта для её прерывания
        STA  003Bh
pc2:    MVI  C,10               ; строк знака
pcrow:  LHLD GPTR
        MOV  B,M
        INX  H
        SHLD GPTR
        LDA  INV
        XRA  B
        MOV  B,A
        ANI  0E0h               ; левые точки -- план C000h
        MVI  D,0C0h
        CALL PLOT
        MOV  A,B
        RLC
        RLC
        RLC
        ANI  0E0h               ; правые -- A000h
        MVI  D,0A0h
        CALL PLOT
        LDA  GLINE
        DCR  A
        STA  GLINE
        DCR  C
        JNZ  pcrow
        MVI  A,WIN
        OUT  10h
        LDA  OSID
        CPI  2
        JNZ  pc3
        MVI  A,WIN
        STA  003Bh
pc3:    EI
        RET

; Три точки A (разряды 7..5) в план D (старший байт), колонка GCOL, линия
; GLINE, со сдвигом GSH. B, C -- целы.
PLOT:   PUSH B
        MOV  H,A                ; HL -- точки, DE -- маска
        MVI  L,0
        MVI  E,0E0h
        PUSH D
        MOV  D,E
        MVI  E,0
        LDA  GSH
pl1:    ORA  A
        JZ   pl2
        PUSH PSW
        MOV  A,H                ; HL >>= 1
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        MOV  A,D                ; DE >>= 1
        ORA  A
        RAR
        MOV  D,A
        MOV  A,E
        RAR
        MOV  E,A
        POP  PSW
        DCR  A
        JMP  pl1
pl2:    MOV  B,D                ; B, C -- маска
        MOV  C,E
        POP  D                  ; D -- план
        LDA  GCOL
        ADD  D
        MOV  D,A
        LDA  GLINE
        MOV  E,A                ; DE -- байт экрана
        LDAX D
        MOV  A,B
        CMA
        PUSH H
        XCHG
        ANA  M
        XCHG
        POP  H
        ORA  H
        STAX D
        MOV  A,C
        ORA  A
        JZ   pl3
        INR  D
        LDAX D
        MOV  A,C
        CMA
        XCHG
        ANA  M
        XCHG
        ORA  L
        STAX D
pl3:    POP  B
        RET

OSID:   .db  0
INV:    .db  0
GPTR:   .dw  0
GLINE:  .db  0
GSH:    .db  0
GCOL:   .db  0

        INCLUDE font-probe.inc
