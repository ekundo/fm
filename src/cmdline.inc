; Командная строка, история, FM.EXT, протокол - как у CO (разбор co.asm:
; 074A-0805, 07D7, 269A, 36C2, 3C3E, 3891, 200F, 13CB). Подключается в core.asm.
;
; Строка - в CLBUF (до 70 знаков), курсор - индекс CLPOS (0..CLLEN). На
; экране - строка 23 с колонки 3; курсор - мигающая клетка-негатив (у CO -
; курсор консоли T-72; он же мигает в колонке 3, пока строка пуста).
; Пока строка набирается (CLACT = 1), клавиши разбирает CLLOOP: прочие знаки -
; в строку, стрелки без СС - по строке, с СС (или с края строки) - по
; панели.

CLMAX   EQU  70
HSLOT   EQU  72                 ; слот истории: длина, 70 знаков, запас
HNUM    EQU  14
HREC    EQU  STREC+1            ; история - 8 записей подкачки за состоянием

; ---- курсор ------------------------------------------------------------------
; Клетка курсора ролью A.
CELL:   PUSH PSW
        LDA  CLPOS
        MOV  E,A
        MVI  D,0
        LXI  H,CLBUF
        DAD  D
        LDA  CLLEN
        CMP  E
        MOV  A,M
        JNZ  ce1
        MVI  A,' '              ; курсор за концом строки
ce1:    STA  CELBUF
        LDA  CLPOS
        ADI  3
        MOV  E,A
        MVI  D,23
        LXI  H,CELBUF
        POP  PSW
        JMP  SC_PUTS
CELBUF: .db  0,0

; Мигание: зовётся раз в кадр, пока ждём клавишу.
BLINK:  LDA  BLCNT
        INR  A
        STA  BLCNT
        ANI  15
        RNZ
        LDA  CVIS
        XRI  1
        STA  CVIS
        MVI  A,R_CURS
        JNZ  bl1
        MVI  A,R_CMD
bl1:    CALL CELL
        JMP  SC_SHOW

; Курсор - погасить перед правкой / показать после.
CURHIDE:
        LDA  CVIS
        ORA  A
        RZ
        XRA  A
        STA  CVIS
        MVI  A,R_CMD
        JMP  CELL
CURSHOW:
        MVI  A,1
        STA  CVIS
        XRA  A
        STA  BLCNT
        MVI  A,R_CURS
        JMP  CELL
BLCNT:  .db  0
CVIS:   .db  0

; Строка с позиции A до конца поля (колонки 3+A .. 74: в 74 - хвост сообщений
; накладок, ovui.inc oputr).
CLDRAW: PUSH PSW
        MOV  C,A
        LXI  D,LBUF
cd1:    MOV  A,C
        CPI  CLMAX+2
        JNC  cd3
        LDA  CLLEN
        CMP  C
        MVI  A,' '
        JC   cd2
        JZ   cd2
        PUSH D
        MOV  E,C
        MVI  D,0
        LXI  H,CLBUF
        DAD  D
        POP  D
        MOV  A,M
cd2:    STAX D
        INX  D
        INR  C
        JMP  cd1
cd3:    XRA  A
        STAX D
        POP  PSW
        ADI  3
        MOV  E,A
        MVI  D,23
        LXI  H,LBUF
        MVI  A,R_CMD
        JMP  SC_PUTS

; Строка - пуста, поле - чисто (CO 0FE0). HIDX - на начало (0Eh).
CLCLR:  CALL CURHIDE
        XRA  A
        STA  MSG23              ; сообщения в поле больше нет
        STA  CLLEN
        STA  CLPOS
        STA  CLACT
        MVI  A,HNUM
        STA  HIDX
        XRA  A
        CALL CLDRAW
        CALL CURSHOW
        JMP  SC_SHOW

; ---- правка ------------------------------------------------------------------
; Знак A - в строку по курсору. NC - не влез.
CLINS:  MOV  B,A
        LDA  CLLEN
        CPI  CLMAX
        RNC                     ; полна
        MOV  C,A                ; хвост - на знак вправо, с конца
        LXI  H,CLBUF
        MOV  E,A
        MVI  D,0
        DAD  D                  ; HL - CLBUF + LEN
        LDA  CLPOS
        MOV  D,A
