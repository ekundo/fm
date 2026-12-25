; Накладка M_DISK: дисковые функции, которых у CO нет. Вход 0 - СС+8
; восстановление удалённого.
;
; Восстановление. CP/M стирает файл, ставя E5h вместо номера пользователя в
; записях каталога; имя, экстент и номера блоков остаются, пока запись и
; блоки не займёт другой файл. FM обходит каталог диска панели (ф. 17/18 с
; «?»), как DIRLOAD: до первой записи E5 E5. Живые записи (пользователи
; 0..31) дают карту занятых блоков (и блоки каталога по AL0/AL1), стёртые
; - в список; записи одного имени - один файл. Файл можно вернуть, если ни
; один его блок не занят, экстенты не повторяются и у пользователя панели нет
; живого файла с этим именем. Возврат - через БДОС, без записи секторов: на
; каждый экстент ф. 22 (создать запись с этим экстентом; её RC и блоки БДОС
; обнуляет), затем в ФУБ - RC и блоки стёртой записи, ф. 16 (закрыть: блоки
; из ФУБ БДОС переносит в пустую запись каталога). Потом ф. 37 - сброс
; диска: вектор занятых блоков БДОС строит заново по каталогу.
; Пользователь стёртого файла не известен (E5h на его месте): файл
; возвращается пользователю панели.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  udel               ; 0 - СС+8 восстановление удалённого
        JMP  dcopy              ; 1 - СС+3 копия дискеты
        JMP  kdsave             ; 2 - «@KDSAVE»: квазидиск - в его образ

ROWD    EQU  23
        INCLUDE ovui.inc

UBM     EQU  WBUF               ; карта блоков: бит на блок, до 8192 блоков
UDMA    EQU  WBUF+400h          ; буфер записи каталога (ф. 17/18)
UDEL    EQU  WBUF+480h          ; стёртые записи, по 32 байта
UDELMX  EQU  256
UCND    EQU  UDEL+UDELMX*32     ; файлы: по 8 байт (UC_...)
UC_FST  EQU  0                  ; номер первой записи в UDEL (2)
UC_BLK  EQU  2                  ; блоков (2)
UC_ST   EQU  4                  ; состояние: 0 можно, 1 занят, 2 есть, 3 нельзя, 4 готово
NROWS   EQU  20

; ---- вход -------------------------------------------------------------------
udel:   CALL CURHIDE
        LDA  ACTIVE
        STA  DPAN
        CALL PANPTR
        MOV  A,M
        STA  udrv
        INX  H
        MOV  A,M
        STA  uusr
        XRA  A
        STA  uchg
        CALL uscan
        JC   uerr
        LHLD ucn
        MOV  A,H
        ORA  L
        LXI  H,tnone
        JZ   umsg
        XRA  A
        STA  ubase
        INR  A
        STA  ucur
        CALL CURHIDE
        CALL upage
        CALL ubar
uloop:  CALL SC_SHOW
        MVI  A,3
        CALL GETKM
        CPI  19h
        JZ   uup
        CPI  1Ah
        JZ   udn
        CPI  08h
        JZ   upgb
        CPI  18h
        JZ   upgf
        CPI  0Dh
        JZ   ugo
        CPI  1Bh
        JNZ  uloop
; АР2: панели - как были; что-то вернули - каталоги заново.
        CALL oclr
        LDA  uchg
        ORA  A
        JZ   ux1
        MVI  A,1
        CALL ux2
        XRA  A
        CALL ux2
        JMP  ux3
ux1:    LDA  ACTIVE
        CALL DRAWPAN
ux3:    LDA  ACTIVE
        STA  DPAN
        MVI  A,1
        CALL HILITE
        CALL DRAWBAR
        JMP  SC_SHOW
ux2:    PUSH PSW
        CALL DIRLOAD
        POP  PSW
        JMP  DRAWPAN

uerr:   LXI  H,tbig
umsg:   PUSH H
        CALL oclr
        POP  H
        JMP  oputs

; ---- курсор и страницы ---------------------------------------------------------
uup:    LDA  ucur
        DCR  A
        JZ   uup1
        CALL uplain
        LXI  H,ucur
        DCR  M
        CALL uhi
        JMP  uloop
uup1:   LDA  ubase
        ORA  A
        JZ   uloop
        SUI  NROWS
        STA  ubase
        MVI  A,NROWS
        STA  ucur
        CALL upage
        JMP  uloop
udn:    CALL unrows
        LXI  H,ucur
        CMP  M
        JZ   udn1
        CALL uplain
        LXI  H,ucur
        INR  M
        CALL uhi
        JMP  uloop
udn1:   CALL unext
        JC   uloop
        MVI  A,1
        STA  ucur
        CALL upage
        JMP  uloop
upgb:   LDA  ubase
        ORA  A
        JZ   uloop
        SUI  NROWS
        STA  ubase
        MVI  A,1
        STA  ucur
        CALL upage
        JMP  uloop
upgf:   CALL unext
        JC   uloop
        MVI  A,1
        STA  ucur
        CALL upage
        JMP  uloop
; Следующая страница есть? Да - ubase на неё (NC).
unext:  LDA  ubase
        ADI  NROWS              ; за 255 - страницы нет
        RC
        MOV  B,A
        LDA  ucn
        DCR  A
        CMP  B
        RC
        MOV  A,B
        STA  ubase
        RET
; Строк на странице: min(NROWS, ucn - ubase).
unrows: LDA  ubase
        MOV  B,A
        LDA  ucn
        SUB  B
        CPI  NROWS
        RC
        MVI  A,NROWS
        RET

; ---- рисование ----------------------------------------------------------------
; Страница: рамка сверху «Удаленные файлы», строки.
upage:  MVI  B,B_TL
        MVI  C,B_H
        MVI  D,B_TR
        CALL MKLINE
        LXI  H,ttitle
        LXI  D,LBUF+12
up0:    MOV  A,M
        ORA  A
        JZ   up1
        STAX D
        INX  H
        INX  D
        JMP  up0
up1:    LDA  PCOL
        MOV  E,A
        MVI  D,1
        LXI  H,LBUF
        MVI  A,R_FRAME
        CALL SC_PUTS
        XRA  A
up2:    STA  urow
        MVI  B,R_NORM
        CALL udrow
        LDA  urow
        INR  A
        CPI  NROWS
        JC   up2
uhi:    LDA  ucur
        DCR  A
        STA  urow
        MVI  B,R_CURS
        JMP  udrow
uplain: LDA  ucur
        DCR  A
        STA  urow
        MVI  B,R_NORM
; Строка urow страницы ролью B: «ИМЯ     .ТИП│ NNNK│состояние».
udrow:  PUSH B
        LXI  H,urb
        MVI  B,38
ud0:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  ud0
        MVI  M,0
        LXI  H,urb+12
        MVI  M,B_VS
        LXI  H,urb+18
        MVI  M,B_VS
        LDA  ubase
        MOV  B,A
        LDA  urow
        ADD  B
        MOV  C,A
        LDA  ucn
        CMP  C
        JC   ud9
        JZ   ud9
        MOV  A,C
        CALL ucptr              ; HL - файл
        PUSH H
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        CALL udptr              ; HL - первая запись
        INX  H
        LXI  D,urb
        MVI  B,8
ud1:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ud1
        MVI  A,'.'
        STAX D
        INX  D
        MVI  B,3
ud2:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ud2
        POP  H
        PUSH H
        INX  H
        INX  H
        MOV  E,M                ; блоков -> КБ: << (BSH - 3)
        INX  H
        MOV  D,M
        XCHG
        LDA  ubsh
        SUI  3
        JZ   ud4
ud3:    DAD  H
        DCR  A
        JNZ  ud3
