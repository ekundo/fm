; Драйвер экрана: блиттер ComboLite (спецификация VGA-DBUF-BLIT, ред. 3.10).
; Весь интерфейс рисует ESP в своём слое поверх видеопамяти, в 4 цвета; видно
; только на VGA. Встаёт в SCRDRV, входы - в layout.inc.
;
; Кольцо команд - 4 КБ в окне квазидиска A000-AFFF (страница 3, блок 0Ah),
; процессор пишет туда обычными записями через окно. Заголовок - 16 байт,
; данные - 4080 байт по кругу. Указатель записи публикуется после каждой
; команды, поэтому кольцо не переполняется посреди кадра.
; Холст - режим 512. Цвет у FILL и TEXT в режиме 512 - пара: левая точка
; c & 3, правая c >> 2 & 3; сплошной цвет v - v * 5. Знаки - TEXT со
; встроенным шрифтом (r = FFh), x знака - 6 * колонка + 16 (слева, как у
; консолей ОС, 16 пустых точек), y - линия FFh - 10 * строка.

        INCLUDE ../out/core.sym
RDATA   EQU  RING+16
RSIZE   EQU  4080

        ORG  SCRDRV
        JMP  B_INIT
        JMP  B_PUTS
        JMP  B_FILL
        JMP  B_SHOW
        JMP  B_DONE
        JMP  B_SYS
        JMP  B_BLNK
        JMP  B_PTR
        JMP  BDRAIN
        JMP  B_NAME             ; SC_TEXT: плата рисует клетку целиком - как PUTS
        JMP  B_PUTN
        JMP  CLOCK
        JMP  B_EXT

; Указатель мыши - курсор блиттера: заголовок кольца, байт 7 - X (в режиме
; 512 - старшие 8 разрядов, младший - разряд 0 байта 13), 8 - Y, 9 -
; ресурс (FEh - встроенная стрелка, FFh - нет курсора). Блиттер рисует его
; сам поверх слоя, перерисовывать ничего не надо.
B_PTR:  ORA  A
        MVI  A,0FFh
        JZ   bpt1
        MOV  A,B
        STA  RING+7
        MOV  A,C                ; стрелка - 10 строк вниз от острия: ниже Y 9
        CPI  9                  ; хвост ушёл бы через край наверх экрана;
        JNC  bpt0               ; острие и так в нижней строке (24)
        MVI  A,9
bpt0:   STA  RING+8
        LDA  RING+13
        ANI  0FEh
        STA  RING+13
        MVI  A,PRES             ; своя стрелка (B_INIT), не встроенная FEh
bpt1:   STA  RING+9
        RET

B_INIT: LXI  H,B_NAME           ; строка под курсором панели - тоже файл списка
        SHLD HLOUT+1
        MVI  A,1                ; кольцо работает - BDRAIN ждёт
        STA  BACT
        CALL OS_GSCR            ; сдвиг системы - вернуть на выходе
        STA  BSCR
        LXI  H,RING             ; заголовок: нули, курсора нет, режим 512
        MVI  B,16
bi1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  bi1
        MVI  A,0FFh
        STA  RING+9
        MVI  A,1
        STA  RING+12
        LXI  H,RDATA
        SHLD WADR
        LXI  H,0
        SHLD RFREE
        MVI  A,83h              ; кольцо: страница 3
        OUT  3Fh
        MVI  A,9Ah              ; блок 0Ah - INIT
        OUT  3Fh
bi2:    IN   3Fh                ; ящик забран?
        ANI  04h
        JNZ  bi2
        MVI  B,50               ; забран - ещё не исполнен: плата чистит и
bi6:    LDA  RING+6             ; сводит страницы (на реале от 80 мс), в конце
        ORA  A                  ; пишет сюда свою версию. Не дольше 1 с
        JNZ  bi7
        CALL BWAIT
        DCR  B
        JNZ  bi6
