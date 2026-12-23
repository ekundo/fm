; Модуль M_ESCR: сдвиг строк текста редактора на экране. Редактор (ovedit)
; грузит его при входе в хвост рабочего буфера (ESCR, за буфером текста): в
; окне накладок места нет.
;
; Без блиттера строки 0..21 текста целиком (f = 0, экран вверх: курсор ушёл
; ниже последней строки) - портом 3: экран сдвигается на строку знаков, шапку
; и подвал (командная строка, подсказка, 6 пустых линий под ней) переносим
; байтами на новые места, пока луч их не видит, - они не мигают. Строки
; 1..21 текста при этом не переписываются. Остальные сдвиги - копией
; столбцов видеопамяти (как раньше). Линии считаются от SCRV: верх строки
; экрана r - SCRV - 10r.
;
; С блиттером - командой COPY: копирует прямоугольник холста, кадр
; показывает SHOW после новой строки.

        INCLUDE ../out/core.sym
        INCLUDE ../out/blit.sym

esh     EQU  WBUFEND-22*80      ; копия экрана редактора: 22 строки по 80
XDLY    EQU  362                ; ожидание после прерывания: луч - за строкой 1
XB      EQU  RING               ; буфер сдвига вниз: 1800 байт кольца блиттера в КД
QDST    EQU  1Ch                ; порт 10h: стек - страница 3 КД (там кольцо), окна нет
XD1     EQU  305                ; вниз: после прерывания - за строку 0
XD2     EQU  592  ; вниз: до линии s+10 в конце кадра

        ORG  ESCR
        JMP  XSCRL
        JMP  XRST

; A = 1: строки текста f+1..21 -> f..20, 2: f..20 -> f+1..21; C - f, B - n
; = 21 - f строк. Копию экрана (esh) редактор уже сдвинул.
XSCRL:  STA  xdir
        MOV  A,C
        STA  xf
        MOV  A,B
        STA  xn
        LDA  SCKIND
        CPI  1
        JNZ  xblit
        CALL SC_DONE            ; указатель мыши (XOR в видеопамяти) - долой
        LDA  xf
        ORA  A
        JNZ  xsoft
        LDA  0038h              ; прерывание - через JMP в 0038h: его вектор
        CPI  0C3h               ; подменим на кадр-другой
        JNZ  xsoft
        LDA  xdir
        DCR  A
        JZ   xhw
        JMP  xhd

; ---- копия столбцов (CO): n строк по 10 линий, планы C000 и A000, байты 1..30
xsoft:  LDA  xn                 ; пар линий: 5n
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        STA  xcnt
        LDA  xdir
        DCR  A
        JNZ  xs2
        LDA  xf                 ; вверх: с верха строки экрана f+1, откуда -
        INR  A                  ; на 10 ниже
        CALL xline
        MOV  L,A
        SUI  10
        JMP  xs3
xs2:    LDA  SCRV               ; вниз: с низа строки экрана 22 (SCRV - 229),
        ADI  1Bh                ; откуда - на 10 выше
        MOV  L,A
        ADI  10
xs3:    STA  xse0
        MOV  A,L
        STA  xsl0
        MVI  C,1
xs4:    MVI  A,0C0h
        ADD  C
        CALL xcol
        MVI  A,0A0h
        ADD  C
        CALL xcol
        INR  C
        MOV  A,C
        CPI  31
        JNZ  xs4
        RET
; Столбец байтов A (страница плана). Под окном КД - экран: прерывания
; закрыты на столбец.
xcol:   PUSH B
        MOV  H,A
        MOV  D,A
        CALL OS_WOFF
        LDA  xsl0
        MOV  L,A
        LDA  xse0
        MOV  E,A
        LDA  xcnt
        MOV  B,A
        LDA  xdir
        DCR  A
        JNZ  xc2
xc1:    LDAX D
        MOV  M,A
        DCR  L
        DCR  E
        LDAX D
        MOV  M,A
        DCR  L
        DCR  E
        DCR  B
        JNZ  xc1
        JMP  xc3
xc2:    LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        DCR  B
        JNZ  xc2
