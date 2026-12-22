; ---------------------------------------------------------------------------
; Винчестер портами ATA 50h-58h - как БСВВ (co-src/hdlist.asm): так читаются
; и дискеты, не назначенные ни на какой диск. От ОС не зависит. Раскладка:
; LBA 0 - заголовок (слово 84h - сколько дискет), дискета N - 1570
; секторов, её каталог - с 1570*(N-1) + 82, сектор метки - ещё +1568:
; «HDLB» и 32 знака КОИ-8 (пишет HDIR /M), прочее E5.
; ---------------------------------------------------------------------------
HDBUF   EQU  WVARS              ; сектор, 512 байт (окно КД)
HDLAB   EQU  1568

; HLBA = 1570*(HL-1) + 82, HL >= 1.
HDSEEK: DCX  H
        MOV  B,H
        MOV  C,L
        LXI  H,82
        MVI  E,0
hsk1:   MOV  A,B
        ORA  C
        JZ   hsk3
        MOV  A,L
        ADI  22h
        MOV  L,A
        MOV  A,H
        ACI  06h
        MOV  H,A
        JNC  hsk2
        INR  E
hsk2:   DCX  B
        JMP  hsk1
hsk3:   SHLD HLBA
        MOV  A,E
        STA  HLBA+2
        RET

; HLBA += DE.
HDADD:  LHLD HLBA
        DAD  D
        SHLD HLBA
        RNC
        LXI  H,HLBA+2
        INR  M
        RET

; Сектор HLBA -> HL (HDRD) или HL -> сектор (HDWR). Z - вышло.
HDRD:   PUSH H
        MVI  A,20h
        CALL hdcmd
        POP  H
        JZ   hderr
        MVI  D,0
hrd1:   IN   50h
        MOV  M,A
        INX  H
        IN   58h
        MOV  M,A
        INX  H
        DCR  D
        JNZ  hrd1
        CALL MPTR               ; указатель - за мышью между секторами
        JMP  hdend
HDWR:   PUSH H
        MVI  A,30h
        CALL hdcmd
        POP  H
        JZ   hderr
        MVI  D,0
hwr1:   MOV  E,M                ; старший - в 58h, младший в 50h шлёт слово
        INX  H
        MOV  A,M
        OUT  58h
        MOV  A,E
        OUT  50h
        INX  H
        DCR  D
        JNZ  hwr1
hdend:  CALL hdrdy
        ANI  0D5h
        SUI  50h                ; норма - 50h или 58h
        RZ
hderr:  ORI  1
        RET
hdcmd:  PUSH PSW
        LDA  HLBA+2
        OUT  55h
        LDA  HLBA
        OUT  53h
        LDA  HLBA+1
        OUT  54h
        MVI  A,0E0h
        OUT  56h
        MVI  A,1
        OUT  52h
        POP  PSW
        OUT  57h
        CALL hdrdy
        ANI  08h                ; буфер ждёт обмена? Z - нет
        RET
hdrdy:  MVI  D,5                ; A = 0 - не дождались, иначе состояние
        LXI  B,0
hry1:   IN   57h
        ANI  0C0h
        CPI  40h
        JZ   hry2
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  hry1
        DCR  D
        JNZ  hry1
        XRA  A
        RET
hry2:   IN   57h
        RET

; Метка дискеты HL -> HDBUF+4 (32 знака). A - её длина без хвостовых
; пробелов (0 - метки нет).
HDGLAB: CALL HDSEEK
        LXI  D,HDLAB
        CALL HDADD
        LXI  H,HDBUF
        CALL HDRD
        JNZ  hgl8
        LXI  H,HDBUF
        LXI  D,HDSIG
        MVI  B,4
hgl1:   LDAX D
        CMP  M
        JNZ  hgl8
        INX  H
        INX  D
        DCR  B
        JNZ  hgl1
        LXI  H,HDBUF+4+31
        MVI  B,32
hgl2:   MOV  A,M
        CPI  ' '
        MOV  A,B
        RNZ
        DCX  H
        DCR  B
        JNZ  hgl2
hgl8:   XRA  A
        RET
HDSIG:  .db  'HDLB'
tngmd:  .db  'НГМД'

; Номер дискеты и метка - в верхней рамке панели DPAN (co-src/hdinfo.asm):
; « NNNN Метка » вывороткой, прижато вправо к колонке 36 панели (полоса -
; колонки 3..36). Только у A: и B: при НЖМД; дисковод - « 0000 НГМД », а с
; дискетой НЖМД в виртуальном НГМД платы - « 0000 Метка » (VFDN).
; Рамку DRAWPAN только что нарисовал целиком - добивать слева нечего.
HDINFO: MVI  E,P_DRV
        CALL PGET
        CPI  2
        RNC
        MOV  E,A
        CALL OS_HDG
        RC
        MOV  A,H                ; 0000 - дисковод: « 0000 НГМД »
        ORA  L
        PUSH H
        JNZ  hdi7
        MVI  E,P_DRV            ; в виртуальном НГМД платы дискета НЖМД -
        CALL PGET               ; « 0000 Её метка »
        LXI  H,VFDL
        CMP  M
        LHLD VFDN
        JNZ  hdi6
        MOV  A,H
        ORA  L
        JNZ  hdi7
hdi6:   LXI  H,tngmd
        LXI  D,HDBUF+4
        MVI  B,4
        CALL CPYB
        MVI  A,4
        JMP  hdi8
hdi7:   CALL HDGLAB
hdi8:   POP  H
        CPI  28                 ; метка - до 27 знаков, чтобы « NNNN метка »
        JC   hdi0               ; влезла в полосу 3..36 (CO hdinfo.asm rl3)
        MVI  A,27
hdi0:   STA  HDLEN
        LXI  D,LBUF
        MVI  A,' '
        STAX D
        INX  D
        MOV  A,H
        CALL hdhex
        MOV  A,L
        CALL hdhex
        MVI  A,' '
        STAX D
        INX  D
        LDA  HDLEN
        ORA  A
        JZ   hdi2
        MOV  B,A
        LXI  H,HDBUF+4
        CALL CPYB
        MVI  A,' '
        STAX D
        INX  D
hdi2:   XRA  A
        STAX D
        MOV  A,E                ; длина надписи - до колонки 37
        SUI  LBUF & 0FFh
        MOV  B,A
        CALL PCOL0
        ADI  37
        SUB  B
        MOV  E,A
        MVI  D,1
        LXI  H,LBUF
        MVI  A,R_HACT
        JMP  SC_PUTS
hdhex:  PUSH PSW
        RRC
        RRC
        RRC
        RRC
        CALL HEXD1
        STAX D
        INX  D
        POP  PSW
        CALL HEXD1
        STAX D
        INX  D
        RET

HLBA:   .ds  3
HDLEN:  .db  0