ud4:    XCHG
        MOV  A,E                ; 1000 и больше - 999
        SUI  0E8h
        MOV  A,D
        SBI  3
        JC   ud4b
        LXI  D,999
ud4b:   LXI  H,urb+14
        CALL NUM3
        MVI  M,'K'
        POP  H
        LXI  D,UC_ST
        DAD  D
        MOV  A,M
        ADD  A
        MOV  E,A
        MVI  D,0
        LXI  H,tstat
        DAD  D
        MOV  A,M
        INX  H
        MOV  H,M
        MOV  L,A
        LXI  D,urb+20
ud5:    MOV  A,M
        ORA  A
        JZ   ud9
        STAX D
        INX  H
        INX  D
        JMP  ud5
ud9:    POP  B
        LDA  urow
        ADI  2
        MOV  D,A
        LDA  PCOL
        INR  A
        MOV  E,A
        LXI  H,urb
        MOV  A,B
        JMP  SC_PUTS

; Подсказка: строка 23.
ubar:   CALL oclr
        LXI  H,thelp
        JMP  oputs

; HL - файл A (UCND + 8A).
ucptr:  MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        LXI  D,UCND
        DAD  D
        RET
; HL - запись HL в UDEL (UDEL + 32HL).
udptr:  DAD  H
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        LXI  D,UDEL
        DAD  D
        RET

; ---- ВК: вернуть файл под курсором -------------------------------------------
ugo:    LDA  ubase
        MOV  B,A
        LDA  ucur
        DCR  A
        ADD  B
        CALL ucptr
        SHLD ucp
        LXI  D,UC_ST
        DAD  D
        MOV  A,M
        ORA  A
        JNZ  uloop              ; нельзя или уже
        LHLD ucp                ; блоки не занял ли только что возвращённый
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD ufirst
        CALL ubusy
        MVI  B,1
        JNZ  ugo9a
        CALL ugoset
        LHLD ufirst             ; имя - в ФУБ, ищем живой с ним у пользователя
        CALL udptr
        INX  H
        LXI  D,ufcb+1
        MVI  B,11
        CALL CPYB
        XRA  A
        STA  ufcb
        MVI  A,'?'
        STA  ufcb+12
        XRA  A
        STA  ufcb+13
        MVI  A,'?'
        STA  ufcb+14
        LXI  D,UDMA
        MVI  C,26
        CALL BDOS
        LXI  D,ufcb
        MVI  C,17
        CALL BDOS
        INR  A
        MVI  B,2                ; есть живой - «есть»
        JNZ  ugo9
        CALL utmpq              ; временные имена заняты - «нельзя»
        LXI  D,ufcb
        MVI  C,17
        CALL BDOS
        INR  A
        MVI  B,3
        JNZ  ugo9
        XRA  A
        STA  useq
; Экстенты по возрастанию (s2:ex): из UDEL - запись этого имени с наименьшим
; ключом, ещё не возвращённая (возвращённой - первый байт 0). Каждый - под
; своим временным именем: T-72 не создаёт запись (ф. 22), если у
; пользователя уже есть запись с этим именем, и не переименовывает в занятое.
ugo1:   CALL umin
        JC   ugo7               ; всё
        PUSH H
        LXI  D,12               ; ex, s1, s2
        DAD  D
        LXI  D,ufcb+12
        MVI  B,3
        CALL CPYB
        CALL utmpn
        XRA  A
        STA  ufcb
        STA  ufcb+13
        LDA  ufcb+14
        ANI  3Fh
        STA  ufcb+14
        LXI  D,ufcb
        MVI  C,22
        CALL BDOS
        POP  H
        INR  A
        JZ   ugofl
        PUSH H
        LXI  D,15               ; RC и блоки
        DAD  D
        LXI  D,ufcb+15
        MVI  B,17
        CALL CPYB
        LDA  ufcb+14            ; запись была - для закрытия
        ANI  3Fh
        STA  ufcb+14
        LXI  D,ufcb
        MVI  C,16
        CALL BDOS
        POP  H
        MVI  M,0                ; эта - готова
        INR  A
        JZ   ugofl
        LXI  H,useq
        INR  M
        JMP  ugo1
; Все экстенты - под временными: одним ф. 23 по маске - в настоящее имя (с
; признаками, как было).
ugo7:   CALL utmpq
        LHLD ufirst
        CALL udptr
        INX  H
        LXI  D,ufcb+17
        MVI  B,11
        CALL CPYB
        XRA  A
        STA  ufcb+16
        LXI  D,ufcb
        MVI  C,23
        CALL BDOS
        INR  A
        JZ   ugofl
ugo8:   LHLD ufirst             ; готово: блоки - в карту, диск - сбросить
        CALL umark
        MVI  B,4
        JMP  ugo9
; Отказ: временные - стереть (их блоки снова свободны), «нельзя».
ugofl:  CALL utmpq
        LXI  D,ufcb
        MVI  C,19
        CALL BDOS
        MVI  B,3
        JMP  ugo9
; ФУБ - маска временных имён «FM$UND??.$$$».
utmpq:  LXI  H,ttmp
        LXI  D,ufcb
        MVI  B,12
        CALL CPYB
        MVI  A,'?'
        STA  ufcb+7
        STA  ufcb+8
        STA  ufcb+12
        STA  ufcb+14
        XRA  A
        STA  ufcb+13
        RET
; Имя в ФУБ - временное с номером useq (две 16-ричные цифры).
utmpn:  LXI  H,ttmp+1
        LXI  D,ufcb+1
        MVI  B,11
        CALL CPYB
        LDA  useq
        PUSH PSW
        RRC
        RRC
        RRC
        RRC
        CALL HEXD1
        STA  ufcb+7
        POP  PSW
        CALL HEXD1
        STA  ufcb+8
        RET
ttmp:   .db  0,'FM$UND00$$$'
useq:   .db  0
ugo9a:  LHLD ucp
        LXI  D,UC_ST
        DAD  D
        MOV  M,B
        CALL uhi
        JMP  uloop
ugo9:   LHLD ucp
        LXI  D,UC_ST
        DAD  D
        MOV  M,B
        MVI  A,1
        STA  uchg
        LXI  D,80h
        MVI  C,26
        CALL BDOS
        LDA  udrv               ; ф. 37: сбросить диск - вектор блоков заново
        INR  A
        LXI  H,1
uz1:    DCR  A
        JZ   uz2
        DAD  H
        JMP  uz1
uz2:    XCHG
        MVI  C,37
        CALL BDOS
        CALL uback
        CALL uhi
        JMP  uloop

; Диск и пользователь панели - для БДОС (обратно - uback).
ugoset: MVI  C,32
        MVI  E,0FFh
        CALL BDOS
        STA  uosu
        LDA  uusr
        MOV  E,A
        MVI  C,32
        CALL BDOS
        LDA  udrv
        MOV  E,A
        MVI  C,14
        JMP  BDOS
uback:  LDA  uosu
        MOV  E,A
        MVI  C,32
        JMP  BDOS

; Запись этого имени (как у ufirst) с наименьшим ключом s2:ex, ещё в UDEL
; (первый байт E5h). HL - она, NC; нет - CY.
umin:   LXI  H,0FFFFh
        SHLD ukey
        LXI  H,0
        SHLD ubest
        LXI  H,0
umi1:   XCHG
        LHLD udcnt
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        XCHG
        JNC  umi9
        PUSH H
        CALL udptr
        MOV  A,M
        CPI  0E5h
        JNZ  umi5
        PUSH H
        CALL usame
        POP  H
        JNZ  umi5
        PUSH H                  ; ключ = s2 * 32 + ex
        LXI  D,14
        DAD  D
        MOV  A,M
        ANI  3Fh
        MOV  E,A
        MVI  D,0
        XCHG
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        XCHG
        DCX  H
        DCX  H
        MOV  A,M
        ANI  1Fh
        ORA  E
        MOV  E,A
        LHLD ukey
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        POP  H
        JNC  umi5
        XCHG
        SHLD ukey
        XCHG
        SHLD ubest