bi7:    MVI  A,1                ; палитра - чёрная до первого SHOW: до него плата
        STA  BPAL               ; показывает экран Вектора, а в цветах FM видны
        CALL B_BLNK             ; и планы с данными программ (мусор на старте)
        CALL BWAIT              ; ... и слой включать, когда она уже чёрная
        MVI  A,02h              ; весь холст - фоном экрана (R_CMD)
        CALL RPUT
        XRA  A
        CALL RPUT
        MVI  A,0FFh
        CALL RPUT
        MVI  A,32
        CALL RPUT
        XRA  A
        CALL RPUT
        LDA  ROLES+R_CMD*3+1    ; фон экрана (чёрный), панели - подложкой
        CALL C5
        CALL RPUT
        LXI  H,PTRCMD           ; указатель мыши: ресурс PRES - белая стрелка
        MVI  B,PTRCEND-PTRCMD   ; с чёрной окантовкой (RES, PUTR формата 1)
bi5:    MOV  A,M
        PUSH H
        PUSH B
        CALL RPUT
        POP  B
        POP  H
        INX  H
        DCR  B
        JNZ  bi5
        CALL PUBL
        MVI  A,0FFh             ; слой сдвигается портом 3, как экран: свой сдвиг
        CALL OS_SSCR
        MVI  A,04h              ; слой - включить (без двойного буфера)
        OUT  3Fh
        RET

B_DONE: CALL BDRAIN             ; дорисовать, потом кольцо - забыть
        XRA  A
        STA  BACT
        CALL BLKW               ; чёрный, слой долой, кольцо - забыть, цвета
        XRA  A                  ; системы
        OUT  3Fh
        CALL SYSPAL
        MVI  A,0FFh
        OUT  3Fh
        LDA  BSCR             ; сдвиг системы - как был
        JMP  OS_SSCR

; Палитра у слоя и экрана Вектора одна. В цветах FM видны все планы
; видеопамяти, а в них - данные программ: экран системы под слоем был
; мусором (пробел, запуск). Вернуть палитру консоли ОС: у T-72 и RDS одно
; правило - ячейки 0, 1, 8, 9 (i & 6 = 0) фоном, прочие знаками.
SYSPAL: CALL OS_COLG
        RC
        LXI  H,SYSPT
        MVI  E,0
sp1:    MOV  A,E
        ANI  6
        MOV  A,B
        JZ   sp2
        MOV  A,C
sp2:    MOV  M,A
        INX  H
        INR  E
        MOV  A,E
        CPI  16
        JC   sp1
        LXI  H,SYSPT
        JMP  OS_PAL
SYSPT:  .ds  16

; Экран системы: он и так под слоем блиттера - слой выключить или включить.
; Гашение: палитра - нулями; обратно - заново из COLORS (их меняет «Экран»).
B_BLNK: ORA  A
        LXI  H,PALZ
        JNZ  OS_PAL
        LXI  H,PALT             ; палитра: ячейки v и 4v - COLORS[v]
        MVI  C,0
bi3:    MOV  A,C
        ANI  3
        JNZ  bi4
        MOV  A,C
        RRC
        RRC
        ANI  3
bi4:    PUSH H
        MOV  E,A
        MVI  D,0
        LXI  H,COLORS
        DAD  D
        MOV  A,M
        POP  H
        MOV  M,A
        INX  H
        INR  C
        MOV  A,C
        CPI  16
        JC   bi3
        LXI  H,PALT
        JMP  OS_PAL
PALZ:   .ds  16

; Слой и экран меняются сразу, а палитру T-72 ставит в начале следующего
; кадра: между ними экран Вектора был виден в чужих цветах (мусор при пробеле,
; старте, запуске программы). Поэтому: чёрная палитра, кадр, смена, цвета.
B_SYS:  PUSH PSW
        CALL BLKW
        POP  PSW
        ORA  A
        JZ   bs1
        XRA  A                  ; системный: слой долой, его цвета и сдвиг
        OUT  3Fh
        CALL SYSPAL
        LDA  BSCR               ; и его сдвиг
        CALL OS_SSCR
        XRA  A
        RET
bs1:    MVI  A,04h              ; свой: слой, сдвиг FFh, своя палитра
        OUT  3Fh
        MVI  A,0FFh
        CALL OS_SSCR
        XRA  A
        CALL B_BLNK
        XRA  A
        RET

BSCR:   .db  0FFh

; Палитру - в чёрный и дождаться кадра: она уже стоит.
BLKW:   MVI  A,1
        CALL B_BLNK
BWAIT:  EI
        HLT
        RET

