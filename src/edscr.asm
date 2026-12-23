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
        LDA  xdir
        DCR  A
        JNZ  xsoft
        LDA  0038h              ; прерывание - через JMP в 0038h: его вектор
        CPI  0C3h               ; подменим на кадр-другой
        JZ   xhw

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
        CALL xsweep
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
        CALL xsweep
        LHLD xold
        SHLD 0039h
        CALL OS_WON
        LXI  H,esh+21*80        ; копия экрана: строки 21 на экране нет
        MVI  B,80
xh2:    MVI  M,0
        INX  H
        DCR  B
        JNZ  xh2
        RET
xirq:   EI
        RET

; Проход по 60 столбцам (C000-план, затем A000): C линий (до 26) с линии
; A в линию L, снизу вверх. B = 1 - затем в том же столбце строку экрана
; 22 - фоном (фон - из пустой линии SCRV+1). Окно КД - долой, DI.
xsweep: STA  xse+1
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
        MVI  A,26               ; вход в развёрнутый цикл: 4 * (26 - C)
        SUB  C
        ADD  A
        ADD  A
        MOV  E,A
        MVI  D,0
        LXI  H,xu
        DAD  D
        SHLD xsj+1
        CALL OS_WOFF
        MVI  B,0C1h
xs6:    MOV  H,B
        MOV  D,B
xsl:    MVI  L,0
xse:    MVI  E,0
xsj:    JMP  xu
xu:
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
        LDAX D
        MOV  M,A
        INR  L
        INR  E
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
        RET
xs9:    MVI  B,0A1h
        JMP  xs6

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

        END
