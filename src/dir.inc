; Каталог диска -> список панели, как у CO (co-src/co.asm 19E8-1D5B).
; Подключается в core.asm.
;
; Список панели p - с PANELS + p * PLSIZE, до 128 записей по 14 байт:
;   +0  имя, 8 байт как в каталоге (со старшими разрядами);
;   +8  метка: 20h или B_MARK (отмечен);
;   +9  тип, 3 байта как в каталоге: старшие разряды - признаки (R/O, SYS,
;       третий); CO их не снимает и печатает как есть;
;   +12 размер, КБ (байт, как у CO: переполнение молчит);
;   +13 строка каталога другого пользователя: 80h | номер; у файла - 0.
; Строки других пользователей (0..15, кроме своего, у кого на диске есть
; записи) - в начале списка по возрастанию номера, файлы - за ними,
; отсортированные.
;
; Записи читаем поиском БДОС с «?» вместо диска (ф. 17/18): так приходят
; записи всех пользователей. Экстенты одного файла склеиваются по имени и
; типу вместе со старшими разрядами (как FIX16K). Размер в КБ - как у CO
; (1A9E): экстент * 16 + записи последнего экстента, округлённые до блока,
; / 8; берётся наибольший. Системные файлы при «Спрятаны» в список не идут,
; а счётчик скрытых растёт на каждый их экстент - как у CO.

PLSIZE  EQU  128*14
DENT    EQU  14
E_MARK  EQU  8
E_KB    EQU  12
E_USR   EQU  13

; То же, что DIRLOAD, когда в панель попал другой диск или дискета: у её
; пользователя там ни одной записи - панель уходит к пользователю 0 (issue 1;
; CO оставлял пустого). После удаления последнего файла пользователь прежний:
; иначе следующая копия с соседней панели молча легла бы пользователю 0.
DIRLDU: CALL DIRLOAD
        LDA  DUSR               ; 0 - и после ошибки диска
        ORA  A
        RZ
        MOV  E,A
        MVI  D,0
        LXI  H,USEEN
        DAD  D
        MOV  A,M
        ORA  A
        RNZ
        LDA  DPAN
        PUSH PSW
        CALL PANPTR
        INX  H
        MVI  M,0                ; P_USR
        CALL DRAWCMD            ; «1A>» -> « A>»
        POP  PSW
; Прочитать каталог панели A (0/1).
DIRLOAD:
        STA  DPAN
        CALL PANSET             ; DLIST и прочее - по DPAN
        XRA  A
        STA  DCNT
        STA  DHID
        LXI  H,USEEN
        MVI  B,16
        CALL MFILL
; Пустой дисковод - пустая панель с «Ошибка диска» (CO 0F33: « Диск Error »), без вопроса
; ОС: у T-72 перехват ошибки диска, как CO 12A7; у RDS - проба готовности.
        LXI  H,0
        DAD  SP
        SHLD DLSP
        LXI  H,dlerr
        CALL OS_ETRP
        JNC  dl2b
        LDA  DDRV
        CPI  2
        JNC  dl2b
        CALL OS_DRDY
        JC   dlerr
dl2b:   CALL dhopen             ; дискета НЖМД - прямо с винта, мимо БДОС
        LXI  H,dhpar
        JNC  dl2c
        LDA  DDRV               ; диск - выбрать
        MOV  E,A
        MVI  C,14
        CALL BDOS
        MVI  C,31               ; параметры диска: BSH, BLM, DSM, AL0/AL1
        CALL BDOS
dl2c:   INX  H
        INX  H
        MOV  A,M
        STA  DBSH
        INX  H
        MOV  A,M
        STA  DBLM
        INX  H
        INX  H
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD DDSM
        XCHG
        INX  H                  ; DRM
        INX  H
        INX  H
        MOV  E,M                ; AL0, AL1 - первые биты карты
        INX  H
        MOV  D,M
        PUSH D
        LXI  H,DBMP             ; карта - нули, 512 байт
        XRA  A
        MOV  B,A
        CALL MFILL
        CALL MFILL
        POP  D
        LXI  H,DBMP
        MOV  M,E
        INX  H
        MOV  A,M
        ORA  D
        MOV  M,A
        LDA  dhon
        ORA  A
        JNZ  dh0
        LXI  D,WBUF
        MVI  C,26
        CALL BDOS
        LXI  H,FCBQ             ; «?» - все записи каталога
        MVI  A,'?'
        MVI  B,13
        CALL MFILL
        XRA  A
        MVI  B,23
        CALL MFILL
        LXI  D,FCBQ
        MVI  C,17
