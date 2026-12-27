; Накладка M_HDD: дискеты НЖМД - «..» (список, номер набором),
; «9» (поиск файла, ovfind.inc), пусковое восстановление выбора. Как доработка CO этого проекта
; (co-src/hdlist.asm, hdcmd.asm, hdprobe.asm; docs/co-hdd-list.md).
;
; Список - в поле активной панели (строки 2..21), по строке на дискету:
; номер (4 16-ричных), метка (24 знака, длиннее - «...»), файлов (3), занято
; (3 и «K»). Строка 0 - «0000 Дисковод». Страница - 20 строк. ↑↓ - курсор
; (за край - соседняя страница), ← → - страница, влево-вверх - в начало,
; ВК - назначить на диск панели, «1» - метка, «2» - привод, ТАБ - соседняя
; панель, АР2 - назад. Винчестер -
; портами (hd.inc ядра), назначение - драйвером ОС (OS_HDS).

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  hlist              ; 0 - список («..»)
        JMP  hlist              ; 1 - (был ввод номера, теперь - в списке)
        JMP  hboot              ; 2 - старт
        JMP  hfind              ; 3 - «9» поиск файла
        JMP  hmset              ; 4 - «@HDD» меню пользователя

ROWD    EQU  23
        INCLUDE ovui.inc
        INCLUDE ovin.inc

ROWBUF  EQU  WBUF               ; 20 строк по 40
DIRBUF  EQU  WBUF+800h          ; каталог дискеты, 4 КБ
FBUF    EQU  WBUF+1800h         ; находки поиска по 16 байт, до A000h
FMAX    EQU  380                ; до HITST
NROWS   EQU  20

; ---- старт: НЖМД нет - подпись «9» (поиск) пустая; есть - выбранные в FM
; дискеты - обратно на A: и B: (CO hdinit0, каждый старт).
; Подписи, которым нужно устройство: без дисководов и дискет
; НЖМД (A:, B:) - СС+5 (копия дискеты) пустая, без НЖМД - «9» (поиск на нём).
hboot:  CALL rdtins
        CALL swrds
        CALL tdpat
        CALL hvfget
        LDA  SCKIND
        CPI  2
        CZ   SC_EXT             ; типы FM.EXT - для цвета файлов
        CALL hwprb
        LDA  DRVAB
        CPI  'Y'
        LXI  D,BARDC
        CNZ  hbsp
        MVI  E,0
        CALL OS_HDG
        JNC  hb3
        LXI  D,BARHF
hbsp:   LXI  H,tblank
        MVI  B,6
; B байт HL -> DE.
hb0:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  hb0
        RET
; Дискета на диске (E) - не та, что помнит FM (HL): вернуть свою, только если
; эту поставила система на старте (A: 0001; B: 0005 у T-72, 0000) или «@HDD»
; меню на время (HDTA/HDTB). Иначе её выбрал человек («9 A:100») - запомнить.
hb3:    LHLD HDTA
        SHLD hbtmp
        LHLD HDNA
        LXI  B,2*256+2
        MVI  E,0
        CALL hb2
        SHLD HDNA
        LHLD HDTB
        SHLD hbtmp
        LHLD HDNB
        LXI  B,1*256+1
        LDA  OSKIND
        DCR  A
        JNZ  hb4
        MVI  C,6
hb4:    MVI  E,1
        CALL hb2
        SHLD HDNB
        LXI  H,0
        SHLD HDTA
        SHLD HDTB
        RET
; HL - помнит FM, B, C - ставит система (всё - номер + 1). HL - что запомнить.
hb2:    MOV  A,H
        ORA  L
        RZ
        PUSH H
        PUSH B
        PUSH D
        CALL OS_HDG
        POP  D
        POP  B
        INX  H                  ; HL - что там сейчас
        MOV  A,H
        ORA  A
        JNZ  hb5
        MOV  A,L
        CMP  B
        JZ   hb6
        CMP  C
        JZ   hb6
hb5:    LDA  hbtmp
        CMP  L
        JNZ  hb7
        LDA  hbtmp+1
        CMP  H
        JZ   hb6
hb7:    POP  B                  ; выбор человека
        RET
hb6:    POP  H
        PUSH H
        DCX  H
        CALL OS_HDS
        POP  H
        RET
hbtmp:  .dw  0
        INCLUDE rdstrap.inc
; FM.SWP лежит в блоках RDS (rdsblk.inc). Под T-72 там может быть только его
; начало - 16 блоков снимка экрана; иначе - сделать заново: сперва кусок в этих
; блоках, остальное допишет SWINIT. Под RDS там её резидент - файл переносим.
; Состояние и история уже прочитаны - записать в новый. Под RDS стирание
; снимает в карте БДОС и блоки RDS.SYS, поэтому C: войти заново: ф. 37 и забыть
; текущий диск (A345h, адрес - только у проверенной RDS, как в rdstrap.inc);
; ф. 13 нельзя - она читает A:.
swrds:  LDA  FCBS
        CPI  3
        RNZ
        LXI  H,SWBLK
        MVI  B,SWNB
        LDA  OSKIND
        DCR  A
        JNZ  swr1
        LXI  H,SWBLK+16
        MVI  B,SWNB-16
swr1:   MOV  A,M
        SUI  RDSB1
        CPI  RDSBN
        JC   swr2
        INX  H
        DCR  B
        JNZ  swr1
        RET
swr2:   CALL USER0
        LXI  D,FCBS
        CALL FCBCLR
        MVI  C,19
        CALL BDOS
        LDA  OSKIND
        DCR  A
        LXI  H,FCBS
        CZ   stub
        CALL USERBK
        LDA  OSKIND
        DCR  A
        JNZ  swr4
        CALL SWINIT
        JMP  swr5
swr4:   MVI  C,25
        CALL BDOS
        PUSH PSW
        LXI  D,4
        MVI  C,37
        CALL BDOS
        DI
        MVI  A,20h
        OUT  10h
        LHLD 0B5B2h
        LXI  D,-02FEh
        DAD  D
        MOV  A,H
        ORA  L
        JNZ  swr3
        DCR  A
        STA  0A345h
swr3:   MVI  A,WIN
        OUT  10h
        EI
        MVI  E,2
        MVI  C,14
        CALL BDOS
        CALL SWINIT
        POP  PSW
        MOV  E,A
        MVI  C,14
        CALL BDOS