umi5:   POP  H
        INX  H
        JMP  umi1
umi9:   LHLD ubest
        MOV  A,H
        ORA  L
        STC
        RZ
        ORA  A
        RET

; Запись HL (в UDEL) - того же имени, что ufirst? Z - да.
usame:  PUSH H
        LHLD ufirst
        CALL udptr
        XCHG
        POP  H
usm1:   MVI  B,11
usm2:   INX  H
        INX  D
        LDAX D
        CMP  M
        RNZ
        DCR  B
        JNZ  usm2
        RET

; Блок какой-нибудь записи имени ufirst занят по карте? NZ - да.
ubusy:  LXI  H,0
uby1:   XCHG
        LHLD udcnt
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        XCHG
        JNC  uby9
        PUSH H
        CALL udptr
        PUSH H
        CALL usame
        POP  H
        MVI  B,0
        CZ   ucnt
        POP  H
        MOV  A,B
        ORA  A
        RNZ
        INX  H
        JMP  uby1
uby9:   XRA  A
        RET

; Блоки всех записей имени записи HL - в карту занятых.
umark:  SHLD ufirst
        LXI  H,0
umk1:   XCHG
        LHLD udcnt
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        XCHG
        RNC
        PUSH H
        CALL udptr
        PUSH H
        CALL usame
        POP  H
        CZ   ublks
        POP  H
        INX  H
        JMP  umk1

; ---- обход каталога ------------------------------------------------------------
; CY - диск больше, чем карта (8192 блоков).
uscan:  CALL ugoset
        MVI  C,31               ; параметры диска
        CALL BDOS
        INX  H
        INX  H
        MOV  A,M
        STA  ubsh
        INX  H
        INX  H
        INX  H
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD udsm
        XCHG
        INX  H
        INX  H
        INX  H
        MOV  A,M
        STA  ual0
        INX  H
        MOV  A,M
        STA  ual1
        LHLD udsm
        MOV  A,H
        CPI  20h
        JC   us0
        CALL uback
        STC
        RET
us0:
        LXI  H,UBM              ; карта - нули
        LXI  B,400h
us1:    MVI  M,0
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  us1
        LDA  ual0               ; блоки каталога
        STA  UBM
        LDA  ual1
        STA  UBM+1
        LXI  H,0
        SHLD udcnt
        SHLD ucn
        LXI  D,UDMA
        MVI  C,26
        CALL BDOS
        LXI  H,ufcb
        MVI  M,'?'
        INX  H
        MVI  B,14
us2:    MVI  M,'?'
        INX  H
        DCR  B
        JNZ  us2
        MVI  B,20
us3:    MVI  M,0
        INX  H
        DCR  B
        JNZ  us3
        LXI  D,ufcb
        MVI  C,17
us4:    CALL BDOS
        CPI  0FFh
        JZ   us9
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  L,A
        MVI  H,UDMA >> 8
        MOV  A,M
        CPI  0E5h
        JNZ  us5
        INX  H                  ; E5 E5 - конец каталога (как DIRLOAD)
        CMP  M
        DCX  H
        JZ   us9
        CALL uokay
        JNZ  us8
        CALL uadd
        JMP  us8
us5:    CPI  32                 ; живой файл - его блоки заняты
        CC   ublks
us8:    LXI  D,ufcb
        MVI  C,18
        JMP  us4
us9:    CALL ugroup
        CALL ulive
        CALL uback
        LXI  D,80h
        MVI  C,26
        CALL BDOS
        ORA  A
        RET

; Запись HL похожа на стёртый файл? Z - да: имя - знаки, ex < 32, RC <= 128,
; блоки не за DSM, хотя бы один.
uokay:  PUSH H
        INX  H
        MVI  B,11
uok1:   MOV  A,M
        ANI  7Fh
        CPI  20h
        JC   uok8
        CPI  7Fh
        JNC  uok8
        INX  H
        DCR  B
        JNZ  uok1
        MOV  A,M                ; ex
        CPI  32
        JNC  uok8
        INX  H
        INX  H
        INX  H
        MOV  A,M                ; RC
        CPI  129
        JNC  uok8
        INX  H
        MVI  C,0                ; блоков
        CALL ub16
        MVI  B,16
        JZ   uok2
        MVI  B,8
uok2:   CALL ubget
        MOV  A,D
        ORA  E
        JZ   uok3
        INR  C
        PUSH H
        LHLD udsm
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        POP  H
        JC   uok8
uok3:   DCR  B
        JNZ  uok2
        MOV  A,C
        ORA  A
        JZ   uok8
        POP  H
        XRA  A
        RET
uok8:   POP  H
        ORI  1
        RET

; Блоки номерами в байт? Z - да (DSM < 256).
ub16:   LDA  udsm+1
        ORA  A
        RET
; DE - номер блока по HL (байт или слово), HL - за ним.
ubget:  MOV  E,M
        INX  H
        MVI  D,0
        PUSH PSW
        CALL ub16
        JZ   ubg1
        MOV  D,M
        INX  H
ubg1:   POP  PSW
        RET

; Блоки записи HL - в карту занятых.
ublks:  PUSH H
        LXI  D,16
        DAD  D
        CALL ub16
        MVI  B,16
        JZ   ubk1
        MVI  B,8
ubk1:   CALL ubget
        MOV  A,D
        ORA  E
        JZ   ubk2
        PUSH H
        PUSH B
        CALL ubit
        ORA  M
        MOV  M,A
        POP  B
        POP  H
ubk2:   DCR  B
        JNZ  ubk1
        POP  H
        RET
; Блок DE: HL - байт карты, A - его бит.
ubit:   MOV  A,E
        ANI  7
        MOV  B,A
        MVI  A,80h
        INR  B
ubt1:   DCR  B
        JZ   ubt2
        RRC
        JMP  ubt1
ubt2:   MOV  C,A
        MOV  A,E
        MVI  B,3
ubt3:   MOV  A,D
        ORA  A
        RAR
        MOV  D,A
        MOV  A,E
        RAR
        MOV  E,A
        DCR  B
        JNZ  ubt3
        LXI  H,UBM
        DAD  D
        MOV  A,C
        RET

; Стёртая запись HL - в UDEL (места нет - мимо).
uadd:   PUSH H
        LHLD udcnt
        MOV  A,H
        ORA  A
        JNZ  uad9
        MOV  A,L
        CPI  255                ; файлов - не больше 255 (номер - байт)
        JNC  uad9
        PUSH H
        INX  H
        SHLD udcnt
        POP  H
        CALL udptr
        POP  D
        XCHG
        MVI  B,32
        JMP  CPYB
uad9:   POP  H
        RET

; Записи UDEL - в файлы по имени. Состояние: блок занят (картой) - 1;
; экстент повторился - 3.
ugroup: LXI  H,0
ugr1:   XCHG
        LHLD udcnt
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        XCHG
        RNC
        SHLD ui
        CALL ufind              ; файл с этим именем? HL - он
        JNC  ugr3
        LDA  ucn                ; файлов - до 255: номера строк - байт
        INR  A
        RZ
        LHLD ucn                ; новый
        MOV  A,L
        INX  H
        SHLD ucn
        CALL ucptr
        PUSH H
        XCHG
        LHLD ui
        XCHG
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        XRA  A
        MOV  M,A
        INX  H
        MOV  M,A
        INX  H
        MOV  M,A
        POP  H
        JMP  ugr4