dl5:    CALL BDOS
        CPI  0FFh
        JZ   dl9
        RRC                     ; запись каталога - WBUF + 32*A, A = 0..3
        RRC
        RRC
        MOV  L,A
        MVI  H,WBUF >> 8
        CALL DREC
        JZ   dl9
        LXI  D,FCBQ
        MVI  C,18
        JMP  dl5
dl9:    CALL DSORT
        MVI  C,15               ; строки пользователей 15..0 - в начало
        MVI  B,0                ; (B - сколько вставили)
dl10:   LDA  DUSR
        CMP  C
        JZ   dl11
        MOV  E,C
        MVI  D,0
        LXI  H,USEEN
        DAD  D
        MOV  A,M
        ORA  A
        JZ   dl11
        PUSH B
        CALL DINSU
        POP  B
        INR  B
dl11:   DCR  C
        JP   dl10
        PUSH B
        CALL DFREE
        POP  B
dlfin:  SHLD DFRE
        PUSH B
        LXI  H,0
        CALL OS_ETRP
        POP  B
        CALL dlup               ; и с ошибкой «..» - иначе дискету не сменить
        MOV  A,B
        STA  DNUS
        JMP  PANPUT             ; итоги - в переменные панели
dlerr:  LHLD DLSP
        SPHL
        XRA  A
        STA  DCNT
        STA  DHID
        STA  DUSR               ; DIRLDU: пользователя не менять
        MOV  H,A
        MOV  L,A
        MOV  B,A
        JMP  dlfin
; Каталог дискеты НЖМД - 8 секторов ATA. Через БДОС он шёл 35-50 кадров на 50
; файлов: вход на диск читает его целиком, а каждая ф. 18 копирует 128 байт.
; Несписанное: RDS пишет каталог сразу (b7h.inc DRIV40), в буфере у неё только
; данные файлов; T-72 держит последний сектор у себя - E203h пишет его.
; CY - на диске не дискета НЖМД. Иначе HLBA - её каталог, dhon = 1.
dhopen: XRA  A
        STA  dhon
        LDA  DDRV
        CPI  2
        CMC
        RC
        MOV  E,A
        CALL OS_HDG
        RC
        MOV  A,H
        ORA  L
        STC
        RZ                      ; 0000 - дисковод
        PUSH H
        LDA  OSKIND
        STA  dhon
        DCR  A
        CZ   0E203h
        POP  H
        CALL HDSEEK
        ORA  A
        RET
dh0:    MVI  B,8
dh1:    PUSH B
        LXI  H,HDBUF
        CALL HDRD
        JNZ  dlerr
        LXI  H,HDBUF
dh2:    CALL DREC
        JZ   dh4
        LXI  D,32
        DAD  D
        MOV  A,H
        CPI  (HDBUF+512) >> 8
        JNZ  dh2
        LXI  D,1
        CALL HDADD
        POP  B
        DCR  B
        JNZ  dh1
        JMP  dl9
dh4:    POP  B
        JMP  dl9
dhon:   .db  0
; Запись каталога HL - в карту блоков и в список; HL цел. Z - E5 E5: запись ни
; разу не занята, каталог кончился, дальше - что угодно (CO 1E47: обход до
; неё, остальное - F5). Иначе мусор за концом шёл в список файлов и строки
; «. user N dir».
DREC:   MOV  A,M
        CPI  0E5h
        JNZ  dr1
        INX  H
        CMP  M
        DCX  H
        RZ
