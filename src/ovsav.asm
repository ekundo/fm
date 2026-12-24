; Накладка M_SAV: заставка - звёздное небо, как «Starfield» в Windows 3.1
; (была отдельной программой C:FM.SCR, scr/stars.asm). Работает в самом FM:
; в любом ожидании клавиши - и туда же возвращается.
;
; Звёзды вылетают из середины экрана и разлетаются к краям, разгоняясь: за
; кадр каждая уходит от середины на шестнадцатую долю того, где она есть. У
; края звезда становится крупнее, а уйдя за край, рождается у середины.
; Любая клавиша (съедается) или мышь (сдвиг, кнопка, колесо) - выход.
;
; Место - хвост рабочего буфера (ESCR): ядро (SAVER) бережёт его в подкачке
; и возвращает, а экран бережёт сама заставка, - поэтому она работает в любом
; ожидании клавиши и всё оставляет как было. Цвета - свои, из
; настроек «Экран»: звёзды SAVFG, небо SAVBG. Рисуем процессором в планы
; A000 и C000 (режим 512): палитра 0, 1, 8, 9 - небо, прочие - звёзды.
; С блиттером экран процессора - это экран системы под слоем FM: его - в
; подкачку (записи 0-127, при блиттере свободны) и обратно, слой не трогаем.
;
; Процессором экран FM - в подкачку (записи 128-255) и обратно. Выход: NC
; (без прямой подкачки ядро её не зовёт - гасит экран).

        INCLUDE ../out/core.sym
        ORG  ESCR

NSTARS  EQU  80                 ; сколько звёзд
REC     EQU  8                  ; запись звезды, см. zstep

zsav:   LDA  SCKIND
        CPI  2
        JNZ  zs1
        MVI  A,1                ; блиттер: слой долой, под ним экран системы
        CALL SC_SYS
        CALL zblk
        LXI  D,0
        CALL SCRSAVE
        JMP  zs2
zs1:    XRA  A                  ; процессор: указатель мыши - долой, экран
        CALL SC_PTR             ; FM - в подкачку (записи 128-255)
        CALL zblk
        LXI  D,128
        CALL SCRSAVE
        XRA  A                  ; там лежал экран панелей (SCKEEP, «Пробел»)
        STA  SKEPT              ; - его больше нет, панели - перерисовать
zs2:    MVI  A,41               ; стенду: 41 - заставка
        STA  PHASE
        CALL OS_WOFF
        CALL zcls
        CALL OS_WON
        CALL OS_GSCR
        STA  zscrl
        LHLD SAVFG              ; L - звёзды, H - небо
        CALL zpset
        LDA  MOUSE              ; мышь: колесо - с нуля, где указатель сейчас
        ORA  A
        JZ   zs5
        MVI  A,3
        CALL zmreg
        MVI  A,1
        CALL zmreg
        STA  zmxy
        MVI  A,2
        CALL zmreg
        STA  zmxy+1
        ; Первое поколение - по всему небу, чтобы оно не начиналось с
        ; пустоты; дальше звёзды рождаются у середины.
zs5:    LXI  H,STARS
        MVI  B,NSTARS
zs6:    PUSH B
        PUSH H
        SHLD zrp
        CALL zwide
        POP  H
        LXI  D,REC
        DAD  D
        POP  B
        DCR  B
        JNZ  zs6

; Звёзды рисуем при погашенном окне, но с EI, как прежняя FM.SCR: все 80 -
; дольше кадра, а прерывание, попавшее на DI, теряется (T-72 по нему
; опрашивает клавиатуру - клавиша бы не ловилась). Обработчики обеих ОС окно
; не включают: T-72 его не трогает, RDS ставит порт 10h из [003Bh] (OS_WOFF
; пишет туда 0).
zfr:    EI
        HLT
        CALL OS_WOFF
        EI
        LXI  H,STARS
        MVI  B,NSTARS
zf1:    PUSH B
        PUSH H
        CALL zstep
        POP  H
        LXI  D,REC
        DAD  D
        POP  B
        DCR  B
        JNZ  zf1
        CALL OS_WON
        CALL OS_KEY             ; клавиша - выход (съедается)
        CPI  0FFh
        JNZ  zq
        CALL zmchk              ; или мышь
        JZ   zfr
zrel:   EI                      ; кнопку - отпустить, иначе щелчок уйдёт
        HLT                     ; дальше
        MVI  A,8
        CALL zmreg
        ANI  3
        JNZ  zrel
zq:     CALL zblk               ; в чёрном - чистый экран
        CALL OS_WOFF
        CALL zcls
        CALL OS_WON
        MVI  A,43
        STA  PHASE
        LDA  SCKIND
        CPI  2
        JNZ  zq1
        LXI  D,0                ; блиттер: экран системы - обратно, слой - на
        CALL SCRREST            ; место, с его палитрой (на «Пробеле» -
        LDA  SKEPT              ; SKEPT = 1 - слой так и остаётся снятым:
        CALL SC_SYS             ; виден экран системы)
        XRA  A                  ; Z, NC
        RET
