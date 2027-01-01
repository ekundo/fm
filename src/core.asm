; FM - файловый менеджер для «Вектора-06Ц» под MicroDOS T-72 и RDS.
; (c) 2026 Е. Кундо; идея и образец - CO С. М. Шишатского (1993).
;
; Ядро, FM.COM. Схема - docs/fm-design.md. Раскладка памяти и таблицы входов
; драйверов - layout.inc. Драйверы ОС и экрана лежат в FM.OVL на C:
; (пользователь 0), при старте нужные читаются в свои места (OSDRV, SCRDRV).
;
; Каркас: старт, узнавание ОС, драйверы, подкачка (C:FM.SWP), рамки двух
; панелей, подсказка; клавиши: ТАБ - другая панель, пробел - экран системы,
; «1» - пробные накладки (вложенный вызов), АР2 - выход с вопросом.

        INCLUDE layout.inc

        ORG  CORE
        JMP  START
        .db  0                  ; 0103 PHASE
        .db  0                  ; 0104 OSKIND
        .db  0                  ; 0105 SCKIND
        .dw  BLDIDV             ; 0106 BLDID: метка сборки, её же несёт FM.OVL
        .db  0                  ; 0108 LASTK: последняя клавиша (для стенда)
        .db  'N'                ; 0109 DRVD: второй квазидиск
        .db  'Y'                ; 010A DRVAB: дисководы или НЖМД
        .db  3                  ; 010B HOME: домашний диск
        .db  0                  ; 010C MSG23: в строке 23 сообщение накладки
        .ds  CAPI-$

; ---- службы ядра для накладок (CAPI) ------------------------------------------
        JMP  SC_PUTS            ; 0110
        JMP  SC_FILL            ; 0113
        JMP  SC_SHOW            ; 0116
        JMP  GETKEY             ; 0119
        JMP  OVLCALL            ; 011C
        JMP  REDRAW             ; 011F
        .ds  BDOS-$
; БДОС, затем окно КД - на место: обмен T-72 с D: его гасит (у CO - буфер в
; видеопамяти), а в окне у FM история, сектор НЖМД, кольцо блиттера.
        CALL BDOSR              ; 0130
        PUSH PSW
        MVI  A,WIN
        OUT  10h
MPSW:   .db  3Ah                ; LDA - ничего; 0CDh (CALL) - указатель за мышью
        .dw  MPTR               ; после каждого вызова БДОС: включают долгие
        POP  PSW                ; операции (копия, поиск), но не на время GETKEY -
        RET                     ; там заставка и SCRSAVE, стрелка попала бы в копию экрана
        .ds  ROLES-$

; ---- роли (ROLES): знак, фон (номера цветов 0..3), негатив без блиттера ------
        .db  2, 3, 0            ; R_NORM: белые по синему
        .db  0, 1, 0FFh         ; R_CURS: чёрные по голубому
        .db  0, 1, 0FFh         ; R_HACT: чёрные по голубому
        .db  2, 0, 0            ; R_HEAD: белые по чёрному
        .db  1, 3, 0            ; R_FRAME: голубые по синему
        .db  0, 1, 0FFh         ; R_BAR: чёрные по голубому
        .db  2, 0, 0            ; R_MSG: белые по чёрному
        .db  2, 0, 0            ; R_CMD: белые по чёрному; её фон - фон экрана
        .ds  COLORS-$
        .db  00h, 0F8h, 0FFh, 0C0h ; чёрный, голубой, белый, синий (BBGGGRRR);
                                ; чёрный - нулевой: им T-72 красит бордюр (OUT 02h 10h)
        .ds  ROLES+R_CLK*3-$
        .db  1, 0, 0            ; R_CLK: голубые по чёрному
        .ds  CLDAT-$            ; часы (clock.inc обоих драйверов экрана)
        .db  'AT*CL',13,0A5h,0E1h,19h,0,0FAh ; cltx: в канал, запрос TIME
        .db  1                  ; clfr: кадров до запроса
        .db  0,0,0,0,0,0,0      ; clrb: номер, код, длина, статус, год, месяц, число
        .db  0,0,0,0            ; clkh, clkm, секунды, день недели
        .db  ' 00:00',0         ; cltxt
        .ds  KOI866-$
        INCLUDE font.inc        ; KOI866 и FONT

; ==== старт ===================================================================
START:  LXI  SP,STKTOP
        CALL ARGS               ; параметры строки ПКК - пока 0080h цел
        CALL OSDET
        STA  OSKIND
        ORA  A
        LXI  D,MNOOS
        JZ   FAIL
        CALL MINIT              ; мышь
        CALL RSTCHK             ; перезапуск после программы - прежние параметры
        LDA  ARGE
        ORA  A
        LXI  D,MARGS
        JNZ  FAIL
        LDA  ARGH               ; дом задан параметром - туда
        ORA  A
        JNZ  stah
        CALL HOMED              ; дом на D:? (FM.OVL этой сборки там)
        JZ   st0
        MVI  A,3
        STA  FCBO
        CALL OVOPEN             ; FM.OVL и её заголовок
        JZ   st0
        CALL DPROBE             ; на C: нет - RDS после своего CCP стоит на C:,
        JZ   st0                ; строки ПКК нет: дом D: - по метке в окне КД
        CALL LDRV               ; на C: нет - запущены с другого диска:
        STA  FCBO               ; там FM.OVL этой сборки - поставить FM на C:
        CALL OVOPEN
        LXI  D,MNOOVL
        JNZ  FAIL
        MVI  A,3
        STA  ARGH
stin:   MVI  A,M_SET
        MVI  B,1
        CALL OVLCALL            ; копирует на ARGH, открывает там FM.OVL заново
        LXI  D,MNOOVL
        JNZ  FAIL
        JMP  st0
; Дом - параметр (3 - C:, 4 - D:). FM.OVL этой сборки там уже есть - он;
; нет - поставить FM туда с текущего диска, а если и там нет - с C:.
stah:   CPI  4
        JNZ  sth1
        CALL DSELD              ; D: нет - БДОС на него ответил бы тёплым стартом
        LXI  D,MNOD
        JZ   FAIL
sth1:   LDA  ARGH
        STA  FCBO
        CALL OVOPEN
        JZ   st0
        CALL LDRV
        LXI  H,ARGH
        CMP  M
        JZ   sth2
        STA  FCBO
        CALL OVOPEN
        JZ   stin
sth2:   LXI  H,ARGH
        MVI  A,3
        CMP  M
        LXI  D,MNOOVL
        JZ   FAIL
        STA  FCBO
        CALL OVOPEN
        LXI  D,MNOOVL
        JNZ  FAIL
        JMP  stin
st0:    LDA  FCBO               ; дом - где нашлась FM.OVL: там и FM.SWP
        STA  HOME
        STA  WHOME+2            ; метка дома - следующему запуску (окно КД уже WIN:
        LXI  H,'M'*256+'F'      ; OVOPEN звала БДОС)
        SHLD WHOME
        STA  FCBS
        LDA  OSKIND             ; драйвер ОС
        ADI  M_T72-1
        CALL OVLOAD
        LXI  D,MNOOVL
        JNZ  FAIL
        MVI  B,M_CPU            ; драйвер экрана: блиттер, если он есть
        LDA  ARGN               ; и не запрещён параметром /N
        ORA  A
        JNZ  st1
        IN   3Fh
        MOV  C,A
        ANI  0F0h
        CPI  50h
        JNZ  st1
        MOV  A,C
        ANI  08h
        JZ   st1
        MVI  B,M_BLIT
st1:    MOV  A,B
        SUI  M_CPU-1
        STA  SCKIND
        MOV  A,B
        CALL OVLOAD
        LXI  D,MNOOVL
        JNZ  FAIL
        CALL OS_INIT
        CALL OS_UNRG            ; RDS: свой CCP (после запуска) - снять
        CALL SWINIT             ; подкачка
        MVI  B,0                ; параметры с платы - в подкачку, STLOAD (состояние,
        CALL KVCALL             ; если вернулись после запуска)
        MVI  A,M_HDD            ; дискеты НЖМД: есть ли, восстановить выбор
        MVI  B,2
        CALL OVLCALL
        LDA  SCKIND             ; вывод процессором: экран системы - в подкачку,
        CPI  1                  ; пока его не затёрли
        JNZ  st2
        CALL OS_GSCR
        STA  SVSCRL
        LXI  D,0
        CALL SCRSAVE
st2:
        CALL SC_INIT
        LDA  MOUSE              ; указатель между секторами винта - можно
        STA  MPTRON
        LDA  ACTIVE             ; активная панель - сразу, как прочитана; каталог
        CALL stpan              ; второй на винте - ещё до секунды
        CALL DRAWTL
        CALL SC_SHOW
        LDA  ACTIVE
        XRI  1
        CALL stpan
        MVI  A,1
        STA  PHASE
        CALL SC_SHOW
        MVI  B,2                ; история: с платы она идёт долго, панели уже видны
        CALL KVCALL
        LDA  ARGK               ; «FM @KDSAVE»
        ORA  A
        MVI  A,M_DISK
        MVI  B,2
        CNZ  OVLCALL