dr1:    PUSH H
        CALL DBLKS
        POP  H
        PUSH H
        CALL DENTRY
        POP  H
        ORI  1
        RET
; B байт A с HL.
MFILL:  MOV  M,A
        INX  H
        DCR  B
        JNZ  MFILL
        RET
; Параметры диска дискеты НЖМД - одни у T-72 (D_E935) и RDS (PARA).
dhpar:  .dw  40
        .db  4, 15, 0
        .dw  187h, 127
        .db  0C0h, 0
; A: и B: на дискете НЖМД - первой строкой «..»: родитель дискеты - список
; дискет винчестера (ВК; затея владельца, у CO нет). B - строк вставлено.
dlup:   LDA  DDRV
        CPI  2
        RNC
        MOV  E,A
        PUSH B
        CALL OS_HDG
        POP  B
        RC
        MVI  C,40h              ; E_USR = C0h
        PUSH B
        CALL DINSU
        POP  B
        INR  B
        RET
DLSP:   .dw  0

; Запись каталога по HL -> список.
DENTRY: MOV  A,M
        CPI  32
        RNC                     ; пустая (E5h) или не файл
        MOV  B,A                ; пользователь (0..15, и свой) - запомнить
        CPI  16
        RNC
        MOV  E,A
        MVI  D,0
        PUSH H
        LXI  H,USEEN
        DAD  D
        MVI  M,1
        POP  H
        LDA  DUSR
        CMP  B
        RNZ                     ; чужой
        INX  H                  ; HL - имя
        MOV  A,M                ; с пробела или знака меньше - не файл (у
        ANI  7Fh                ; 0001_Boot платы записи из нулей шли в
        CPI  21h                ; список пустыми строками)
        RC
        SHLD DNAME
        LXI  D,9                ; системный?
        DAD  D
        MOV  A,M
        ORA  A
        JP   de0
        LDA  DSHOW
        ORA  A
        JNZ  de0
        LXI  H,DHID             ; спрятан: в счётчик, по экстенту
        INR  M
        RET
de0:    LHLD DLIST              ; уже есть в списке?
        LDA  DCNT
        MOV  C,A
de2:    MOV  A,C
        ORA  A
        JZ   de5
        PUSH H
        XCHG
        LHLD DNAME
        MVI  B,8                ; имя
de3:    LDAX D
        CMP  M
        JNZ  de4
        INX  H
        INX  D
        DCR  B
        JNZ  de3
        INX  D                  ; метка - мимо
        MVI  B,3                ; тип
de3b:   LDAX D
        CMP  M
        JNZ  de4
        INX  H
        INX  D
        DCR  B
        JNZ  de3b
        POP  H                  ; нашли - HL: запись списка
        JMP  de7
de4:    POP  H
        LXI  D,DENT
        DAD  D
        DCR  C
        JMP  de2
de5:    LDA  DCNT               ; новый
        CPI  128
        RNC                     ; места нет
        INR  A
        STA  DCNT
        DCR  A
        LHLD DLIST
        CALL DLADR
        PUSH H
        XCHG
        LHLD DNAME
        MVI  B,8
        CALL CPYB
        MVI  A,' '              ; метки нет
        STAX D
        INX  D
        MVI  B,3
        CALL CPYB
        XRA  A
        STAX D                  ; КБ
        INX  D
        STAX D                  ; не строка пользователя
        POP  H
de7:    PUSH H                  ; КБ = экстент*16 + ((зап + BLM) & ~BLM) / 8
        LHLD DNAME
        LXI  D,11
        DAD  D
        MOV  A,M                ; экстент
        ANI  1Fh
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  B,A
        INX  H
        INX  H
        INX  H
        LDA  DBLM
        MOV  C,A
        ADD  M                  ; записей
        MOV  E,A
        MOV  A,C
        CMA
        ANA  E
        RRC
        RRC
        RRC
        ANI  1Fh
        ADD  B
        MOV  B,A
        POP  H
        PUSH H
        LXI  D,E_KB             ; наибольший
        DAD  D
        MOV  A,B
        CMP  M
        JC   de8
        MOV  M,A
