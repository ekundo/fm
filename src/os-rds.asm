; Драйвер ОС для RDS 3.10, режим 0. Встаёт в OSDRV, входы - в layout.inc.
; Разбор - docs/fm-design.md, разделы 1 и 5.
;
; Блок данных BIOS дисплея RDS (disp.asm, от XX): COLOR +4 (16 ячеек), SETCOL
; +3, KEYCNT +1Fh, KEYPNT +21h, KEYBUF +22h (8 байт). Лежит в странице
; резидента (порт 10h = 20h), адрес - по [A002h] + 1Eh.

        INCLUDE layout.inc
        ORG  OSDRV
        JMP  R_INIT
        JMP  R_KEY
        JMP  R_WOFF
        JMP  R_WON
        JMP  R_PAL
        JMP  R_DONE
        JMP  R_GSCR
        JMP  R_SSCR
        JMP  R_RUN
        JMP  R_UNRG
        JMP  R_COLR
        JMP  R_COLG
        JMP  R_HDG
        JMP  R_HDS
        JMP  R_ETRP
        JMP  R_DRDY

; Перехват ошибок диска - rdstrap.inc в E000h. CY - пустой дисковод сперва
; проверить R_DRDY: RDS ждёт его дольше.
R_ETRP: CALL 0E006h
        STC
        RET

; Готов ли дисковод - как RDS MOTOR (b7h.inc): выбрать его (порт 1Ch:
; номер, разряд 2 - сторона 0) и ждать, пока ВГ93 снимет «не готов» (разряд
; 7 порта 1Bh). RDS ждёт 65536 оборотов и спрашивает «ДИСК НЕ ГОТОВ»; мы так
; же долго ждём и молча отвечаем CY. Перед своим обменом RDS выводит в 1Ch
; своё сама.
R_DRDY: PUSH PSW                ; дискета винчестера - готов
        MOV  E,A
        CALL R_HDG
        JC   rdy0
        MOV  A,H
        ORA  L
        JZ   rdy0
        POP  PSW
        ORA  A
        RET
rdy0:   POP  PSW
        ANI  1
        ORI  04h
        MOV  B,A
        LXI  H,DRDYN            ; до 0,5 с (было 65536 оборотов - 2,5 с)
rdy1:   MOV  A,B
        OUT  1Ch
        IN   1Bh
        RLC
        RNC
        XTHL
        XTHL
        XTHL
        XTHL
        DCX  H
        MOV  A,H
        ORA  L
        JNZ  rdy1
        STC
        RET

R_INIT: MVI  A,0C9h             ; перехват поставит hboot (rdstrap.inc), пока - RET
        STA  0E003h
        STA  0E006h
        XRA  A
        STA  PALSET
        DI
        MVI  A,20h
        OUT  10h
        LHLD 0A002h
        LXI  D,1Eh
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD DBLK
; COLOR переживает сброс машины: RDS.COM на C: берёт резидент с квазидиска как
; есть. Сбросили при работе FM - там наша палитра (или чёрная), и на выходе
; она вернулась бы как системная: мусор или чёрный экран. Цвета консоли -
; ячейки i & 6 = 0 фоном, прочие знаками, фон не равен знакам; иначе -
; белым по чёрному, как у RDS с загрузки.
        LXI  D,4
        DAD  D
        MOV  B,M
        INX  H
        INX  H
        MOV  C,M
        DCX  H
        DCX  H
        MOV  A,B
        CMP  C
        JZ   ri3
        XRA  A
ri1:    MOV  E,A
        ANI  6
        MOV  A,B
        JZ   ri2
        MOV  A,C
ri2:    CMP  M
        JNZ  ri3
        INX  H
        INR  E
        MOV  A,E
        CPI  16
        JC   ri1
        JMP  SCREND
ri3:    LXI  B,00FFh
        JMP  rcset

; Клавиша - прямо из кольца RDS, как её INKEY. Через BIOS (TSKEY) нельзя:
; он рисует курсор консоли XOR-ом поверх нашей картинки. Коды - как у T-72:
; у RDS «влево-вверх» - 0Bh, СТР - 0Ch, у T-72 - 0Ch и 1Fh.
; POVTK (+2Eh) - сколько кадров клавишу держат: RDS повторяет её с 50, это 1 с.
; Не даём счётчику быть меньше KRRDS - остаётся 0,3 с, как у T-72 (os-t72.asm).
R_KEY:  CALL SCRADR             ; HL - +19h
        LXI  D,2Eh-19h
        DAD  D                  ; POVTK
        MVI  A,KRRDS-1
        CMP  M
        JC   rk0
        MVI  M,KRRDS