; ==== главный цикл ==============================================================
; Клавиши - как в таблицах CO (05DA, 0637). Во втором наборе подсказки
; (BARSET = 2) цифры - как с СС: «0» - вопрос о выходе, «1»-«9» - код
; минус 10h («!» ... «)»), как CO 0574.
MAIN:   LDA  CLACT          ; набирается строка - клавиши ей
        ORA  A
        JZ   mn0
        LDA  CLLEN              ; строка пуста (Ф1/Ф3 по пустой истории, ЗБ
        ORA  A                  ; до конца) - клавиши снова панелям
        JNZ  CLLOOP
        STA  CLACT
mn0:    CALL PKEY
        STA  LASTK
        LXI  H,MSG23            ; сообщение в строке 23: клавиша его стирает
        MOV  B,M                ; и делает своё (у CO 0D44 она только
        INR  B                  ; стирает - лишнее нажатие); признак снимает
        DCR  B                  ; CLCLR
        CNZ  mnclr
        MOV  B,A
        LDA  BARSET
        CPI  2
        MOV  A,B
        JNZ  mn1
        CPI  '0'
        JZ   kexit
        JC   mn1
        CPI  '9'+1
        JNC  mn1
        SUI  10h
mn1:    CPI  40h                ; знаки от 40h, «<» - начать командную строку
        JNC  CLSTART
        CPI  '<'
        JZ   CLSTART
        ORA  A                  ; Ф1, Ф3 - история
        JZ   kh1
        CPI  02h
        JZ   kh3
        CPI  03h                ; Ф4 - имя файла в строку
        JZ   kname
        CPI  0Ah                ; ПС - протокол
        JZ   kptk
        CPI  01h                ; Ф2 - кодировка
        MVI  B,2
        JZ   kvw
        CPI  '1'                ; помощь
        MVI  B,3
        JZ   kvw
        CPI  27h                ; СС+7 настройки - и на пустой панели
        JZ   kset
        CPI  '0'                ; «Монит» - тоже
        JZ   kmon
        CPI  '2'                ; меню пользователя - тоже
        JZ   kmenu
        CPI  '7'                ; диск - и на пустой панели
        MVI  B,6
        JZ   kfop
        LXI  H,KOTAB            ; прочие клавиши CO, «9» и СС+3,5,8,9 - накладка
        MVI  B,KOTABN           ; M_KEYS, вход - номер в KOTAB с конца; пустую
mn3:    CMP  M                  ; панель она проверяет сама
        JZ   kkeys
        INX  H
        DCR  B
        JNZ  mn3
        MOV  C,A                ; прочие - только на непустой (CO 05AA)
        PUSH B
        LDA  ACTIVE
        STA  DPAN
        CALL PGETN
        POP  B
        ORA  A
        MOV  A,C
        JZ   mn2
        CPI  '5'                ; копия
        MVI  B,0
        JZ   kfop
        CPI  '&'                ; СС+6 копия с именем
        MVI  B,1
        JZ   kfop
        CPI  '6'                ; имя
        MVI  B,2
        JZ   kfop
        CPI  '8'                ; убрать
        MVI  B,3
        JZ   kfop
        CPI  '"'                ; СС+2 атрибуты
        MVI  B,4
        JZ   kfop
        CPI  '3'                ; просмотр
        MVI  B,0
        JZ   kvw
        CPI  '4'                ; правка - свой редактор
        MVI  B,0
        JZ   kedt
mn2:    CPI  09h                ; ТАБ - другая панель
        JZ   ktab
        CPI  1Bh                ; АР2 - другой набор подсказки
        JZ   kbar
        CPI  ' '                ; пробел - экран системы, с СС - выход
        JZ   kspace
        CPI  1Ah                ; вниз
        JZ   kdown
        CPI  19h                ; вверх
        JZ   kup
        CPI  18h                ; вправо: +20
        JZ   kright
        CPI  08h                ; влево: -20, с первой колонки - на 1
        JZ   kleft
        CPI  0Ch                ; влево-вверх - другая панель, как ТАБ
        JZ   ktab
        CPI  ';'                ; «;» + знак - на первый файл с этого знака
        JZ   ksemi
        CPI  '!'                ; СС+1 - вид 40/60
        JZ   kview
        CPI  1Fh                ; СТР - отметить
        JZ   kmark
        CPI  '-'                ; снять все отметки
        JZ   kunm
        CPI  0Dh                ; ВК: на строке пользователя - к нему
        JZ   kenter
        JMP  MAIN

kdown:  CALL CURGET
        INR  A
        JMP  kgo
kup:    CALL CURGET
        DCR  A
        JNZ  kgo
        INR  A
        JMP  kgo
kright: CALL CURGET
        ADI  20
        JNC  kgo
        MVI  A,0FFh
        JMP  kgo
kleft:  CALL CURGET
        CPI  21
        MVI  B,1
        JC   kl1
        SUI  20
        MOV  B,A
kl1:    MOV  A,B
kgo:    CALL SETCK
ksh:    CALL SC_SHOW
        JMP  MAIN

; A - курсор активной панели; DPAN = ACTIVE.
CURGET: LDA  ACTIVE
        STA  DPAN
        MVI  E,P_CUR
        JMP  PGET

ksemi:  CALL GETKEY             ; знак (на экран не идёт)
        MOV  C,A
        LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        CALL PGETN
        ORA  A
        JZ   MAIN
        MOV  B,A
        MVI  D,0                ; номер строки
ks1:    MOV  A,D
        LHLD DLIST
        CALL DLADR
        MOV  A,M                ; первый байт имени >= знака
        CMP  C
        JNC  ks2
        INR  D
        MOV  A,D
        CMP  B
        JC   ks1
        MOV  A,B                ; нет такого - на последнюю
        JMP  kgo
ks2:    MOV  A,D
        INR  A
        JMP  kgo

kview:  LDA  ACTIVE             ; вид «P» <-> «K», курсор - на 1
        CALL PANPTR
        PUSH H
        LXI  D,P_VIEW
        DAD  D
        MOV  A,M
        CPI  'P'
        MVI  A,'P'
        JNZ  kv1
        MVI  A,'K'
kv1:    MOV  M,A
        POP  H
        LXI  D,P_CUR
        DAD  D
        MVI  M,1
        INX  H
        MVI  M,0
        LDA  ACTIVE
        CALL DRAWPAN
        LDA  ACTIVE
        STA  DPAN
        MVI  A,1
        CALL HILITE
        JMP  ksh

kmark:  CALL CURREC             ; HL - запись под курсором
        JZ   MAIN
        LXI  D,E_USR
        PUSH H
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        JM   kmx                ; строку пользователя не отмечают
        LXI  D,E_MARK
        DAD  D
        MOV  A,M
        CPI  B_MARK
        MVI  C,B_MARK
        MVI  B,1                ; +1
        JNZ  km1
        MVI  C,' '
        MVI  B,0FFh             ; -1
km1:    MOV  M,C
        LXI  D,E_KB-E_MARK      ; КБ записи
        DAD  D
        MOV  E,M
        MVI  D,0
        MOV  A,B
        ORA  A
        JP   km2
        MOV  A,E                ; вычитать: DE = -DE
        CMA
        MOV  E,A
        MVI  D,0FFh
        INX  D
km2:    LDA  ACTIVE
        CALL PANPTR
        PUSH H
        PUSH D
        LXI  D,P_NSEL
        DAD  D
        MOV  A,M
        ADD  B
        MOV  M,A
        INX  H
        POP  D
        MOV  A,M
        ADD  E
        MOV  M,A
        INX  H
        MOV  A,M
        ADC  D
        MOV  M,A
        POP  H
        LDA  ACTIVE
        STA  DPAN
        CALL DRAWSEL
        LXI  H,MRMARK           ; отметка правой кнопкой - курсор на месте,
        MOV  C,M                ; с клавиш - на следующий; клетка с меткой -
        MVI  M,0                ; заново и на последнем (SETCUR, не SETCK)
        MVI  E,P_CUR
        CALL PGET
        DCR  C
        JZ   km9
        INR  A
km9:    CALL SETCUR
        JMP  ksh
kmx:    XRA  A                  ; правая кнопка на строке пользователя
        STA  MRMARK
        JMP  MAIN
MRMARK: .db  0

; HL - запись под курсором активной панели (DPAN, DLIST выставлены); Z -
; список пуст.
CURREC: LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        CALL PGETN
        ORA  A
        RZ
        MVI  E,P_CUR
        CALL PGET
        DCR  A
        LHLD DLIST
        CALL DLADR
        ORI  1
        RET

kunm:   LDA  ACTIVE             ; все метки - долой
        STA  DPAN
        CALL PANSET
        CALL PGETN
        ORA  A
        JZ   MAIN
        MOV  B,A
        LHLD DLIST
        LXI  D,E_MARK
        DAD  D
        LXI  D,DENT
ku1:    MVI  M,' '
        DAD  D
        DCR  B
        JNZ  ku1
        LDA  ACTIVE
        CALL PANPTR
        LXI  D,P_NSEL
        DAD  D
        XRA  A
        MOV  M,A
        INX  H
        MOV  M,A
        INX  H
        MOV  M,A
        CALL DRAWROWS
        CALL DRAWSEL
        MVI  A,1
        CALL HILITE
        JMP  ksh

