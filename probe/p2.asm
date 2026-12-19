; Проба 2 для FM: каталог C: поиском БДОС с «?», свободное место по карте
; блоков (ф. 31 и 27, как в CP/M 2.2) и скорость обмена через БДОС:
; записать 16 КБ, прочитать их, скопировать файл (16 КБ разом через буфер).
;
; Фазы -- в PHASE (адрес 0103h), стенд по ним считает кадры:
; 1 -- пишем TEST1.DAT, 2 -- читаем его, 3 -- копируем в TEST2.DAT, 4 -- всё.

BDOS    EQU  0005h
WIN     EQU  23h
BUF     EQU  6000h              ; 16 КБ
DMA0    EQU  5F00h              ; буфер записи каталога

        ORG  100h
        JMP  START
PHASE:  .db  0

START:  LXI  SP,STACK
        CALL OSDET
        STA  OSID
        MVI  C,2
        MVI  E,1Fh
        CALL BDOS
        LXI  H,TXT1
        LXI  D,0000h
        CALL PUTSN
; ---- каталог -------------------------------------------------------------
        LXI  D,DMA0
        MVI  C,26
        CALL BDOS
        LXI  H,0
        SHLD NALL
        SHLD NUSED
        MVI  A,2                ; строка экрана для списка
        STA  LROW
        LXI  D,FCBQ
        MVI  C,17
dlp:    CALL BDOS
        CPI  0FFh
        JZ   ddone
        ADD  A                  ; запись = DMA0 + 32*A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  L,A
        MVI  H,DMA0 >> 8
        PUSH H
        LHLD NALL
        INX  H
        SHLD NALL
        POP  H
        MOV  A,M
        CPI  0E5h
        JZ   dnext
        PUSH H
        LHLD NUSED
        INX  H
        SHLD NUSED
        POP  H
        LDA  LROW
        CPI  22
        JNC  dnext
        CALL SHOWE
        LXI  H,LROW
        INR  M
dnext:  LXI  D,FCBQ
        MVI  C,18
        JMP  dlp
ddone:  LXI  H,TXT2             ; «записей всего / занято»
        LXI  D,0100h
        CALL PUTSN
        LHLD NALL
        LXI  D,010Fh
        CALL PUTDEC
        LHLD NUSED
        LXI  D,011Fh
        CALL PUTDEC
; ---- свободно ------------------------------------------------------------
        MVI  C,31               ; DPB
        CALL BDOS
        INX  H
        INX  H
        MOV  A,M                ; BSH
        STA  BSH
        INX  H
        INX  H
        INX  H
        MOV  E,M
        INX  H
        MOV  D,M                ; DSM
        INX  D                  ; блоков
        PUSH D
        MVI  C,27               ; карта блоков
        CALL BDOS
        POP  D
        LXI  B,0                ; свободных
fr1:    MOV  A,M
        INX  H
        PUSH H
        MVI  H,8
fr2:    RLC
        JC   fr3
        INX  B
fr3:    DCX  D
        MOV  L,A
        MOV  A,D
        ORA  E
        JZ   fr4
        MOV  A,L
        DCR  H
        JNZ  fr2
        POP  H
        JMP  fr1
fr4:    POP  H
        MOV  H,B
        MOV  L,C
        LDA  BSH                ; КБ = блоков << (BSH-3)
        SUI  3
fr5:    JZ   fr6
        DAD  H
        DCR  A
        JMP  fr5
fr6:    PUSH H
        LXI  H,TXT3
        LXI  D,0128h
        CALL PUTSN
        POP  H
        LXI  D,0131h
        CALL PUTDEC
; ---- скорость ------------------------------------------------------------
        LXI  D,FCB1             ; стереть старые
        MVI  C,19
        CALL BDOS
        LXI  D,FCB2
        MVI  C,19
        CALL BDOS
        MVI  A,1
        STA  PHASE
        LXI  D,FCB1             ; записать 16 КБ
        CALL FCBCLR
        MVI  C,22
        CALL BDOS
        LXI  H,BUF
        CALL WR128
        LXI  D,FCB1
        MVI  C,16
        CALL BDOS
        MVI  A,2
        STA  PHASE
        LXI  D,FCB1             ; прочитать 16 КБ
        CALL FCBCLR
        MVI  C,15
        CALL BDOS
        LXI  H,BUF
        CALL RD128
        MVI  A,3
        STA  PHASE
        LXI  D,FCB1             ; копия: всё в буфер, потом в новый файл
        CALL FCBCLR
        MVI  C,15
        CALL BDOS
        LXI  H,BUF
        CALL RD128
        LXI  D,FCB2
        CALL FCBCLR
        MVI  C,22
        CALL BDOS
        LXI  H,BUF
        LXI  D,FCB2
        CALL WR128X
        LXI  D,FCB2
        MVI  C,16
        CALL BDOS
        MVI  A,4
        STA  PHASE
        LXI  H,TXT4
        LXI  D,1800h
        CALL PUTSN
        JMP  $