zq1:    LXI  D,128              ; процессор: экран FM - обратно, палитра
        CALL SCRREST            ; FM (как BLANK)
        LDA  COLBG
        MOV  H,A
        LDA  COLFG
        MOV  L,A
        CALL zpset
        ORA  A                  ; NC
        RET

; Палитра: 0, 1, 8, 9 - фон H, прочие - знаки L (план A000 или C000).
zpset:  XCHG
        LXI  H,zpal
        MVI  C,0
zs3:    MOV  A,C
        ANI  6
        MOV  A,D
        JZ   zs4
        MOV  A,E
zs4:    MOV  M,A
        INX  H
        INR  C
        MOV  A,C
        CPI  16
        JC   zs3
        LXI  H,zpal
        JMP  OS_PAL

zmreg:  OUT  0D4h               ; мышь: регистр A -> A
        IN   0D4h
        RET

; Палитру - в чёрный и дождаться кадра (T-72 ставит её в начале кадра).
zblk:   LXI  H,zpal0
        CALL OS_PAL
        EI
        HLT
        RET

; Очистить оба плана (A000-DFFF): окно погашено, DI. Стеком - 16 КБ за
; 8192 PUSH, около двух кадров.
zcls:   LXI  H,0
        DAD  SP
        SHLD zsp
        LXI  SP,0E000h
        LXI  H,0
        MVI  B,0
zc1:    PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        PUSH H
        DCR  B
        JNZ  zc1
        LHLD zsp
        SPHL
        RET

; Мышь: NZ - сдвинули, нажали кнопку или крутили колесо.
zmchk:  LDA  MOUSE
        ORA  A
        RZ
        MVI  A,3
        CALL zmreg
        ORA  A
        RNZ
        MVI  A,8
        CALL zmreg
        ANI  3
        RNZ
        MVI  A,1
        CALL zmreg
        LXI  H,zmxy
        CMP  M
        RNZ
        MVI  A,2
        CALL zmreg
        INX  H
        CMP  M
        RET

; ---------------------------------------------------------------------------
; Один кадр одной звезды: стереть, сдвинуть, нарисовать. HL - её запись:
;   +0 x  - от середины, в 1/128 точки: на экране x>>7, от -256 до 255
;   +2 y  - от середины, в 1/256 точки: на экране y>>8, от -128 до 127
;   +4    - адрес, по которому она нарисована (план A000 или C000)
;   +6    - маска её точки в байте (0 - не нарисована)
;   +7    - 0 мелкая, точка; 1 крупная, два на два
; Точки по x вдвое уже, чем по y (512 на 256), поэтому и единицы у x вдвое
; мельче: разлёт выходит круглым.
; ---------------------------------------------------------------------------
zstep:   SHLD zrp
        LXI  D,4
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        MOV  A,M
        INX  H
        MOV  B,M
        ORA  A
        JZ   zmove
        CMA
        MOV  C,A
        XCHG
        CALL zpix                ; стереть - И с обратной маской
zmove:   LHLD zrp
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG                    ; HL = x, DE -> старший байт x
        CALL zgrow
        JC   zrebo             ; ушла за край
        XCHG
        MOV  M,D
        DCX  H
        MOV  M,E
        INX  H
        INX  H
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG                    ; HL = y
        CALL zgrow
        JC   zrebo
        XCHG
        MOV  M,D
        DCX  H
        MOV  M,E
        JMP  zdraw
zrebo: CALL znear

; Нарисовать звезду по её x и y и запомнить, где нарисована.
zdraw:   LHLD zrp
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        INX  H
        MOV  B,M                ; B = точка по y со знаком
        XCHG
        DAD  H                  ; H = x>>7, перенос - знак x
        MVI  D,10h              ; правая половина: столбцы 16..31
        JNC  zdr1
        MVI  D,0                ; левая: 0..15
zdr1:    MVI  E,0                ; мелкая, если |x| < 128 точек: старший
        MOV  A,H                ; бит H равен знаку x, то есть не равен
        RRC                     ; разряду 10h в D
        RRC
        RRC
        XRA  D
        ANI  10h
        JNZ  zdr2
        INR  E
zdr2:    MOV  A,B                ; ... и |y| < 64
        ADI  40h
        ANI  80h
        JZ   zdr3
        MVI  E,1
zdr3:    MOV  A,H                ; столбец: x>>4 от левого края
        RRC
        RRC
        RRC
        RRC
        ANI  0Fh
        ADD  D
        MOV  D,A
        MOV  A,H                ; точка в паре столбцов: план и бит
        ANI  0Fh
        RAR
        MVI  H,0C0h             ; чётная точка - план C000 ...
        JNC  zdr4
        MVI  H,0A0h             ; ... нечётная - A000