CMDBUF: .ds  82

kmenu:  MVI  A,M_MENU
        JMP  kset1
kset:   MVI  A,M_SET
kset1:
        MVI  B,0
        CALL OVLCALL
        JMP  ksh
khd1:   MVI  A,M_HDD
        JMP  kset1+2
kvw:    MVI  A,M_VIEW
        CALL OVLCALL
        JMP  ksh
kkeys:  MVI  A,M_KEYS
        JMP  kvw+2
kedt:   MVI  A,M_EDIT
        JMP  kvw+2
KOTAB:  .db  29h,'%(#9$',0FFh,0FFh,'=/?+' ; входы M_KEYS 12..1: СС+9, СС+5, СС+8, СС+3,
KOTABN  EQU  12                 ; «9», MEDIT, (магнитофон - FM.MNU), «=», «/», «?», «+»
CLRUN   EQU  clrun
kfop:   MVI  A,M_FILE           ; файловые операции - накладка
        CALL OVLCALL
        JMP  ksh

kh1:    CALL CLNEW
        JMP  clh1
kh3:    CALL CLNEW
        JMP  clh3
kfile:  CALL EXTRUN             ; ВК на файле - по FM.EXT
        JMP  MAIN

kenter: CALL CURREC
        JZ   MAIN
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        ORA  A
        JP   kfile              ; файл
        CPI  0C0h               ; «..» - список дискет НЖМД
        MVI  B,0
        JNC  khd1
        ANI  0Fh                ; пользователь N - в панель, каталог заново
        MOV  B,A
        LDA  ACTIVE
        CALL PANPTR
        INX  H
        MOV  M,B
        LDA  ACTIVE
        CALL DIRLOAD
        LDA  ACTIVE
        CALL DRAWPAN
        CALL DRAWT1
        JMP  ksh
kbar:   CALL BARTGL
        JMP  ksh
kspace: LDA  KMOD               ; СС нажата - вопрос о выходе (CO 036D)
        ANI  20h
        JZ   kexit
        MVI  A,30               ; стенду: 30 - пробел, 31 - экран системы,
        STA  PHASE              ; 32 - свой снова
        MVI  A,1
        CALL SC_SYS
        JZ   ksp1               ; блиттер: слой выключен, под ним экран системы
        CALL BLKON              ; процессор: в чёрном (копия 32 КБ на виду -
        LXI  D,128              ; мусор) свой экран - в подкачку, системный
        CALL SCRSAVE            ; - из неё, со своим сдвигом
        LXI  D,0
        CALL SCRREST
        LDA  SVSCRL
        CALL OS_SSCR
        XRA  A
        CALL blk1
ksp1:   MVI  A,31
        STA  PHASE
        MVI  A,1                ; свой экран в записях 128-255: заставка без
        STA  SKEPT              ; блиттера кладёт туда свой и снимает SKEPT
        CALL GETKEY
        LXI  H,SKEPT
        MOV  A,M
        MVI  M,0
        STA  kspk
        XRA  A
        CALL SC_SYS
        JZ   MAIN
        CALL BLKON
        LDA  kspk
        ORA  A
        JZ   ksp2
        LXI  D,128              ; свой экран - обратно, без перерисовки
        CALL SCRREST
ksp2:   LDA  SCRV               ; сдвиг, при котором экран снят
        CALL OS_SSCR
        XRA  A
        CALL blk1
        MVI  A,32
        STA  PHASE
        LDA  kspk
        ORA  A
        CZ   REDRAW
        JMP  MAIN
kspk:   .db  0
ktab:   LDA  ACTIVE             ; курсор старой - снять, шапки обеих, курсор новой
        STA  DPAN
        XRA  A
        CALL HILITE
        LDA  ACTIVE
        XRI  1
        STA  ACTIVE
        XRA  A
        STA  DPAN
        CALL DRAWHD1
        MVI  A,1
        STA  DPAN
        CALL DRAWHD1
        LDA  ACTIVE
        STA  DPAN
        MVI  A,1
        CALL HILITE
        CALL DRAWCMD
        JMP  ksh
kexit:  CALL KEXASK
        CALL DRAWCMD
        JMP  ksh
; Вопрос о выходе; «нет» - RET, строка 23 - за вызвавшим (и ovhdd, «0»).
KEXASK: LXI  D,1700h            ; строка 23 - вопрос
        MVI  B,1
        MVI  C,80
        MVI  A,R_MSG
        CALL SC_FILL
        LXI  H,MEXIT
        LXI  D,1701h
        MVI  A,R_MSG
        CALL SC_PUTS
        CALL SC_SHOW
        CALL GETKEY
        CPI  'Y'                ; Y, y и они же в РУС: Н, н
        JZ   EXIT
        CPI  'y'
        JZ   EXIT
        CPI  'Н'
        JZ   EXIT
        CPI  'н'
        JZ   EXIT
        RET

; ==== выполнить команду ОС и вернуться ===========================================
; HL - команда (до 0). Состояние - в подкачку, экран - системе, команду -
; ОС; FM потом запустится снова (OS_RUN) и прочтёт состояние (STLOAD).
RUNCMD: PUSH H
        MVI  A,40               ; стенду: 40 - запуск
        STA  PHASE
        MVI  A,1
        STA  STBUF+2
        CALL STSAVE
        CALL SC_DONE
        CALL OS_DONE
        MVI  E,1Fh              ; экран - чисто, « >команда» (CO 1009, CMDLINE)
        CALL rcout
        MVI  E,0Ah
        CALL rcout
        MVI  E,' '
        CALL rcout
        MVI  E,'>'
        CALL rcout
        POP  H
        PUSH H
        LDA  OSKIND             ; RDS «<» не получит (R_RUN) - не печатать
        CPI  2
        JNZ  rc2
        MOV  A,M
        CPI  '<'
        JNZ  rc2
        INX  H
rc2:    MOV  A,M
        ORA  A
        JZ   rc3
        MOV  E,A
        PUSH H
        CALL rcout
        POP  H
        INX  H
        JMP  rc2
rc3:    MVI  E,19h
        CALL rcout
        LDA  RUNUSR             ; пользователь ОС - RUNUSR, а FFh - панели;
        CPI  0FFh               ; диск - RUNDRV
        JNZ  rc4
        LDA  ACTIVE
        CALL PANPTR
        INX  H
        MOV  A,M
rc4:    PUSH PSW                ; пользователь - ф. 32 (CO так и оставляет)
        MOV  E,A
        MVI  C,32
        CALL BDOS
        POP  PSW
        ADD  A                  ; RDS: ПКК берёт его из 0004h (старшие 4 разряда),
        ADD  A                  ; T-72 читает 0004h целиком как диск (10h -
        ADD  A                  ; «Q:») - там только диск, как CO 0CA2
        ADD  A
        MOV  B,A
        LDA  OSKIND
        DCR  A
        JNZ  rc5
        MOV  B,A
rc5:    LDA  RUNDRV
        ORA  B
        STA  0004h
        POP  H
        MVI  B,1                ; «<» - пакет: без возврата (CO 2054)
        MOV  A,M
        CPI  '<'
        JNZ  OS_RUN
        DCR  B
        JMP  OS_RUN
RUNUSR: .db  0FFh
rcout:  MVI  C,2
        JMP  BDOS

; ---- состояние между запусками: запись STREC подкачки -----------------------
; STBUF: 'F','3', признак «вернёмся» (1), ACTIVE, панели (PSTR, 2 * PSZ),
; PTK, настройки (SETS), цвета блиттера (COLORS, 4).
STSAVE: LDA  STBUF+2            ; «вернёмся» и параметры - и в окно КД: по ним
        STA  WHOME+3            ; следующий старт узнает перезапуск (RSTCHK)
        LDA  ARGN
        STA  WHOME+4
        LXI  H,STBUF
        MVI  M,'F'
        INX  H
        MVI  M,'4'              ; 4 - чёрный нулевым (3 - синий, 2 - с жёлтым)
        INX  H
        INX  H
        LDA  ACTIVE
        MOV  M,A
        INX  H
        XCHG
        LXI  H,PSTR
        MVI  B,2*PSZ
        CALL CPYB
        LDA  PTK
        STAX D
        INX  D
        LXI  H,SETS
        MVI  B,SETSZ
        CALL CPYB
        LXI  H,COLORS
        MVI  B,4
        CALL CPYB
        LXI  H,SAVMK
        MVI  B,SAVZ
        CALL CPYB
        CALL STWR
        MVI  B,1                ; и на плату
KVCALL: MVI  A,M_KV
        JMP  OVLCALL
STWR:   LXI  H,STBUF
        LXI  D,STREC
        MVI  B,1
        JMP  SWWR