swr5:   LXI  H,STBUF
        LXI  D,STREC
        MVI  B,1
        CALL SWWR
        LXI  H,HIST             ; HIST - в окне КД, подкачка - ниже A000
        LXI  D,WBUF
        LXI  B,1024
        CALL MOVE
        LXI  H,WBUF
        LXI  D,HREC
        MVI  B,8
        JMP  SWWR
        INCLUDE rdsblk.inc
; T-72 на пустом дисководе спрашивает сама, внутри драйвера (« ошибка диска.»,
; ф. 9 и 1, _E200h.asm LeE852): вывод идёт под номером ф. 9, и TERR его
; пропускает. Перед вопросом печатаем ВК прямо через F809 - номер функции ещё
; дисковый, TERR её кончает. Место - за счёт ответа: «N» - сброс, прочее -
; повтор (было: прочее - спросить снова). Без FM вопрос прежний, поэтому
; заплатка остаётся в T-72 до её перезагрузки; новый запуск FM её узнаёт.
; TE3 в TERR - конец L_IFHD: буфер сектора забыть. Иначе T-72 держит
; несписанный сектор после отказа, каждый следующий обмен снова кончается
; отказом, а на смененную дискету сектор ложится чужими данными.
tdpat:  LDA  OSKIND
        DCR  A
        RNZ
; FM запустили из FM: на горячем старте ПКК - возврат прежнего (T_RUN, JMP
; DF63), и выход попадал бы снова в FM. Снять, как код возврата RETCODE (у RDS
; свой CCP снимает OS_UNRG). После обычной программы он снят уже сам.
        LHLD 0DA32h
        LXI  D,-0DF63h
        DAD  D
        MOV  A,H
        ORA  L
        JNZ  tdpr
        LXI  H,0E176h
        SHLD 0DA32h
        MVI  A,31h
        STA  0DA31h
tdpr:
        LHLD 0E204h             ; L_IFHD: LDA, ORA A, CNZ, затем MVI A,E2h
        LXI  D,7
        DAD  D
        MOV  A,M
        CPI  3Eh
        JNZ  tdp0
        INX  H
        MOV  A,M
        DCX  H
        CPI  0E2h
        JNZ  tdp0
        SHLD TE3OP
tdp0:   LXI  H,0E700h           ; уже исправленный по tdsig не найдётся
tdp1:   PUSH H
        LXI  D,tdsig
        MVI  B,18
tdp2:   LDAX D
        ORA  A
        JZ   tdp3
        CMP  M
        JNZ  tdp4
tdp3:   INX  H
        INX  D
        DCR  B
        JNZ  tdp2
        LXI  D,9                ; +27: адрес повтора - в последний JMP (+30)
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        INX  H
        MOV  M,E
        INX  H
        MOV  M,D
        POP  H
        PUSH H
        LXI  D,23
        DAD  D
        XCHG                    ; DE - +23, HL - +28
        LXI  H,5
        DAD  D
        MVI  B,23               ; байты +1..+23 - на 5 дальше
tdp5:   LDAX D
        MOV  M,A
        DCX  D
        DCX  H
        DCR  B
        JNZ  tdp5
        POP  D
        INX  D
        LXI  H,tdpe
        MVI  B,5
        JMP  hb0
tdp4:   POP  H
        INX  H
        MOV  A,H
        CPI  0EFh
        JC   tdp1
        RET
tdsig:  .db  0C5h,11h,0,0,0CDh,0,0,11h,0,0,0CDh,0,0,0Eh,1,0CDh,5,0
tdpe:   MVI  C,0Dh
        CALL 0F809h

; Проба оборудования (CO hdprobe.asm). Второй квазидиск: BIOS «выбрать диск»
; с номером 3 возвращает 0, если его нет; выбор потом вернуть - на текущий
; диск БДОС (вызов меняет диск за спиной БДОС, поэтому только на старте). Дисководы:
; у T-72 таблица ImproverX (FFC9 - дисков 3..4, FFD0 - верх памяти BCh с
; флоповодами, C0h без, FFCD - адрес записи дискеты НЖМД в области ОС); нет
; ни флоповодов, ни дискет НЖМД - A: и B: нет. У RDS таблицы нет - есть.
; Панель на диске, которого нет, - на C: (CO PDTAB).
hwprb:  LHLD 0001h              ; BIOS + 18h - SELDSK
        LXI  D,18h
        DAD  D
        SHLD hbsel+1
        MVI  C,3
        MVI  E,0                ; впервые
        CALL hbsel
        MOV  A,H
        ORA  L
        MVI  A,'N'
        JZ   hw1
        MVI  A,'Y'
hw1:    STA  DRVD
        MVI  C,25               ; вернуть выбор на текущий диск БДОС (не 0004:
        CALL BDOS               ; у RDS после своего CCP БДОС стоит на C:, а в
        MOV  C,A                ; 0004 - диск панели; тогда чтение C: шло с A:)
        MVI  E,1
        CALL hbsel
        MVI  A,'Y'
        STA  DRVAB
        LDA  OSKIND
        CPI  1
        JNZ  hw3
        LDA  0FFC9h
        CPI  3
        JC   hw3
        CPI  5
        JNC  hw3
        LDA  0FFCDh
        CPI  0E0h
        JC   hw3
        LDA  0FFD0h
        CPI  0BCh
        JZ   hw3
        CPI  0C0h
        JNZ  hw3
        LHLD 0FFCAh
        MOV  A,H
        ORA  L
        JNZ  hw3
        MVI  A,'N'
        STA  DRVAB
hw3:    LDA  OSKIND             ; T-72: C:FM.COM системным ставила сборка 0c2279c
        DCR  A                  ; (возврат к пользователю 0 теперь делает код
        JNZ  hw3a               ; возврата) - признак снять, если стоит
        CALL USER0
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        LXI  D,fmsys
        MVI  C,17
        CALL BDOS
        CPI  4
        JNC  hw3b
        RRC                     ; запись каталога: 80h + 32 * A, t2 - +10
        RRC
        RRC
        ADI  80h+10
        MOV  L,A
        MVI  H,0
        MOV  A,M
        ORA  A
        JP   hw3b
        LXI  D,fmsys
        MVI  C,30
        CALL BDOS