zdr4:    MVI  C,80h
        ORA  A
        JZ   zdr6
        MOV  L,A
zdr5:    MOV  A,C
        RRC
        MOV  C,A
        DCR  L
        JNZ  zdr5
zdr6:    MOV  A,H
        ADD  D
        MOV  H,A
        MOV  A,B                ; строка: сдвиг экрана минус Y от верха
        XRI  80h
        MOV  B,A
        LDA  zscrl
        SUB  B
        MOV  L,A
        MOV  B,E                ; B - крупная ли, C - маска
        PUSH H
        PUSH B
        CALL zpix0               ; нарисовать - ИЛИ с маской
        POP  B
        POP  D
        LHLD zrp
        INX  H
        INX  H
        INX  H
        INX  H
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        MOV  M,C
        INX  H
        MOV  M,B
        RET

; Тронуть точку звезды по HL: B=0 - одну, иначе четыре (два плана, две
; строки). zpix стирает (C - обратная маска), zpix0 рисует (C - маска).
zpix:    MOV  A,M
        ANA  C
        MOV  M,A
        DCR  B
        RM
        MOV  A,H
        XRI  60h                ; A0xx <-> C0xx: соседняя точка
        MOV  H,A
        MOV  A,M
        ANA  C
        MOV  M,A
        DCR  L
        MOV  A,M
        ANA  C
        MOV  M,A
        MOV  A,H
        XRI  60h
        MOV  H,A
        MOV  A,M
        ANA  C
        MOV  M,A
        RET
zpix0:   MOV  A,M
        ORA  C
        MOV  M,A
        DCR  B
        RM
        MOV  A,H
        XRI  60h
        MOV  H,A
        MOV  A,M
        ORA  C
        MOV  M,A
        DCR  L
        MOV  A,M
        ORA  C
        MOV  M,A
        MOV  A,H
        XRI  60h
        MOV  H,A
        MOV  A,M
        ORA  C
        MOV  M,A
        RET

; HL += HL>>4 со знаком. Перенос - если вышло за край (знак сменился).
zgrow:   PUSH D
        MOV  A,L
        RRC
        RRC
        RRC
        RRC
        ANI  0Fh
        MOV  E,A
        MOV  A,H
        RLC
        RLC
        RLC
        RLC
        MOV  D,A
        ANI  0F0h
        ORA  E
        MOV  E,A
        MOV  A,D
        ANI  0Fh
        MOV  D,A
        MOV  A,H
        ORA  A
        JP   zgr1
        MOV  A,D
        ORI  0F0h
        MOV  D,A
zgr1:    MOV  A,H
        DAD  D
        XRA  H
        POP  D
        RAL
        RET

; Новая звезда у середины, в квадрате шириной в тридцать две точки. Положительный
; x не бывает меньше 16: иначе HL>>4 даст нуль, и звезда так и застынет.
znear:   CALL zrnd
        ANI  1Fh
        SUI  10h
        MOV  D,A
        CALL zrnd
        ORI  10h
        MOV  E,A
        CALL zrnd
        ANI  1Fh
        SUI  10h
        MOV  B,A
        CALL zrnd
        MOV  C,A
        JMP  zput
; Звезда где угодно на экране - для первого поколения.
zwide:   CALL zrnd
        MOV  D,A
        CALL zrnd
        ORI  10h
        MOV  E,A
        CALL zrnd
        MOV  B,A
        CALL zrnd
        MOV  C,A
; Записать x=DE, y=BC в запись по zrp; нарисованной она пока не числится.
zput:    LHLD zrp
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        MOV  M,C
        INX  H
        MOV  M,B
        INX  H
        INX  H
        INX  H
        MVI  M,0
        RET

; Случайный байт: восемь шагов 16-разрядного сдвигового регистра. По шагу на
; байт соседние байты вышли бы сдвинутыми копиями друг друга, и звёзды
; выстроились бы по диагоналям.
zrnd:    PUSH B
        PUSH H
        LHLD SAVSD
        MVI  B,8
zrn1:    MOV  A,H
        ORA  A                  ; перенос - в нуль
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        JNC  zrn2
        MOV  A,H
        XRI  0B4h
        MOV  H,A
zrn2:    DCR  B
        JNZ  zrn1
        SHLD SAVSD
        MOV  A,L
        POP  H
        POP  B
        RET


zrp:    .dw  0
zscrl:  .db  0
zsp:    .dw  0
zmxy:   .dw  0
zpal:   .ds  16
zpal0:  .db  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
; Записи звёзд - за модулем, в хвосте WBUF (не в файле).
STARS   EQU  $
