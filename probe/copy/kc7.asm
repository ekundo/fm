; Быстрое копирование 32 КБ (2 экстента) на C:, T-72 и RDS. Фазы (0103h):
; 1 чтение TEST.DAT через БДОС в 1000h; 2 прямое чтение (32 блока) в 1000h;
; 3 NEW.DAT: размещение БДОС (ф.34, запись на блок); 4 прямая запись;
; 5 последняя запись + close; 6 NEW2.DAT записью БДОС (эталон); 7 обнуление;
; 8 чтение NEW.DAT через БДОС в 1000h; 9 конец (дамп 1000h и 0F00h).
; 0F00h: плохих сумм при прямом чтении; 0F01h..: коды ф.34; 0F40h: блоки.
BDOS    EQU 5
WIN     EQU 23h
ERRS    EQU 0F00h
RCS     EQU 0F01h
BLKS    EQU 0F40h
        ORG 100h
        JMP START
PHASE:  .db 0
START:  LXI SP,0EF0h
        XRA A
        STA ERRS
        MVI C,14
        MVI E,2
        CALL BDOS
        MVI A,1
        STA PHASE
        LXI D,FCB1
        CALL FCLR
        MVI C,15
        CALL BDOS
        LXI H,1000h
        LXI D,FCB1
        MVI B,0                 ; 256 записей
        CALL RDSEQ
        MVI A,2
        STA PHASE
; ---- прямое чтение: экстенты 0 и 1
        LXI H,1000h
        SHLD DST
        XRA A
        CALL DREXT
        MVI A,1
        CALL DREXT
        MVI A,3
        STA PHASE
; ---- NEW.DAT
        LXI D,FCB2
        CALL FCLR
        MVI C,19
        CALL BDOS
        LXI D,FCB2
        CALL FCLR
        MVI C,22
        CALL BDOS
        MVI A,10
        STA PHASE
        LXI H,1000h+7*128
        SHLD DST
        LXI H,RCS
        SHLD BPTR
        XRA A
        STA IDX
hw1:    LDA IDX
        ADI 20h
        STA PHASE
        LDA IDX                 ; граница экстента: перезаписать запись 127
        ORA A                   ; последовательно -- ОС сама откроет следующий
        JZ hw2
        ANI 15
        JNZ hw2
        LHLD DST
        LXI D,-1024
        DAD D
        XCHG
        MVI C,26
        CALL BDOS
        MVI A,127
        STA FCB2+32
        LXI D,FCB2
        MVI C,21
        CALL BDOS
hw2:
        LHLD DST
        XCHG
        MVI C,26
        CALL BDOS
        LDA IDX
        ADD A
        ADD A
        ADD A
        ADI 7
        STA FCB2+33
        XRA A
        STA FCB2+34
        STA FCB2+35
        LXI D,FCB2
        MVI C,34
        CALL BDOS
        LHLD BPTR
        MOV M,A
        INX H
        SHLD BPTR
        LDA IDX                 ; блок = FCB2[16 + (IDX & 15)] -> BLKS[IDX]
        ANI 15
        MOV E,A
        MVI D,0
        LXI H,FCB2+16
        DAD D
        MOV B,M
        LDA IDX
        MOV E,A
        LXI H,BLKS
        DAD D
        MOV M,B
        LHLD DST
        LXI D,1024
        DAD D
        SHLD DST
        LDA IDX
        INR A
        STA IDX
        CPI 32
        JC hw1
        MVI A,4
        STA PHASE
        LXI H,BLKS
        SHLD BPTR
        LXI H,1000h
        SHLD DST
        MVI A,32
        STA CNT
dw1:    LHLD BPTR
        MOV A,M
        INX H
        SHLD BPTR
        CALL TRKADR
        LHLD DST
        CALL TRKWR
        SHLD DST
        LDA CNT
        DCR A
        STA CNT
        JNZ dw1
        MVI A,5
        STA PHASE
        LXI D,1000h+255*128
        MVI C,26
        CALL BDOS
        MVI A,255
        STA FCB2+33
        LXI D,FCB2
        MVI C,34
        CALL BDOS
        LXI D,FCB2
        MVI C,16
        CALL BDOS
        MVI A,6
        STA PHASE
; ---- эталон: NEW2.DAT последовательной записью БДОС
        LXI D,FCB3
        CALL FCLR
        MVI C,19
        CALL BDOS
        LXI D,FCB3
        CALL FCLR
        MVI C,22
        CALL BDOS
        LXI H,1000h
        MVI B,0
ws1:    PUSH B
        PUSH H
        XCHG
        MVI C,26
        CALL BDOS
        LXI D,FCB3
        MVI C,21
        CALL BDOS
        POP H
        LXI D,128
        DAD D
        POP B
        DCR B
        JNZ ws1
        LXI D,FCB3
        MVI C,16
        CALL BDOS
        MVI A,7
        STA PHASE
        LXI H,1000h
        LXI B,8000h
z1:     MVI M,0
        INX H
        DCX B
        MOV A,B
        ORA C
        JNZ z1
        MVI A,8
        STA PHASE
        LXI D,FCB2
        CALL FCLR
        MVI C,15
        CALL BDOS
        LXI H,1000h
        LXI D,FCB2
        MVI B,0
        CALL RDSEQ
        MVI A,9
        STA PHASE
        JMP $

; Экстент A файла FCB1: открыть и прочитать его 16 блоков прямо в DST.
DREXT:  STA FCB1+12
        LXI D,FCB1
        MVI C,15
        CALL BDOS
        LXI H,FCB1+16
        SHLD BPTR
        MVI A,16
        STA CNT