ci1:    MOV  A,C
        CMP  D
        JZ   ci2
        DCX  H
        MOV  A,M
        INX  H
        MOV  M,A
        DCX  H
        DCR  C
        JMP  ci1
ci2:    MOV  M,B
        LXI  H,CLLEN
        INR  M
        LXI  H,CLPOS
        INR  M
        STC
        RET

; Знак слева от курсора - долой (CO 269A).
CLDEL:  LDA  CLPOS
        ORA  A
        RZ
        DCR  A
        STA  CLPOS
        MOV  E,A
        MVI  D,0
        LXI  H,CLBUF
        DAD  D
        LDA  CLLEN
        SUB  E
        DCR  A
        MOV  C,A
cl1:    MOV  A,C
        ORA  A
        JZ   cl2
        INX  H
        MOV  A,M
        DCX  H
        MOV  M,A
        INX  H
        DCR  C
        JMP  cl1
cl2:    LXI  H,CLLEN
        DCR  M
        RET

; ---- вход в строку ------------------------------------------------------------
; Из панелей: знак A >= 40h, «<» - начать строку с него.
CLSTART:
        PUSH PSW
        CALL CLNEW
        POP  PSW
        JMP  clk                ; разобрать по таблице строки
CLNEW:  CALL CURHIDE
        XRA  A
        STA  CLLEN
        STA  CLPOS
        INR  A
        STA  CLACT
        RET

; Цикл строки (CO 0762): ждать клавишу, разобрать.
CLLOOP: CALL CLKEY
clk:    STA  LASTK
        CPI  0Dh
        JZ   clrun
        CPI  1Bh                ; АР2 - строку долой
        JZ   clesc
        CPI  7Fh                ; ЗБ
        JZ   clbs
        CPI  08h
        JZ   clleft
        CPI  18h
        JZ   clright
        CPI  19h
        JZ   kup
        CPI  1Ah
        JZ   kdown
        CPI  09h
        JZ   ktab
        CPI  0Ch
        JZ   ktab
        ORA  A                  ; Ф1, Ф3 - история
        JZ   clh1
        CPI  02h
        JZ   clh3
        CPI  03h                ; Ф4 - имя файла, СТР - имя с типом
        JZ   clnam
        CPI  1Fh
        JZ   clnamx
        CPI  0Ah                ; ПС - протокол
        JZ   kptk
        CPI  01h                ; Ф2 - кодировка
        MVI  B,2
        JZ   kvw
        CALL CURHIDE            ; прочее - в строку
        LDA  CLPOS
        PUSH PSW
        LDA  LASTK
        CALL CLINS
        POP  PSW
        CALL CLDRAW
        CALL CURSHOW
        CALL SC_SHOW
        JMP  MAIN

clesc:  CALL CLCLR
        JMP  MAIN
mnclr:  PUSH PSW                ; сообщение долой, клавиша - дальше
        CALL CLCLR
        POP  PSW
        RET
clbs:   LDA  CLLEN              ; один знак - вся строка долой (CO 07F4)
        CPI  2
        JC   clesc
        CALL CURHIDE
        CALL CLDEL
        LDA  CLPOS
        CALL CLDRAW
        CALL CURSHOW
        CALL SC_SHOW
        JMP  MAIN
clleft: LDA  KMOD               ; с СС или с начала строки - панель
        ANI  20h
        JZ   kleft
        LDA  CLPOS
        ORA  A
        JZ   kleft
        CALL CURHIDE
        LXI  H,CLPOS
        DCR  M
        JMP  clmv
clright:
        LDA  KMOD
        ANI  20h
        JZ   kright
        LDA  CLLEN
        MOV  B,A
        LDA  CLPOS
        CMP  B
        JZ   kright
        CALL CURHIDE
        LXI  H,CLPOS
        INR  M
clmv:   CALL CURSHOW
        CALL SC_SHOW
        JMP  MAIN

; Ждать клавишу в строке: мигать курсором; KMOD - порт 1 на миг клавиши.
CLKEY:  CALL IDL0
        MVI  A,2
        CALL MPMODE
clk1:   IN   01h
        STA  KMOD
        CALL OS_KEY
        CPI  0FFh
        RNZ
        EI
        HLT
        CALL BLINK
        CALL IDLE
        CALL MPOLL
        CPI  0FFh
        RNZ
        JMP  clk1

