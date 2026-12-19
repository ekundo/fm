; Проба 6 для FM: дискеты НЖМД -- узнать, какая стоит на A:, сколько их,
; назначить на A: дискету 1, потом 2, и каждый раз прочитать каталог A:.
;
; T-72: номер дискеты A: -- первые 2 байта записи по [FFCCh], число дискет --
; [FFCAh] (байт); назначить -- команда ОС «9» через E218h (A = 9, ФУБ 005Ch:
; диск, номер 16-рично; [0080h] не 0).
; RDS: ф. 0E80h (E = 0 -- A:): HL -- номер, DE -- сколько; ф. 0F80h: диск -- из
; [0004h] (только номер диска, без пользователя), DE -- номер.
; PHASE (0103h): 1 -- начало, 2 -- всё.

BDOS    EQU  0005h
WIN     EQU  23h

        ORG  100h
        JMP  START
PHASE:  .db  0

START:  LXI  SP,STACK
        CALL OSDET
        STA  OSID
        MVI  A,1
        STA  PHASE
        MVI  C,2
        MVI  E,1Fh
        CALL BDOS
        LXI  H,TXT0
        LXI  D,0000h
        CALL PUTSN
        CALL GETHD              ; было: HL -- номер, DE -- сколько
        PUSH D
        LXI  D,0100h
        CALL PUTHEX
        POP  H
        LXI  D,0108h
        CALL PUTHEX
        LXI  H,1
        CALL SETHD
        MVI  A,2
        STA  LROW
        CALL SHOWA
        LXI  H,2
        CALL SETHD
        MVI  A,13
        STA  LROW
        CALL SHOWA
        MVI  A,2
        STA  PHASE
        JMP  $

; ---- слой ОС ------------------------------------------------------------
GETHD:  LDA  OSID
        CPI  2
        JZ   ghrds
        LHLD 0FFCCh             ; T-72
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        LDA  0FFCAh
        MOV  E,A
        MVI  D,0
        RET
ghrds:  MVI  C,80h
        MVI  B,14
        MVI  E,0
        JMP  BDOS

; Дискету HL -- на A:.
SETHD:  LDA  OSID
        CPI  2
        JZ   shrds
        PUSH H                  ; T-72: «9» -- ФУБ 005Ch: A:, номер 16-рично
        MVI  A,1
        STA  005Ch
        LXI  D,005Dh
        MOV  A,H
        CALL HEX2D
        POP  H
        MOV  A,L
        CALL HEX2D
        MVI  B,7
sh1:    MVI  A,' '
        STAX D
        INX  D
        DCR  B
        JNZ  sh1
        MVI  A,1
        STA  0080h
        MVI  A,9
        CALL 0E218h
        RET
shrds:  LDA  0004h              ; RDS: в [0004] -- только диск A:
        PUSH PSW
        XRA  A
        STA  0004h
        XCHG
        MVI  C,80h
        MVI  B,15
        CALL BDOS
        POP  PSW
        STA  0004h
        LXI  D,1                ; сбросить A: (ф. 37), чтобы БДОС перечитала
        MVI  C,37
        JMP  BDOS

; ---- каталог A: в строки с LROW -------------------------------------------
SHOWA:  CALL GETHD
        LDA  LROW
        MOV  D,A
        MVI  E,0
        PUSH D
        LXI  H,TXT1
        CALL PUTSN
        POP  D
        MVI  E,10
        CALL GETHD
        CALL PUTHEX
        LXI  H,LROW
        INR  M
        LXI  D,DMA0
        MVI  C,26
        CALL BDOS
        MVI  A,0
        STA  NFILE
        LXI  D,FCBA
        MVI  C,17
sa1:    CALL BDOS
        CPI  0FFh
        JZ   sa9
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  L,A
        MVI  H,DMA0 >> 8
        LDA  NFILE
        INR  A
        STA  NFILE
        CPI  9
        JNC  sa2
        LXI  D,LBUF             ; имя.тип
        INX  H
        MVI  B,8
sa3:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  sa3
        MVI  A,'.'
        STAX D
        INX  D
        MVI  B,3
sa4:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  sa4
        XRA  A
        STAX D
        LDA  LROW
        MOV  D,A
        MVI  E,2
        LXI  H,LBUF
        CALL PUTSN
        LXI  H,LROW
        INR  M
sa2:    LXI  D,FCBA
        MVI  C,18
        JMP  sa1
sa9:    LDA  LROW
        MOV  D,A
        MVI  E,0
        LXI  H,TXT2
        CALL PUTSN
        LDA  NFILE
        MOV  L,A
        MVI  H,0
        LDA  LROW
        MOV  D,A
        MVI  E,16
        CALL PUTHEX
        RET

PUTHEX: PUSH D                  ; HL 16-рично в (D, E)
        LXI  D,LBUF
        MOV  A,H
        CALL HEX2D
        MOV  A,L
        CALL HEX2D
        XRA  A
        STAX D
        POP  D
        LXI  H,LBUF
        JMP  PUTSN
HEX2D:  PUSH PSW
        RRC
        RRC
        RRC
        RRC
        CALL HEXD
        STAX D
        INX  D
        POP  PSW
        CALL HEXD
        STAX D
        INX  D
        RET
PUTSN:  MVI  A,0
        JMP  PUTS

TXT0:   .db  'FM проба 6: НЖМД. Было на A:     из',0
TXT1:   .db  'A: теперь',0
TXT2:   .db  'записей каталога',0
FCBA:   .db  1,'???????????','?',0,0,0
        .ds  20
NFILE:  .db  0
LROW:   .db  0
LBUF:   .ds  32
DMA0:   EQU  5F00h

        INCLUDE common.inc

        .ds  128
STACK:
        END