; Указатель мыши: стрелка из «Сапёра» (minesweeper-v06c), 14 x 10 точек 512,
; белая с окантовкой в две точки. Формат 1 задаёт точку 256 = пару точек
; 512: прозрачность - на пару (маска, 1 - прозрачно), поэтому там, где
; окантовка шла нечётным числом точек, одна точка снята. Цвет - на каждую
; точку: P2 - левая белая (цвет 2), P0 - правая; прочее - чёрный, цвет 0.
; Острие - в левом верхнем углу. Строки - сверху вниз: PUTR в y = 9.
PRES    EQU  0
PTRCMD: .db  10h, PRES, 1, 10               ; RES: 1 колонка, 10 строк
        .db  12h, PRES, 1, 1, 10, 0, 9, 50, 0 ; PUTR: формат 1, x 0, y 9, 50 байт
        .db  03Fh, 000h, 000h, 000h, 000h   ; BBBB..........
        .db  01Fh, 040h, 000h, 040h, 000h   ; BBWWBB........
        .db  00Fh, 060h, 000h, 060h, 000h   ; BBWWWWBB......
        .db  007h, 070h, 000h, 070h, 000h   ; BBWWWWWWBB....
        .db  003h, 078h, 000h, 078h, 000h   ; BBWWWWWWWWBB..
        .db  001h, 07Ch, 000h, 07Ch, 000h   ; BBWWWWWWWWWWBB
        .db  001h, 070h, 000h, 078h, 000h   ; BBWWWWWWWBBBBB
        .db  003h, 058h, 000h, 048h, 000h   ; BBWWBBBWWWBB..
        .db  0A3h, 008h, 000h, 00Ch, 000h   ; ..BB..BBWWWB..
        .db  0F3h, 000h, 000h, 000h, 000h   ; ........BBBB..
PTRCEND:

B_SHOW: MVI  A,20h              ; SHOW
        CALL RPUT
        CALL PUBL
        LXI  H,BPAL             ; первый - палитра из COLORS
        MOV  A,M
        ORA  A
        RZ
        MVI  M,0
        MVI  A,7                ; кольцо дочитано - ещё не на экране: плата потом
        OUT  3Fh                ; выгружает слой, а ПЛИС его сводит. Ждём «кадр
        LXI  D,0                ; готов»: ПЛИС снимает кадр, когда ESP всё
bsh1:   IN   3Fh                ; выгрузила, и снимает «занято». Не дольше 1 с
        ANI  02h
        JZ   bsh2
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  bsh1
bsh2:   MVI  A,04h              ; обычный режим: оба снимка ПЛИС переснимает по
        OUT  3Fh                ; лучу, по кадру на каждый, - пока экран чёрный.
        MVI  B,3                ; Первый кадр неполный. Раньше цвета вставали
bsh3:   CALL BWAIT              ; через кадр, и на реале старт мелькал мусором
        DCR  B
        JNZ  bsh3
        XRA  A
        JMP  B_BLNK
BPAL:   .db  0
BACT:   .db  0

; Дождаться, пока ESP дочитает кольцо (не дольше 2 с). Перед каждым обменом с
; диском (БДОС, свой ATA): блиттер и винчестер - одна плата, и на реале
; чтение по ATA, пока она рисует, отдавало мусор (каталог 0008 - верен
; только первый сектор, прочие всякий раз разные). Регистры целы.
BDRAIN: PUSH B
        PUSH D
        PUSH H
        PUSH PSW
        LDA  BACT
        ORA  A
        JZ   bdr3
        MVI  A,WIN              ; кольцо - в окне КД
        OUT  10h
        MVI  B,100
bdr1:   LHLD RING+2
        XCHG
        LHLD RING
        MOV  A,L
        CMP  E
        JNZ  bdr2
        MOV  A,H
        CMP  D
        JZ   bdr3
bdr2:   EI
        HLT
        DCR  B
        JNZ  bdr1
bdr3:   POP  PSW
        POP  H
        POP  D
        POP  B
        RET

; Шаблон списка (DRAWROWS, единственный, кто зовёт): строка HL в 20 строках
; экрана со 2-й, колонка E - 0 или 40. Знаками - только первая, остальные
; плата размножает сама (COPY): 20 строк знаков - 0,38 с на панель.
B_PUTN: PUSH D
        CALL B_PUTS
        POP  D
        MOV  A,E
        ORA  A
        MVI  C,8                ; x в парах точек: 16 и 256
        JZ   bpk1
        MVI  C,128