xc3:    POP  B
        JMP  OS_WON
; A = SCRV - 10 * A: верх строки экрана A.
xline:  ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        MOV  B,A
        LDA  SCRV
        SUB  B
        RET

; ---- портом 3 ----------------------------------------------------------------
; s = SCRV. Кадр N, луч - за строкой 1 экрана: одним проходом снизу вверх,
; каждая линия - на 10 ниже: шапка (s..s-9) - в строку 1 (s-10..s-19), на её
; место - низ подсказки (линии 6..9) и 4 пустые линии из-под неё
; (s+10..s+1). Сдвиг - s-10 (защёлкнется в начале кадра N+1). Кадр N+1,
; сразу после прерывания: верх подсказки и командная строка - на 10 линий
; ниже (s+11..s+26 -> s+1..s+16), луч придёт туда только к строке 23. В
; каждом столбце после этого - строка экрана 22 (бывшая командная) фоном:
; туда редактор выведет новую строку текста. Кадр - около 60 000 тактов, луч
; доходит до строки экрана r через 7680 + 1920r. Прерывание на эти два кадра
; - своё, из двух команд: от него и отсчёт, своё у ОС длиннее и разное.
xhw:    DI
        LHLD 0039h
        SHLD xold
        LXI  H,xirq
        SHLD 0039h
        EI
        HLT                     ; кадр N
        DI
        LXI  B,XDLY
xh1:    DCX  B
        MOV  A,B
        ORA  C
        JNZ  xh1
        LDA  SCRV
        SUI  19
        MOV  L,A
        ADI  10
        MVI  C,20
        MVI  B,0
        CALL xswo
        LDA  SCRV
        SUI  10
        STA  SCRV
        CALL OS_SSCR
        CALL OS_WON
        HLT                     ; кадр N+1
        LDA  SCRV               ; s' = s-10: s'+11.. <- s'+21..
        ADI  11
        MOV  L,A
        ADI  10
        MVI  C,16
        MVI  B,1
        CALL xswo
        LHLD xold
        SHLD 0039h
        CALL OS_WON
        LXI  H,esh+21*80        ; копия экрана: строки 21 на экране нет
xz:     MVI  B,80
xh2:    MVI  M,0
        INX  H
        DCR  B
        JNZ  xh2
        RET
xirq:   EI
        RET

xswo:   PUSH PSW
        PUSH H
        PUSH B
        CALL OS_WOFF
        POP  B
        POP  H
        POP  PSW
; Проход по 60 столбцам (C000-план, затем A000): C линий (чётное, до 26) с
; линии A в линию L, снизу вверх (L ниже A, или участки не пересекаются): SP
; - на источник, POP и два MOV M - 22 такта на байт. B = 1 - затем в том же
; столбце строку экрана 22 - фоном (фон - из пустой линии SCRV+1). Окно КД
; закрыто (xswo), прерывания - тоже.
xsweep: MOV  E,A                ; источник через 0FFh -> 0 (SP шагнул бы на
        ADD  C                  ; страницу выше) - двумя проходами: до 0FFh и
        JNC  xsw1               ; с 0 (A и C чётные - кусок тоже)
        JZ   xsw1
        MOV  A,E
        CMA
        INR  A
        MOV  D,A
        PUSH B
        PUSH H
        PUSH D
        MOV  C,A
        MVI  B,0
        MOV  A,E
        CALL xsw2
        POP  D
        POP  H
        POP  B
        MOV  A,L
        ADD  D
        MOV  L,A
        MOV  A,C
        SUB  D
        MOV  C,A
        XRA  A
        JMP  xsw2
xsw1:   MOV  A,E
xsw2:   STA  xse+1
        MOV  A,L
        STA  xsl+1
        MOV  A,B
        ORA  A
        LXI  H,xs8
        JZ   xw1
        LDA  SCRV               ; пустая линия и верх строки экрана 22
        INR  A
        STA  xcb+1
        ADI  23h                ; SCRV - 220 = SCRV + 36
        STA  xct+1
        LXI  H,xcb