; Прочитать при старте. Записи нет - умолчания (ACTIVE, PSTR, SETS) как в
; CO.PRM поставки, цвета из них - ОС. Подпись есть - как CO из CO.PRM (14B5): активная
; панель, диск, пользователь, сортировка, системные, вид панелей и настройки
; (протокол - нет: CO его на каждом старте снимает). Признак «вернёмся»
; (STRET = 1) - ещё и курсоры (STCUR); признак - долой.
STLOAD: XRA  A
        STA  STRET
        STA  STBUF
        LXI  H,STBUF
        LXI  D,STREC
        MVI  B,1
        CALL SWRD
        LHLD STBUF
        LXI  D,-('4'*256+'F')
        DAD  D
        MOV  A,H
        ORA  L
        JNZ  sl9                ; записи нет - умолчания, как CO.PRM поставки
        LDA  STBUF+3
        ANI  1
        STA  ACTIVE
        LXI  H,STBUF+4          ; панели: первые 5 полей (P_DRV..P_VIEW)
        LXI  D,PSTR
        MVI  B,5
        CALL CPYB
        LXI  H,STBUF+4+PSZ
        LXI  D,PSTR+PSZ
        MVI  B,5
        CALL CPYB
        LXI  H,STBUF+4+2*PSZ+1
        LXI  D,SETS
        MVI  B,SETSZ
        CALL CPYB
        LXI  D,COLORS
        MVI  B,4
        CALL CPYB
        MOV  A,M                ; цвета заставки - если записаны
        CPI  'Z'
        JNZ  sl8
        LXI  D,SAVMK
        MVI  B,SAVZ
        CALL CPYB
sl8:    LDA  STBUF+2
        DCR  A
        JNZ  sl9
        STA  STBUF+2            ; признак - долой (A = 0)
        INR  A
        STA  STRET
        CALL STWR
sl9:    LDA  COLBG              ; цвета - ОС (CO 151F)
        MOV  B,A
        LDA  COLFG
        MOV  C,A
        JMP  OS_COLR

; Панель A на старте: каталог, курсор - как был до запуска, рисунок.
stpan:  CALL DIRLDU
        CALL STCUR
        LDA  DPAN
        JMP  DRAWPAN
; После чтения каталога: курсор панели DPAN - как в STBUF (если вернулись), не
; дальше конца списка; окно - чтобы курсор был виден.
STCUR:  LDA  STRET
        ORA  A
        RZ
        LDA  DPAN
        CALL PANPTR
        PUSH H
        LXI  D,P_N
        DAD  D
        MOV  B,M                ; строк
        POP  H
        PUSH H
        LDA  DPAN               ; курсор из STBUF
        ORA  A
        LXI  D,STBUF+4+P_CUR
        JZ   stc2
        LXI  D,STBUF+4+PSZ+P_CUR
stc2:   LDAX D
        INX  D
        CMP  B
        JC   stc3
        JZ   stc3
        MOV  A,B
stc3:   ORA  A
        JNZ  stc4
        INR  A
stc4:   MOV  C,A                ; курсор
        LDAX D                  ; окно
        MOV  E,A
        POP  H
        PUSH H
        PUSH D
        LXI  D,P_CUR
        DAD  D
        MOV  M,C
        POP  D
        INX  H
        MOV  M,E
        POP  H
        ; окно должно показывать курсор: колонка курсора - (C-1)/20
        MOV  A,C
        DCR  A
        MVI  D,0
stc5:   CPI  20
        JC   stc6
        SUI  20
        INR  D
        JMP  stc5
stc6:   CALL PGVP               ; видно колонок: K - 3, P - 2
        MVI  E,3
        JNZ  stc8
        DCR  E
stc8:   LXI  B,P_TOP
        DAD  B
        MOV  A,D
        CMP  M
        JC   stc7               ; левее окна
        MOV  A,M
        ADD  E
        DCR  A                  ; последняя видимая
        CMP  D
        RNC
        MOV  A,D                ; правее: окно - до курсора
        SUB  E
        INR  A
        MOV  M,A
        RET
stc7:   MOV  M,D
        RET

STBUF:  .ds  128
STRET:  .db  0

EXIT:   XRA  A                  ; состояние - в подкачку (CO пишет CO.PRM, 05CE)
        STA  STBUF+2
        CALL STSAVE
        CALL SC_DONE
        CALL OS_DONE
        MVI  C,2
        MVI  E,1Fh
        CALL BDOS
        JMP  0

; Ждать клавишу. Пока ждём - спим до прерывания.
; Клавиша над панелями: пока ждём - следим за СС (порт 1, разряд 5, 0 -
; нажата), как CO 04C1: нажали - подсказка второго набора, отпустили -
; первого (если её переключила СС, а не АР2). KMOD - порт 1 на миг клавиши.
PKEY:   CALL IDL0               ; простой - с нуля (CO A800)
        MVI  A,1
        CALL MPMODE
pk0:    IN   01h
        STA  KMOD
        ANI  20h
        JNZ  pk2
        LDA  BARSET             ; СС нажата
        CPI  1
        JNZ  pk3
        CALL BARTGL
        CALL SC_SHOW
        XRA  A
        STA  BARSS
        JMP  pk3
pk2:    LDA  BARSS              ; отпущена
        ORA  A
        JNZ  pk3
        CALL BARTGL
        CALL SC_SHOW
        MVI  A,1
        STA  BARSS
pk3:    CALL OS_KEY
        CPI  0FFh
        RNZ
        EI
        HLT
        CALL BLINK
        CALL SC_CLK
        CALL IDLE
        CALL MPOLL
        CPI  0FFh
        RNZ
        JMP  pk0
KMOD:   .db  0FFh
BARSS:  .db  1                  ; 0 - второй набор включила СС

; Подсказка: другой набор.
BARTGL: LDA  BARSET
        XRI  3
        STA  BARSET
; Подсказка (строка 24): набор 1 - негативом, 2 - обычная.
DRAWBAR:
        LDA  BARSET
        CPI  2
        LXI  H,BAR1
        JNZ  db1
        LXI  H,BAR2
db1:    LXI  D,1800h
; Строка подсказки с HL (разметка - как у BAR1) с D, E. Кусок до следующей
; разметки выводится за раз: на место разметки - 0, потом обратно.
BARDRW: MOV  A,M
        ORA  A
        RZ
        INX  H
        CMA                     ; 1 - R_MSG (6), 2 - R_BAR (5)
        ADI  8
        STA  bdrole
        PUSH H
        MVI  C,0
bd1:    MOV  A,M
        CPI  3
        JC   bd2
        INX  H
        INR  C
        JMP  bd1
bd2:    MOV  B,M
        MVI  M,0
        XTHL
        PUSH B
        PUSH D
        LDA  bdrole
        CALL SC_PUTS
        POP  D
        POP  B
        POP  H
        MOV  M,B
        MOV  A,E
        ADD  C
        MOV  E,A
        JMP  BARDRW
bdrole: .db  0
BARSET: .db  1

GETKEY: XRA  A
GETKM:  PUSH PSW                ; A - режим мыши (3 - список дискет)
        CALL IDL0
        POP  PSW
        CALL MPMODE
gk1:    CALL OS_KEY
        CPI  0FFh
        RNZ
        EI
        HLT
        CALL IDLE
        CALL MPOLL
        CPI  0FFh
        RNZ
        JMP  gk1

; ==== гашение экрана (CO 04C1-0536, 0498) =======================================
; Простой считается в кадрах: шаг «Паузы» - IDLSTP кадров, 10 с (CO считает
; оборотами опроса, у неё шаг - около 9,4 с; «9», «Экран» пишет минуты). Пауза
; 0 - не гасить. Срок вышел - заставка (накладка M_SAV) в любом ожидании;
; не вышла - палитра в чёрный до клавиши. Клавиша съедается, отсчёт -
; заново.
IDLSTP  EQU  500
IDL0:   LXI  H,0
        SHLD IDLCNT
        LDA  PAUSE
        STA  IDLU
        RET
IDLE:   LDA  PAUSE
        ORA  A
        RZ
        LHLD IDLCNT
        INX  H
        SHLD IDLCNT
        LXI  D,-IDLSTP
        DAD  D
        RNC
        LXI  H,0
        SHLD IDLCNT
        LXI  H,IDLU
        DCR  M
        STC
        CMC
        RNZ
        LDA  PAUSE
        MOV  M,A
        CALL SAVER
        RNC
        CALL BLANK
        ORA  A
        RET

; Экран - в чёрный до клавиши (CO 04A6, 050E).
BLANK:  MVI  A,42               ; стенду: 42 - погашен, 43 - снова
        STA  PHASE
        MVI  A,1
        CALL blk1
        XRA  A
        STA  MACT
blk3:   EI
        HLT
        CALL MPOLL              ; мышь будит тоже: сдвиг или кнопка
        LDA  MACT
        ORA  A
        JNZ  blk4
        CALL OS_KEY
        CPI  0FFh
        JZ   blk3
blk4:
        MVI  A,43               ; клавиша съедена (CO 050E: БДОС 6)
        STA  PHASE
        XRA  A
blk1:   PUSH PSW
        LDA  SCKIND
        CPI  1
        JNZ  blk2
        POP  PSW                ; процессором: палитра прямо (OS_PAL), цвета
        LXI  H,BLKPAL           ; - как ставит ESC P: 0, 1, 8, 9 - фон,
        MVI  C,0                ; прочие - знаки. ESC P тут нельзя: у T-72