hw3b:   CALL USERBK
hw3a:   XRA  A
        CALL hw4
        MVI  A,1
hw4:    CALL PANPTR             ; HL - P_DRV панели
        MOV  A,M
        CPI  2
        RZ
        JC   hw5
        LDA  DRVD
        JMP  hw6
hw5:    LDA  DRVAB
hw6:    CPI  'Y'
        RZ
        MVI  M,2
        RET
hbsel:  JMP  0
fmsys:  .db  3,'FM      COM'
        .ds  24


; Диск активной панели -> hdisk; HL - дискета на нём, hmax - сколько.
; CY - не A:/B: или НЖМД нет.
hprep:  LDA  ACTIVE
        STA  DPAN
        CALL PCOL0
        MVI  E,P_DRV
        CALL PGET
        CPI  2
        CMC
        RC
        STA  hdisk
        MOV  E,A
        CALL OS_HDG
        RC
        XCHG
        SHLD hmax
        XCHG
        PUSH H
        CALL hgmax
        POP  H
        ORA  A
        RET
; Сколько дискет - из заголовка винчестера (слово 84h), как у CO: номера
; до FFFFh; у T-72 в FFCA - только младший байт (324 дискеты она видит как
; 68). Не прочитался - число от ОС (уже в hmax).
hgmax:  LXI  H,0
        SHLD HLBA
        XRA  A
        STA  HLBA+2
        LXI  H,HDBUF
        CALL HDRD
        RNZ
        LHLD HDBUF+84h
        MOV  A,H
        ORA  L
        RZ
        SHLD hmax
        RET

; Дискета hwn висит на другой букве: ОС сняла бы её оттуда в 0000 (T-72
; «9» системы), а дисковода может не быть. Обмен (решение владельца 2026-12-19):
; другой букве - прежняя дискета hdisk; там был дисковод - 0001 (hwn = 1 -
; 0000). Соседняя панель на этой букве - перечитать. 0000 на обеих буквах -
; разные дисководы, не конфликт.
hswap:  LHLD hwn
        MOV  A,H
        ORA  L
        RZ
        LDA  hdisk
        MOV  E,A
        CALL OS_HDG
        RC                      ; НЖМД нет
        SHLD hwprv
        LDA  hdisk
        XRI  1
        MOV  E,A
        CALL OS_HDG
        RC
        XCHG
        LHLD hwn
        MOV  A,L
        CMP  E
        RNZ
        MOV  A,H
        CMP  D
        RNZ
        LHLD hwprv
        MOV  A,H
        ORA  L
        JNZ  hsw1
        LHLD hwn
        DCX  H
        MOV  A,H
        ORA  L
        LXI  H,1
        JNZ  hsw1
        LXI  H,0
hsw1:    PUSH H
        LDA  hdisk
        XRI  1
        MOV  E,A
        CALL OS_HDS
        POP  H
        INX  H                  ; в памяти FM - номер + 1
        LDA  hdisk
        ORA  A
        JZ   hsw2
        SHLD HDNA
        JMP  hsw3
hsw2:    SHLD HDNB
hsw3:   LDA  hquiet
        ORA  A
        RNZ
        LDA  ACTIVE
        XRI  1
        STA  DPAN
        CALL PANPTR
        LDA  hdisk
        XRI  1
        CMP  M                  ; P_DRV - первый байт
        RNZ
        LDA  ACTIVE
        XRI  1
        PUSH PSW
        CALL DIRLOAD
        POP  PSW
        JMP  DRAWPAN
hwn:    .dw  0
hwprv:  .dw  0

; «@HDD A:0012» (ovmenu): дискету MHARG - на диск, без панелей: за ней запуск
; программы, а чтение каталога заняло бы WBUF, где файл меню.
hmset:  MVI  A,1
        STA  hquiet
        LDA  MHARG
        STA  hdisk
        LHLD MHARG+1
        JMP  hset
hquiet: .db  0
; Назначить дискету HL на hdisk, запомнить (HDNA/HDNB = номер + 1),
; перечитать панель.
hset:   SHLD hwn             ; дискета HL уже на другой букве - обмен
        CALL hswap
        LHLD hwn
        PUSH H
        LDA  hdisk
        MOV  E,A
        CALL OS_HDS
        POP  H
        INX  H
        LDA  hdisk              ; та же дискета на другом диске ОС снята
        ORA  A                  ; (там дисковод, номер 0) - и в памяти FM
        JNZ  hs1
        SHLD HDNA
        LXI  D,HDNB
        JMP  hs2
hs1:    SHLD HDNB
        LXI  D,HDNA
hs2:    LDAX D
        CMP  L
        JNZ  hs3
        INX  D
        LDAX D
        DCX  D
        CMP  H
        JNZ  hs3
        MVI  A,1
        STAX D
        INX  D
        XRA  A
        STAX D
hs3:    LDA  hquiet
        ORA  A
        RNZ
        LDA  ACTIVE             ; сразу - пустая панель: выбор виден до
        STA  DPAN               ; чтения каталога. Шапка и метка в рамке -
        CALL PANPTR             ; потом: метка - тоже чтение НЖМД, и рамку
        LXI  D,P_N              ; DRAWPAN всё равно перерисует (мигнула бы)
        DAD  D
        MVI  M,0
        CALL DRAWROWS
        CALL SC_SHOW
        LDA  ACTIVE             ; как «7-Диск» (CO 28AE): только активная
        PUSH PSW
        CALL DIRLOAD
        POP  PSW
        PUSH PSW
        CALL DRAWPAN
        POP  PSW
        STA  DPAN
        MVI  A,1
        CALL HILITE
        LDA  ACTIVE             ; шапка соседней: ПС консоли T-72 мог её задеть
        XRI  1
        STA  DPAN
        CALL DRAWHD1
        CALL DRAWBAR
        CALL oclr
        JMP  SC_SHOW