de8:    POP  H
        RET

; Вставить в начало списка строку пользователя C: «. user N dir» (C = 40h -
; «..», список дискет НЖМД).
DINSU:  LDA  DCNT
        CPI  128                ; полон - последняя теряется, как у CO
        JC   du1
        DCR  A
du1:    MOV  B,A                ; сдвинуть B записей на одну вниз (с конца)
        PUSH B
        LHLD DLIST
        CALL DLADR              ; HL - за последней сдвигаемой
        DCX  H                  ; последний байт сдвигаемых
        LXI  D,DENT
        PUSH H
        DAD  D
        XCHG                    ; DE - куда
        POP  H                  ; HL - откуда
        POP  B
        MOV  A,B
        ORA  A
        JZ   du3
du2:    PUSH B
        MVI  B,DENT
du2b:   MOV  A,M
        STAX D
        DCX  H
        DCX  D
        DCR  B
        JNZ  du2b
        POP  B
        DCR  B
        JNZ  du2
du3:    LHLD DLIST              ; запись 0
        MVI  M,'.'
        INX  H
        MVI  A,' '
        MVI  B,11
        CALL MFILL
        MVI  M,0
        INX  H
        MOV  A,C
        ORI  80h
        MOV  M,A
        LDA  DCNT
        CPI  128
        RNC
        INR  A
        STA  DCNT
        RET

; ---- сортировка Шелла (CO 1AEF): шаг пополам; режим DSORTM: 1 - по
; имени (12 байт), 2 - по типу (тип, затем 12 байт), 3 - по размеру (затем
; по имени), 4 - как в каталоге.
DSORT:  LDA  DSORTM
        CPI  4
        RNC
        LDA  DCNT
        CPI  2
        RC
        ORA  A                  ; шаг = n / 2
        RAR
        STA  SGAP
ds1:    LXI  H,0                ; -14 * шаг: от e[j] к e[j-шаг]
        LDA  SGAP
        CALL DLADR
        XRA  A
        SUB  L
        MOV  L,A
        SBB  A
        SUB  H
        MOV  H,A
        SHLD SK
        LDA  SGAP               ; i = шаг .. n-1
        STA  SI
ds2:    LDA  SI
        STA  SJ
        LHLD DLIST
        CALL DLADR              ; HL - e[j]
ds3:    LDA  SGAP               ; j >= шаг и e[j-шаг] > e[j] - обмен
        MOV  B,A
        LDA  SJ
        SUB  B
        JC   ds4
        STA  SJ
        XCHG
        LHLD SK
        DAD  D
        XCHG                    ; DE - e[j-шаг]
        PUSH H
        PUSH D
        CALL DCMP               ; C - e[j] < e[j-шаг]
        POP  D
        POP  H
        JNC  ds4
        PUSH D
        MVI  B,DENT             ; обмен
ds5:    LDAX D
        MOV  C,M
        MOV  M,A
        MOV  A,C
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ds5
        POP  H
        JMP  ds3
ds4:    LDA  DCNT
        MOV  B,A
        LDA  SI
        INR  A
        STA  SI
        CMP  B
        JC   ds2
        LDA  SGAP
        ORA  A
        RAR
        STA  SGAP
        JNZ  ds1
        RET

; HL, DE - записи. C - (HL) раньше (DE) в порядке DSORTM.
DCMP:   LDA  DSORTM
        CPI  2
        JZ   dc2
        CPI  3
        JZ   dc3
dc1:    MVI  B,12               ; по имени: имя, метка, тип
dc1b:   LDAX D
        MOV  C,A
        MOV  A,M
        CMP  C
        RNZ                     ; C - (HL) меньше
        INX  H
        INX  D
        DCR  B
        JNZ  dc1b
        RET                     ; равны: C = 0
dc2:    PUSH H                  ; по типу
        PUSH D
        LXI  B,9
        DAD  B
        XCHG
        DAD  B
        XCHG
        MVI  B,3