ugr3:   PUSH H                  ; экстент уже был у этого файла - нельзя
        CALL udupe
        POP  H
        JNZ  ugr4
        PUSH H
        LXI  D,UC_ST
        DAD  D
        MVI  M,3
        POP  H
ugr4:   PUSH H                  ; блоки: занят - 1; счёт
        LHLD ui
        CALL udptr
        CALL ucnt               ; C - блоков, B - занятых
        POP  H
        PUSH H
        INX  H
        INX  H
        MOV  A,M
        ADD  C
        MOV  M,A
        INX  H
        MOV  A,M
        ACI  0
        MOV  M,A
        POP  H
        MOV  A,B
        ORA  A
        JZ   ugr5
        LXI  D,UC_ST
        DAD  D
        MOV  A,M
        ORA  A
        JNZ  ugr5
        MVI  M,1
ugr5:   LHLD ui
        INX  H
        JMP  ugr1

; Файл с именем записи ui: HL - он (NC); нет - CY.
ufind:  LXI  H,0
uf1:    XCHG
        LHLD ucn
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        XCHG
        CMC
        RC
        PUSH H
        MOV  A,L
        CALL ucptr
        PUSH H
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD ufirst
        LHLD ui
        CALL udptr
        CALL usame
        POP  H
        POP  D
        RZ                      ; Z, NC
        XCHG
        INX  H
        JMP  uf1

; Запись ui: у её файла (первая - ufirst) раньше была запись с тем же s2:ex?
; Z - да.
udupe:  LHLD ui
        CALL udptr
        LXI  D,12
        DAD  D
        MOV  A,M
        STA  ukey
        INX  H
        INX  H
        MOV  A,M
        STA  ukey+1
        LXI  H,0
udp1:   XCHG
        LHLD ui
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        XCHG
        JNC  udp9
        PUSH H
        CALL udptr
        PUSH H
        CALL usame
        POP  H
        JNZ  udp5
        PUSH H
        LXI  D,12
        DAD  D
        LDA  ukey
        CMP  M
        INX  H
        INX  H
        JNZ  udp4
        LDA  ukey+1
        CMP  M
udp4:   POP  H
        JNZ  udp5
        POP  H
        XRA  A
        RET
udp5:   POP  H
        INX  H
        JMP  udp1
udp9:   ORI  1
        RET

; Запись HL: C - блоков, B - из них занятых по карте.
ucnt:   LXI  D,16
        DAD  D
        LXI  B,0
        CALL ub16
        MVI  A,16
        JZ   ucn1
        MVI  A,8
ucn1:   STA  uk
ucn2:   CALL ubget
        MOV  A,D
        ORA  E
        JZ   ucn3
        INR  C
        PUSH H
        PUSH B
        CALL ubit
        ANA  M
        POP  B
        POP  H
        JZ   ucn3
        INR  B
ucn3:   LDA  uk
        DCR  A
        STA  uk
        JNZ  ucn2
        RET

; У пользователя панели есть живой файл с именем файла - «есть» (2), если
; ещё можно. Каталог - второй раз.
ulive:  LXI  D,ufcb
        MVI  C,17
ul1:    CALL BDOS
        CPI  0FFh
        RZ
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  L,A
        MVI  H,UDMA >> 8
        LDA  uusr
        CMP  M
        JNZ  ul8
        SHLD ulp
        LXI  H,0
ul2:    XCHG
        LHLD ucn
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        XCHG
        JNC  ul8
        PUSH H
        MOV  A,L
        CALL ucptr
        PUSH H
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        CALL udptr
        XCHG
        LHLD ulp
        MVI  B,11
ul3:    INX  H
        INX  D
        LDAX D
        XRA  M
        ANI  7Fh
        JNZ  ul4
        DCR  B
        JNZ  ul3
ul4:    POP  H
        JNZ  ul5
        LXI  D,UC_ST
        DAD  D
        MOV  A,M
        ORA  A
        JNZ  ul5
        MVI  M,2
ul5:    POP  H
        INX  H
        JMP  ul2
ul8:    LXI  D,ufcb
        MVI  C,18
        JMP  ul1

; ==== СС+3: копия дискеты ====================================================
; Дискета панели - на дискету соседней панели, дорожка за дорожкой через BIOS
; (записи по 128 байт, номер сектора - через SECTRAN). Только A: и B: (это и
; дискеты винчестера). Геометрия - из DPB обоих дисков, должна совпасть:
; дорожек OFF + (DSM + 1) * блок / SPT. Дорожка читается в WBUF целиком,
; потом пишется; последняя запись дорожки - с C = 1 (буфер сектора BIOS - на
; диск сразу). АР2 между дорожками - стоп. BIOS работает за спиной БДОС:
; потом ф. 37 на оба диска и выбор BIOS - обратно на диск БДОС.
dcopy:  CALL CURHIDE
        XRA  A
        STA  dvon
        STA  dlbl
        LDA  DRVAB              ; ни дисководов, ни дискет НЖМД - подпись «3»
        CPI  'Y'                ; пустая, клавиша - только сказать
        LXI  H,tcnod
        JNZ  umsg
        LHLD 0001h              ; BIOS: WBOOT + n
        SHLD dbios
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M
        STA  dsrc
        LDA  ACTIVE
        XRI  1
        CALL PANPTR
        MOV  A,M
        STA  ddst
        MOV  B,A
        LDA  dsrc
        CPI  2
        JNC  dcab
        CMP  B
        JZ   dcab
        MOV  A,B
        CPI  2
        JC   dc1
dcab:   LXI  H,tcab
        JMP  umsg
dc1:    LDA  dsrc               ; дискеты НЖМД - секторами винчестера
        CALL dhnum
        SHLD dsn
        LDA  ddst
        CALL dhnum
        SHLD ddn
        MOV  A,H
        ORA  L
        LHLD dsn
        JZ   dc1a
        MOV  A,H
        ORA  L
        JNZ  dca
        JMP  dc1b               ; дисковод -> дискета НЖМД
dc1a:   MOV  A,H
        ORA  L
        JNZ  dc1b
dc1g:   LDA  dsrc               ; геометрия обоих
        CALL ddpb
        JC   dcerr
        LXI  H,dgeo
        LXI  D,dgeo2
        MVI  B,10
        CALL CPYB
        LDA  ddst
        CALL ddpb
        JC   dcerr
        LXI  H,dgeo
        LXI  D,dgeo2
        MVI  B,10
dc2:    LDAX D
        CMP  M
        JNZ  dcdif
        INX  H
        INX  D
        DCR  B
        JNZ  dc2
        LHLD dspt               ; дорожка - в WBUF (12 КБ): SPT <= 96
        MOV  A,H
        ORA  A
        JNZ  dcbig
        MOV  A,L
        CPI  97
        JNC  dcbig
        ORA  A
        JZ   dcbig
        CALL dntrk              ; дорожек
        LHLD dspt               ; 800 КБ МикроДОС: по DPB выходит 165 (DSM
        MOV  A,H                ; на блок дальше конца), а дискета - 82
        ORA  A                  ; цилиндра, 164 дорожки: 165-я - ошибка диска
        JNZ  dc2b
        MOV  A,L
        CPI  40
        JNZ  dc2b
        LHLD dntr
        LXI  D,-164
        DAD  D
        JNC  dc2b
        LXI  H,164
        SHLD dntr
dc2b:
        LDA  dvon               ; через виртуальный дисковод - уже спросили
        ORA  A
        JNZ  dc2a
        CALL dask
        JNZ  dcend
dc2a:   XRA  A
        STA  dpfl
        LXI  H,0
        SHLD dtrk