; ---- УС+СС+7: номер вручную (CO hdask) ---------------------------------------
; ---- номер дискеты набором в списке --------------------------------------------
; «3» начинает номер в строке 23, дальше в него идут все 16-ричные цифры. Первая
; цифра, которая не команда списка (4, 6, A-F), начинает его и без «3»
; (hnn - цифр в номере + 1, 0 - набора нет). Курсор за набором не ходит: ВК
; сразу ставит дискету на диск (затея владельца - быстро на знакомый номер),
; ЗБ стирает цифру, АР2 и прочие клавиши бросают набор. A - клавиша; CY -
; клавиша забрана, иначе A цела.
hnum:   MOV  B,A
        LDA  hmode
        ORA  A
        JNZ  hnx
        LDA  hnn
        ORA  A
        JNZ  hn1
        MOV  A,B
        CPI  '3'
        JNZ  hn0
        MVI  A,1
        STA  hnn
        JMP  hnd
hn0:    CALL hcmdk              ; цифра-команда списка - не в номер
        JZ   hnx
        CALL hhex
        JNC  hnadd
hnx:    MOV  A,B
        ORA  A                  ; NC
        RET
hn1:    MOV  A,B
        CPI  0Dh
        JZ   hngo
        CPI  7Fh
        JZ   hnbs
        CPI  5Fh                ; ЗБ под T-72 с СС
        JZ   hnbs
        CPI  1Bh
        JZ   hnc
        CALL hhex
        JNC  hnadd
        CALL hnclr              ; прочее - набор долой, клавиша - дальше
        JMP  hnx
hnc:    CALL hnclr
        STC
        RET
hnadd:  MOV  C,A
        LDA  hnn
        ORA  A
        JNZ  hna1
        INR  A
hna1:   CPI  5
        CMC
        RC                      ; пятая - мимо
        INR  A
        STA  hnn
        LHLD hnv
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        MOV  A,L
        ORA  C
        MOV  L,A
        SHLD hnv
        JMP  hnd
hnbs:   LXI  H,hnn
        DCR  M
        JZ   hnc
        LHLD hnv
        MVI  B,4
hnb1:   MOV  A,H
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        DCR  B
        JNZ  hnb1
        SHLD hnv
hnd:    CALL oclr               ; строка: «Номер дискеты - 01A»
        LXI  H,tnum
        CALL oputs
        LDA  hnn
        DCR  A
        STC
        RZ                      ; цифр ещё нет
        MOV  C,A                ; цифры - с младшей тетрады набора вверх
        LHLD hnv
hnd1:   CPI  4
        JNC  hnd2
        DAD  H                  ; выровнять набор к старшим разрядам
        DAD  H
        DAD  H
        DAD  H
        INR  A
        JMP  hnd1
hnd2:   MOV  A,H
        RRC
        RRC
        RRC
        RRC
        ANI  0Fh
        ADI  '0'
        CPI  '9'+1
        JC   hnd3
        ADI  7
hnd3:   PUSH B
        PUSH H
        CALL oputc
        POP  H
        POP  B
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        DCR  C
        JNZ  hnd2
        STC
        RET
hngo:   LDA  hnn
        DCR  A
        JZ   hnc                ; номера нет
        LHLD hnv                ; больше, чем дискет, - мимо (ОС ответила бы
        XCHG                    ; «Неверное имя» консолью поверх экрана)
        LHLD hmax
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JC   hnc
        PUSH D
        CALL hnclr
        POP  H
        POP  B                  ; мимо hloop
        JMP  hset
hnclr:  XRA  A
        STA  hnn
        MOV  H,A
        MOV  L,A
        SHLD hnv
        JMP  oclr
; A - 16-ричная цифра знаком: A - её значение, NC; иначе CY.
hhex:   SUI  '0'
        RC
        CPI  10
        CMC
        RNC
        SUI  'A'-'0'
        RC
        CPI  6
        CMC
        RC
        ADI  10
        RET
hnn:    .db  0
hnv:    .dw  0
tnum:   .db  ' Номер дискеты - ',0

; ---- СС+7: список ------------------------------------------------------------
hlist:  CALL hprep
        RC
hlgo:   XRA  A
        STA  hmode
        PUSH H
        CALL CURHIDE
        POP  H
        PUSH H                  ; открыться на назначенной: страница и строка
        XCHG
        LHLD hmax
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        POP  H
        JNC  hl1
        LXI  H,0                ; больше, чем есть, - с начала
hl1:    LXI  D,0                ; база страницы
hl2:    MOV  A,L
        SUI  NROWS
        MOV  C,A
        MOV  A,H
        SBI  0
        JC   hl3
        MOV  H,A
        MOV  L,C
        PUSH H
        LXI  H,NROWS
        DAD  D
        XCHG
        POP  H
        JMP  hl2
hl3:    MOV  A,L
        INR  A
        XCHG
        CALL hpage
        CALL hvset              ; «2» - если на шине есть канал ComboLite
        CALL hbar
hloop:  CALL SC_SHOW
        CALL hfillk             ; дочитать строки, пока клавиш нет
        CPI  0FFh
        JNZ  hl5
        MVI  A,3
        CALL GETKM
hl5:    MOV  B,A                ; сообщение в строке 23 - долой первой же
        LDA  hnn                ; клавишей, сама клавиша - как обычно (кроме
        ORA  A                  ; набора номера: его строку рисует hnum)
        JNZ  hl5c
        LDA  MSG23
        ORA  A
        JZ   hl5c
        PUSH B
        CALL oclr
        POP  B
hl5c:   MOV  A,B
hl5a:   CALL hnum               ; набор номера - забрал клавишу
        JC   hloop
hlk:    MOV  B,A                ; у находок - свои: отметка, «5», «8»
        LDA  hmode
        ORA  A
        MOV  A,B
        JNZ  hfkey
hlk1:   CPI  0FEh
        JZ   hmclk
        CPI  19h
        JZ   hup
        CPI  1Ah
        JZ   hdn
        CPI  08h
        JZ   hleft
        CPI  18h
        JZ   hdng
        CPI  0Ch
        JZ   hhome
        CPI  0Dh
        JZ   hsel
        CPI  '0'
        JZ   hexit
        CPI  '1'
        JZ   hlabel
        CPI  '2'
        JZ   hmount
        CPI  '5'
        JZ   hcopy
        CPI  '9'
        JZ   hsrch
        CPI  '8'
        JZ   hclear
        CPI  '7'
        JZ   hnew
        CPI  09h
        JZ   htab
        CPI  1Bh
        JNZ  hloop