rk0:    LXI  D,1Fh-2Eh
        DAD  D                  ; KEYCNT
        MOV  A,M
        ORA  A
        MVI  B,0FFh
        JZ   rk1
        DCR  M
        INX  H
        INX  H                  ; KEYPNT
        MOV  A,M
        MOV  C,A
        INR  A
        ANI  7
        MOV  M,A
        INX  H                  ; KEYBUF
        MVI  B,0
        DAD  B
        MOV  B,M
rk1:    CALL SCREND
        MOV  A,B
        CPI  0Ch
        JNZ  rk2
        MVI  A,1Fh              ; СТР
        RET
rk2:    CPI  0Bh
        RNZ
        MVI  A,0Ch              ; влево-вверх
        RET

; Окно: у RDS прерывание после себя ставит порт 10h из [003Bh] - держать её
; равной порту.
R_WOFF: DI
        XRA  A
        OUT  10h
        STA  003Bh
        RET
R_WON:  MVI  A,WIN
        OUT  10h
        STA  003Bh
        EI
        RET

; Палитра: COLOR и SETCOL = 80h - прерывание RDS само грузит её в начале
; кадров, пока SETCOL не ноль. Прежние цвета - в PSAVE (один раз).
R_PAL:  PUSH H
        CALL SCRWIN
        MVI  M,80h              ; SETCOL
        INX  H
        PUSH H                  ; COLOR
        LDA  PALSET
        ORA  A
        LXI  D,PSAVE            ; сохранить системные
        MVI  B,16
        CZ   COPY
        POP  D
        POP  H
        MVI  B,16
        CALL COPY
        MVI  A,1
        STA  PALSET
        JMP  SCREND

R_DONE: CALL 0E003h             ; перехват ошибок диска - снять
        LDA  PALSET
        ORA  A
        RZ
        LXI  H,PSAVE            ; PALSET = 1: R_PAL их не перезапишет
        CALL R_PAL
        XRA  A
        STA  PALSET
        RET

COPY:   MOV  A,M                ; B байт из HL в DE
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  COPY
        RET

DBLK:   .dw  0
; Сдвиг экрана - SCROLL блока данных (+19h): прерывание RDS пишет его в
; порт 3 каждый кадр.
R_GSCR: CALL SCRADR
        MOV  B,M
        CALL SCREND
        MOV  A,B
        RET
R_SSCR: MOV  B,A
        CALL SCRADR
        MOV  M,B
        MOV  A,B
        OUT  03h
SCREND: MVI  A,WIN
        OUT  10h
        EI
        RET
SCRADR: LXI  D,19h
scra1:  DI
        MVI  A,20h
        OUT  10h
        LHLD DBLK
        DAD  D
        RET

; ---- запуск команды с возвратом (проба 4) -----------------------------------
; Альтернативный CCP RDS - C:FM.COM (ф. 80h, B = 11, DE - ФУБ): после
; каждой команды RDS грузит его снова. Команда основному CCP - строкой в
; 0080h (ВК, ПС, 1Ah) и ф. 80h, B = 10.
; Перенаправление «>файл» у RDS подменяет вход BIOS CONOUT (CBIOS+0Ch = AE0Ch,
; b7h.inc COUT), а BDOS выводит знак мимо него - прямо драйвером дисплея
; (bdos.inc AA148 CALL PRINTC, функция 6 - JMP PRINTC). Поэтому в файл не
; попадало ничего. Направляем оба вызова через AE0Ch: без перенаправления там
; JMP PRINTC, то есть ничего не меняется; BC вход сохраняет (COUPRN). Правим,
; только если на месте ровно ожидаемые байты RDS 3.10.
rpatch: CALL SCRWIN
        LXI  H,0A159h
        MVI  B,0CDh
        CALL rpt1
        LXI  H,0A2E6h
        MVI  B,0C3h
        CALL rpt1
        JMP  SCREND
rpt1:   MOV  A,M
        CMP  B
        RNZ
        INX  H
        MOV  A,M
        CPI  09h
        RNZ
        INX  H
        MOV  A,M
        CPI  0CAh
        RNZ
        MVI  M,0AEh
        DCX  H
        MVI  M,0Ch
        RET

R_RUN:  PUSH H
        MOV  A,B
        ORA  A
        JZ   rr0                ; без возврата
        PUSH B
        LDA  HOME               ; свой CCP - FM.COM с дома FM
        STA  FCBME
        MVI  C,80h
        MVI  B,11
        LXI  D,FCBME
        CALL BDOS
        POP  B
        MOV  A,B                ; B = 2: только свой CCP (заставка)
        CPI  2
        JNZ  rr01
        POP  H
        RET