; ---- история (CO 0805, 138F, 139E) --------------------------------------------
; HIST: слоты 0..13 по HSLOT байт, слот 0 - последняя команда. HIDX - номер
; 1..14 (n-я по давности), начальный 14. Ф3: +1, за 15 - 1; Ф1: -1, за 0 - 14.
clh3:   LDA  HIDX
        INR  A
        CPI  HNUM+1
        JC   clh
        MVI  A,1
        JMP  clh
clh1:   LDA  HIDX
        DCR  A
        JNZ  clh
        MVI  A,HNUM
clh:    STA  HIDX
        CALL CURHIDE
        LDA  HIDX
        DCR  A
        LXI  H,HIST
        LXI  D,HSLOT
ch1:    ORA  A
        JZ   ch2
        DAD  D
        DCR  A
        JMP  ch1
ch2:    MOV  A,M                ; длина
        CPI  CLMAX+1
        JC   ch3
        XRA  A
ch3:    STA  CLLEN
        STA  CLPOS
        MOV  C,A
        INX  H
        LXI  D,CLBUF
ch4:    MOV  A,C
        ORA  A
        JZ   ch5
        MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  C
        JMP  ch4
ch5:    MVI  A,1
        STA  CLACT
        XRA  A
        CALL CLDRAW
        CALL CURSHOW
        CALL SC_SHOW
        JMP  MAIN

; Команду CLBUF - в историю (слот 0, остальные - на слот дальше) и в подкачку.
HPUSH:  LXI  H,HIST+HSLOT*(HNUM-1)-1   ; последний байт слота 12
        LXI  D,HIST+HSLOT*HNUM-1       ; последний байт слота 13
        LXI  B,HSLOT*(HNUM-1)
hp1:    MOV  A,M
        STAX D
        DCX  H
        DCX  D
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  hp1
        LXI  H,HIST
        LDA  CLLEN
        MOV  M,A
        MOV  C,A
        INX  H
        LXI  D,CLBUF
hp2:    MOV  A,C
        ORA  A
        JZ   hp3
        LDAX D
        MOV  M,A
        INX  H
        INX  D
        DCR  C
        JMP  hp2
; HIST - в окне КД (WVARS), а подкачка пишет и читает ниже A000: через WBUF.
hp3:    LXI  H,HIST
        LXI  D,WBUF
        CALL hmove
        LXI  H,WBUF
        LXI  D,HREC
        MVI  B,8
        JMP  SWWR
HLOAD:  LXI  H,WBUF             ; подкачки нет - история пуста
        LXI  B,1024
hld1:   MVI  M,0
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  hld1
        LXI  H,WBUF
        LXI  D,HREC
        MVI  B,8
        CALL SWRD
        LXI  H,WBUF
        LXI  D,HIST
hmove:  LXI  B,1024
        JMP  MOVE

; ---- имя файла в строку (CO 36C2, 36C8): «D:ИМЯ » или «D:ИМЯ.ТИП » ---------
; Из панелей Ф4 начинает строку.
kname:  CALL CLNEW
clnam:  XRA  A
        JMP  cln
clnamx: MVI  A,1
cln:    STA  NAMX
        CALL CURREC
        JZ   MAIN               ; панель пуста
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        JM   MAIN               ; строка пользователя
        LDA  CLLEN
        CPI  55
        JNC  MAIN
        PUSH H
        CALL CURHIDE
        LDA  CLPOS
        STA  NAMP
        LDA  ACTIVE
        STA  DPAN
        CALL PGETD
        ADI  'A'
        CALL CLINS
        MVI  A,':'
        CALL CLINS
        POP  H
        PUSH H
        MVI  B,8
cn1:    MOV  A,M
        CPI  ' '
        JZ   cn2
        PUSH H
        PUSH B
        CALL CLINS
        POP  B
        POP  H
        INX  H
        DCR  B
        JNZ  cn1
cn2:    POP  H
        LDA  NAMX
        ORA  A
        JZ   cn4
        LXI  D,9
        DAD  D
        MVI  A,'.'
        PUSH H
        CALL CLINS
        POP  H
        MVI  B,3