dc3:    CALL dprog
        CALL MPTR               ; указатель - за мышью
        CALL OS_KEY             ; АР2 - стоп
        CPI  1Bh
        JZ   dcstop
        LDA  dsrc
        MVI  B,0                ; чтение
        CALL dtrack
        JNZ  dcerr
        LDA  ddst
        MVI  B,1                ; запись
        CALL dtrack
        JNZ  dcerr
        LHLD dtrk
        INX  H
        SHLD dtrk
        XCHG
        LHLD dntr
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        JC   dc3
        CALL dlast
        JNZ  dcerr
        CALL dvfin
        LXI  H,tcok
        JMP  umsg
dcstop: CALL dvfin
        LXI  H,tcstp
        JMP  umsg
dcerr:  CALL dvfin
        LXI  H,tcerr
        JMP  umsg
dcdif:  CALL dvchk
        LXI  H,tcdif
        JMP  umsg
dcbig:  CALL dvchk
        LXI  H,tcbig
        JMP  umsg

; Дисковод и дискета НЖМД (оцифровка дискеты и запись образа): дискету НЖМД
; ставим в виртуальный дисковод ComboLite на её же букву (как «5» в списке
; дискет), на букве - 0000 «Дисковод», и дальше - как два дисковода: дорожки
; через BIOS, весь образ .fdd со системными дорожками. В конце в виртуальный
; дисковод - прежний образ на прежнюю букву, на букву - снова дискета НЖМД. Пока образ в дисководе,
; плата не даёт писать в него через винт, поэтому буфер ОС сбрасывается до
; монтирования (OS_HDS 0). Без платы - отказ. Виртуальный дисковод на другой
; букве - там образ, а не настоящая дискета: отказ.
dc1b:   LHLD dsn
        LDA  dsrc
        MOV  B,A
        MOV  A,H
        ORA  L
        JNZ  dcv1
        LHLD ddn
        LDA  ddst
        MOV  B,A
dcv1:   SHLD dvn
        MOV  A,B
        STA  dvd
        CALL dask
        JNZ  dcend
        CALL vcprb              ; платы нет - без системных дорожек
        JNZ  dcf
        LHLD dvn                ; старая плата знает только 1..256
        DCX  H
        MOV  A,H
        ORA  A
        JZ   dcv2
        CALL vcopen
        CALL vcvget
        PUSH PSW
        CALL vcclos
        POP  PSW
        JC   dcf
dcv2:
        CALL oclr
        LXI  H,tcvw
        CALL oputs
        CALL SC_SHOW
        CALL vcopen
        CALL vcgetl
        JC   dcvno
        STA  dvol               ; буква до копии - вернуть в конце
        ORA  A
        JZ   dcv3
        MOV  B,A
        LDA  dvd
        INR  A
        CMP  B
        JNZ  dcvf               ; виртуальный дисковод занят - без него
dcv3:   CALL dfbuf              ; несписанное - на прежнюю дискету, не в образ
        CALL dvsav
        MVI  A,1
        STA  dvon
        LDA  dvd                ; буфер ОС - на диск, на букве - дисковод
        MOV  E,A
        LXI  H,0
        CALL OS_HDS
        LHLD dvn
        CALL vcimg
        JC   dcvbad
        LDA  dvd
        INR  A
        CALL vclet
        JC   dcvbad
        CALL vcclos
        JMP  dc1g
dcvf:   CALL vcclos
        JMP  dcf
dcvno:  LXI  H,tcverr
dcvm:   PUSH H
        CALL vcclos
        POP  H
        JMP  umsg
dcvbad: CALL vcclos
        CALL dvfin
        LXI  H,tcverr
        JMP  umsg
; Без виртуального дисковода (платы нет или он занят другой буквой): только
; файловая часть. Дорожки 8..163 дисковода (формат 800 КБ: SPT 40, OFF 8) -
; через BIOS, у дискеты НЖМД те же байты - с первого сектора каталога, по 10
; секторов на дорожку портами ATA. Служебные дорожки у приёмника остаются
; прежними, метку дискеты НЖМД снимает dunlab. Буфер ОС дискеты НЖМД - на диск
; до копии и забыть после (назначить её ещё раз).
dcf:    LDA  dvd
        XRI  1
        CALL ddpb
        JC   dcerr
        LHLD dspt
        MOV  A,H
        ORA  A
        JNZ  dcdif
        MOV  A,L
        CPI  40
        JNZ  dcdif
        LHLD doff
        MOV  A,H
        ORA  A
        JNZ  dcdif
        MOV  A,L
        CPI  8
        JNZ  dcdif
        CALL dfreas
        LXI  H,164
        SHLD dntr
        LXI  H,0
        SHLD dk
        LXI  H,8
        SHLD dtrk
        XRA  A
        STA  dpfl
dcf1:   CALL dprog
        CALL MPTR               ; указатель - за мышью
        CALL OS_KEY
        CPI  1Bh
        JZ   dcfstp
        MVI  A,10
        STA  dn
        LDA  dvd
        MOV  B,A
        LDA  dsrc
        CMP  B
        JZ   dcf2
        MVI  B,0                ; дисковод -> НЖМД
        CALL dtrack
        JNZ  dcferr
        LHLD dvn
        CALL dpos
        CALL drw1
        JNZ  dcferr
        JMP  dcf3
dcf2:   LHLD dvn                ; НЖМД -> дисковод
        CALL dpos
        CALL drw0
        JNZ  dcferr
        LDA  ddst
        MVI  B,1
        CALL dtrack
        JNZ  dcferr
dcf3:   LHLD dk
        LXI  D,10
        DAD  D
        SHLD dk
        LHLD dtrk
        INX  H
        SHLD dtrk
        MOV  A,L
        CPI  164
        JC   dcf1
        LDA  dvd                ; на НГМД - последний сектор ещё в буфере
        LXI  H,dsrc
        CMP  M
        JNZ  dcfe
        CALL dlast
        JNZ  dcferr
dcfe:   LXI  H,tcfok
        JMP  dcf9
dcfstp: LXI  H,tcstp
        JMP  dcf9
dcferr: LXI  H,tcerr
dcf9:   PUSH H
        CALL dunlab
        CALL dfreas
        CALL dfin
        POP  H
        JMP  umsg
dfreas: LDA  dvd
        MOV  E,A
        LHLD dvn
        JMP  OS_HDS

; Конец копии через виртуальный дисковод - снять его, вернуть дискету НЖМД.
dvchk:  LDA  dvon
        ORA  A
        RZ
dvfin:  LDA  dvon
        ORA  A
        JZ   dfin
        XRA  A
        STA  dvon
        CALL dfbuf              ; несписанное - в образ, пока он на букве
        CALL vcopen             ; в виртуальный НГМД - что было до копии
        LHLD dvonn              ; дискета НЖМД - по номеру (имя длиннее 30
        MOV  A,H                ; знаков канал обрезает)
        ORA  L
        JZ   dvf2
        CALL vcimg
        JMP  dvf1
dvf2:
        LDA  dvonl
        ORA  A
        JZ   dvf1
        MOV  C,A
        MVI  A,3                ; STRSET 3, прежнее имя образа
        STA  hvq
        LXI  H,dvonm
        LXI  D,hvq+1
        MOV  B,C
dvf0:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  dvf0
        MOV  B,C
        INR  B
        MVI  A,10h
        CALL hvreq
dvf1:   LDA  dvol               ; и прежняя буква (0 - снят)
        CALL vclet
        CALL vcclos
        LHLD dvovn              ; рамка - как до копии
        SHLD VFDN
        LDA  dvovl
        STA  VFDL
        CALL dunlab
        LDA  dvd
        MOV  E,A
        LHLD dvn
        CALL OS_HDS
        JMP  dfin