bpk1:   LXI  H,BPKT
bpk2:   MOV  A,M
        INX  H
        ORA  A
        JZ   PUBL
        CPI  0FFh
        JNZ  bpk3
        MOV  A,C
bpk3:   CALL RPUT
        JMP  bpk2
; COPY: x, y (FFh - 10 * строка), ширина в колонках по 16 точек, высота, куда x, y.
BPKT:   .db  3, 0FFh, 235, 15, 10, 0FFh, 225
        .db  3, 0FFh, 235, 15, 20, 0FFh, 215
        .db  3, 0FFh, 235, 15, 40, 0FFh, 195
        .db  3, 0FFh, 235, 15, 80, 0FFh, 155
        .db  3, 0FFh, 235, 15, 40, 0FFh, 75, 0
; Файл списка (имя 8, метка, тип): запускаемый - как все, белым, прочие - ролью
; рамки, голубым. Под курсором (роль не R_NORM) и если выключено (EXTHL) - как есть.
B_NAME: ORA  A
        JNZ  B_PUTS
        LDA  EXTHL
        ORA  A
        MVI  A,R_NORM
        JNZ  bpone
        LDA  EXTAB              ; FM.EXT нет или пуст - выделять нечего
        ORA  A
        JZ   bpone
        PUSH H
        PUSH D
        LXI  D,9
        DAD  D
        CALL EXTQ
        POP  D
        POP  H
        MVI  A,R_NORM
        JZ   bpone
        MVI  A,R_FRAME
bpone:  STA  FROLE              ; в имени рамок нет - одним отрезком
        JMP  bpall
B_PUTS: STA  FROLE
        ORA  A                  ; R_NORM: ║ и │ в строке - ролью рамки, как
        JZ   bpn                ; у NC (рамки голубые, файлы белые)
bpall:  PUSH H                  ; длина
        MVI  B,0
bp1:    MOV  A,M
        ORA  A
        JZ   bp2
        INR  B
        INX  H
        JMP  bp1
bp2:    POP  H
        MOV  A,B
        ORA  A
        RZ
        CALL BSEG
        JMP  PUBL

; Отрезок одной роли (FROLE): B знаков с HL в место D, E. HL - за ним, DE цел.
; Знаки - в TBUF в CP866, оттуда в кольцо куском (RPBLK): по байту через RPUT
; полная панель имён рисовалась 0,4 с.
BSEG:   PUSH D
        PUSH B
        PUSH D
        LXI  D,TBUF
bg1:    MOV  A,M
        INX  H
        CPI  20h
        JC   bg2
        CPI  7Fh
        JC   bg3
bg2:    PUSH H
        PUSH B
        CALL K866
        POP  B
        POP  H
bg3:    STAX D
        INX  D
        DCR  B
        JNZ  bg1
        POP  D
        POP  B
        PUSH H
        PUSH B
        LDA  FROLE
        CALL THEAD
        POP  B
        LXI  H,TBUF
        CALL RPBLK
        POP  H
        POP  D
        RET

; Z - тип HL (3 знака) есть в EXTAB. Портит DE, BC; HL цел. Старшие разряды -
; признаки файла - не в счёт, регистр букв - в счёт, как у ВК (EXTRUN).
EXTQ:   LXI  D,EXTAB
eq1:    LDAX D
        ORA  A
        JZ   eq9
        PUSH H
        PUSH D
        MVI  B,3
eq2:    MOV  A,M
        ANI  7Fh
        MOV  C,A
        LDAX D
        CMP  C
        JNZ  eq3
        INX  H
        INX  D
        DCR  B
        JNZ  eq2
eq3:    POP  D
        POP  H
        RZ
        INX  D
        INX  D
        INX  D
        JMP  eq1
eq9:    INR  A                  ; NZ - нет
        RET

; Типы из FM.EXT - в EXTAB, каждый один раз. Строки читаются, как в EXTRUN:
; конец - «.» или 1Ah. Файла нет - таблица пуста.
B_EXT:  XRA  A
        STA  EXTAB
        LDA  HOME               ; дом, затем другой квазидиск. Дискеты, в отличие от
        CALL bxop               ; ВК, не смотрим: старт и выход из редактора ждали бы
        JNZ  bx0                ; их до секунд
        LDA  DRVD
        CPI  'Y'
        RNZ
        LDA  HOME
        XRI  7                  ; 3 <-> 4
        CALL bxop
        RZ