rr01:
rr0:    CALL rpatch
        POP  H
        MOV  A,M                ; «<пакет» (FM.EXT, меню): у RDS «<» нет,
        CPI  '<'                ; BAT-файл запускается по имени
        JNZ  rr00
        INX  H
rr00:   LXI  D,0080h
        MVI  B,0
rr1:    MOV  A,M
        ORA  A
        JZ   rr2
        STAX D
        INX  H
        INX  D
        INR  B
        MOV  A,B
        CPI  120
        JC   rr1
rr2:    MVI  A,0Dh
        STAX D
        INX  D
        MVI  A,0Ah
        STAX D
        INX  D
        MVI  A,1Ah
        STAX D
        MVI  C,80h
        MVI  B,10
        CALL BDOS
        JMP  0
; Свой CCP - снять (ф. 80h, B = 12, E = 0).
; Цвета консоли: блок данных дисплея, COLOR (+4): 0, 1, 8, 9 - фон, прочие
; - знаки; так их ставит ESC P у RDS (disp.asm ESCCLR). SETCOL = 80h -
; прерывание загрузит. С блиттером цвета свои (COLORS) - не трогаем.
R_COLG: LDA  PALSET             ; палитру уже меняли мы: в COLOR - наша (или
        ORA  A                  ; чёрная), системная - в PSAVE
        JZ   rcg0
        LDA  PSAVE
        MOV  B,A
        LDA  PSAVE+2
        MOV  C,A
        ORA  A
        RET
rcg0:   CALL SCRWIN
        INX  H
        MOV  B,M                ; COLOR+0 - фон
        INX  H
        INX  H
        MOV  C,M                ; COLOR+2 - знаки
        JMP  SCREND             ; CY = 0 с ORA A
R_COLR: LDA  SCKIND
        CPI  1
        RNZ
rcset:  CALL SCRWIN
        MVI  M,80h              ; SETCOL
        INX  H
        MVI  D,2
rc1:    MOV  M,B
        INX  H
        MOV  M,B
        INX  H
        MVI  E,6
rc2:    MOV  M,C
        INX  H
        DCR  E
        JNZ  rc2
        DCR  D
        JNZ  rc1
        JMP  SCREND
; DI, окно - на ОЗУ ОС, HL - SETCOL (+3) блока данных.
SCRWIN: LXI  D,3
        JMP  scra1

R_UNRG: MVI  C,80h
        MVI  B,12
        MVI  E,0
        JMP  BDOS
FCBME:  .db  3,'FM      COM'
        .ds  24

; ---- дискеты НЖМД: функции 80h, B = 0Eh (GETHDD) и 0Fh (SETHDD) ------------
; GETHDD: E - диск (0 A:, 1 B:) -> HL номер, DE сколько дискет (0 - НЖМД
; нет). SETHDD: диск - байт 0004 целиком (как делает ССР, команда HDD), DE
; - номер; A = 0 - назначено.
R_HDG:  MVI  C,80h
        MVI  B,0Eh
        CALL BDOS
        MOV  A,D
        ORA  E
        STC
        RZ
        MOV  A,D
        INR  A
        JNZ  rhg1
        MOV  A,E
        INR  A
        STC
        RZ                      ; FFFF - тоже нет
rhg1:   ORA  A
        RET
; Назначить, как команда «9» T-72 (_E200h.asm P_Ex01): та же дискета на
; другом диске - ему 0 (дисковод), иначе у BDOS две карты занятых блоков
; одного места и файлы ложатся друг на друга. RDS SETHDD этого не делает,
; не сбрасывает и диски: после назначения - ф. 37 для A: и B:, чтобы BDOS
; перечитал карту блоков новой дискеты.
R_HDS:  PUSH H
        PUSH D
        MOV  A,E
        XRI  1
        MOV  E,A
        CALL R_HDG
        POP  D
        POP  B
        JC   rhs1
        MOV  A,H
        CMP  B
        JNZ  rhs1
        MOV  A,L
        CMP  C
        JNZ  rhs1
        ORA  H
        JZ   rhs1
        PUSH B
        PUSH D
        MOV  A,E
        XRI  1
        MOV  E,A
        LXI  H,0
        CALL rhset
        POP  D
        POP  B
rhs1:   MOV  H,B
        MOV  L,C
        CALL rhset
        LXI  D,3
        MVI  C,37
        JMP  BDOS
rhset:  LDA  0004h
        PUSH PSW
        MOV  A,E
        STA  0004h
        XCHG
        MVI  C,80h
        MVI  B,0Fh
        CALL BDOS
        POP  PSW
        STA  0004h
        RET

PALSET: .db  0
PSAVE:  .ds  16
        END