dcend:  JMP  oclr
; T-72 держит последний записанный сектор НГМД (1 КБ) в буфере и пишет его при
; следующем обмене с НГМД, на какой бы дискете буква к тому времени ни была.
; dfbuf - записать и забыть (E203, L_IFHD). dlast - записать, прочитав с
; приемника дорожку 0: ошибка этой записи - NZ.
; Дискета НЖМД dvn - приемник, и на неё писали: метку долой. Она о прежнем
; содержимом, а у дискеты НГМД метки нет. Прерванная копия - тоже.
dunlab: LDA  dlbl
        ORA  A
        RZ
        LDA  dvd
        LXI  H,ddst
        CMP  M
        RNZ
        LHLD dvn
        CALL HDGLAB             ; HLBA - сектор метки
        ORA  A
        RZ                      ; её и не было
        LXI  H,HDBUF
        LXI  B,512
dul1:   MVI  M,0E5h
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  dul1
        LXI  H,HDBUF
        JMP  HDWR
dlbl:   .db  0                  ; 1 - копия уже писала
dfbuf:  LDA  OSKIND
        DCR  A
        RNZ
        JMP  0E203h
dlast:  LXI  H,0
        SHLD dtrk
        LDA  ddst
        MVI  B,0
        JMP  dtrack

; Что в виртуальном НГМД до копии: имя образа (STRGET 3) -> dvonm, dvonl
; (0 - не узнали, тогда имя не возвращаем), и что о нём знает рамка.
dvsav:  LHLD VFDN
        SHLD dvovn
        LDA  VFDL
        STA  dvovl
        XRA  A
        STA  dvonl
        CALL vcvget
        JNC  dvs2
        LXI  H,0
dvs2:   SHLD dvonn
        MVI  A,3
        STA  hvq
        MVI  A,0Fh
        MVI  B,1
        CALL hvreq
        RC
        LDA  hvrl               ; за статусом - имя
        DCR  A
        RM
        RZ
        CPI  32
        RNC
        STA  dvonl
        MOV  B,A
        LXI  H,hvr+1
        LXI  D,dvonm
dvs1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  dvs1
        RET
dvol:   .db  0
dvonl:  .db  0
dvonn:  .dw  0                  ; дискета НЖМД в нём (0 - не она или плата не знает)
dvonm:  .ds  31
dvovn:  .dw  0
dvovl:  .db  0

; HL - дискета НЖМД на диске A (0 - дисковод).
dhnum:  MOV  E,A
        CALL OS_HDG
        RNC
        LXI  H,0
        RET

; Дискеты НЖМД: каталог, данные и сектор метки (DCNT секторов от каталога)
; портами ATA, по DCHNK секторов через WBUF. BIOS T-72 тут не годится: его
; дорожки до OFF - хвост соседней дискеты. Буфер сектора ОС - на диск до
; копии и заново после: назначить дискету приёмника ещё раз (T-72 - команда
; «9», она сама сбрасывает буфер).
DCNT    EQU  1569
DCHNK   EQU  20                 ; две дорожки по 10 секторов: на экране - дорожки
dca:    XCHG                    ; та же дискета - мимо
        LHLD ddn
        MOV  A,L
        CMP  E
        JNZ  dca1
        MOV  A,H
        CMP  D
        LXI  H,tcsame
        JZ   umsg
dca1:   LXI  H,(DCNT+9)/10      ; дорожек
        SHLD dntr
        CALL dask
        JNZ  dcend
        CALL dreas
        LXI  H,0
        SHLD dtrk
        SHLD dk
        XRA  A
        STA  dpfl
dca2:   CALL dprog
        CALL MPTR               ; указатель - за мышью
        CALL OS_KEY
        CPI  1Bh
        JZ   dcastp
        LHLD dk                 ; сколько в этот раз
        XCHG
        LXI  H,DCNT
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        MOV  A,H
        ORA  A
        JNZ  dca3
        MOV  A,L
        CPI  DCHNK
        JC   dca4
dca3:   MVI  A,DCHNK
dca4:   STA  dn
        LHLD dsn
        CALL dpos
        CALL drw0
        JNZ  dcaerr
        LHLD ddn
        CALL dpos
        CALL drw1
        JNZ  dcaerr
        LDA  dn
        MOV  E,A
        MVI  D,0
        LHLD dk
        DAD  D
        SHLD dk
        LHLD dtrk
        INX  H
        INX  H
        SHLD dtrk
        XCHG
        LHLD dntr
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        JC   dca2
        CALL dreas
        CALL dfin
        LXI  H,tcok
        JMP  umsg
dcastp: CALL dreas
        CALL dfin
        LXI  H,tcstp
        JMP  umsg
dcaerr: CALL dreas
        CALL dfin
        LXI  H,tcerr
        JMP  umsg
; HLBA - сектор dk дискеты HL.
dpos:   CALL HDSEEK
        LHLD dk
        XCHG
        JMP  HDADD
; dn секторов: drw0 - прочесть в WBUF, drw1 - записать из WBUF. NZ - ошибка.
drw0:   MVI  A,0
        JMP  drw
drw1:   MVI  A,1
        STA  dlbl
drw:    STA  dwr
        LXI  H,WBUF
        SHLD ddma
        LDA  dn
        STA  dcur
drw2:   LHLD ddma
        LDA  dwr
        ORA  A
        JNZ  drw3
        CALL HDRD
        JMP  drw4
drw3:   CALL HDWR
drw4:   RNZ
        LHLD ddma
        LXI  D,512
        DAD  D
        SHLD ddma
        LXI  D,1
        CALL HDADD
        LXI  H,dcur
        DCR  M
        JNZ  drw2
        XRA  A
        RET
; Дискету приёмника - на её диск ещё раз: буфер ОС - на диск / забыть.
dreas:  LDA  ddst
        MOV  E,A
        LHLD ddn
        JMP  OS_HDS
; Вопрос «Копировать дискету A: на B: целиком? (Y/N)». Z - да.
dask:   CALL oclr
        LXI  H,tcq1
        CALL dwho
        LXI  H,tcq3
        CALL oputs
        JMP  oyn

; Конец: БДОС - заново про оба диска, выбор BIOS - на диск БДОС, панели.
dfin:   LDA  dsrc
        CALL dbit
        PUSH H
        LDA  ddst
        CALL dbit
        POP  D
        DAD  D
        XCHG
        MVI  C,37
        CALL BDOS
        MVI  C,25
        CALL BDOS
        MOV  C,A
        MVI  E,1
        CALL dbsel
        MVI  A,1
        CALL ux2
        XRA  A
        CALL ux2
        LDA  ACTIVE
        STA  DPAN
        MVI  A,1
        JMP  HILITE
; HL - бит диска A для ф. 37.
dbit:   INR  A
        LXI  H,1
dbt1:   DCR  A
        RZ
        DAD  H
        JMP  dbt1

; DPB диска A - в dgeo (SPT, BSH, BLM, EXM, DSM, OFF; 10 байт) и XLT - в dxlt.
; CY - диска нет.
ddpb:   MOV  C,A
        MVI  E,1                ; не «впервые»: T-72 тогда перевешивает дискету НЖМД на B:
        CALL dbsel
        MOV  A,H
        ORA  L
        STC
        RZ
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD dxlt
        XCHG
        LXI  D,9                ; DPH + 10 - DPB
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG                    ; HL - DPB
        LXI  D,dgeo
        MVI  B,7                ; SPT(2) BSH BLM EXM DSM(2)
        CALL CPYB
        LXI  D,6                ; DRM AL0 AL1 CKS(2) - мимо, OFF
        DAD  D
        LXI  D,dgeo+7
        MVI  B,2
        CALL CPYB
        XRA  A
        STA  dgeo+9
        RET