xw1:    SHLD xsk+1
        MOV  A,C                ; вход в развёрнутый цикл: 5 * (13 - C/2)
        RRC
        ANI  7Fh
        CMA
        ADI  14
        MOV  E,A
        ADD  A
        ADD  A
        ADD  E
        MOV  E,A
        MVI  D,0
        LXI  H,xu
        DAD  D
        SHLD xsj+1
        LXI  H,0
        DAD  SP
        SHLD xws
        MVI  B,0C1h
xs6:    MOV  H,B
xse:    MVI  L,0
        SPHL
xsl:    MVI  L,0
xsj:    JMP  xu
xu:
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
        POP  D
        MOV  M,E
        INR  L
        MOV  M,D
        INR  L
xsk:    JMP  xs8
xcb:    MVI  L,0
        MOV  C,M
xct:    MVI  L,0
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
        DCR  L
        MOV  M,C
xs8:    INR  B
        MOV  A,B
        CPI  0DFh
        JZ   xs9
        CPI  0BFh
        JNZ  xs6
        LHLD xws
        SPHL
        RET
xs9:    MVI  B,0A1h
        JMP  xs6


; ---- портом 3, вниз ----------------------------------------------------------
; s = SCRV, новый сдвиг s+10: шапка - в линии s+10..s+1 (4 нижние линии
; подсказки и 6 пустых), строки 0..21 становятся 1..22, командная строка - на
; место строки 22, подсказка - на место командной, верх подсказки - пустые.
; Линии s+10..s+1 луч показывает в конце кадра N (подсказкой) и сразу - в
; начале N+1 (шапкой): окно на каждую линию - 12672 такта, шапку пишем по
; линиям из буфера (22 такта на байт), за лучом. Буфер - кольцо блиттера в
; КД (без блиттера оно свободно), через стековый режим: POP читает КД, MOV M
; пишет экран. Заранее (до кадра N) - шапку, командную строку и подсказку в
; буфер. Кадр N: за строкой 0 - её место (строка 1 нового экрана) фоном,
; сдвиг - в порт; к концу кадра - шапка. Кадр N+1: командная строка и
; подсказка из буфера - на 10 линий выше, пока луч до них не дошёл.
xhd:    DI
        LHLD 0039h
        SHLD xold
        LXI  H,xirq
        SHLD 0039h
        CALL OS_WOFF
        LDA  SCRV               ; фон - из пустой линии s+1: план C, план A
        INR  A
        MOV  L,A
        MVI  H,0C1h
        MOV  A,M
        STA  xbgc
        MVI  H,0A1h
        MOV  A,M
        STA  xbga
        LDA  SCRV               ; шапка (s..s-9)
        LXI  H,XB
        CALL xsv
        LDA  SCRV               ; командная строка и подсказка (s-230..s-249)
        SUI  230
        LXI  H,XB+600
        CALL xsv
        LDA  SCRV
        SUI  240
        LXI  H,XB+1200
        CALL xsv
        EI
        HLT                     ; кадр N
        DI
        LXI  B,XD1
xd1:    DCX  B
        MOV  A,B
        ORA  C
        JNZ  xd1
        LDA  SCRV               ; строка 0 показана: её место - фоном
        INR  A
        MVI  C,5
        CALL xfill
        LDA  SCRV
        ADI  10
        OUT  3                  ; защёлкнется в начале N+1
        LXI  B,XD2
xd2:    DCX  B
        MOV  A,B
        ORA  C
        JNZ  xd2
        LDA  SCRV               ; шапка - в s+10..s+1, за лучом
        ADI  10
        LXI  H,XB
        CALL xwr
        LDA  SCRV               ; кадр N+1: командная строка - в s-220..s-229
        SUI  220
        LXI  H,XB+600
        CALL xwr
        LDA  SCRV               ; подсказка - в s-230..s-239
        SUI  230
        LXI  H,XB+1200
        CALL xwr
        LDA  SCRV               ; s-240..s-245 - фоном (пустые линии)
        SUI  239
        MVI  C,3
        CALL xfill
        LHLD xold
        SHLD 0039h
        LDA  SCRV
        ADI  10
        STA  SCRV
        CALL OS_SSCR
        CALL OS_WON
        LXI  H,esh              ; копия экрана: строки 0 на экране нет
        JMP  xz