blk6:   ORA  A                  ; вывод ловит клавишу выхода
        MVI  M,0
        JNZ  blk8
        PUSH PSW
        MOV  A,C
        ANI  6
        LDA  COLBG
        JZ   blk7
        LDA  COLFG
blk7:   MOV  M,A
        POP  PSW
blk8:   INX  H
        INR  C
        MOV  B,A
        MOV  A,C
        CPI  16
        MOV  A,B
        JC   blk6
        LXI  H,BLKPAL
        JMP  OS_PAL
blk2:   POP  PSW
        JMP  SC_BLNK
BLKPAL: .ds  16
; Палитру - в чёрный и дождаться кадра (T-72 ставит её в начале кадра).
BLKON:  MVI  A,1
        CALL blk1
        EI
        HLT
        RET
IDLU:   .db  0
IDLCNT: .dw  0

; «0» - «Монит» (CO 0498): заставка или чёрный экран сразу.
kmon:   CALL SAVER
        CC   BLANK
        JMP  MAIN

; Заставка - накладка M_SAV в хвосте WBUF (ESCR). Его - в подкачку и после
; обратно, экран заставка бережёт сама: где бы ни ждали клавишу, всё как
; было. CY - нет её (нет прямой подкачки, нет накладки).
SAVER:  LDA  SWDIR
        ORA  A
        STC
        RZ
        CALL svt
        CALL SWWR
        MVI  A,M_SAV
        CALL OVLOAD
        STC
        CZ   ESCR
        PUSH PSW
        CALL svt                ; хвост - обратно (и M_ESCR правки и просмотра)
        CALL SWRD
        POP  PSW
        RET
svt:    LXI  H,ESCR
        LXI  D,SAVREC
        MVI  B,SAVRN
        RET

; ==== экран =====================================================================
; Экран панелей - в подкачку (записи 128-255) перед просмотром и помощью;
; SCBACK вернёт его оттуда, без перерисовки (так CO возвращает панели после
; просмотра). Только процессором и прямо в квазидиск: через БДОС дольше
; перерисовки, у блиттера экран свой.
SCKEEP: XRA  A
        STA  SKEPT
        LDA  SCKIND
        DCR  A
        RNZ
        LDA  SCRV               ; экран сдвинут: выход из просмотра вернёт
        INR  A                  ; сдвиг FFh - снимок лёг бы криво
        RNZ
        LDA  SWDIR
        ORA  A
        RZ
        XRA  A                  ; указатель мыши - долой: копия без него
        CALL SC_PTR
        LXI  D,128
        CALL SCRSAVE
        MVI  A,1
        STA  SKEPT
        RET
SCBACK: LDA  SKEPT
        ORA  A
        JZ   REDRAW
        XRA  A                  ; указатель - долой: снимок без него, а
        CALL SC_PTR             ; драйвер считал бы его видимым
        MVI  A,20
        STA  PHASE
        XRA  A
        STA  SKEPT
        LXI  D,128
        CALL SCRREST
        CALL DRAWCMD            ; кодировка (Ф2 в просмотре) - в строке 23
        MVI  A,21
        STA  PHASE
        RET
SKEPT:  .db  0

REDRAW: MVI  A,20               ; стенду: перерисовка (20 - начало, 21 - конец)
        STA  PHASE
        XRA  A
        STA  SKEPT
        LXI  D,1700h            ; строки 0-22 панели рисуют целиком (шапка и
        MVI  B,2                ; рамка - по 40 колонок), фоном - только
        MVI  C,80               ; командная строка и подсказка
        MVI  A,R_CMD
        CALL SC_FILL
        CALL CLKFLD
        CALL DRAWALL
        CALL SC_SHOW
        MVI  A,21
        STA  PHASE
        RET

; Место часов (строка 0, колонки 74-79): шапка правой панели до него не
; доходит, а без часов платы его никто не чистит.
CLKFLD: MVI  A,1                ; часы платы - в следующем же кадре
        STA  CLDAT+11           ; clfr (clock.inc)
        LXI  D,004Ah
        MVI  B,1
        MVI  C,6
        MVI  A,R_CMD
        JMP  SC_FILL

DRAWALL:
        XRA  A
        CALL DRAWPAN
        MVI  A,1
        CALL DRAWPAN
DRAWTL: CALL DRAWT1
        JMP  DRAWBAR
DRAWT1: LDA  ACTIVE
        STA  DPAN
        MVI  A,1
        CALL HILITE
        JMP  DRAWCMD

HEXD1:  ANI  0Fh                ; цифра A -> знак 0-9, A-F
        ADI  90h
        DAA
        ACI  40h
        DAA
        RET

; ==== ОС ========================================================================
; A = 1 - T-72, 2 - RDS, 0 - не знаю.
; Сначала T-72: запущенная из RDS (OS.COM), она оставляет «РДС» по 000Bh, и
; FM принимал её за RDS: чужой драйвер, с блиттером - без своих цветов. RDS
; по 0000 держит JMP.
OSDET:  LXI  H,0000h            ; T-72: LXI H,C003 по 0000, таблица JMP по F800
        MOV  A,M
        CPI  21h
        JNZ  od1
        INX  H
        MOV  A,M
        CPI  03h
        JNZ  od1
        INX  H
        MOV  A,M
        CPI  0C0h
        JNZ  od1
        LDA  0F800h
        CPI  0C3h
        MVI  A,1
        RZ
od1:    LXI  H,000Bh            ; RDS: «РДС» в КОИ-8 по 000Bh
        MOV  A,M
        CPI  0F2h
        JNZ  od0
        INX  H
        MOV  A,M
        CPI  0E4h
        JNZ  od0
        INX  H
        MOV  A,M
        CPI  0F3h
        MVI  A,2
        RZ
od0:    XRA  A
        RET

; Сообщение DE ($) через БДОС и выход в ОС.
FAIL:   MVI  C,9
        CALL BDOS
        JMP  0

; ==== FM.OVL ====================================================================
; Диск, с которого ПКК загрузила FM.COM, в A: 1 - A:, 3 - C:, 4 - D:. T-72:
; строка ПКК (DF14 - длина, DF15 - знаки) «X:FM» - диск X (так и CO, 3E98:
; «A:CO» из INITIAL.SUB при текущем C:); RDS - диск ФУБ загрузки (004Ch, 0 -
; текущий). Без буквы - текущий диск.
LDRV:   LDA  OSKIND
        DCR  A
        JNZ  ldr1
        LDA  0DF16h
        CPI  ':'
        JNZ  ldr2
        LDA  0DF15h
        SUI  'A'-1
        RET
ldr1:   LDA  004Ch
        ORA  A
        RNZ
ldr2:   MVI  C,25
        CALL BDOS
        INR  A
        RET

; Дом FM - D:, если запущены оттуда («D:FM» - так и перезапуск после
; программы, или текущий D:) и на D: FM.OVL этой сборки. Z - да, FM.OVL
; открыта. Иначе дом - C:.
HOMED:  CALL LDRV
        CPI  4
        JNZ  hmd0
hmd1:   MVI  A,4
        STA  FCBO
        JMP  OVOPEN
hmd0:   ORI  1                  ; NZ
        RET

; Только RDS и только если прошлый FM оставил в окне КД метку «дом D:»
; (WHOME): тогда D: есть и размечен. Вслепую D: не трогаем - неразмеченный
; квазидиск даёт ошибку БДОС (T-72: «Ошибка БСВВ на D:FM.OVL»). Диск D: есть
; (BIOS SELDSK - не 0; БДОС на несуществующий диск ответил бы «Select» и
; тёплым стартом) - открыть D:FM.OVL. Z - открыта. Выбор BIOS - обратно на
; текущий диск БДОС.
DPROBE: LDA  OSKIND
        CPI  1
        JZ   dpno
        LHLD WHOME
        LXI  D,-('M'*256+'F')
        DAD  D
        MOV  A,H
        ORA  L
        JNZ  dpno
        LDA  WHOME+2
        CPI  4
        JZ   dpyes
dpno:   ORI  1
        RET
dpyes:  CALL DSELD
        JZ   hmd0
        JMP  hmd1
; Есть ли диск D: - BIOS SELDSK(3) не ноль. NZ - есть. Выбор BIOS - обратно
; на текущий диск БДОС.
DSELD:  LHLD 0001h              ; BIOS + 18h - SELDSK
        LXI  D,18h
        DAD  D
        SHLD dpsel+1
        MVI  C,3
        MVI  E,0
        CALL dpsel
        MOV  A,H
        ORA  L
        PUSH PSW
        MVI  C,25
        CALL BDOS
        MOV  C,A
        MVI  E,1
        CALL dpsel
        POP  PSW
        RET
dpsel:  JMP  0

; Параметры (хвост строки ПКК в 0080h, ПКК дала их заглавными):
;   FM [C:|D:] [/N]
; C: или D: (двоеточие можно опустить) - дом FM (ARGH = 3 или 4): там FM.OVL,
; FM.SWP; FM нет там - ставится туда. /N - без блиттера ComboLite
; (ARGN = 1). «@KDSAVE [D:]» (последним) - записать квазидиск в его образ,
; когда FM поднимется: последняя строка пункта FM.MNU из нескольких команд
; (ARGK - последняя буква: диск или «E» от слова). Непонятное - подсказка и выход.
ARGS:   LXI  H,0080h
        MOV  B,M