; 128 записей с HL в файл FCB1 / FCB по DE (WR128X).
WR128:  LXI  D,FCB1
WR128X: SHLD WPTR
        XCHG
        SHLD WFCB
        MVI  A,128
wr1:    PUSH PSW
        LHLD WPTR
        XCHG
        MVI  C,26
        CALL BDOS
        LHLD WFCB
        XCHG
        MVI  C,21
        CALL BDOS
        LHLD WPTR
        LXI  D,128
        DAD  D
        SHLD WPTR
        POP  PSW
        DCR  A
        JNZ  wr1
        RET
RD128:  SHLD WPTR
        LXI  H,FCB1
        SHLD WFCB
        MVI  A,128
rd1:    PUSH PSW
        LHLD WPTR
        XCHG
        MVI  C,26
        CALL BDOS
        LHLD WFCB
        XCHG
        MVI  C,20
        CALL BDOS
        LHLD WPTR
        LXI  D,128
        DAD  D
        SHLD WPTR
        POP  PSW
        DCR  A
        JNZ  rd1
        RET
; Обнулить ФУБ по DE с 12-го байта (экстент, счётчики), DE цел.
FCBCLR: LXI  H,12
        DAD  D
        MVI  B,24
fc1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  fc1
        RET

; Запись каталога по HL в строке LROW: польз., имя.тип, экстент, записей.
SHOWE:  PUSH H
        LXI  D,LBUF
        MOV  A,M                ; пользователь
        CALL HEX2D
        MVI  A,' '
        STAX D
        INX  D
        INX  H
        MVI  B,8
se1:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  se1
        MVI  A,'.'
        STAX D
        INX  D
        MVI  B,3
se2:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  se2
        MVI  A,' '
        STAX D
        INX  D
        MOV  A,M                ; экстент
        CALL HEX2D
        MVI  A,' '
        STAX D
        INX  D
        INX  H
        INX  H
        INX  H
        MOV  A,M                ; записей
        CALL HEX2D
        XRA  A
        STAX D
        POP  H
        LXI  H,LBUF
        LDA  LROW
        MOV  D,A
        MVI  E,0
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

; Число HL десятично в (D, E).
PUTDEC: PUSH D
        LXI  D,DBUF+5
        XRA  A
        STAX D
pd1:    DCX  D
        PUSH D
        LXI  B,10               ; HL / 10
        LXI  D,0
pd2:    MOV  A,L
        SUB  C
        MOV  L,A
        MOV  A,H
        SBB  B
        MOV  H,A
        JC   pd3
        INX  D
        JMP  pd2
pd3:    MOV  A,L
        ADD  C                  ; остаток
        ADI  '0'
        XCHG
        POP  D
        STAX D
        MOV  A,H
        ORA  L
        JNZ  pd1
        XCHG
        POP  D
        JMP  PUTSN
DBUF:   .db  0,0,0,0,0,0

PUTSN:  MVI  A,0
        JMP  PUTS

TXT1:   .db  'FM проба 2: каталог C: (польз. имя эк зап), свободно, скорость',0
TXT2:   .db  'Записей всего      занято      ',0
TXT3:   .db  'Свободно,КБ ',0
TXT4:   .db  'Готово',0

FCBQ:   .db  '?','???????????',0,0,0,0
        .ds  20
FCB1:   .db  3,'TEST1   DAT'
        .ds  24
FCB2:   .db  3,'TEST2   DAT'
        .ds  24

NALL:   .dw  0
NUSED:  .dw  0
LROW:   .db  0
BSH:    .db  0
WPTR:   .dw  0
WFCB:   .dw  0
LBUF:   .ds  32

        INCLUDE common.inc

        .ds  128
STACK:
        END