dr1:    LHLD BPTR
        MOV A,M
        INX H
        SHLD BPTR
        CALL TRKADR
        LHLD DST
        CALL TRKRD
        SHLD DST
        LDA CNT
        DCR A
        STA CNT
        JNZ dr1
        RET

; B записей (0 = 256) FCB (DE) в HL
RDSEQ:  SHLD DST
        XCHG
        SHLD FP
rs1:    PUSH B
        LHLD DST
        XCHG
        MVI C,26
        CALL BDOS
        LHLD FP
        XCHG
        MVI C,20
        CALL BDOS
        LHLD DST
        LXI D,128
        DAD D
        SHLD DST
        POP B
        DCR B
        JNZ rs1
        RET
FCLR:   LXI H,12
        DAD D
        MVI B,24
fc1:    MVI M,0
        INX H
        DCR B
        JNZ fc1
        RET

TRKADR: STA KTRK
        MOV B,A
        MVI A,0FBh
        SUB B
        CPI 0F8h
        JNC ta1
        SUI 10h
ta1:    RRC
        RRC
        RRC
        RRC
        MOV H,A
        ANI 0Ch
        ORI 10h
        STA KPORT
        MOV A,H
        RRC
        RRC
        ORI 3
        INR A
        STA KTOP+1
        XRA A
        STA KTOP
        LDA KTRK
        MOV L,A
        MVI H,0
        DAD H
        DAD H
        DAD H
        DAD H
        LXI D,0F000h
        DAD D
        SHLD KCRC
        RET

; Дорожка -> 1 КБ с HL, сверка сумм. HL += 1024. Цикл развёрнут на 4 слова.
TRKRD:  SHLD DST0
        LXI H,SUMS
        SHLD SUMP
        DI
        LXI H,0
        DAD SP
        SHLD SAVSP
        LHLD KTOP
        LXI D,-1024
        DAD D
        SPHL
        LHLD DST0
        LXI D,7*128
        DAD D
        LDA KPORT
        OUT 10h
        MVI C,8
rt1:    XRA A
        MVI B,16
rt2:    POP D
        MOV M,E
        ADD E
        INX H
        MOV M,D
        ADD D
        INX H
        POP D
        MOV M,E
        ADD E
        INX H
        MOV M,D
        ADD D
        INX H
        POP D
        MOV M,E
        ADD E
        INX H
        MOV M,D
        ADD D
        INX H
        POP D
        MOV M,E
        ADD E
        INX H
        MOV M,D
        ADD D
        INX H
        DCR B
        JNZ rt2
        XCHG
        LHLD SUMP
        MOV M,A
        INX H
        SHLD SUMP
        LXI H,-256
        DAD D
        DCR C
        JNZ rt1
        MVI A,1Ch
        OUT 10h
        LHLD KCRC
        SPHL
        LXI H,SUMS+7
        MVI C,8
        MVI B,0
rt3:    POP D
        MOV A,E
        CMP D
        JNZ rt4
        CMP M
        JZ rt5
rt4:    INR B
rt5:    DCX H
        DCR C
        JNZ rt3
        MVI A,WIN
        OUT 10h
        LHLD SAVSP
        SPHL
        EI
        LDA ERRS
        ADD B
        STA ERRS
        LHLD DST0
        LXI D,1024
        DAD D
        RET

; 1 КБ с HL -> дорожка, сумма считается на лету. HL += 1024.
TRKWR:  SHLD DST0
        LXI H,WS
        SHLD SUMP
        DI
        LXI H,0
        DAD SP
        SHLD SAVSP
        LHLD KTOP
        SPHL
        LHLD DST0
        LXI D,128
        DAD D
        LDA KPORT
        OUT 10h
        MVI C,8
tw3:    XRA A
        MVI B,16
tw4:    DCX H
        MOV D,M
        ADD D
        DCX H
        MOV E,M
        ADD E
        PUSH D
        DCX H
        MOV D,M
        ADD D
        DCX H
        MOV E,M
        ADD E
        PUSH D
        DCX H
        MOV D,M
        ADD D
        DCX H
        MOV E,M
        ADD E
        PUSH D
        DCX H
        MOV D,M
        ADD D
        DCX H
        MOV E,M
        ADD E
        PUSH D
        DCR B
        JNZ tw4
        XCHG
        LHLD SUMP
        MOV M,A
        INX H
        SHLD SUMP
        LXI H,256
        DAD D
        DCR C
        JNZ tw3
        MVI A,1Ch
        OUT 10h
        LHLD KCRC
        LXI D,16
        DAD D
        SPHL
        LXI H,WS+7
        MVI C,8
tw5:    MOV D,M
        MOV E,M
        PUSH D
        DCX H
        DCR C
        JNZ tw5
        MVI A,WIN
        OUT 10h
        LHLD SAVSP
        SPHL
        EI
        LHLD DST0
        LXI D,1024
        DAD D
        RET

FCB1:   .db 3,'TEST    DAT'
        .ds 24
FCB2:   .db 3,'NEW     DAT'
        .ds 24
FCB3:   .db 3,'NEW2    DAT'
        .ds 24
BPTR:   .dw 0
DST:    .dw 0
DST0:   .dw 0
FP:     .dw 0
CNT:    .db 0
IDX:    .db 0
KTRK:   .db 0
KPORT:  .db 0
KTOP:   .dw 0
KCRC:   .dw 0
SAVSP:  .dw 0
SUMP:   .dw 0
SUMS:   .ds 8
WS:     .ds 8
        END
