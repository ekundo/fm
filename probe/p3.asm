; Проба 3 для FM: 16 КБ с C: секторами BIOS CP/M (SELDSK, SETTRK, SETSEC,
; SETDMA, READ по таблице с [0001]-3), как читает каталоги нынешняя CO.
; Сравнить с чтением файла через БДОС (проба 2). Фазы в PHASE (0103h):
; 1 -- читаем 128 секторов, 2 -- всё.

BDOS    EQU  0005h
WIN     EQU  23h
BUF     EQU  6000h

        ORG  100h
        JMP  START
PHASE:  .db  0

START:  LXI  SP,STACK
        CALL OSDET
        STA  OSID
        LHLD 0001h              ; таблица BIOS: [0001] - 3
        DCX  H
        DCX  H
        DCX  H
        SHLD BIOS
        MVI  A,1
        STA  PHASE
        MVI  C,2                ; C:
        LXI  D,1Bh              ; SELDSK
        CALL BCALL
        LXI  H,BUF
        SHLD PTR
        LXI  H,1                ; дорожки 1..16 по 8 секторов
        SHLD TRK
t1:     LHLD TRK
        MOV  B,H
        MOV  C,L
        LXI  D,1Eh              ; SETTRK
        CALL BCALL
        MVI  A,1
        STA  SEC
s1:     LDA  SEC
        MOV  C,A
        MVI  B,0
        LXI  D,21h              ; SETSEC
        CALL BCALL
        LHLD PTR
        MOV  B,H
        MOV  C,L
        LXI  D,24h              ; SETDMA
        CALL BCALL
        LXI  D,27h              ; READ
        CALL BCALL
        LHLD PTR
        LXI  D,128
        DAD  D
        SHLD PTR
        LXI  H,SEC
        INR  M
        MOV  A,M
        CPI  9
        JC   s1
        LHLD TRK
        INX  H
        SHLD TRK
        MOV  A,L
        CPI  17
        JC   t1
        MVI  A,2
        STA  PHASE
        JMP  $

; Вызов BIOS по смещению DE от начала таблицы, BC -- аргумент.
BCALL:  LHLD BIOS
        DAD  D
        PCHL

BIOS:   .dw  0
PTR:    .dw  0
TRK:    .dw  0
SEC:    .db  0

        INCLUDE common.inc

        .ds  128
STACK:
        END