ag1:    CALL agch
        RC
        CPI  ' '
        JZ   ag1
        CPI  '/'
        JZ   agopt
        CPI  '-'
        JZ   agopt
        CPI  '@'
        JZ   agkd
        SUI  'C'-3
        CPI  3
        JC   agbad
        CPI  5
        JNC  agbad
        STA  ARGH
        CALL agch
        RC
        CPI  ' '
        JZ   ag1
        CPI  ':'
        JZ   ag1
agbad:                         ; A не 0; ругаться - после RSTCHK: при перезапуске
        STA  ARGE
        RET                     ; хвост чужой (RDS оставляет там команду)
agopt:  CALL agch
        RC
        CPI  ' '
        JZ   ag1
        CPI  'N'
        JNZ  agbad
        STA  ARGN
        JMP  agopt
agkd:   CALL agch
        RC
        CPI  'A'                ; пробел, двоеточие - мимо
        JC   agkd
        STA  ARGK
        JMP  agkd
agch:   DCR  B                  ; следующий знак хвоста; CY - кончился
        STC
        RM
        INX  H
        MOV  A,M
        ORA  A
        RET
ARGH:   .db  0
ARGN:   .db  0
ARGE:   .db  0
ARGK:   .db  0

; Перезапуск после программы (FM сам ушёл в неё с возвратом): хвост в 0080h -
; чужой, дом и /N - прошлого запуска (окно КД, STSAVE). Метка - долой.
RSTCHK: MVI  C,25               ; БДОС: окно КД - на место
        CALL BDOS
        LHLD WHOME
        LXI  D,-('M'*256+'F')
        DAD  D
        MOV  A,H
        ORA  L
        RNZ
        LXI  H,WHOME+3
        MOV  A,M
        DCR  A
        RNZ
        MOV  M,A
        STA  ARGH
        STA  ARGE
        LDA  WHOME+4
        STA  ARGN
        RET

; Открыть FM.OVL (диск - байт 0 FCBO, обычно C:; пользователь 0) и прочитать
; заголовок в WBUF. Z - норма.
OVOPEN: CALL USER0
        LXI  H,FCBO+12          ; ФУБ: с 12-го байта нули
        MVI  B,24
oo1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  oo1
        LXI  D,FCBO
        MVI  C,15
        CALL BDOS
        INR  A
        JZ   oofail
        LXI  H,WBUF
        LXI  D,0
        CALL RDREC
        JNZ  oofail
        LXI  H,WBUF             ; подпись
        LXI  D,OVSIG
        MVI  B,5
oo2:    LDAX D
        CMP  M
        JNZ  oofail
        INX  H
        INX  D
        DCR  B
        JNZ  oo2
        LHLD BLDID              ; метка сборки
        XCHG
        LHLD WBUF+5
        MOV  A,L
        CMP  E
        JNZ  oofail
        MOV  A,H
        CMP  D
        JNZ  oofail
        LXI  H,WBUF             ; каталог модулей - себе: WBUF уйдёт под дело
        LXI  D,OVDIR
        MVI  B,128
        CALL CPYB
        XRA  A                  ; карта блоков: только на C:, D: (квазидиски)
        STA  OVDIRF
        LDA  FCBO               ; C: или D:
        SUI  3
        CPI  2
        JNC  oo4
        LDA  OVDIR+127          ; блоков в файле - build.py, до 64
        MOV  C,A
        LXI  H,FCBO
        LXI  D,OVBLK
        CALL MAPF
        STA  OVDIRF
oo4:    CALL USERBK
        XRA  A
        RET
oofail: CALL USERBK
        ORI  1
        RET

; Пользователь 0 (там FM.OVL и FM.SWP) и обратно.
USER0:  PUSH PSW
        PUSH H
        PUSH D
        PUSH B
        MVI  C,32
        MVI  E,0FFh
        CALL BDOS
        STA  SVUSER
        MVI  C,32
        MVI  E,0
        CALL BDOS
        JMP  ubk1
USERBK: PUSH PSW
        PUSH H
        PUSH D
        PUSH B
        LDA  SVUSER
        MOV  E,A
        MVI  C,32
        CALL BDOS
ubk1:   POP  B
        POP  D
        POP  H
        POP  PSW
        RET

; Модуль A - в его место. Z - норма. ФУБ FM.OVL открыт с OVOPEN: файл в
; один экстент, и записи по номеру читаются без нового открытия.
OVLOAD: CALL USER0
        CALL ovl0
        JMP  USERBK
ovl0:   MOV  C,A
        LDA  OVDIR+7            ; число модулей
        MOV  B,A
        LXI  H,OVDIR+8
ol1:    MOV  A,M
        CMP  C
        JZ   ol2
        LXI  D,6
        DAD  D
        DCR  B
        JNZ  ol1
        ORI  1                  ; нет такого
        RET
ol2:    INX  H
        MOV  E,M                ; первая запись
        INX  H
        MOV  D,M
        INX  H
        MOV  B,M                ; записей
        INX  H
        MOV  A,M                ; адрес загрузки
        INX  H
        MOV  H,M
        MOV  L,A
        LDA  OVDIRF             ; карта есть - прямо с квазидиска (через БДОС
        ORA  A                  ; - 6 мс на запись: окна 5, 6, 8 ждали 0,25 с)
        JZ   ol3
        PUSH H
        LXI  H,OVBLK
        SHLD KMAP
        POP  H
        MVI  A,33
        STA  SWFN
        CALL SWDIO
        LXI  H,SWBLK
        SHLD KMAP
        XRA  A
        RET
ol3:    PUSH B
        PUSH D
        PUSH H
        CALL RDREC
        POP  H
        POP  D
        POP  B
        RNZ
        INX  D
        PUSH D
        LXI  D,128
        DAD  D
        POP  D
        DCR  B
        JNZ  ol3
        XRA  A
        RET

; Запись номер DE файла FCBO - в HL (ф. 33). Z - норма.
RDREC:  XCHG
        SHLD FCBO+33
        XRA  A
        STA  FCBO+35
        XCHG
        XCHG
        MVI  C,26
        CALL BDOS
        LXI  D,FCBO
        MVI  C,33
        CALL BDOS
        ORA  A
        RET

; Вызвать вход B накладки A. Своя накладка в окне - запоминается и после
; возврата читается заново, если её вытеснили. Регистры и флаги на выходе -
; от вызванной.
OVLCALL:
        STA  OVNEW
        LDA  CUROVL
        PUSH PSW                ; прежняя - на стек
        LDA  OVNEW
        LXI  H,CUROVL
        CMP  M
        JZ   oc1
        MOV  M,A
        PUSH B
        CALL OVLOAD
        POP  B
        JNZ  OVBAD
oc1:    MOV  A,B                ; вход: OVLWIN + 3 * B
        ADD  A
        ADD  B
        MOV  L,A
        MVI  H,OVLWIN >> 8
        CALL oc9
        POP  H                  ; H - прежняя накладка
        PUSH PSW
        LDA  CUROVL
        CMP  H
        JZ   oc2
        MOV  A,H
        STA  CUROVL
        ORA  A
        CNZ  OVLOAD
        JNZ  OVBAD
oc2:    POP  PSW
        RET
oc9:    PCHL
; FM.OVL не читается (стёрли, испорчен) - в окне мусор: не прыгать туда,
; а вернуть экран и ОС и выйти с сообщением.
OVBAD:  CALL SC_DONE
        CALL OS_DONE
        LXI  D,MNOOVL
        JMP  FAIL

; ==== подкачка: C:FM.SWP (пользователь 0) =====================================
; Записи 0-127 - снимок экрана системы (A000-DFFF под окном, 16 КБ).
; Пока - обмен через БДОС, записями по номеру (ф. 33, 34).
SWREC   EQU  288                ; 36 КБ: 0-127 - экран системы, 128-255 -
                                ; свой экран, 256 - состояние (STREC),
                                ; 257-264 - история команд (HREC),
                                ; 265 - место в меню пользователя (ovmenu),
                                ; 272-283 - хвост WBUF на время заставки
SAVREC  EQU  272
SAVRN   EQU  12                 ; ESCR..ESCR+5FFh: накладка M_SAV и звёзды
SWNB    EQU  SWREC/8            ; блоков по 1 КБ
STREC   EQU  256                ; состояние: первая запись последнего блока

; Открыть, а нет - сделать (нулями). SWOK = 1 - есть.
SWINIT: CALL USER0
        CALL sw0
        JMP  USERBK