bx0:    CALL FLOAD
        LXI  H,EXTAB
        SHLD EXTP
        LXI  H,WBUF
bx1:    MOV  A,M
        CPI  '.'
        RZ
        CPI  1Ah
        RZ
        CPI  21h                ; пустая строка
        JC   bx4
        CALL EXTQ
        JZ   bx4                ; уже есть
        XCHG                    ; место в таблице?
        LHLD EXTP
        MOV  A,H
        CPI  (EXTEND-4) >> 8
        JC   bx2
        MOV  A,L
        CPI  (EXTEND-4) & 0FFh
        RNC
bx2:    PUSH D
        MVI  B,3
bx3:    LDAX D
        ANI  7Fh
        MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  bx3
        MVI  M,0
        SHLD EXTP
        POP  H
bx4:    MOV  A,M                ; к следующей строке
        CPI  1Ah
        RZ
        INX  H
        CPI  0Ah
        JNZ  bx4
        JMP  bx1

; Открыть FM.EXT на диске A (3 - C:, 4 - D:): NZ - есть.
bxop:   LXI  H,FCBEXT
        SHLD FFCB
        MOV  M,A
        XCHG
        PUSH D
        CALL FCBCLR
        CALL USER0
        POP  D
        MVI  C,15
        CALL BDOS
        PUSH PSW
        CALL USERBK
        POP  PSW
        INR  A
        RET

; R_NORM по отрезкам: знаки рамки - ролью R_FRAME, прочие - R_NORM.
bpn:    MOV  A,M
        ORA  A
        JZ   PUBL
        CALL bprol
        STA  FROLE
        PUSH H                  ; отрезок одной роли: B знаков
        MVI  B,0
bpn1:   MOV  A,M
        ORA  A
        JZ   bpn2
        CALL bprol
        MOV  C,A
        LDA  FROLE
        CMP  C
        JNZ  bpn2
        INR  B
        INX  H
        JMP  bpn1
bpn2:   POP  H
        PUSH B
        CALL BSEG
        POP  B
        MOV  A,B                ; колонка - за отрезок
        ADD  E
        MOV  E,A
        JMP  bpn
; A - знак: роль R_FRAME для ║ и │, иначе R_NORM.
bprol:  CPI  B_V
        JZ   bpr1
        CPI  B_VS
        MVI  A,R_NORM
        RNZ
bpr1:   MVI  A,R_FRAME
        RET

; Прямоугольник пробелами: D, E - угол, B - строк, C - колонок, роль A.
B_FILL: STA  FROLE
bf1:    PUSH B
        PUSH D
        MOV  B,C
        LDA  FROLE
        CALL THEAD
        POP  D
        POP  B
        PUSH B
bf2:    MVI  A,' '
        CALL RPUT
        DCR  C
        JNZ  bf2
        CALL PUBL
        POP  B
        INR  D
        DCR  B
        JNZ  bf1
        RET
FROLE:  .db  0

; Заголовок TEXT: (D, E) - место, B - знаков, A - роль. Затем B кодов.
THEAD:  PUSH B
        MOV  C,A                ; цвета роли
        ADD  A
        ADD  C
        MOV  C,A
        MVI  B,0
        LXI  H,ROLES
        DAD  B
        MOV  A,M
        CALL C5
        STA  TFG
        INX  H
        MOV  A,M
        CALL C5
        STA  TBG
        MOV  A,E                ; x = 6 * колонка + 16
        ADD  A
        ADD  E
        MOV  L,A
        MVI  H,0
        DAD  H
        LXI  B,16
        DAD  B
        MOV  A,L
        STA  TX
        MOV  A,H                ; >= 256 - флаг X_HI
        ORA  A
        MVI  A,0
        JZ   th1
        MVI  A,80h
th1:    STA  TFLG
        MOV  A,D                ; y = FFh - 10 * строка
        ADD  A
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        CMA
        STA  TY
        POP  B
        MOV  A,B
        STA  TN
        LXI  H,THDR
        MVI  B,11
