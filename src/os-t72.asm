; Драйвер ОС для MicroDOS T-72 (сборки ImproverX f, h, hx, k). Встаёт в OSDRV,
; входы - в layout.inc. Разбор - docs/fm-design.md, разделы 1 и 5.

        INCLUDE layout.inc
        ORG  OSDRV
        JMP  T_INIT
        JMP  T_KEY
        JMP  T_WOFF
        JMP  T_WON
        JMP  T_PAL
        JMP  T_DONE
        JMP  T_GSCR
        JMP  T_SSCR
        JMP  T_RUN
        JMP  T_UNRG
        JMP  T_COLR
        JMP  T_COLG
        JMP  T_HDG
        JMP  T_HDS
        JMP  T_ETRP
        JMP  T_DRDY

; Ошибка диска - мимо вопроса ОС «Игнорировать (Y/N)?»: вектор вывода знака
; F80A (операнд JMP по F809), как CO 12A7. CO ставит его на время поиска
; файла, мы - на всё время FM (te0): вопрос печатается на экран системы, с
; блиттером его не видно, и FM будто завис. HL - куда уйти после TERR (гашение
; курсора и сброс сектора нужны всем), 0 - обычный выход из функции БДОС.
T_ETRP: MOV  A,H
        ORA  L
        JNZ  te1
        LXI  H,0C558h
te1:    SHLD te4+1
te0:    LXI  H,TERR
        SHLD 0F80Ah
        RET
; Знак печатает дисковая функция БДОС (DE5F - её номер, 0Eh и дальше) -
; это начало вопроса: функцию кончить, как она сама (C558: диск и стек
; программы на место), с кодом FFh. Прочий вывод - как был.
TERR:   PUSH PSW
        LDA  0DE5Fh
        CPI  0Eh
        JNC  te2
        POP  PSW
        JMP  0F8B9h
te2:    MVI  C,0Dh              ; ВК консоли - погасить курсор T-72: опрос
        CALL 0F8B9h             ; клавиш перед вопросом рисует его поверх FM
TE3:    CALL tnop               ; tdpat (ovhdd.asm) ставит сюда сброс буфера сектора
        LXI  SP,0E1BCh
        LXI  H,00FFh
        SHLD 0DF0Fh
te4:    JMP  0C558h
; Готов ли дисковод A (0 A:, 1 B:): CY - нет. Дискета НЖМД - готова. Иначе
; флаг «не готов» ВГ93 (1Bh, разряд 7), как у самой T-72 (E83E), но ждём не
; 4 x 65536 оборотов с вопросом «ошибка диска», а до 0,5 с: столько дисковод
; раскручивается. 1Ch T-72 ставит перед каждым обменом сама.
T_DRDY: PUSH PSW
        MOV  E,A
        CALL T_HDG
        JC   tdr0
        MOV  A,H
        ORA  L
        JZ   tdr0
        POP  PSW
        ORA  A
        RET
tdr0:   POP  PSW
        ANI  1
        ORI  04h
        MOV  B,A
        MVI  H,DRDYN/256*13/5   ; оборот - 50 тактов (у RDS - 130), L - любое
tdr1:   MOV  A,B
        OUT  1Ch
        IN   1Bh
        RLC
        RNC
        DCX  H
        MOV  A,H
        ORA  L
        JNZ  tdr1
        STC
        RET

; Щелчок клавиш T-72 (L_F6F6 исходника, во всех сборках - FF58: MVI H,30h;
; XRA A; MVI L,40h ...; STA FFB2; RET) на время FM глушим: начало - XRA A;
; JMP FF69 (STA FFB2). Выход и запуск программ (T_DONE) - как было.
T_INIT: CALL te0                ; PALSET - 0 с загрузки: драйвер каждый раз читается заново
        LDA  0FF59h             ; 26 30 - MVI H,30h: щелчок на месте
        CPI  30h
        RNZ
        LXI  H,0C3AFh
        SHLD 0FF58h
        LXI  H,0FF69h
        SHLD 0FF5Ah
        RET

; Клавиша мимо БДОС: F81B - FFh, если нет (через БДОС теряется Ф1 и
; работают ^S, ^C). FFC6 - признак «пора мигнуть курсором», его ставит
; прерывание; при опросе F81B рисовал бы курсор поверх нашей картинки.
; FFB0 - сколько кадров клавишу держат: T-72 повторяет её с 24, это 0,5 с. Не
; даём счётчику быть меньше KRT72 - остаётся 0,3 с. Частота повтора прежняя,
; сам счётчик T-72 сбрасывает, когда клавишу отпустили.
T_KEY:  DI                      ; иначе прерывание между сбросом и проверкой
        LXI  H,0FFB0h
        MVI  A,KRT72-1
        CMP  M
        JC   tky1
        MVI  M,KRT72
tky1:
        XRA  A                  ; FFC6 (раз в 8 кадров) рисовало курсор T-72
        STA  0FFC6h             ; поверх FM; опрос (FE57) начинается с EI, и
        JMP  0F81Bh             ; FFC6 он читает раньше, чем пустит прерывание

