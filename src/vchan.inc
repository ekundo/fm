; ---- канал ComboLite ---------------------------------------------------------
; UART 16550 на портах 28h-2Dh, кадры настроек (v06c-combolite fw/vchan.h, как
; SETUP.COM): после очистки и строки AT*CL канал говорит кадрами, следующая
; очистка возвращает модем. Общий код ovhdd («2»-«Подкл.», «7»-«Новая») и ovdisk (СС+3:
; дисковод и дискета НЖМД через виртуальный дисковод платы).
VPDAT   EQU  28h
VPIER   EQU  29h
VPFCR   EQU  2Ah
VPLCR   EQU  2Bh
VPMCR   EQU  2Ch
VPLSR   EQU  2Dh
VFLET   EQU  20                 ; поле настроек: буква виртуального дисковода
                                ; (0 - нет, 1 - A:, 2 - B:)

; Z - канал есть (пустая шина даёт FFh: LSR & 9Eh не 0).
vcprb:  IN   VPLSR
        ANI  9Eh
        RET

; Канал - в кадры: без прерываний, 8N1, DTR и RTS, очистка, AT*CL.
vcopen: XRA  A
        OUT  VPIER
        MVI  A,3
        OUT  VPLCR
        OUT  VPMCR
        MVI  A,6
        OUT  VPFCR
        LXI  H,tatcl
vco1:   MOV  A,M
        ORA  A
        RZ
        CALL hvtx
        INX  H
        JMP  vco1
tatcl:  .db  'AT*CL',13,0
; Очистка - канал снова модем.
vcclos: MVI  A,6
        OUT  VPFCR
        RET

; Номер дискеты НЖМД, чей образ в виртуальном дисководе (0 - ничей), -> HL:
; VDISK без данных. CY - плата этого запроса не знает или ошибка.
vcvget: MVI  B,0
; Дискета HL (hvq) - в виртуальный дисковод (B = 2).
vcvd:   SHLD hvq
        MVI  A,0FFh
        STA  hvr                ; нет ответа - не «нет такого запроса»
        MVI  A,1Ah
        CALL hvreq
        LHLD hvr+1
        RET

; Образ дискеты НЖМД HL (с 1) - в виртуальный дисковод. CY - не вышло.
; Прошивка (и эмуляторы) старше 25.12.2026 запроса VDISK не знает (статус 1):
; тогда FILE 1, HL-1 даёт имя образа в /fdd, STRSET 3 ставит его - только
; первые 256.
vcimg:  PUSH H
        MVI  B,2
        CALL vcvd
        POP  H
        RNC
        LDA  hvr
        DCR  A
        STC
        RNZ
        DCX  H
        MOV  A,H
        ORA  A
        STC
        RNZ
        MOV  A,L
        STA  hvq+1
        MVI  A,1
        STA  hvq
        MVI  A,11h
        MVI  B,2
        CALL hvreq
        RC
        LDA  hvrl               ; имя - за статусом и числом образов
        SUI  2
        RC
        STC
        RZ
        MOV  B,A
        INR  B                  ; STRSET 3, имя
        MVI  A,3
        STA  hvq
        LXI  H,hvr+2
        LXI  D,hvq+1
        MOV  C,B
        DCR  C
vci1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  C
        JNZ  vci1
        MVI  A,10h
        JMP  hvreq

; SET: виртуальный дисковод - на букву A (0 - снять). CY - не вышло.
vclet:  STA  hvq+1
        MVI  A,VFLET
        STA  hvq
        MVI  A,03h
        MVI  B,2
        JMP  hvreq

; GET: A - буква виртуального дисковода (поле VFLET). CY - не вышло.
vcgetl: MVI  A,02h
        MVI  B,0
        CALL hvreq
        RC
        LDA  hvrl
        CPI  VFLET+2
        RC
        LDA  hvr+1+VFLET
        ORA  A
        RET

; Запрос A с B байтами из hvq; ответ - hvrl, hvr (hvr+0 - статус). CY -
; нет ответа (около 8 с) или статус не 0.
hvreq:  STA  hvop
        MOV  A,B
        STA  hvql
        LXI  H,hvseq
        INR  M
        MVI  A,0A5h
        CALL hvtx
        LDA  hvseq
        MOV  C,A
        CALL hvtx
        LDA  hvop
        CALL hvtxs
        LDA  hvql
        CALL hvtxs
        LXI  H,hvq
        LDA  hvql
        MOV  B,A
hq1:    MOV  A,B
        ORA  A
        JZ   hq2
        MOV  A,M
        CALL hvtxs
        INX  H
        DCR  B
        JMP  hq1
hq2:    MOV  A,C
        CALL hvtx
        MVI  C,8                ; первый байт - до ~8 с
hq3:    LXI  D,0
hq4:    IN   VPLSR
        RRC
        JC   hq5
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  hq4
        DCR  C
        JNZ  hq3
        STC
        RET
hq5:    CALL hvrx               ; кадр: A5 seq op len data sum
        RC
        CPI  0A5h
        JNZ  hq5
        CALL hvrx
        RC
        MOV  D,A                ; seq
        MOV  C,A
        CALL hvrx
        RC
        ADD  C
        MOV  C,A
        CALL hvrx
        RC
        CPI  33
        JNC  hq5
        STA  hvrl
        MOV  B,A
        ADD  C
        MOV  C,A
        LXI  H,hvr
        MOV  A,B
        ORA  A
        JZ   hq7
hq6:    CALL hvrx
        RC
        MOV  M,A
        INX  H
        ADD  C
        MOV  C,A
        DCR  B
        JNZ  hq6
hq7:    CALL hvrx
        RC
        CMP  C
        JNZ  hq5
        LDA  hvseq
        CMP  D
        JNZ  hq5                ; чужой ответ (остаток прошлой программы)
        LDA  hvrl
        ORA  A
        STC
        RZ
        LDA  hvr                ; статус VS_OK
        ORA  A
        RZ
        STC
        RET

hvtxs:  PUSH PSW
        ADD  C
        MOV  C,A
        POP  PSW
; Байт в канал: ждём «есть место» (около секунды). Регистры целы.
hvtx:   PUSH D
        PUSH PSW
        LXI  D,0
hvt1:   IN   VPLSR
        ANI  20h
        JNZ  hvt2
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  hvt1
hvt2:   POP  PSW
        OUT  VPDAT
        POP  D
        RET
; Байт из канала в A; CY - около секунды ничего.
hvrx:   PUSH D
        LXI  D,0
hvr1:   IN   VPLSR
        RRC
        JC   hvr2
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  hvr1
        POP  D
        STC
        RET
hvr2:   IN   VPDAT
        POP  D
        ORA  A
        RET
hvno:   .dw  0
hvseq:  .db  0
hvop:   .db  0
hvql:   .db  0
hvrl:   .db  0
hvq:    .ds  33
hvr:    .ds  33