hquit:  CALL oclr
        LXI  H,hrel             ; дискету на букве переписали - каталоги
        MOV  A,M                ; обеих панелей заново
        ORA  A
        JZ   hqr1
        MVI  M,0
        LDA  ACTIVE
        XRI  1
        PUSH PSW
        CALL DIRLOAD
        POP  PSW
        PUSH PSW
        CALL DRAWPAN
        POP  PSW
        STA  DPAN
        CALL DRAWHD1
        LDA  ACTIVE
        CALL DIRLOAD
hqr1:   LDA  ACTIVE             ; АР2: панель как была (CO 2DC3)
        PUSH PSW
        CALL DRAWPAN
        POP  PSW
        STA  DPAN
        MVI  A,1
        CALL HILITE
        CALL DRAWBAR
        JMP  SC_SHOW
; ТАБ (и щелчок по соседней панели): список - долой, как АР2, и на соседнюю
; панель, как ТАБ над панелями (ядро ktab).
htab:   CALL hquit
        LDA  ACTIVE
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
        JMP  SC_SHOW

; Щелчок левой по строке: курсор - на неё; по той же строке ещё раз, пока
; окно двойного щелчка открыто, - ВК (как программа в панели файлов).
hmclk:  LXI  H,MSHIT
        MOV  A,M
        ORA  A
        JZ   hloop              ; «Ч» с клавиатуры
        MVI  M,0
        LHLD MSCELL             ; L - колонка, H - строка
        MOV  A,H
        CPI  24
        JNZ  hmc0
        CALL MSBAR              ; подпись внизу - её клавиша; номер мышью
        CPI  '3'                ; начинает только «3»
        JZ   hl5a
        JMP  hlk
hmc0:   LDA  PCOL
        MOV  B,A
        MOV  A,L
        SUB  B
        JC   hmoth
        CPI  40
        JNC  hmoth
        MOV  A,H
        SUI  2
        CPI  NROWS
        JNC  hloop
        INR  A
        MOV  B,A                ; строка страницы, 1..NROWS
        CALL hnrows
        CMP  B
        JC   hloop              ; ниже последней дискеты
        LDA  MSDBL              ; окно открыто и щелчок по курсору - ВК
        ORA  A
        JZ   hmc1
        LDA  hcur
        CMP  B
        JZ   hsel
        JMP  hmc1               ; по другой (или окна нет) - курсор туда,
; «0»: выйти из FM, как СС+0; «нет» - список на месте.
hexit:  CALL KEXASK
        CALL DRAWCMD            ; oclr чистит с колонки 3, вопрос - с 1
        JMP  hloop
hmoth:  MOV  A,H                ; мимо списка: по соседней панели - ТАБ
        DCR  A
        CPI  22
        JC   htab
        JMP  hloop
hmc1:   MVI  A,MDBLN            ; окно - открыть (hmv на ту же - ничего)
        STA  MSDBL
        MOV  A,B
        CALL hmv
        JMP  hloop

hup:    LDA  hcur
        DCR  A
        JZ   hupg
        CALL hmv
        JMP  hloop
hupg:   CALL hpgbck
        JC   hloop
        MVI  A,NROWS
        CALL hpage
        JMP  hloop
hdn:    CALL hnrows
        LXI  H,hcur
        CMP  M
        JZ   hdng
        MOV  A,M
        INR  A
        CALL hmv
        JMP  hloop
hdng:   CALL hpgfwd
        JC   hloop
        MVI  A,1
        CALL hpage
        JMP  hloop
hleft:  CALL hpgbck
        JC   hloop
        MVI  A,1
        CALL hpage
        JMP  hloop
hhome:  LHLD hbase
        MOV  A,H
        ORA  L
        JNZ  hhm1
        MVI  A,1
        CALL hmv
        JMP  hloop
hhm1:   LXI  H,0
        MVI  A,1
        CALL hpage
        JMP  hloop

hsel:   CALL hnrows
        LXI  H,hcur
        CMP  M
        JC   hloop              ; за последней - нечего
        LDA  hmode
        ORA  A
        JNZ  hfsel
        CALL hcurno
        JMP  hset

; Страница назад/вперёд: HL - новая база, CY - некуда.
hpgbck: LHLD hbase
        MOV  A,H
        ORA  A
        JNZ  hpb1
        MOV  A,L
        CPI  NROWS
        RC
hpb1:   LXI  D,-NROWS
        DAD  D
        ORA  A
        RET
hpgfwd: LHLD hbase
        LXI  D,NROWS
        DAD  D
        XCHG
        LHLD hmax
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        XCHG
        RET

; Занятых строк на странице: min(20, hmax - hbase + 1).
hnrows: LHLD hbase
        XCHG
        LHLD hmax
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        INX  H
        MOV  A,H
        ORA  A
        MVI  A,NROWS
        RNZ
        MOV  A,L
        CPI  NROWS+1
        RC
        MVI  A,NROWS
        RET

; HL - номер дискеты под курсором.
hcurno: LDA  hcur
        DCR  A
hrowno: MOV  E,A                ; A - строка страницы
        MVI  D,0
        LHLD hbase
        DAD  D
        RET

; Страница с базой HL, курсор - на строку A. Списку дискет строки сначала
; - одни номера (метка и каталог - 9 секторов на дискету, страница - 171,
; на Векторе с платой 1,7 с), остальное дочитывает hfillk между клавишами в
; два прохода: сперва метки всех строк (19 секторов, 0,2 с), потом каталоги
; - файлы и занятое. Находкам поиска читать нечего - строки сразу целиком.
hpage:  STA  hcur
        SHLD hbase
        LDA  hmode
        ORA  A
        MVI  A,2*NROWS
        JNZ  hpg0
        XRA  A
hpg0:   STA  hfill
        MVI  A,0
hpg1:   STA  hrow
        CALL hmkrow
        LDA  hrow
        INR  A
        CPI  NROWS
        JC   hpg1
; Вся страница: верхняя рамка - без надписи (номер и метка той дискеты, что
; стоит сейчас, только сбивают - CO lframe), строки. Поле не чистим: строка
; - все 38 колонок.
        MVI  B,B_TL
        MVI  C,B_H
        MVI  D,B_TR
        CALL MKLINE
        LDA  PCOL
        MOV  E,A
        MVI  D,1
        LXI  H,LBUF
        MVI  A,R_FRAME
        CALL SC_PUTS
        XRA  A