dc2b:   LDAX D
        MOV  C,A
        MOV  A,M
        CMP  C
        JNZ  dc9
        INX  H
        INX  D
        DCR  B
        JNZ  dc2b
        POP  D
        POP  H
        JMP  dc1
dc3:    PUSH H                  ; по размеру
        PUSH D
        LXI  B,E_KB
        DAD  B
        XCHG
        DAD  B
        XCHG
        LDAX D
        MOV  C,A
        MOV  A,M
        CMP  C
        JNZ  dc9
        POP  D
        POP  H
        JMP  dc1
dc9:    POP  D
        POP  H
        RET

; HL = HL + A * 14.
DLADR:  PUSH D
        XCHG
        MOV  L,A
        MVI  H,0
        DAD  H                  ; + 2A
        XCHG
        DAD  D
        XCHG
        DAD  H                  ; + 4A
        XCHG
        DAD  D
        XCHG
        DAD  H                  ; + 8A
        DAD  D
        POP  D
        RET

; Блоки записи каталога HL -> карта DBMP. Свободная запись (E5h) и
; служебные (пользователь > 31) - мимо.
DBLKS:  MOV  A,M
        CPI  32
        RNC
        LXI  D,16
        DAD  D
        MVI  C,16
        LDA  DDSM+1             ; DSM > 255 - указатели по 2 байта
        ORA  A
        JZ   dbk1
        MVI  C,8
dbk1:   MOV  E,M
        INX  H
        MVI  D,0
        ORA  A
        JZ   dbk2
        MOV  D,M
        INX  H
dbk2:   PUSH PSW
        PUSH H
        PUSH B
        CALL DBSET
        POP  B
        POP  H
        POP  PSW
        DCR  C
        JNZ  dbk1
        RET
; Блок DE (0 - нет; за DSM - мимо) -> бит карты.
DBSET:  MOV  A,D
        ORA  E
        RZ
        LHLD DDSM
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        RC
        MOV  A,E
        ANI  7
        MOV  B,A
        MVI  C,3                ; байт = DE / 8
dbs1:   MOV  A,D
        ORA  A
        RAR
        MOV  D,A
        MOV  A,E
        RAR
        MOV  E,A
        DCR  C
        JNZ  dbs1
        LXI  H,DBMP
        DAD  D
        MVI  A,80h              ; блок 0 - старший разряд, как в AL0
        INR  B
dbs2:   DCR  B
        JZ   dbs3
        RRC
        JMP  dbs2
dbs3:   ORA  M
        MOV  M,A
        RET

; Свободно на диске, КБ -> HL: нули карты DBMP на блоках 0..DSM. Карту
; собирает DIRLOAD по указателям записей каталога. Вектор распределения ОС
; (ф. 27) не годится: у T-72 он после выбора дискеты пуст (только блоки
; каталога), и выходило 780 КБ вместо 508, как у CO.
DFREE:  LHLD DDSM
        INX  H
        XCHG                    ; блоков
        LXI  H,DBMP
        LXI  B,0                ; свободных
fr1:    MOV  A,M
        INX  H
        PUSH H
        MVI  H,8
fr2:    RLC
        JC   fr3
        INX  B
fr3:    MOV  L,A
        DCX  D
        MOV  A,D
        ORA  E
        JZ   fr4
        MOV  A,L
        DCR  H
        JNZ  fr2
        POP  H
        JMP  fr1
fr4:    POP  H
        MOV  H,B
        MOV  L,C
        LDA  DBSH               ; КБ = блоков << (BSH - 3)
        SUI  3
fr5:    RZ
        DAD  H
        DCR  A
        JMP  fr5

DDSM:   .dw  0
DBMP    EQU  WBUF+128           ; карта блоков, до 512 байт (DSM до 4095)

DPAN:   .db  0
DCNT:   .db  0
DHID:   .db  0
DNUS:   .db  0
DBLM:   .db  0
DBSH:   .db  0
DFRE:   .dw  0
DNAME:  .dw  0
USEEN:  .ds  16
SGAP:   .db  0
SI:     .db  0
SJ:     .db  0
SK:     .dw  0