sw0:    XRA  A
        STA  SWOK
        LXI  D,FCBS
        CALL FCBCLR
        CALL SWMAP              ; есть целиком на квазидиске - обмен прямой,
                                ; БДОС (4 прохода каталога) не нужна
        LDA  SWDIR
        ORA  A
        JNZ  swfast
        LXI  D,FCBS
        PUSH D                  ; ф. 17 кладёт запись каталога по DMA, а
        LXI  D,0080h            ; RDREC оставил его на последней записи
        MVI  C,26               ; накладки - в драйвере экрана (3C00)
        CALL BDOS
        POP  D
        MVI  C,17               ; сперва поиск: неудачное открытие T-72 ищет
        CALL BDOS               ; ещё и на A: - без дисковода ошибка диска
        INR  A
        JZ   sw0n
        LXI  D,FCBS
        MVI  C,15
        CALL BDOS
        INR  A
        JZ   sw0n
        LXI  D,FCBS             ; есть: короче нужного (старой сборки) -
        MVI  C,35               ; дописать записями (что по DMA - всё
        CALL BDOS               ; равно), состояние и история - целы
        LHLD FCBS+33
swx:    PUSH H
        LXI  D,-SWREC
        DAD  D
        POP  H
        JC   sw3
        SHLD FCBS+33
        XRA  A
        STA  FCBS+35
        LXI  D,FCBS
        MVI  C,34
        CALL BDOS
        ORA  A
        JNZ  swbad
        LHLD FCBS+33
        INX  H
        JMP  swx
sw0n:   LXI  D,FCBS             ; нет - сделать
        CALL FCBCLR
        MVI  C,22
        CALL BDOS
        INR  A
        RZ                      ; места в каталоге нет - без подкачки
        LXI  H,WBUF
        MVI  B,128
sw1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  sw1
        LXI  D,WBUF
        MVI  C,26
        CALL BDOS
        LXI  H,SWREC
sw2:    PUSH H
        LXI  D,FCBS
        MVI  C,21
        CALL BDOS
        POP  H
        ORA  A
        JNZ  swbad              ; места нет
        DCX  H
        MOV  A,H
        ORA  L
        JNZ  sw2
sw3:    LXI  D,FCBS
        MVI  C,16
        CALL BDOS
        ; Признак «системный» не ставим: T-72 в такой файл писать не даёт
        ; («Ошибка БСВВ ... системный файл»).
        LXI  D,FCBS
        CALL FCBCLR
        MVI  C,15
        CALL BDOS
        INR  A
        RZ
sw9:    MVI  A,1
        STA  SWOK
        JMP  SWMAP
swfast: STA  SWOK
        RET
swbad:  LXI  D,FCBS             ; не влез - долой
        MVI  C,16
        CALL BDOS
        LXI  D,FCBS
        CALL FCBCLR
        MVI  C,19
        JMP  BDOS

; B записей с HL - в подкачку с записи DE (SWWR) или из неё (SWRD).
; Прямо в квазидиск (SWDIR) HL может указывать и под окно A000-DFFF: там
; при обмене видна видеопамять. Через БДОС - только ниже A000.
SWWR:   MVI  A,34
        JMP  swio
SWRD:   MVI  A,33
swio:   STA  SWFN
        LDA  SWOK
        ORA  A
        RZ
        LDA  SWDIR
        ORA  A
        JNZ  SWDIO
        CALL USER0
swi1:   PUSH B
        PUSH D
        PUSH H
        XCHG
        SHLD FCBS+33
        XRA  A
        STA  FCBS+35
        XCHG
        XCHG
        MVI  C,26
        CALL BDOS
        LXI  D,FCBS
        LDA  SWFN
        MOV  C,A
        CALL BDOS
        POP  H
        LXI  D,128
        DAD  D
        POP  D
        INX  D
        POP  B
        DCR  B
        JNZ  swi1
        JMP  USERBK