hpg2:   STA  hrow
        MVI  B,R_NORM
        CALL hdrow
        LDA  hrow
        INR  A
        CPI  NROWS
        JC   hpg2
        JMP  hhi

; Дочитать строки страницы по одной, пока нет клавиши: hfill 0..NROWS-1 -
; метка строки hfill, NROWS..2*NROWS-1 - каталог строки hfill-NROWS. A -
; клавиша, FFh - дочитано всё.
; Без файлов и занятого (HDLST) - только первый проход.
hfillk: LDA  HDLST
        ORA  A
        MVI  B,2*NROWS
        JZ   hfk
        MVI  B,NROWS
hfk:    LDA  hfill
        CMP  B
        MVI  A,0FFh
        RNC
        CALL OS_KEY
        CPI  0FFh
        RNZ
        MVI  A,3                ; и мышь: колесо и кнопки - как в GETKEY,
        CALL MPMODE             ; иначе курсор стоял, пока всё не дочитано
        CALL MPOLL
        CPI  0FFh
        RNZ
        LDA  hfill
        MOV  B,A
        INR  A
        STA  hfill              ; hmkrow смотрит, что уже дочитано
        MOV  A,B                ; рисуется только дочитанное: метка - с
        MVI  C,5                ; колонки 5, каталог - с 30 (файлы, занято);
        CPI  NROWS              ; номер и метку не трогаем - не мигают
        JC   hfk0
        SUI  NROWS
        MVI  C,30
hfk0:   STA  hrow
        MOV  A,C
        STA  hdco
        CALL hmkrow
        LDA  hcur               ; ролью курсора, если он на ней
        DCR  A
        MOV  B,A
        LDA  hrow
        CMP  B
        MVI  B,R_NORM
        JNZ  hfk1
        MVI  B,R_CURS
hfk1:   LDA  hdco
        CALL hdrowc
        CALL SC_SHOW
        JMP  hfillk

; Строка hrow - ролью B; hdrowc - с колонки A строки.
hdrow:  XRA  A
hdrowc: STA  hdco
        LDA  hrow
        CALL hraddr
        LDA  hdco
        MOV  E,A
        MVI  D,0
        DAD  D
        LDA  hrow
        ADI  2
        MOV  D,A
        LDA  PCOL
        INR  A
        ADD  E
        MOV  E,A
        MOV  A,B
        JMP  SC_PUTS
hdco:   .db  0
; Курсор - на строку A (с 1). Строка списка шире клетки файла, обе за одно
; ожидание луча не успеть: новая - сразу за лучом, потом старая - за ним же
; (кадр между ними - с двумя курсорами, без рваных строк).
hmv:    LXI  H,hcur
        MOV  B,M                ; B - старая, C - новая
        CMP  B                  ; та же - не трогать (иначе мигнёт и
        RZ                      ; погаснет: hplain после hhi)
        MOV  C,A
        MOV  M,A
        PUSH B
        INR  A                  ; строка экрана = курсор + 1
        MOV  D,A
        CALL RSYNC
        CALL hhi
        POP  B
        PUSH B
        MOV  A,B
        STA  hcur
        INR  A
        MOV  D,A
        CALL RSYNC
        CALL hplain
        POP  B
        MOV  A,C
        STA  hcur
        RET
hplain: LDA  hcur
        DCR  A
        STA  hrow
        MVI  B,R_NORM
        JMP  hdrow
hhi:    LDA  hcur
        DCR  A
        STA  hrow
        MVI  B,R_CURS
        JMP  hdrow

; HL -> строка A в ROWBUF (по 40).
hraddr: MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        PUSH H
        DAD  H
        DAD  H
        POP  D
        DAD  D
        LXI  D,ROWBUF
        DAD  D
        RET

; Собрать строку hrow: пробелы; номер; для 0 - «Дисковод»; для дискеты -
; метка, файлы, занято; дальше последней - пусто.
hmkrow: LDA  hrow
        CALL hraddr
        PUSH H
        MVI  B,38
hmk1:   MVI  M,' '
        INX  H
        DCR  B
        JNZ  hmk1
        MVI  M,0
        POP  H                  ; разделители колонок, как у панелей файлов,
        PUSH H                  ; и на пустых строках: список - номер│метка│
        LXI  D,4                ; файлы│занято (4, 29, 33), находки -
        DAD  D                  ; номер│имя│метка (4, 17)
        MVI  M,B_VS
        LDA  hmode
        ORA  A
        LXI  D,13
        JNZ  hmk0
        LDA  HDLST              ; номер и метка - одна черта
        ORA  A
        JNZ  hmk8
        LXI  D,25
        DAD  D
        MVI  M,B_VS
        LXI  D,4
hmk0:   DAD  D
        MVI  M,B_VS
hmk8:   LDA  hrow
        CALL hrowno
        SHLD hno
        XCHG
        LHLD hmax
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        POP  D                  ; DE - строка
        RC                      ; такой дискеты нет
        LDA  hmode
        ORA  A
        JNZ  hfrow
        LHLD hno
        CALL hhex4
        INX  D
        MOV  A,H
        ORA  L
        JNZ  hmk3
        LXI  H,tdrv
hmk2:   MOV  A,M
        ORA  A
        RZ
        STAX D
        INX  H
        INX  D
        JMP  hmk2
hmk3:   LDA  hfill            ; метка строки ещё не дочитана - только номер
        MOV  B,A
        LDA  hrow
        CMP  B
        RNC
        PUSH D
        CALL HDGLAB             ; метка: 24 знака, длиннее - «...»
        POP  D
        ORA  A
        JZ   hmk6
        MOV  C,A
        LXI  H,HDBUF+4
        LDA  HDLST              ; без файлов и занятого - вся, 32 знака
        ORA  A
        MVI  B,24
        JZ   hmk4
        MVI  B,32
hmk4:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  hmk4
        LDA  HDLST
        ORA  A
        RNZ
        MOV  A,C
        CPI  25
        JC   hmk5
        DCX  D
        DCX  D
        DCX  D
        MVI  A,'.'
        STAX D
        INX  D
        STAX D
        INX  D
        STAX D
        INX  D
        JMP  hmk7
hmk5:   JMP  hmk7
hmk6:   LXI  H,24
        DAD  D
        XCHG
