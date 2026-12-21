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
        ADI  NROWS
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

ttitle: .db  ' Удаленные файлы ',0
tnone:  .db  ' Удаленных файлов нет',0
tbig:   .db  ' Диск велик для восстановления',0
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