T_WOFF: DI
        XRA  A
        OUT  10h
        RET
T_WON:  MVI  A,WIN
        OUT  10h
        EI
        RET

; Палитра, 16 ячеек с HL. Своя загрузка T-72 (L_F600) ставит только фон и
; знак, поэтому на один кадр прерывание - на PALIRQ: она в начале кадра, пока
; луч в бордюре, пишет ячейки (OUT 2 - номер, OUT 0Ch - цвет, дважды, как
; L_F600) и уходит в обычное прерывание T-72. Вне начала кадра писать нельзя:
; номер ячейки тогда берётся из-под луча.
T_PAL:  LXI  D,PALT
        MVI  B,16
tp1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  tp1
        LHLD 0039h              ; обычное прерывание: если вектор - на загрузке
        MOV  A,M                ; палитры (PUSH PSW, PUSH D), то оно на 30h
        CPI  0F5h               ; дальше (L_F600 - F65C, L_F630 - F68C у
        JNZ  tp2                ; сборок ImproverX; метки в исходнике - по
        INX  H                  ; старым адресам)
        MOV  A,M
        DCX  H
        CPI  0D5h
        JNZ  tp2
        LXI  D,30h
        DAD  D
tp2:    SHLD PLAIN
        DI
        LXI  H,PALIRQ
        SHLD 0039h
        EI
        HLT
        HLT
        MVI  A,1
        STA  PALSET
        RET
PALIRQ: PUSH PSW
        PUSH H
        PUSH B
        LXI  H,PALT+15
        MVI  C,15
pi1:    MOV  A,C
        OUT  02h
        MOV  A,M
        OUT  0Ch
        PUSH PSW
        POP  PSW
        PUSH PSW
        POP  PSW
        OUT  0Ch
        DCX  H
        DCR  C
        JP   pi1
        LHLD PLAIN
        SHLD 0039h
        POP  B
        POP  H
        POP  PSW
        JMP  0                  ; операнд - обычное прерывание
PLAIN   EQU  $-2

; Палитру ставили - вернуть системную: «ЭСК P фон знак» консолью, T-72
; заново грузит её из FFBF/FFC0.
T_DONE: LXI  H,0F8B9h           ; вывод знака - как был
        SHLD 0F80Ah
        LDA  0FF59h             ; щелчок - на место
        CPI  0C3h
        JNZ  tdn1
        LXI  H,3026h
        SHLD 0FF58h
        LXI  H,2EAFh
        SHLD 0FF5Ah
tdn1:   LDA  PALSET
        ORA  A
        RZ
        CALL T_COLG
        JMP  tcl1
; Знак E - консоли мимо разбора БДОС (ф. 6): ф. 2 разворачивает 09h в
; пробелы до колонки, кратной 8, - цвет 09 в «ЭСК P» рвал последовательность,
; и прочее печаталось поверх экрана. FD-FF у ф. 6 T-72 - не вывод (FF -
; ввод, FE - опрос): их - ф. 2.
CONOUT: MOV  A,E
        CPI  0FDh
        MVI  C,6
        JC   BDOS
        MVI  C,2
        JMP  BDOS

T_GSCR: LDA  0FFABh            ; прерывание T-72 пишет её в порт 3 каждый кадр
        RET
T_SSCR: STA  0FFABh
        OUT  03h
        RET

; ---- запуск команды с возвратом (как CO, проба 4) -------------------------
; Команда - в строку ПКК (DF14: длина, знаки, ВК), ввод строки ПКК (операнд
; по C05D) - на ловушку RHK1: ПКК зовёт её вместо ввода, строка уже лежит.
; Ловушка ставит на горячий старт (DA31) переход на код возврата по DF63, тот
; после программы кладёт в строку ПКК «C:FM» (D:FM, если дом FM - D:) и пользователя 0 (DE60 - его
; ячейка у T-72): FM.COM лежит у пользователя 0, а команда могла работать у
; другого - у CO тут «C:CO?». Код возврата обязан уложиться в DF63-DF93:
; дальше, с DF94, - ячейки самой ПКК. Отсюда и предел команды: DF15-DF61,
; 77 знаков.
T_RUN:  MOV  A,B
        CPI  2
        JZ   trscr
        PUSH PSW                ; 0 - без возврата
        LXI  D,0DF15h           ; знаки
        MVI  B,0
tr1:    MOV  A,M
        ORA  A
        JZ   tr2
        STAX D
        INX  H
        INX  D
        INR  B
        MOV  A,B
        CPI  77
        JC   tr1
tr2:    MVI  A,0Dh
        STAX D
        MOV  A,B
        STA  0DF14h
        CALL rhome
        LXI  H,RHK1
        POP  PSW
        ORA  A
        JNZ  tr4
        LXI  H,RHK0             ; без возврата (CO 2066)
tr4:    SHLD 0C05Dh
        JMP  0
RHK0:   PUSH H
        LXI  H,0C713h
        SHLD 0C05Dh
        POP  H
        RET
RHK1:   CALL RHK0               ; ввод строки - на место
        PUSH H
        CALL trs2               ; DA31: JMP DF63
        POP  H
        RET