cn3:    MOV  A,M
        PUSH H
        PUSH B
        CALL CLINS
        POP  B
        POP  H
        INX  H
        DCR  B
        JNZ  cn3
cn4:    MVI  A,' '
        CALL CLINS
        LDA  NAMP
        CALL CLDRAW
        CALL CURSHOW
        CALL SC_SHOW
        JMP  MAIN
NAMX:   .db  0
NAMP:   .db  0

; ---- протокол (CO 26E1): ПС - вкл./выкл. -------------------------------------
; Включён - к команде дописывается «>C:FM.PTK», а в нижней рамке левой
; панели, в колонках 3-11, - « >FM.PTK » негативом.
kptk:   LDA  PTK
        XRI  1
        STA  PTK
        CALL DRAWPTK
        CALL SC_SHOW
        JMP  MAIN
DRAWPTK:
        LDA  PTK
        ORA  A
        LXI  H,TPTK
        MVI  A,R_HACT
        JNZ  dp1
        LXI  H,TPTK0
        MVI  A,R_FRAME
dp1:    LXI  D,1603h
        JMP  SC_PUTS
TPTK:   .db  ' >FM.PTK ',0
TPTK0:  .db  B_H,B_H,B_H,B_H,B_H,B_H,B_H,B_H,B_H,0
SPTK:   .db  '>C:FM.PTK',0
PTK:    .db  0

; ---- выполнить строку (CO 200F) ------------------------------------------------
clrun:  LDA  CLLEN
        ORA  A
        JZ   clesc
        CALL HPUSH
        LXI  H,CLBUF            ; команда - в CMDBUF
        LXI  D,CMDBUF
        LDA  CLLEN
        MOV  C,A
cr1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  C
        JNZ  cr1
        LDA  PTK                ; протокол - если влезет (CO 13DB)
        ORA  A
        JZ   cr3
        LDA  CLLEN
        ADI  9
        CPI  CLMAX
        JNC  cr3
        LXI  H,SPTK
cr2:    MOV  A,M
        STAX D
        INX  H
        INX  D
        ORA  A
        JNZ  cr2
        DCX  D
cr3:    XRA  A
        STAX D
        LDA  ACTIVE
        STA  DPAN
        CALL PGETD
        STA  RUNDRV
        LXI  H,CMDBUF
        JMP  RUNCMD

; ---- ВК на файле: FM.EXT (CO 3C3E) ------------------------------------------------
; Строки FM.EXT: «ТТТ» (тип), разделитель, команда. Строка с «.» в начале -
; конец. Берётся первая строка с типом файла, с СС - вторая, с УС - третья,
; с СС и УС - четвёртая. В команде «!.!» - «D:ИМЯ.ТИП», «!» - «D:ИМЯ» (D -
; диск панели). Если команда начинается не с «!» и не с «<», её первое слово
; - программа: ищется «слово.COM» как FM.EXT (FFIND: дом, другой квазидиск,
; A:, B:), запуск - с диска находки.
EXTRUN: CALL CURREC
        RZ
        SHLD EXREC
        IN   01h                ; m: без клавиш 3, СС 2, УС 1, обе 0 -> пропуск
        RLC                     ; 3 - m подходящих строк
        RLC
        RLC
        ANI  3
        CMA
        ADI  4
        STA  EXSKIP
        LXI  H,FCBEXT           ; FM.EXT
        CALL FFIND
        JC   exnf
        CALL FLOAD              ; в WBUF, конец - 1Ah
        LXI  H,WBUF
ex1:    MOV  A,M                ; строка: HL
        CPI  '.'
        RZ
        CPI  1Ah
        RZ
        PUSH H                  ; тип совпал?
        LHLD EXREC
        LXI  D,9
        DAD  D
        XCHG
        POP  H
        PUSH H
        MVI  B,3
ex2:    LDAX D
        ANI  7Fh
        MOV  C,A
        MOV  A,M
        ANI  7Fh
        CMP  C
        JNZ  ex3
        INX  H
        INX  D
        DCR  B
        JNZ  ex2
        LXI  H,EXSKIP
        MOV  A,M
        DCR  M
        ORA  A
        JZ   ex5                ; она