hmk7:   INX  D                  ; DE - колонка 30: файлы
        LDA  hfill              ; каталог ещё не дочитан - без файлов
        SUI  NROWS
        RC
        MOV  B,A
        LDA  hrow
        CMP  B
        RNC
        PUSH D
        CALL hcount
        POP  D
        RNZ                     ; каталог не читается - пусто
        LDA  hnf
        MOV  L,A
        MVI  H,0
        CALL hdec3
        INX  D
        LHLD hnu
        DAD  H                  ; блоки по 2 КБ
        CALL hdec3
        MVI  A,'K'
        STAX D
        RET
tdrv:   .db  'НГМД',0

; Каталог дискеты hno: hnf - файлов (нулевой экстент), hnu - занятых
; блоков (ненулевые 16-битные ссылки). NZ - не прочитался.
hcount: CALL hrddir
        RNZ
        XRA  A
        STA  hnf
        LXI  H,0
        SHLD hnu
        LXI  H,DIRBUF
        MVI  C,128
        JMP  hc2
; Каталог дискеты hno -> DIRBUF; NZ - не прочитался.
hrddir: LHLD hno
        CALL HDSEEK
        LXI  H,DIRBUF
        MVI  C,8
hc1:    PUSH B
        PUSH H
        CALL HDRD
        POP  H
        POP  B
        RNZ
        LXI  D,512
        DAD  D
        PUSH H
        PUSH B
        LXI  D,1
        CALL HDADD
        POP  B
        POP  H
        DCR  C
        JNZ  hc1
        XRA  A
        RET
hc2:    MOV  A,M                ; E5 E5 - конец каталога, как в списке
        CPI  0E5h               ; файлов (DIRLOAD)
        JNZ  hc2a
        INX  H
        CMP  M
        DCX  H
        JZ   hc7
hc2a:   CPI  16
        JNC  hc6
        INX  H                  ; имя с пробела или знака меньше - не файл
        MOV  A,M                ; (у 0001_Boot записи из нулей)
        DCX  H
        ANI  7Fh
        CPI  21h
        JC   hc6
        PUSH H
        LXI  D,12
        DAD  D
        MOV  A,M
        ANI  1Fh
        INX  H
        INX  H
        ORA  M
        JNZ  hc3
        LDA  hnf
        INR  A
        STA  hnf
hc3:    POP  H
        PUSH H
        LXI  D,16
        DAD  D
        MVI  B,8
hc4:    MOV  A,M
        INX  H
        ORA  M
        INX  H
        JZ   hc5
        XCHG
        LHLD hnu
        INX  H
        SHLD hnu
        XCHG
hc5:    DCR  B
        JNZ  hc4
        POP  H
hc6:    LXI  D,32
        DAD  D
        DCR  C
        JNZ  hc2
hc7:    XRA  A
        RET

; Четыре 16-ричных знака HL -> DE.
hhex4:  MOV  A,H
        CALL hhex2
        MOV  A,L
hhex2:  PUSH PSW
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

; Три десятичных знака HL (больше 999 - 999) -> DE, ведущие нули - пробелы.
hdec3:  PUSH H
        LXI  B,-1000
        DAD  B
        POP  H
        JNC  hd0
        LXI  H,999
hd0:    PUSH D
        MVI  A,'0'-1
        LXI  B,-100
hd1:    INR  A
        DAD  B
        JC   hd1
        LXI  B,100
        DAD  B
        STAX D
        INX  D
        MVI  A,'0'-1
        LXI  B,-10
hd2:    INR  A
        DAD  B
        JC   hd2
        LXI  B,10
        DAD  B
        STAX D
        INX  D
        MOV  A,L
        ADI  '0'
        STAX D
        INX  D
        POP  H
        MOV  A,M
        CPI  '0'
        RNZ
        MVI  M,' '
        INX  H
        MOV  A,M
        CPI  '0'
        RNZ
        MVI  M,' '
        RET

; Подсказка на время списка: вся строка вывороткой, на месте «6-Имя» -
; «1-Метка», «2-Подкл.» (CO lhint).
hbar:   LXI  H,tbar
        LXI  D,1800h
        CALL BARDRW
        LDA  hmode              ; у находок команд списка нет - пустые голубые
        ORA  A
        RZ
        LXI  H,hbrt
hbr1:   MOV  A,M
        ORA  A
        JZ   hbr2
        MOV  E,A
        MVI  D,18h
        INX  H
        PUSH H
        LXI  B,0106h
        MVI  A,R_BAR
        CALL SC_FILL
        POP  H
        JMP  hbr1
hbr2:   LXI  H,tdlb             ; «8» - удалить файлы, а не очистить дискету
        LXI  D,1839h
        MVI  A,R_BAR
        JMP  SC_PUTS
tdlb:   .db  'Убрать',0
hbrt:   .db  01h,09h,11h,31h,0 ; колонки «1», «2», «3», «7»
; Все десять клавиш, как BAR1 (NC): у неактивных - пустая голубая подпись.
tbar:   .db  1,'1',2,'Метка ',1,' 2',2
tbar5:  .db  '      '
        .db  1,' 3',2,'Номер ',1,' 4',2,'      ',1,' 5',2,'Копия '
        .db  1,' 6',2,'      ',1,' 7',2
tbar7:  .db  '      '
        .db  1,' 8',2,'Очист.'
        .db  1,' 9',2,'Поиск ',1,' 0',2,'Выход ',0

; ---- «1»: метка (CO llabel) -----------------------------------------------------
hlabel: LDA  hmode
        ORA  A
        JNZ  hloop
        CALL hnrows
        LXI  H,hcur
        CMP  M
        JC   hloop
        CALL hcurno
        MOV  A,H
        ORA  L
        JZ   hloop              ; дисковод - нечего метить
        SHLD hno
        CALL oclr
        LXI  H,tlab
        CALL oputs
        MVI  A,32
        STA  oimax
        CALL oinput
        PUSH PSW
        MVI  A,14
        STA  oimax
        CALL oclr
        POP  PSW
        ORA  A
        JZ   hl9                ; пусто - как было (снять - пробел)
        LXI  H,HDBUF            ; сектор: E5, «HDLB», 32 знака
        LXI  B,512
hlb1:   MVI  M,0E5h
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  hlb1
        LXI  H,HDSIG
        LXI  D,HDBUF
        MVI  B,4