; 10 линий с A вниз - в буфер КД с HL по линиям: 30 байт плана C, 30 -
; плана A (как читает xwr). Пишем PUSH с конца: последняя линия, справа
; налево. Прерывания закрыты.
xsv:    LXI  D,600
        DAD  D
        SUI  9                  ; последняя линия
        MOV  E,A
        MVI  D,10
        SHLD xwp
        LXI  H,0
        DAD  SP
        SHLD xws
        LHLD xwp
        SPHL
        MVI  A,QDST
        OUT  10h
xv1:    MOV  L,E
        MVI  H,0BEh
xv2:    MVI  A,15
xv3:    MOV  B,M
        DCR  H
        MOV  C,M
        DCR  H
        PUSH B
        DCR  A
        JNZ  xv3
        MOV  A,H
        CPI  0A0h
        MVI  H,0DEh
        JZ   xv2
        INR  E
        DCR  D
        JNZ  xv1
        XRA  A
        OUT  10h
        LHLD xws
        SPHL
        RET

; 10 линий с A вниз - из буфера КД с HL (как пишет xsv). SP - на буфер в
; стековом режиме: 22 такта на байт. Прерывания закрыты.
xwr:    MOV  E,A
        MVI  D,10
        SHLD xwp
        LXI  H,0
        DAD  SP
        SHLD xws
        LHLD xwp
        SPHL
        MVI  A,QDST
        OUT  10h
xw2:    MOV  L,E
        MVI  H,0C1h
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        MVI  H,0A1h
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        POP  B
        MOV  M,C
        INR  H
        MOV  M,B
        INR  H
        DCR  E
        DCR  D
        JNZ  xw2
        XRA  A
        OUT  10h
        LHLD xws
        SPHL
        RET

; Линии от A-1 вниз, 2C штук - фоном (xbgc: план C, xbga: план A), по
; столбцам. Окно КД закрыто.
xfill:  DCR  A
        STA  xfl
        MOV  A,C
        ADD  A
        STA  xfn
        LDA  xbgc
        MOV  B,A
        MVI  H,0C1h
        CALL xfp
        LDA  xbga
        MOV  B,A
        MVI  H,0A1h
xfp:    MVI  E,30
xfq:    LDA  xfl
        MOV  L,A
        LDA  xfn
        MOV  D,A
xfr:    MOV  M,B
        DCR  L
        DCR  D
        JNZ  xfr
        INR  H
        DCR  E
        JNZ  xfq
        RET

; ---- блиттер: COPY (3, sx, sy, w, h, dx, dy), y - FFh - 10 * строка ---------
xblit:  LDA  xf                 ; вверх: из строки экрана f+2 в f+1
        ADI  2
        ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        CMA
        MOV  D,A
        ADI  10
        MOV  E,A
        LDA  xdir
        DCR  A
        JZ   xb1
        MOV  A,D                ; вниз: из f+1 в f+2
        MOV  D,E
        MOV  E,A
xb1:    MVI  A,3
        CALL RPUT
        XRA  A
        CALL RPUT
        MOV  A,D
        CALL RPUT
        MVI  A,32               ; во всю ширину: 32 колонки по 16 точек
        CALL RPUT
        LDA  xn                 ; 10n линий
        ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        CALL RPUT
        XRA  A
        CALL RPUT
        MOV  A,E
        CALL RPUT
        JMP  PUBL

; Выход из редактора: сдвиг экрана - снова FFh (панели, экран системы и
; программы его ждут); экран - чистый, ядро перерисует.
XRST:   LDA  SCKIND
        CPI  1
        RNZ
        LDA  SCRV
        INR  A
        RZ
        CALL SC_DONE
        JMP  SC_INIT

xdir:   .db  0
xf:     .db  0
xn:     .db  0
xcnt:   .db  0
xsl0:   .db  0
xse0:   .db  0
xold:   .dw  0
xbgc:   .db  0
xbga:   .db  0
xwp:    .dw  0
xws:    .dw  0
xfl:    .db  0
xfn:    .db  0

        END