ex3:    POP  H                  ; к следующей строке
ex4:    MOV  A,M
        INX  H
        CPI  1Ah
        JZ   exend
        CPI  0Dh
        JNZ  ex4
        MOV  A,M
        CPI  0Ah
        JNZ  ex1
        INX  H
        JMP  ex1
exend:  RET
ex5:    POP  H                  ; команда - с 4-го знака, с подстановкой
        INX  H
        INX  H
        INX  H
        INX  H
        SHLD EXCMD
        LDA  ACTIVE
        STA  DPAN
        CALL PGETD
        STA  RUNDRV
        LXI  D,CMDBUF
        MVI  C,CLMAX
ex6:    MOV  A,M
        CPI  0Dh
        JZ   ex9
        CPI  1Ah
        JZ   ex9
        CPI  '!'
        JNZ  ex8
        INX  H                  ; «!.!»?
        MOV  A,M
        CPI  '.'
        JNZ  ex7
        INX  H
        MOV  A,M
        CPI  '!'
        JZ   ex7x
        DCX  H
ex7:    XRA  A                  ; «!» - D:ИМЯ
        CALL EXNAME
        JMP  ex6
ex7x:   INX  H
        MVI  A,1                ; «!.!» - D:ИМЯ.ТИП
        CALL EXNAME
        JMP  ex6
ex8:    CALL EXPUT
        INX  H
        JMP  ex6
ex9:    XRA  A
        STAX D
        LHLD EXCMD              ; программа: первое слово, если не «!»/«<»
        MOV  A,M
        CPI  '!'
        JZ   exgo
        CPI  '<'
        JZ   exgo
        LXI  D,FCBPRG+1         ; ФУБ «слово.COM»
        MVI  B,8
ex10:   MOV  A,M
        CPI  ' '
        JZ   ex11
        CPI  0Dh
        JZ   ex11
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ex10
ex11:   MOV  A,B
        ORA  A
        JZ   ex12
        MVI  A,' '
        STAX D
        INX  D
        DCR  B
        JMP  ex11
ex12:   LXI  H,FCBPRG
        CALL FFIND
        JC   exnfp
        LDA  FDRV               ; диск находки
        STA  RUNDRV
exgo:   LXI  H,CMDBUF
        JMP  RUNCMD
exnf:   LXI  H,FCBEXT+1         ; «Файл FM      ?EXT не найден»
        MVI  A,03h
        JMP  NOTFND
exnfp:  LHLD EXREC              ; разделитель - байт метки записи (CO)
        LXI  D,E_MARK
        DAD  D
        MOV  A,M
        LXI  H,FCBPRG+1
        JMP  NOTFND

; Знак A - в CMDBUF (DE), не больше CLMAX (C).
EXPUT:  MOV  B,A
        MOV  A,C
        ORA  A
        RZ
        MOV  A,B
        STAX D
        INX  D
        DCR  C
        RET
; «D:ИМЯ» (A = 0) или «D:ИМЯ.ТИП» (A = 1, тип - 3 байта как есть).
EXNAME: PUSH H
        STA  NAMX
        LDA  ACTIVE
        STA  DPAN
        PUSH D
        CALL PGETD
        POP  D
        ADI  'A'
        CALL EXPUT
        MVI  A,':'
        CALL EXPUT
        LHLD EXREC
        MVI  B,8
en1:    MOV  A,M
        CPI  ' '
        JZ   en2
        PUSH B
        CALL EXPUT
        POP  B
        INX  H
        DCR  B
        JNZ  en1
en2:    LDA  NAMX
        ORA  A
        JZ   en4
        LHLD EXREC
        PUSH D
        LXI  D,9
        DAD  D
        POP  D
        MVI  A,'.'
        CALL EXPUT
        MVI  B,3
en3:    MOV  A,M
        PUSH B
        CALL EXPUT
        POP  B
        INX  H
        DCR  B
        JNZ  en3
en4:    POP  H
        RET