; dntr = OFF + ((DSM + 1) << BSH + SPT - 1) / SPT.
dntrk:  LHLD ddsm
        INX  H
        LDA  dgeo+2             ; BSH
dnt1:   DAD  H
        DCR  A
        JNZ  dnt1
        XCHG                    ; DE - записей
        LHLD dspt
        DCX  H
        DAD  D
        XCHG                    ; DE - записей + SPT - 1
        LXI  H,0
dnt2:   PUSH H
        LHLD dspt
        MOV  A,E
        SUB  L
        MOV  E,A
        MOV  A,D
        SBB  H
        MOV  D,A
        POP  H
        JC   dnt3
        INX  H
        JMP  dnt2
dnt3:   XCHG
        LHLD doff
        DAD  D
        SHLD dntr
        RET

; Дорожка dtrk диска A: B = 0 - прочесть в WBUF, 1 - записать из WBUF. NZ -
; ошибка BIOS.
dtrack: STA  dcur
        MOV  A,B
        STA  dwr
        LXI  H,dlbl             ; писали - метка дискеты НЖМД уже не о ней
        ORA  M
        MOV  M,A
        LDA  dcur
        MOV  C,A
        MVI  E,1
        CALL dbsel
        LHLD dtrk
        MOV  B,H
        MOV  C,L
        MVI  A,1Bh              ; SETTRK
        CALL dbios1
        LXI  H,0
        SHLD dsec
        LXI  H,WBUF
        SHLD ddma
dtr1:   LHLD dxlt               ; таблицы нет - физический = логический + 1:
        MOV  A,H                ; SECTRAN T-72 читает таблицу и по адресу 0
        ORA  L                  ; (XLT у неё 0), SETSEC считает с 1
        LHLD dsec
        INX  H
        JZ   dtr1a
        DCX  H
        MOV  B,H                ; SECTRAN: BC - логический, DE - XLT
        MOV  C,L
        XCHG
        LHLD dxlt
        XCHG
        MVI  A,2Dh
        CALL dbios1
dtr1a:  MOV  B,H
        MOV  C,L
        MVI  A,1Eh              ; SETSEC
        CALL dbios1
        LHLD ddma
        MOV  B,H
        MOV  C,L
        MVI  A,21h              ; SETDMA
        CALL dbios1
        LHLD dsec               ; последняя на дорожке? C = 1
        INX  H
        XCHG
        LHLD dspt
        MOV  A,E
        CMP  L
        MVI  C,0
        JNZ  dtr2
        MOV  A,D
        CMP  H
        JNZ  dtr2
        MVI  C,1
dtr2:   LDA  dwr
        ORA  A
        MVI  A,24h              ; READ
        JZ   dtr3
        MVI  A,27h              ; WRITE
dtr3:   CALL dbios1
        ORA  A
        RNZ
        LHLD ddma
        LXI  D,128
        DAD  D
        SHLD ddma
        LHLD dsec
        INX  H
        SHLD dsec
        XCHG
        LHLD dspt
        MOV  A,E
        CMP  L
        JNZ  dtr1
        MOV  A,D
        CMP  H
        JNZ  dtr1
        XRA  A
        RET

; SELDSK: C - диск, E - 0 впервые. HL - DPH.
dbsel:  MVI  A,18h
; Вызов BIOS: A - смещение от WBOOT, BC/DE - как BIOS ждёт.
dbios1: PUSH D
        LHLD dbios
        MOV  E,A
        MVI  D,0
        DAD  D
        POP  D
        PCHL

; Строка 23: « Копия A:XXXX на B:YYYY, дорожка NNN из MMM» и градусник справа. Первый
; раз - вся поверх прежней, хвост - пробелами; потом - только номер и новые
; клетки градусника (ovprog.inc): перепечатанный текст мигает, когда луч
; застаёт его на полпути. dpfl - 0 перед циклом копии.
dprog:  LDA  dpfl
        ORA  A
        JZ   dpg1
        MVI  A,36               ; за « Копия A:XXXX на B:YYYY, дорожка »
        STA  ocx
        LHLD dtrk
        CALL dnum
        CALL SC_SHOW
        JMP  dpg2
dpg1:   INR  A
        STA  dpfl
        MVI  A,3
        STA  ocx
        LXI  H,tctrk
        CALL dwho
        LXI  H,tctr2
        CALL oputs
        LHLD dtrk
        CALL dnum
        LXI  H,tcof
        CALL oputs
        LHLD dntr
        CALL dnum
        LDA  ocx
        CALL oclrf
        CALL pbinit
dpg2:   LHLD dntr
        XCHG
        LHLD dtrk
        JMP  pbset
dpfl:   .db  0
dnum:   XCHG
        LXI  H,urb
        CALL NUM3
        MVI  M,0
        LXI  H,urb
        JMP  oputs
; HL - начало; « ... A:XXXX на B:YYYY»: XXXX - дискета НЖМД, 0000 - сам НГМД
; (как в списке дискет). Номера взяты до копии: в виртуальный НГМД буква уходит.
dwho:   CALL oputs
        LDA  dsrc
        CALL dlet
        LHLD dsn
        CALL dhex4
        LXI  H,tcq2
        CALL oputs
        LDA  ddst
        CALL dlet
        LHLD ddn
dhex4:  LXI  D,urb
        MOV  A,H
        CALL dhex2
        MOV  A,L
        CALL dhex2
        XRA  A
        STAX D
        LXI  H,urb
        JMP  oputs
dhex2:  PUSH PSW
        RRC
        RRC
        RRC
        RRC
        CALL dhex1
        POP  PSW
dhex1:  ANI  0Fh
        ADI  90h
        DAA
        ACI  40h
        DAA
        STAX D
        INX  D
        RET
dlet:   ADI  'A'
        CALL oputc
        MVI  A,':'
        JMP  oputc

tcnod:  .db  ' НГМД не обнаружен',0
tcab:   .db  ' Копия дискеты: на панелях A: и B:',0
tcq1:   .db  ' Копировать дискету ',0
tcq2:   .db  ' на ',0
tcq3:   .db  ' целиком? (Y/N) ',0
tctrk:  .db  ' Копия ',0
tctr2:  .db  ', дорожка ',0
tcvw:   .db  ' Подключение образа...',0
tcverr: .db  ' Не удалось подключить образ к НГМД',0
tcfok:  .db  ' Дискета скопирована без системных дорожек',0
tcsame: .db  ' Та же дискета',0
tcof:   .db  ' из ',0
tcok:   .db  ' Дискета скопирована',0
tcstp:  .db  ' Копия прервана',0
tcerr:  .db  ' Ошибка диска - копия не закончена',0
tcdif:  .db  ' Дискеты разного формата',0
tcbig:  .db  ' Формат дискеты не поддерживается',0
dvon:   .db  0                  ; 1 - копия через виртуальный дисковод
dvd:    .db  0                  ; его буква (0 A:, 1 B:)
dvn:    .dw  0                  ; и дискета НЖМД, что на ней была
dsrc:   .db  0
ddst:   .db  0
dsn:    .dw  0
ddn:    .dw  0
dk:     .dw  0
dn:     .db  0
dcur:   .db  0
dwr:    .db  0
dbios:  .dw  0
dxlt:   .dw  0
dtrk:   .dw  0
dntr:   .dw  0
dsec:   .dw  0
ddma:   .dw  0
dgeo:
dspt:   .dw  0
        .db  0,0,0
ddsm:   .dw  0
doff:   .dw  0
        .db  0
dgeo2:  .ds  10