hlb2:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  hlb2
        LXI  H,obuf
        LDA  olen
        MOV  C,A
        MVI  B,32
hlb3:   MOV  A,C
        ORA  A
        MVI  A,' '
        JZ   hlb4
        MOV  A,M
        INX  H
        DCR  C
hlb4:   STAX D
        INX  D
        DCR  B
        JNZ  hlb3
        LHLD hno
        CALL HDSEEK
        LXI  D,HDLAB
        CALL HDADD
        LXI  H,HDBUF
        CALL HDWR
        LDA  hcur
        DCR  A
        STA  hrow
        CALL hmkrow
hl9:    CALL hhi
        JMP  hloop
tlab:   .db  ' Метка дискеты - ',0

hdisk:  .db  0
hmax:   .dw  0
hbase:  .dw  0
hcur:   .db  1
hrow:   .db  0
hfill:  .db  2*NROWS             ; строки ниже - ещё не дочитаны (только номер)
hno:    .dw  0
hnf:    .db  0
hnu:    .dw  0
hmode:  .db  0                  ; 0 - список дискет, 1 - находки поиска

        INCLUDE ovfind.inc

        END

; ---- «2»: дискету - в виртуальный дисковод ComboLite ------------------------
; Затея владельца (2026-12-19), у CO нет. Канал платы - UART 16550 на портах
; 28h-2Dh, кадры настроек (v06c-combolite fw/vchan.h, как SETUP.COM):
; VDISK N - дискету N в виртуальный дисковод (прошивка с 25.12.2026);
; SET 20 - дисковод на букву панели. Потом на этой букве - 0000 «Дисковод»:
; образ виден сразу. Канала нет (LSR & 9Eh не 0: пустая шина - FFh) -
; клавиши нет.
hvset:  CALL vcprb
        LXI  H,tvfd
        JZ   hvs1
        LXI  H,tblank
hvs1:   STA  hvnone
        PUSH PSW
        LXI  D,tbar5
        MVI  B,6
        CALL hb0
        POP  PSW
        LXI  H,tnew             ; «7» - тоже только с платой
        JZ   hvs2
        LXI  H,tblank
hvs2:   LXI  D,tbar7
        MVI  B,6
        JMP  hb0
; Что в виртуальном НГМД платы (на старте): STRGET 3 - имя образа, его
; «NNNN_Метка.fdd» - номер дискеты НЖМД. -> VFDN, VFDL. Нет платы, дисковод
; не на букве или имя не такое - VFDN = 0.
hvfget: LXI  H,0
        SHLD VFDN
        CALL vcprb
        RNZ
        CALL vcopen
        CALL vcgetl
        JC   hvf9
        JZ   hvf9
        DCR  A
        STA  VFDL
        CALL vcvget             ; номер знает сама плата
        JNC  hvf8
        MVI  A,3
        STA  hvq
        MVI  A,0Fh
        MVI  B,1
        CALL hvreq
        JC   hvf9
        LDA  hvrl               ; статус и хоть 4 знака
        CPI  5
        JC   hvf9
        LXI  H,hvr+1
        LXI  D,0
        MVI  B,4
hvf1:   MOV  A,M                ; 16-ричная цифра
        SUI  '0'
        JC   hvf9
        CPI  10
        JC   hvf2
        SUI  'A'-'0'-10
        CPI  10
        JC   hvf9
        CPI  16
        JNC  hvf9
hvf2:   XCHG
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        ORA  L
        MOV  L,A
        XCHG
        INX  H
        DCR  B
        JNZ  hvf1
        XCHG
hvf8:   SHLD VFDN
hvf9:   JMP  vcclos
tnew:   .db  'Новая '
tvfd:   .db  'Подкл.'
tblank: .db  '      '
hvnone: .db  1

hmount: LDA  hmode
        ORA  A
        JNZ  hloop
        LDA  hvnone
        ORA  A
        JNZ  hloop
        CALL hnrows
        LXI  H,hcur
        CMP  M
        JC   hloop
        CALL hcurno
        SHLD hvno
        CALL oclr
        LXI  H,tvwait
        CALL oputs
        CALL SC_SHOW
        LDA  OSKIND             ; T-72: несписанный буфер дисковода - в
        DCR  A                  ; прежний образ, пока он ещё на букве (после
        CZ   0E203h             ; смены он лёг бы в новый)
        CALL vcopen
        LHLD hvno               ; 0000 «Дисковод» - виртуальный долой:
        MOV  A,H                ; SET 20 = 0, на букве - физический
        ORA  L
        JZ   hm4
        CALL vcimg
        JC   hmerr
        LDA  hdisk              ; SET: поле 20 (буква дисковода) - A: 1, B: 2
        INR  A
hm4:    CALL vclet
        JC   hmerr
        CALL vcclos
        LDA  OSKIND             ; T-72: буфер дисковода (1 КБ) - долой. Буква
        DCR  A                  ; уже стояла на 0000 - без этого каталог шёл бы
        CZ   0E203h             ; из буфера прежнего образа. E203 (L_IFHD):
                                ; сброс на диск и «прошлый диск» = E2h
        CALL oclr
        LDA  hdisk              ; что теперь в виртуальном НГМД - для рамки
        STA  VFDL
        LHLD hvno               ; та же дискета на другой букве - обмен
        SHLD VFDN
        SHLD hwn
        CALL hswap
        LXI  H,0                ; на букве - дисковод
        CALL hset
        LHLD hvno
        MOV  A,H
        ORA  L
        LXI  H,tvok0            ; итог - после панели, до клавиши (MSG23)
        JZ   hm5
        LXI  H,tvok1            ; « Дискета NNNN подключена к НГМД»
        CALL oputs
        LHLD hvno
        CALL hputn
        LXI  H,tvok2
hm5:    CALL oputs
        JMP  SC_SHOW
hmerr:  CALL vcclos
        CALL oclr
        LXI  H,tverr
        CALL oputs
        JMP  hloop
tvwait: .db  ' Подключение образа...',0
tverr:  .db  ' Не удалось подключить образ к НГМД',0
tvok0:  .db  ' Подключен физический НГМД',0
tvok1:  .db  ' Дискета ',0
tvok2:  .db  ' подключена к НГМД',0

        INCLUDE vchan.inc
        INCLUDE ovhcp.inc
        INCLUDE ovprog.inc