; «Файл XXXXXXXXsTTT не найден» в строке 23 (CO 1067): HL - 8 знаков имени и
; 3 типа подряд (ФУБ), A - разделитель. Ждать клавишу, строку - на место.
NOTFND: STA  LBUF+13
        LXI  D,LBUF
        PUSH H
        LXI  H,TNF1
        MVI  B,5
        CALL CPYB
        POP  H
        MVI  B,8
        CALL CPYB
        INX  D                  ; разделитель уже стоит
        MVI  B,3
        CALL CPYB
        LXI  H,TNF2
        MVI  B,11
        CALL CPYB
        CALL CURHIDE
        LXI  D,1703h
        MVI  B,1
        MVI  C,71
        MVI  A,R_MSG
        CALL SC_FILL
        LXI  H,LBUF
        LXI  D,1703h
        MVI  A,R_MSG
        CALL SC_PUTS
        CALL SC_SHOW
        CALL GETKEY
        JMP  CLCLR
TNF1:   .db  'Файл '
TNF2:   .db  ' не найден',0
; B байт из HL в DE.
CPYB:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  CPYB
        RET

; ---- поиск файла по дискам ----------------------------------------------------
; HL - ФУБ (имя и тип). Ищется под пользователем 0 на дисках C:, A:, B:
; (если он разрешён в «9»), как CO 1038 - текущий диск CO не смотрит.
; Второй квазидиск CO пробует после C: (врезка xdrive) - у FM его пока нет.
; NC - нашёлся, FDRV - его диск (0 - A), ФУБ открыт (диск проставлен).
FFIND:  SHLD FFCB
        CALL USER0
        LDA  HOME               ; сперва дом FM, затем другой квазидиск (у CO
        DCR  A                  ; C:, D: - xdrive.asm)
        CALL ffone
        JNC  ff9
        LDA  HOME
        CPI  4
        MVI  A,2
        JZ   ff0                ; дом D: - затем C:
        LDA  DRVD
        CPI  'Y'
        JNZ  ff1
        MVI  A,3
ff0:    CALL ffone
        JNC  ff9
ff1:    XRA  A
        CALL ffone
        JNC  ff9
        LDA  BENA
        CPI  'Y'
        STC
        JNZ  ff9
        MVI  A,1
        CALL ffone
ff9:    JMP  USERBK
; Один диск. Ошибка диска (пустой дисковод) - «нет», без вопроса ОС (CO
; 1248); у RDS перехвата нет - дисковод A:/B: сперва проверяем на готовность.
ffone:  LXI  H,0
        DAD  SP
        SHLD FFSP
        PUSH PSW
        CPI  2                  ; A:, B: - сперва готовность (до 0,5 с): у T-72
        JNC  ffo0               ; пустой дисковод - 2 с ожидания до ошибки
        CALL OS_DRDY
        JNC  ffo0
        POP  PSW
        STC                     ; не готов - «нет»
        RET
ffo0:   LXI  H,fferr
        CALL OS_ETRP
ffo1:   POP  PSW
        STA  FDRV
        LHLD FFCB
        INR  A
        MOV  M,A
        XCHG
        PUSH D
        CALL FCBCLR
        POP  D
        MVI  C,15
        CALL BDOS
        PUSH PSW
        LXI  H,0
        CALL OS_ETRP
        POP  PSW
        CPI  0FFh
        STC
        RZ                      ; FFh - нет: C
        ORA  A
        RET
fferr:  LHLD FFSP
        SPHL
        LXI  H,0
        CALL OS_ETRP
        STC
        RET
FFSP:   .dw  0
FFCB:   .dw  0
FDRV:   .db  0

; Открытый файл FFCB - в WBUF целиком (до 32 записей), за концом - 1Ah.
FLOAD:  CALL USER0
        LXI  H,WBUF
fl1:    PUSH H
        XCHG
        MVI  C,26
        CALL BDOS
        LHLD FFCB
        XCHG
        MVI  C,20
        CALL BDOS
        POP  H
        ORA  A
        JNZ  fl2
        LXI  D,128
        DAD  D
        MOV  A,H
        CPI  (WBUF >> 8) + 16
        JC   fl1
fl2:    MVI  M,1Ah
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        JMP  USERBK

FCBEXT: .db  0,'FM      EXT'
        .ds  24
FCBPRG: .db  0,'        COM'
        .ds  24
EXREC:  .dw  0
EXCMD:  .dw  0
EXSKIP: .db  0
RUNDRV: .db  0
CLBUF:  .ds  CLMAX+2
CLLEN:  .db  0
CLPOS:  .db  0
CLACT:  .db  0
HIDX:   .db  HNUM