; B байт с HL - в кольцо. Есть место подряд - прямо, иначе по одному (RPUT).
RPBLK:  PUSH H
        LHLD RFREE
        MOV  A,L
        SUB  B
        MOV  E,A
        MOV  A,H
        SBI  0
        MOV  D,A
        LHLD WADR
        JC   rb1
        MOV  A,L
        ADD  B
        MOV  A,H
        ACI  0
        CPI  (RDATA+RSIZE) >> 8
        CMC
rb1:    XCHG
        JC   rb3
        SHLD RFREE
        POP  H
rb2:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  rb2
        XCHG
        SHLD WADR
        RET
rb3:    POP  H
th2:    MOV  A,M
        CALL RPUT
        INX  H
        DCR  B
        JNZ  th2
        RET
THDR:   .db  08h, 0FFh          ; TEXT, встроенный шрифт
TX:     .db  0
TY:     .db  0
        .db  6, 6, 10           ; ширина знака, шаг, высота
TFG:    .db  0
TBG:    .db  0
TFLG:   .db  0
TN:     .db  0

C5:     ANI  3                  ; цвет v -> пара (v, v): v * 5
        MOV  B,A
        ADD  A
        ADD  A
        ADD  B
        RET

K866:   ORA  A                  ; КОИ-8 -> CP866 (встроенный шрифт - CP866)
        JP   k8lo
        ANI  7Fh
        MOV  C,A
        MVI  B,0
        LXI  H,KOI866
        DAD  B
        MOV  A,M
        RET
; Своих знаков FM у платы нет: 7Fh (метка отмеченного файла), 0Eh и 0Fh (Р/Л
; в просмотре) в её шрифте пусты - заменить похожими: ■, ∙, *.
k8lo:   CPI  7Fh
        MVI  C,0FEh
        JZ   k8l1
        CPI  0Eh
        MVI  C,0F9h
        JZ   k8l1
        CPI  0Fh
        RNZ
        MVI  C,'*'
k8l1:   MOV  A,C
        RET

; Байт A - в кольцо. Места нет - ждём, пока ESP прочтёт. Регистры, кроме
; флагов, целы. Указатель чтения ESP читаем, только когда кончилось место,
; известное с прошлого раза (RFREE): чтение на каждый байт съедало половину
; времени перерисовки панелей. Пишем прямо по адресу WADR; данные кольца
; кончаются на B000h (RDATA + RSIZE), поэтому конец - это старший байт B0h.
RPUT:   PUSH H
        PUSH B
        MOV  C,A
        LHLD RFREE
        MOV  A,H
        ORA  L
        JNZ  rpw                ; место есть
        PUSH D
rp1:    LHLD RING+2             ; указатель чтения (ESP): два одинаковых чтения
        XCHG
        LHLD RING+2
        MOV  A,L
        CMP  E
        JNZ  rp1
        MOV  A,H
        CMP  D
        JNZ  rp1
        LHLD WADR               ; запись - смещением
        PUSH D
        LXI  D,-RDATA
        DAD  D
        POP  D
        MOV  A,E                ; d = чтение - запись (по кругу)
        SUB  L
        MOV  L,A
        MOV  A,D
        SBB  H
        MOV  H,A
        JNC  rp2
        LXI  D,RSIZE
        DAD  D
rp2:    MOV  A,H                ; d = 0 - пусто: свободно RSIZE - 1, иначе
        ORA  L                  ; d - 1 (d = 1 - места нет)
        JNZ  rp3
        LXI  H,RSIZE
rp3:    DCX  H
        MOV  A,H
        ORA  L
        JZ   rp1
        POP  D
rpw:    DCX  H                  ; этот байт
        SHLD RFREE
        LHLD WADR
        MOV  M,C
        INX  H
        MOV  A,H
        CPI  (RDATA+RSIZE) >> 8
        JNZ  rp4
        LXI  H,RDATA
rp4:    SHLD WADR
        MOV  A,C
        POP  B
        POP  H
        RET

PUBL:   PUSH D                  ; указатель записи - ESP
        LHLD WADR
        LXI  D,-RDATA
        DAD  D
        SHLD RING
        POP  D
        RET

WADR:   .dw  RDATA
RFREE:  .dw  0
PALT:   .ds  16
        INCLUDE clock.inc
EXTP:   .dw  0
EXTAB:  .db  0                  ; типы по 3 байта, за последним 0; до конца места драйвера
TBUF    EQU  COREND-100         ; знаки отрезка (BSEG)
EXTEND  EQU  TBUF

        END