; B = 2: код возврата - на DF63 и DA31 = JMP DF65 (CO 203A): после
; тёплого старта ПКК выполнит C:FM.
trscr:  CALL rhome
trs2:   LXI  H,0DF63h
        SHLD 0DA32h
        MVI  A,0C3h
        STA  0DA31h
        RET
tnop:
T_UNRG: RET
; Код возврата - на DF63, буква дома FM - в его «C:FM».
rhome:  LXI  H,RETCODE
        LXI  D,0DF63h
        MVI  B,RETEND-RETBEG
tr3:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  tr3
        LDA  HOME
        ADI  'A'-1
        STA  RHL+2
        RET

T_COLG: LDA  0FFBFh             ; ESC P кладёт их сюда
        MOV  B,A
        LDA  0FFC0h
        MOV  C,A
        ORA  A
        RET

; Цвета: ESC P фон знаки, как CO 151F. С блиттером цвета - свои (COLORS).
T_COLR: LDA  SCKIND
        CPI  1
        RNZ
tcl1:   PUSH B
        MVI  E,1Bh
        CALL CONOUT
        MVI  E,'P'
        CALL CONOUT
        POP  B
        PUSH B
        MOV  E,B
        CALL CONOUT
        POP  B
        MOV  E,C
        JMP  CONOUT


RETCODE:
        PHASE 0DF63h
RETBEG: LXI  H,RHOOK            ; ввод строки ПКК - на RHOOK
        SHLD 0C05Dh
        LXI  H,0E176h           ; горячий старт - снова как был
        SHLD 0DA32h
        MVI  A,31h              ; LXI SP
        STA  0DA31h
        JMP  0DA34h
RHOOK:  LXI  H,0C713h           ; строка ПКК: «C:FM», ВК (HL ПКК после
                                ; ввода берёт заново - беречь не надо)
        SHLD 0C05Dh
RHL:    LXI  H,4304h            ; 04, 'C' (буква - HOME, rhome)
        SHLD 0DF14h
        LXI  H,463Ah            ; ':', 'F'
        SHLD 0DF16h
        LXI  H,0D4Dh            ; 'M', ВК
        SHLD 0DF18h
        XRA  A                  ; пользователь 0
        STA  0DE60h
        RET
RETEND:
        DEPHASE

; ---- дискеты НЖМД (co-src/hdprobe.asm, hdinfo.asm, hdcmd.asm) ----------------
; Таблица оборудования T-72: FFC9 - дисков (3, 4), FFCA - дискет НЖМД (0 -
; нет), FFCC/FFCE - адреса записей дискет A:/B: (слово номера - первое),
; FFD0 - BCh или C0h. Признака у таблицы нет: старые сборки - мимо по
; сочетанию значений, как у CO.
T_HDG:  LDA  0FFC9h
        CPI  3
        RC
        CPI  5
        CMC
        RC
        LDA  0FFD0h
        CPI  0BCh
        JZ   thg1
        CPI  0C0h
        STC
        RNZ
thg1:   LDA  0FFCDh
        CPI  0E0h
        RC
        LHLD 0FFCAh
        MOV  A,H
        ORA  L
        STC
        RZ                      ; дискет нет
        PUSH H
        LXI  H,0FFCCh
        MOV  A,E
        ORA  A
        JZ   thg2
        INX  H
        INX  H
thg2:   MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG                    ; HL - номер
        POP  D
        ORA  A
        RET

; Назначить - командой ОС «9» через E218 (как CO docmd): ФУБ 005C - диск
; (1 A:, 2 B:), имя - 4 16-ричных знака номера, 0080 - длина. Команда сама
; сбрасывает дисковый буфер и снимает ту же дискету с другого диска. Печатает
; ПС консолью: на последней строке консоль прокрутила бы экран и стёрла
; полосу - курсор консоли ставим в строку 0 (FFAC - строка, FFA9 - её линия,
; как ESC Y у T-72 F600), сдвиг всё равно возвращаем.
T_HDS:  LDA  0FFABh
        PUSH PSW
        SUI  0Ah
        STA  0FFA9h
        XRA  A
        STA  0FFACh
        PUSH H
        MOV  A,E
        INR  A
        STA  005Ch
        LXI  H,005Dh
        MVI  B,11
ths1:   MVI  M,' '
        INX  H
        DCR  B
        JNZ  ths1
        POP  H
        LXI  D,005Dh
        MOV  A,H
        CALL ths2
        MOV  A,L
        CALL ths2
        MVI  A,4
        STA  0080h
        LXI  H,0F8B9h           ; команда печатает мимо БДОС - вывод системе
        SHLD 0F80Ah
        MVI  B,0
        MVI  A,9
        CALL 0E218h
        CALL te0
        POP  PSW
        JMP  T_SSCR
ths2:   PUSH PSW
        RRC
        RRC
        RRC
        RRC
        CALL ths3
        POP  PSW
ths3:   ANI  0Fh
        ADI  90h
        DAA
        ACI  40h
        DAA
        STAX D
        INX  D
        RET

PALSET: .db  0
PALT:   .ds  16
        END