; ---- прямой обмен подкачки с квазидиском ------------------------------------
; FM.SWP на C: - 32 блока по 1 КБ, блок квазидиска - дорожка (8 секторов
; по 128 байт). Номера блоков - из записей каталога файла (SWBLK). Адрес
; сектора (дорожка T, сектор S) - как у RDS (b7h.inc, KVRAS) и T-72 (L_E3DB),
; разметка и контрольные суммы у них общие (docs/fm-design.md, проба 7):
;   A = 0FBh - T; если A < 0F8h, то A -= 10h; A' = A циклически вправо на 4;
;   порт 10h = (A' & 0Ch) | 10h - стек в страницу КД, окно погашено;
;   верх дорожки = ((A' циклически вправо на 2) | 3) * 100h + 100h; сектор S
;   - 128 байт под (верх - (S-1)*80h).
; Сумма сектора - сумма его байтов, два одинаковых байта по F000h + T*16 +
; (S-1)*2 в странице 3 (порт 10h = 1Ch). Пишем её сами, чтобы файл читался и
; через БДОС. Прерывания запрещены только на время сектора.

; Карта блоков: записи каталога FM.SWP (пользователь 0 уже стоит). SWDIR = 1
; - все 32 блока найдены.
SWMAP:  LDA  FCBS               ; прямо - C: (порт 10h) и D: (11h)
        SUI  3
        CPI  2
        MVI  A,0
        JNC  swm1
        LXI  H,SWBLK
        SHLD KMAP
        LXI  H,FCBS
        LXI  D,SWBLK
        MVI  C,SWNB
        CALL MAPF
swm1:   STA  SWDIR
        RET

; Карта блоков файла по каталогу: HL - ФУБ (имя), DE - карта (16 байт на
; экстент), C - блоков в файле. A = 1 - все C блоков найдены, иначе 0.
MAPF:   PUSH H
        XCHG
        SHLD MMAP
        MOV  A,C
        STA  MNB
mf0:    MVI  M,0
        INX  H
        DCR  C
        JNZ  mf0
        LXI  D,WBUF
        MVI  C,26
        CALL BDOS
        POP  H                  ; поиск: то же имя, любой экстент
        LXI  D,FCBQ
        MVI  B,12
        CALL CPYB
        MVI  A,'?'
        STAX D
        LXI  D,FCBQ
        MVI  C,17
sm3:    CALL BDOS
        CPI  0FFh
        JZ   sm5
        ADD  A                  ; запись каталога - WBUF + 32*A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  L,A
        MVI  H,WBUF >> 8
        PUSH H
        LXI  D,12
        DAD  D
        MOV  B,M                ; экстент
        LDA  MNB                ; нужных экстентов: (C + 15) / 16
        ADI  15
        RRC
        RRC
        RRC
        RRC
        ANI  0Fh
        DCR  A
        CMP  B
        POP  H
        JC   sm4
        MOV  A,B                ; блоки - в карту + 16*экстент
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  E,A
        MVI  D,0
        LDA  MNB                ; последний экстент - только оставшиеся
        SUB  E                  ; (карта не длиннее файла)
        CPI  16
        JC   sm6
        MVI  A,16
sm6:    PUSH PSW
        PUSH H
        LHLD MMAP
        DAD  D
        XCHG
        POP  H
        LXI  B,16
        DAD  B
        POP  PSW
        MOV  B,A
        CALL CPYB
sm4:    LXI  D,FCBQ
        MVI  C,18
        JMP  sm3
sm5:    LHLD MMAP               ; все - есть?
        LDA  MNB
        MOV  B,A
sm7:    MOV  A,M
        ORA  A
        RZ
        INX  H
        DCR  B
        JNZ  sm7
        MVI  A,1
        RET

; B записей: HL - память, DE - первая запись; SWFN: 33 - читать, 34 -
; писать.
SWDIO:  XRA  A                  ; адреса дорожки ещё нет
        STA  KVAL
sdl:    PUSH B
        PUSH D
        PUSH H
        MOV  A,E                ; сектор той же дорожки - адрес от прошлого
        ANI  7
        JZ   sdn
        LDA  KVAL
        ORA  A
        JZ   sdn
        LHLD KBASE
        LXI  D,-128
        DAD  D
        SHLD KBASE
        LHLD KCRC
        INX  H
        INX  H
        SHLD KCRC
        JMP  sdk
sdn:    CALL KDADR
        MVI  A,1
        STA  KVAL
sdk:    POP  H
        LDA  SWFN
        CPI  33
        JZ   sd1
        CALL KDWR
        JMP  sd2
sd1:    CALL KDRD
sd2:    POP  D
        INX  D
        POP  B
        DCR  B
        JNZ  sdl
        RET
KVAL:   .db  0

; Запись подкачки DE -> KPORT, KBASE (начало сектора), KCRC.
KDADR:  MOV  A,E                ; блок = KMAP[DE >> 3] - дорожка T (записи
        ANI  0F8h               ; до 511: D - 0 или 1, он - разряд 5)
        ORA  D
        RRC
        RRC
        RRC
        MOV  C,A
        MVI  B,0
        LHLD KMAP
        DAD  B
        MOV  A,M
        STA  KTRK
        MOV  A,E                ; сектор S-1 = DE & 7
        ANI  7
        STA  KSEC
        LDA  KTRK
        MOV  B,A
        MVI  A,0FBh
        SUB  B
        CPI  0F8h
        JNC  ka1
        SUI  10h
ka1:    RRC
        RRC
        RRC
        RRC
        MOV  H,A
        ANI  0Ch
        ORI  10h
        STA  KPORT
        MOV  A,H                ; верх дорожки - старший байт
        RRC
        RRC
        ORI  3
        INR  A
        MOV  H,A
        MVI  L,0
        LDA  KSEC               ; начало сектора = верх - (S-1)*80h - 80h
        INR  A
        MOV  B,A
        LXI  D,-128
ka2:    DAD  D
        DCR  B
        JNZ  ka2
        SHLD KBASE
        LDA  KTRK               ; сумма: F000h + T*16 + (S-1)*2
        MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        LDA  KSEC
        ADD  A
        MOV  E,A
        MVI  D,0F0h
        DAD  D
        SHLD KCRC
        RET

; Сектор -> 128 байт с HL (HL += 128).
KDRD:   DI
        XCHG
        LXI  H,0
        DAD  SP
        SHLD KSAVSP
        LHLD KBASE
        SPHL
        XCHG
        LDA  HOME               ; дом D: - вторая плата (порт 11h), C: -
        CPI  4                  ; первая (окно - долой, как у T-72)
        LDA  KPORT
        JZ   kr0
        OUT  10h
        JMP  kr00
kr0:    XRA  A
        OUT  10h
        LDA  KPORT
        OUT  11h
kr00:   MVI  B,16
kr1:    POP  D
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        POP  D
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        POP  D
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        POP  D
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        DCR  B
        JNZ  kr1
        JMP  kdend

; 128 байт с HL -> сектор и его сумма (HL += 128). Пока порт 10h переключён,
; обычным стеком не пользоваться: он - в квазидиске.
KDWR:   SHLD KSRC
        DI
        LXI  H,0
        DAD  SP
        SHLD KSAVSP
        LDA  HOME               ; окно долой: HL может быть в видеопамяти
        CPI  4
        MVI  A,0
        JNZ  kw0
        OUT  10h                ; дом D: - первая плата выключена, вторая
        LDA  KPORT              ; (порт 11h) - стеком
        OUT  11h
        JMP  kw00
kw0:    LDA  KPORT
        OUT  10h
kw00:   LHLD KBASE              ; данные - стеком с конца сектора, сумма -
        LXI  B,128              ; попутно
        DAD  B
        SPHL
        LHLD KSRC
        DAD  B                  ; HL - конец данных
        MVI  B,32
        XRA  A
kw2:    DCX  H
        MOV  D,M
        DCX  H
        MOV  E,M
        PUSH D
        ADD  D
        ADD  E
        DCX  H
        MOV  D,M
        DCX  H
        MOV  E,M
        PUSH D
        ADD  D
        ADD  E
        DCR  B
        JNZ  kw2
        STA  KSUM
        LHLD KCRC               ; сумма - в страницу 3
        INX  H
        INX  H
        SPHL
        LDA  HOME
        CPI  4
        MVI  A,1Ch
        JZ   kw3
        OUT  10h
        JMP  kw4
kw3:    OUT  11h
kw4:    LDA  KSUM
        MOV  D,A
        MOV  E,A
        PUSH D
        XRA  A                  ; вторая плата - выключить (у T-72 - всегда)
        OUT  11h
        MVI  A,WIN
        OUT  10h
        LHLD KSAVSP
        SPHL
        EI
        LHLD KSRC
        LXI  D,128
        DAD  D
        RET
kdend:  XCHG
        LHLD KSAVSP
        SPHL
        XCHG
        XRA  A
        OUT  11h
        MVI  A,WIN
        OUT  10h
        EI
        RET

; Экран (A000-DFFF под окном, 16 КБ) - в подкачку с записи DE и обратно.
; Прямо в квазидиск - одним заходом; через БДОС - по 1 КБ через WBUF.
; Записи 0-127 - экран системы, 128-255 - свой.
SCRSAVE:
        LDA  SWDIR
        ORA  A
        JZ   ssb
        LXI  H,0A000h
        MVI  B,128
        JMP  SWWR
ssb:    LXI  H,0A000h
ss1:    PUSH D
        PUSH H
        CALL OS_WOFF
        LXI  D,WBUF
        LXI  B,1024
        CALL MOVE
        CALL OS_WON
        POP  H
        POP  D
        PUSH H
        PUSH D
        LXI  H,WBUF
        MVI  B,8
        CALL SWWR
        POP  D
        POP  H
        CALL scnext
        JNZ  ss1
        RET
SCRREST:
        LDA  SWDIR
        ORA  A
        JZ   srb
        LXI  H,0A000h
        MVI  B,128
        JMP  SWRD
srb:    LXI  H,0A000h
sr1:    PUSH H
        PUSH D
        LXI  H,WBUF
        MVI  B,8
        CALL SWRD
        POP  D
        POP  H
        PUSH D
        PUSH H
        XCHG                    ; DE - куда (видеопамять)
        LXI  H,WBUF
        CALL OS_WOFF
        LXI  B,1024
        CALL MOVE
        CALL OS_WON
        POP  H
        POP  D
        CALL scnext
        JNZ  sr1
        RET
scnext: LXI  B,1024             ; следующий 1 КБ: HL += 400h, DE += 8; NZ - ещё
        DAD  B
        MOV  A,E
        ADI  8
        MOV  E,A
        MOV  A,H
        CPI  0E0h
        RET

; BC байт из HL в DE.
MOVE:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  MOVE
        RET

; Обнулить ФУБ по DE с 12-го байта, DE цел.
FCBCLR: LXI  H,12
        DAD  D
        MVI  B,24
fc1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  fc1
        RET

        INCLUDE dir.inc
        INCLUDE panel.inc
        INCLUDE cmdline.inc
        INCLUDE mouse.inc
        INCLUDE hd.inc

; ==== данные ====================================================================
FCBO:   .db  3,'FM      OVL'
        .ds  24
OVSIG:  .db  'FMOVL'
SVUSER: .db  0
CUROVL: .db  0                  ; накладка в окне (0 - никакой)
OVNEW:  .db  0
FCBS:   .db  3,'FM      SWP'
        .ds  24
SWOK:   .db  0
SWDIR:  .db  0                  ; 1 - обмен прямо с квазидиском
FCBQ:   .ds  36
KTRK:   .db  0
KSEC:   .db  0
KPORT:  .db  0
KBASE:  .dw  0
KCRC:   .dw  0
KSUM:   .db  0
KSAVSP: .dw  0
KSRC:   .dw  0
SWFN:   .db  0
SVSCRL: .db  0FFh
ACTIVE: .db  1                  ; активная панель: 0 - левая, 1 - правая (CO.PRM поставки)
PCOL:   .db  0
DLIST:  .dw  0
DDRV:   .db  0
DUSR:   .db  0
DSORTM: .db  0
DSHOW:  .db  0
PROW:   .db  0
MNOOS:  .db  'FM: нужна T-72 или RDS',13,10,'$'
MNOOVL: .db  'FM: нет своей FM.OVL',13,10,'$'
MNOD:   .db  'FM: нет диска D:',13,10,'$'
MARGS:  .db  'FM [C:|D:] [/N]',13,10,'$'
; шапка панели (45 байт с LBUF) не должна пересечь страницу: build.py сверяет
LBUF:   .ds  82

MEXIT:  .db  'Выйти в DOS? (Y/N)',0
; Подсказки как у NC: цифра - белая по чёрному, подпись - чёрная по голубому
; постоянной ширины, между ними - чёрный пробел. 1 - дальше чёрное (R_MSG),
; 2 - голубое (R_BAR); знаки 1 и 2 места на экране не занимают.
BAR1:
        .db  1,'1',2
        .db  'Помощь'
        .db  1,' 2',2
        .db  'Меню  '
        .db  1,' 3',2
        .db  'Просм.'
        .db  1,' 4',2
        .db  'Правка'
        .db  1,' 5',2
        .db  'Копия '
        .db  1,' 6',2
        .db  'Имя   '
        .db  1,' 7',2
        .db  'Диск  '
        .db  1,' 8',2
        .db  'Убрать'
        .db  1,' 9',2
BARHF:                          ; без НЖМД - пустая (hboot)
        .db  'Поиск '
        .db  1,' 0',2
        .db  'Экран '
        .db  0
BAR2:
        .db  1,'1',2
        .db  '40/60 '
        .db  1,' 2',2
        .db  'Атриб.'
        .db  1,' 3',2
        .db  'Файл  '
        .db  1,' 4',2
        .db  'Medit '
        .db  1,' 5',2
BARDC:                          ; без НГМД и НЖМД - пустая (hboot)
        .db  'КДиск '
        .db  1,' 6',2
        .db  'КсЗИ  '
        .db  1,' 7',2
        .db  'Настр.'
        .db  1,' 8',2
        .db  'Восст.'
        .db  1,' 9',2
        .db  'Текст '
        .db  1,' 0',2
        .db  'Выход '
        .db  0

CORE_END:
OVDIR   EQU  VVARS              ; каталог FM.OVL, 128 байт: в ядре места нет
OVBLK   EQU  VVARS+112          ; карта блоков FM.OVL, до 64 (поверх пустого хвоста OVDIR)
MMAP    EQU  VVARS+184          ; MAPF: карта
MNB     EQU  VVARS+186          ; MAPF: блоков
KMAP    EQU  VVARS+187          ; карта для KDADR: SWBLK или OVBLK
OVDIRF  EQU  VVARS+189          ; 1 - FM.OVL читается прямо с квазидиска
SWBLK   EQU  VVARS+190          ; блоки FM.SWP, SWNB (до VVARS+232)
        END
