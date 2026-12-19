; Проба 7 для FM: запись в файл на квазидиске C: прямо в память квазидиска,
; мимо БДОС, с контрольными суммами секторов, и чтение его потом через БДОС.
;
; Файл KDT.DAT -- 1 КБ = один блок = одна дорожка T (у КД: 8 секторов по 128
; байт на дорожку, блок 1 КБ, дорожек до каталога нет). Номер блока -- из
; записи каталога. Адрес сектора -- как у RDS (b7h.inc, KVRAS) и T-72:
;   A = 0FBh - T; если A < 0F8h, то A -= 10h; A' = A циклически вправо на 4;
;   порт 10h = (A' & 0Ch) | 10h (стек в страницу КД); верх дорожки =
;   ((A' циклически вправо на 2) | 3) * 100h + 100h; сектор S (1..8) занимает
;   128 байт под (верх - (S-1)*80h).
; Контрольная сумма сектора -- сумма 128 байт, два одинаковых байта по
; F000h + T*16 + (S-1)*2 в странице 3 (порт 10h = 1Ch).
; PHASE (0103h): 1 -- пишем, 2 -- прочитали, совпало; 3 -- не совпало.

BDOS    EQU  0005h
WIN     EQU  23h
DMA0    EQU  5F00h
BUF     EQU  6000h              ; новый узор, 1 КБ
RBUF    EQU  6400h              ; прочитанное через БДОС

        ORG  100h
        JMP  START
PHASE:  .db  0

START:  LXI  SP,STACK
        CALL OSDET
        STA  OSID
        MVI  C,2
        MVI  E,1Fh
        CALL BDOS
        LXI  H,TXT0
        LXI  D,0000h
        CALL PUTSN
; ---- файл 1 КБ нулями через БДОС ------------------------------------------
        LXI  D,FCBK
        MVI  C,19
        CALL BDOS
        LXI  H,BUF
        LXI  B,1024
z1:     MVI  M,0
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  z1
        LXI  D,FCBK
        CALL FCBCLR
        MVI  C,22
        CALL BDOS
        LXI  H,BUF
        MVI  B,8
        CALL WRN
        LXI  D,FCBK
        MVI  C,16
        CALL BDOS
; ---- номер блока: поиск записи каталога ------------------------------------
        LXI  D,DMA0
        MVI  C,26
        CALL BDOS
        LXI  D,FCBK
        CALL FCBCLR
        MVI  C,17
        CALL BDOS
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        ADI  16                 ; карта блоков, байтами (у КД блоков < 256)
        MOV  L,A
        MVI  H,DMA0 >> 8
        MOV  A,M
        STA  TRK
        MOV  L,A
        MVI  H,0
        LXI  D,0100h
        CALL PUTHEX
; ---- узор и запись прямо в КД -------------------------------------------------
        LXI  H,BUF
        LXI  B,1024
        MVI  E,5Ah
p1:     MOV  A,C
        XRA  E
        ADD  B
        MOV  M,A
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  p1
        MVI  A,1
        STA  PHASE
        CALL KDCALC
        LXI  H,BUF
        SHLD SRC
        MVI  A,1
        STA  SEC
w1:     CALL KDSEC
        LHLD SRC
        LXI  D,128
        DAD  D
        SHLD SRC
        LXI  H,SEC
        INR  M
        MOV  A,M
        CPI  9
        JC   w1
; ---- чтение через БДОС и сверка --------------------------------------------
        LXI  D,FCBK
        CALL FCBCLR
        MVI  C,15
        CALL BDOS
        LXI  H,RBUF
        MVI  B,8
        CALL RDN
        LXI  H,BUF
        LXI  D,RBUF
        LXI  B,1024
c1:     LDAX D
        CMP  M
        JNZ  bad
        INX  H
        INX  D
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  c1
        MVI  A,2
        STA  PHASE
        LXI  H,TXTOK
        JMP  fin
bad:    MVI  A,3
        STA  PHASE
        LXI  H,TXTBAD
fin:    LXI  D,0200h
        CALL PUTSN
        JMP  $

; Порт и верх дорожки TRK.
KDCALC: LDA  TRK
        MOV  B,A
        MVI  A,0FBh
        SUB  B
        CPI  0F8h
        JNC  kc1
        SUI  10h
kc1:    RRC
        RRC
        RRC
        RRC
        MOV  H,A
        ANI  0Ch
        ORI  10h
        STA  KPORT
        MOV  A,H
        RRC
        RRC
        ORI  3
        INR  A
        STA  KTOP+1             ; верх = (..|3)*100h + 100h
        XRA  A
        STA  KTOP
        RET

; Сектор SEC с SRC -- в КД, и его сумма. Стек -- в странице КД (порт KPORT),
; окно погашено: код и данные -- ниже A000h.
KDSEC:  LHLD SRC                ; сумма
        MVI  B,128
        XRA  A
ks1:    ADD  M
        INX  H
        DCR  B
        JNZ  ks1
        STA  KSUM
        LHLD KTOP               ; SP = верх - (SEC-1)*80h
        LDA  SEC
        LXI  D,-128
ks2:    DCR  A
        JZ   ks3
        DAD  D
        JMP  ks2
ks3:    SHLD KSP
        DI
        LXI  H,0
        DAD  SP
        SHLD SAVSP
        LHLD SRC                ; HL -- конец данных сектора
        LXI  D,128
        DAD  D
        XCHG                    ; DE -- конец
        LHLD KSP
        SPHL
        XCHG
        LDA  KPORT
        OUT  10h
        MVI  B,64
ks4:    DCX  H
        MOV  D,M
        DCX  H
        MOV  E,M
        PUSH D
        DCR  B
        JNZ  ks4
        LDA  TRK                ; сумма: F000 + T*16 + (SEC-1)*2, страница 3
        MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        LDA  SEC
        DCR  A
        ADD  A
        MOV  E,A
        MVI  D,0F0h
        DAD  D
        INX  H
        INX  H
        SPHL
        MVI  A,1Ch
        OUT  10h
        LDA  KSUM
        MOV  D,A
        MOV  E,A
        PUSH D
        MVI  A,WIN
        OUT  10h
        LHLD SAVSP
        SPHL
        EI
        RET

WRN:    SHLD WPTR               ; B записей с HL в FCBK
wn1:    PUSH B
        LHLD WPTR
        XCHG
        MVI  C,26
        CALL BDOS
        LXI  D,FCBK
        MVI  C,21
        CALL BDOS
        LHLD WPTR
        LXI  D,128
        DAD  D
        SHLD WPTR
        POP  B
        DCR  B
        JNZ  wn1
        RET
RDN:    SHLD WPTR
rn1:    PUSH B
        LHLD WPTR
        XCHG
        MVI  C,26
        CALL BDOS
        LXI  D,FCBK
        MVI  C,20
        CALL BDOS
        LHLD WPTR
        LXI  D,128
        DAD  D
        SHLD WPTR
        POP  B
        DCR  B
        JNZ  rn1
        RET
FCBCLR: LXI  H,12
        DAD  D
        MVI  B,24
fc1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  fc1
        RET
PUTHEX: PUSH D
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

TXT0:   .db  'FM проба 7: запись в КД мимо БДОС, блок файла KDT.DAT:',0
TXTOK:  .db  'Прочитано через БДОС -- совпало',0
TXTBAD: .db  'Прочитано через БДОС -- НЕ совпало',0
FCBK:   .db  3,'KDT     DAT'
        .ds  24
TRK:    .db  0
SEC:    .db  0
SRC:    .dw  0
KPORT:  .db  0
KTOP:   .dw  0
KSP:    .dw  0
KSUM:   .db  0
SAVSP:  .dw  0
WPTR:   .dw  0
LBUF:   .ds  16

        INCLUDE common.inc

        .ds  128
STACK:
        END