ttitle: .db  ' Удаленные файлы ',0
tnone:  .db  ' Удаленных файлов нет',0
tbig:   .db  ' Диск слишком большой: восстановление файлов на нем невозможно',0
thelp:  .db  ' ВК - вернуть файл, АР2 - назад',0
tstat:  .dw  ts0,ts1,ts2,ts3,ts4
ts0:    .db  'можно',0
ts1:    .db  'занят',0
ts2:    .db  'есть',0
ts3:    .db  'нельзя',0
ts4:    .db  'вернули',0

udrv:   .db  0
uusr:   .db  0
uosu:   .db  0
uchg:   .db  0
ubsh:   .db  0
udsm:   .dw  0
ual0:   .db  0
ual1:   .db  0
udcnt:  .dw  0
ucn:    .dw  0
ubase:  .db  0
ucur:   .db  1
urow:   .db  0
ucp:    .dw  0
ufirst: .dw  0
ui:     .dw  0
ukey:   .dw  0
ubest:  .dw  0
ulp:    .dw  0
uk:     .db  0
ufcb:   .ds  36
urb:    .ds  40

;
; «@KDSAVE»: квазидиск ARGK (C - порт 10h, D - 11h) - в образ, назначенный ему
; в настройке платы. Отдельного запроса у платы нет, но, снимая «писать
; изменения в образ» (поле 19, разряд диска), она дописывает на карту блоки,
; изменённые с прошлого раза. Поэтому: тронуть все 8 блоков по 32 КБ (пойдёт
; весь диск, что бы плата ни помнила), переключить разряд и вернуть, как было:
; среди двух запросов один его снимает. Ответ приходит после записи. Об
; ошибке карты плата здесь не сообщает.
VFKDS   EQU  19
kdsave: CALL CURHIDE
        LDA  ARGK
        MOV  C,A
        XRA  A
        STA  ARGK
        MOV  A,C
        CPI  1                  ; после «@BOOT»: OS.COM уже заменена
        MVI  A,0
        JNZ  ksb0
        INR  A
ksb0:   STA  ksbt
        MOV  A,C
        CPI  1
        JZ   ksb1
        CPI  'E'                ; «@KDSAVE» без буквы
        JNZ  ks0
ksb1:
        MVI  A,'C'
ks0:    STA  tksd
        STA  tksn
        STA  tkso
        STA  tkse
        SUI  'C'
        STA  ksn
        CPI  2
        LXI  H,tksb
        JNC  umsg
        CALL vcprb
        LXI  H,tksnp
        JNZ  ksmsg
        CALL vcopen
        LDA  ksn                ; STRGET 0/1 - имя образа
        STA  hvq
        MVI  A,0Fh
        MVI  B,1
        CALL hvreq
        LXI  H,tksnp
        JC   ksx
        LDA  hvrl
        DCR  A
        LXI  H,tksna
        JZ   ksx
        MOV  B,A
        LXI  H,hvr+1
        LXI  D,ksnam
ks1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ks1
        XRA  A
        STAX D
        MVI  A,02h              ; GET: что в поле сейчас
        MVI  B,0
        CALL hvreq
        LXI  H,tksnp
        JC   ksx
        LDA  hvrl
        CPI  VFKDS+2
        JC   ksx
        LDA  hvr+1+VFKDS
        STA  ksold
        CALL oclr
        LXI  H,tksw
        CALL oputs
        LXI  H,ksnam
        CALL oputs
        CALL SC_SHOW
        CALL dfbuf              ; несписанное ОС - на диск
        CALL ksros
        CALL kstch
        LDA  ksn
        INR  A                  ; разряд: 1 или 2
        MOV  C,A
        LDA  ksold
        XRA  C
        CALL ksset
        PUSH PSW                ; вернуть, как было, - в любом случае
        LDA  ksold
        CALL ksset
        PUSH PSW
        CALL ksros2
        POP  PSW
        POP  B
        JC   ksbad
        MOV  A,C                ; CY первого запроса
        RRC
        JC   ksbad
        CALL vcclos
        CALL oclr
        LXI  H,tksok
        CALL ksalt
        CALL oputs
        LXI  H,ksnam
        JMP  oputs
ksbad:  LXI  H,tkser
ksx:    PUSH H
        CALL vcclos
        POP  H
ksmsg:  PUSH H
        CALL oclr
        POP  H
        CALL ksalt
        JMP  oputs
; После «@BOOT» - свои слова: образа может и не быть, OS.COM всё равно новая.
ksalt:  LDA  ksbt
        ORA  A
        RZ
        PUSH D
        LXI  D,tksok
        CALL kscmp
        LXI  H,tkbok
        JZ   ksa1
        LHLD ksmp
        LXI  D,tkser
        CALL kscmp
        LXI  H,tkber
        JZ   ksa1
        LXI  H,tkbno
ksa1:   POP  D
        RET
kscmp:  SHLD ksmp
        MOV  A,H
        CMP  D
        RNZ
        MOV  A,L
        CMP  E
        RET
ksmp:   .dw  0
ksbt:   .db  0
ksset:  STA  hvq+1
        MVI  A,VFKDS
        STA  hvq
        MVI  A,03h
        MVI  B,2
        JMP  hvreq
; RDS работает прямо с C: (RDS.SYS), а её RDS.COM в 128 байт при загрузке
; пускает её оттуда как есть: в образ она должна попасть без наших заплат и
; палитры. SETCOL - 0: на экран палитра на это время не идёт.
ksros:  LDA  OSKIND
        CPI  2
        RNZ
        CALL OS_DONE
        DI
        MVI  A,20h
        OUT  10h
        LHLD 0A002h
        LXI  D,1Eh
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        LXI  H,3
        DAD  D
        MVI  M,0
        MVI  A,WIN
        OUT  10h
        EI
        RET
ksros2: LDA  OSKIND
        CPI  2
        RNZ
        CALL 0E000h             ; перехват ошибок (rdstrap.inc) - обратно
        XRA  A
        JMP  SC_BLNK            ; и палитру
; По слову в начале каждых 32 КБ - записать то же самое.
kstch:  LXI  H,0
        DAD  SP
        SHLD kssp
        MVI  B,10h              ; стек - в страницу 0; дальше +4
        LDA  ksn
        ADI  10h
        STA  ksp1
        STA  ksp2
        DI
        XRA  A                  ; окно долой: включена одна плата
        OUT  10h
kst1:   MOV  A,B
ksp1    EQU  $+1
        OUT  10h
        LXI  SP,0
        POP  D
        PUSH D
        LXI  SP,8000h
        POP  D
        PUSH D
        ADI  4
        MOV  B,A
        CPI  20h
        JNZ  kst1
        XRA  A
ksp2    EQU  $+1
        OUT  10h
        MVI  A,WIN
        OUT  10h
        LHLD kssp
        SPHL
        EI
        RET
kssp:   .dw  0
ksn:    .db  0
ksold:  .db  0
tksb:   .db  ' @KDSAVE: диск - C: или D:',0
tksnp:  .db  ' Нет платы с образами квазидисков',0
tkbok:  .db  ' C:OS.COM заменена и записана в образ ',0
tkber:  .db  ' C:OS.COM заменена, но образ не записан',0
tkbno:  .db  ' C:OS.COM заменена (образа квазидиска нет)',0
tksna:  .db  ' Для '
tksn:   .db  'C: образ не назначен',0
tksw:   .db  ' Запись '
tksd:   .db  'C: в образ ',0
tksok:  .db  ' Квазидиск '
tkso:   .db  'C: записан в образ ',0
tkser:  .db  ' Квазидиск '
tkse:   .db  'C: не записан',0
ksnam:  .ds  33

        INCLUDE vchan.inc
        INCLUDE ovprog.inc
