; ---- часы -------------------------------------------------------------------
; Время платы: запрос TIME (19h) канала vchan (порты 28h-2Dh, как vchan.inc
; накладок). Ответ 99h, 8 байт: статус, год-2000, месяц, число, часы, минуты,
; секунды, день недели, всё двоичное. Плата ещё не знает времени (нет сети) -
; статус не 0, часов нет. Ядро зовёт CLOCK в каждом кадре ожидания клавиши
; над панелями (EI, HLT: 50 раз в секунду); раз в 2 с - запрос (около 20 мс)
; и «ЧЧ:ММ» в строке 0, колонки 75-79: так часы не отстают, пока FM занят, и
; встают на место после перерисовки экрана.
; данные - в ядре, с CLDAT до KOI866 (0180h)
cltx    EQU  CLDAT              ; 11 байт в канал
clfr    EQU  CLDAT+11
clrb    EQU  CLDAT+12           ; 7 байт ответа
clkh     EQU  CLDAT+19
clkm     EQU  CLDAT+20
cltxt   EQU  CLDAT+23           ; ' 00:00',0 - до 017Fh
CLOCK:  LXI  H,clfr
        DCR  M
        RNZ
        MVI  M,100
        IN   2Dh                ; LSR: пустая шина даёт FFh - платы нет
        ANI  9Eh
        RNZ
        CALL clask
        LXI  H,cltxt+1
        LDA  clkh
        CALL cl2d
        LDA  clkm
        CALL cl2d
        LXI  D,74               ; строка 0, колонка 74
        LXI  H,cltxt
        MVI  A,R_CLK
        CALL SC_PUTS
        JMP  SC_SHOW
; A (0..99) -> две цифры в HL, HL - через знак за ними.
cl2d:   MVI  M,'0'-1
cl2a:   INR  M
        SUI  10
        JNC  cl2a
        ADI  '0'+10
        INX  H
        MOV  M,A
        INX  H
        INX  H
        RET

; Запрос: канал в кадры (как vcopen), кадр A5 E1 19 00 FA; ответ A5 E1 99 08
; и 8 байт - в clrb, часы и минуты ложатся на место. Нет времени - не
; возвращается в CLOCK.
clask:  XRA  A
        OUT  29h
        MVI  A,3
        OUT  2Bh
        OUT  2Ch
        MVI  A,6
        OUT  2Ah
        LXI  H,cltx
        MVI  B,11
ca1:    MVI  A,20h              ; есть место
        CALL clw
        JZ   clno
        MOV  A,M
        OUT  28h
        INX  H
        DCR  B
        JNZ  ca1
ca2:    CALL clrx               ; начало кадра
        JZ   clno
        CPI  0A5h
        JNZ  ca2
        LXI  H,clrb             ; номер, код, длина
        MVI  B,3
        CALL clrn
        JZ   clno
        LDA  clrb+2             ; длина не 8 - «нет времени» или не тот ответ
        CPI  8
        JNZ  clno
        MVI  B,8
        CALL clrn
        JZ   clno
        LDA  clrb+3             ; статус VS_OK
        ORA  A
        JZ   caend
clno:   POP  PSW
caend:  MVI  A,6                ; очистка - канал снова модем
        OUT  2Ah
        RET
; B байт из канала в HL. Z - не пришли.
clrn:   CALL clrx
        RZ
        MOV  M,A
        INX  H
        DCR  B
        JNZ  clrn
        INR  B
        RET
; Байт из канала. Z - не пришёл (около секунды).
clrx:   MVI  A,1
; Ждать в LSR разряды A (около секунды). Z - не дождались.
clw:    MOV  C,A
        LXI  D,0
clw1:   IN   2Dh
        ANA  C
        JNZ  clw2
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  clw1
        RET
clw2:   IN   28h                ; для clrx - байт; для места - не важно
        RET
; данные часов - в ядре (CLDAT, layout.inc): драйверу экрана место дорого
