; Накладка M_HIT: действия с находками поиска по НЖМД (ovfind.inc) - копия «5» и
; удаление «8» отмеченных (СТР, байт 14 находки), а нет отмеченных - файла под
; курсором. Затея владельца (2026-12-27), у CO нет.
;
; Дискеты находок на A: и B: не ставятся: каталог и блоки источника читаются
; прямо с винчестера (HDRD), приёмник пишется через БДОС, как у «5» панелей.
; Удаление - E5 в записи каталога, тоже прямо; дискете, которая при этом стоит
; на A: или B:, - hpost, как после очистки. Блок дискеты - 2 КБ (4 сектора),
; каталог - блоки 0 и 1, в записи каталога 8 ссылок по 16 разрядов (16 КБ).
;
; Находки - в FBUF (по 16 байт), их число, курсор и страница - в HITST: ovhdd
; кладёт их туда до вызова и берёт после (накладку ядро читает заново).

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  tcopy              ; 0 - «5»
        JMP  tdele              ; 1 - «8»

ROWD    EQU  23
FBUF    EQU  WBUF+1800h
TDIR    EQU  WBUF+800h          ; каталог дискеты, 4 КБ; WBUF - блок, 2 КБ
TBLKS   EQU  392                ; блоков на дискете
H_BASE  EQU  HITST+3            ; HITST: hdisk, hmax, hbase, hcur, hfn, hfd, hftr, hrel
H_CUR   EQU  HITST+5
H_N     EQU  HITST+6
H_D     EQU  HITST+8
H_REL   EQU  HITST+11

        INCLUDE ovui.inc
        INCLUDE ovcopy.inc
        INCLUDE ovcbad.inc
        INCLUDE ovfits.inc
        INCLUDE ovwprt.inc
        INCLUDE ovdok.inc
        INCLUDE ovprog.inc
        INCLUDE ovpost.inc

; ---- «5»: копия ----------------------------------------------------------------
tcopy:  CALL tinit
        LDA  ACTIVE             ; куда - диск и пользователь соседней панели
        XRI  1
        CALL PANPTR
        MOV  A,M
        STA  oddrv
        INX  H
        MOV  A,M
        STA  odusr
        CALL oclr
        LXI  H,tq1              ; « Копировать NNN файл(ов) на диск: C»
        CALL twhat
        LXI  H,tq2
        CALL oputs
        LDA  oddrv
        ADI  'A'
        CALL okeyc
        CPI  0Dh
        JZ   tc2
        CPI  1Ah
        JZ   tc2
        SUI  'A'                ; буква диска - если он есть в «7»
        CPI  4
        JNC  oclr
        MOV  B,A
        CALL odok
        JNZ  oclr
        MOV  A,B
        STA  oddrv
tc2:    CALL oclr
        LDA  oddrv
        CALL owprot
        RNZ
        LDA  oddrv
        ADI  'A'
        STA  tonl
        LXI  H,tcop
        LXI  D,ton
        CALL tstart
        LXI  H,tcp1
        CALL twalk
        CALL tremap
        LXI  H,tcopd
        JMP  tend

; ---- «8»: удаление --------------------------------------------------------------
tdele:  CALL tinit
        CALL oclr
        LXI  H,tq3              ; « Удалить NNN файл(ов)? (Y/N) »
        CALL twhat
        LXI  H,tq4
        CALL oputs
        CALL oyn
        JNZ  oclr
        CALL oclr
        LXI  H,tdel
        LXI  D,tzero
        CALL tstart
        LXI  H,tdl1
        CALL twalk
        CALL tpack
        LDA  hrel
        ORA  A
        CNZ  tremap
        LXI  H,tdeld
; Итог: HL - « Скопировано » или « Удалено », «NNN из NNN».
tend:   PUSH H
        CALL ompoff
        CALL oclr
        POP  H
        CALL oputs
        LHLD tok
        CALL tnum3
        LXI  H,tof
        CALL oputs
        LHLD tn
        CALL tnum3
        JMP  SC_SHOW

; Соседняя панель - каталог заново (в неё копировали или её дискету правили),
; активная - когда закроют находки (hrel); карты FM.SWP и FM.OVL - тоже.
tremap: MVI  A,1
        STA  H_REL
        XRA  A
        STA  OVDIRF
        CALL OVOPEN
        CALL SWINIT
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
        LDA  ACTIVE             ; список находок - снова в активной
        STA  DPAN
        JMP  PCOL0

; Перед делом: сколько отмечено (tn; нет - одна под курсором, tcurr).
tinit:  LHLD H_BASE
        LDA  H_CUR
        DCR  A
        MOV  E,A
        MVI  D,0
        DAD  D
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        LXI  D,FBUF
        DAD  D
        SHLD tcurr
        LXI  H,0
        SHLD tn
        SHLD tok
        SHLD tbase
        XRA  A
        STA  tone
        LXI  H,tcnt1
        CALL twalk
        LHLD tn
        MOV  A,H
        ORA  L
        RNZ
        INR  A
        STA  tone
        LXI  H,tcnt1
        JMP  twalk
tcnt1:  LHLD tn
        INX  H
        SHLD tn
        RET
; HL - дело, дальше « NNN файл(ов)», а если файл один - его имя.
twhat:  CALL oputs
        LHLD tn
        DCX  H
        MOV  A,H
        ORA  L
        LXI  H,orname
        JZ   onmput
        LHLD tn
        CALL tnum3
        LXI  H,tfls
        JMP  oputs
; Шапка хода: HL - дело, DE - хвост после чисел.
tstart: SHLD ttit
        XCHG
        SHLD ttail
        LXI  H,thead
        SHLD ohfn
        XRA  A
        STA  ohon
        JMP  ompon

; Обход: HL - обработчик, на каждую отмеченную (или tcurr): trec - находка, имя -
; в orname. АР2 между файлами и oabort - стоп.
twalk:  SHLD twfn
        LXI  H,FBUF
        SHLD trec
        LHLD H_N
        SHLD twn
        XRA  A
        STA  oabort
tw1:    LHLD twn
        MOV  A,H
        ORA  L
        RZ
        DCX  H
        SHLD twn
        CALL tsel
        JZ   tw2
        LHLD trec
        INX  H
        INX  H
        INX  H
        LXI  D,orname
        MVI  B,11
        CALL ocpy
        CALL twcal
        LDA  oabort
        ORA  A
        RNZ
        LDA  ohon               ; счёт - не прерывать
        ORA  A
        JZ   tw2
        CALL OS_KEY
        CPI  1Bh
        RZ
tw2:    LHLD trec
        LXI  D,16
        DAD  D
        SHLD trec
        JMP  tw1
twcal:  LHLD twfn
        PCHL
; NZ - находка trec в деле.
tsel:   LDA  tone
        ORA  A
        JNZ  ts1
        LHLD trec
        LXI  D,14
        DAD  D
        MOV  A,M
        ANI  1
        RET
ts1:    LHLD tcurr
        XCHG
        LHLD trec
        MOV  A,L
        XRA  E
        MOV  B,A
        MOV  A,H
        XRA  D
        ORA  B
        JZ   ts2
        XRA  A
        RET
ts2:    INR  A
        RET

; ---- один файл: копия ------------------------------------------------------------
tcp1:   CALL tfile
        CALL tload              ; каталог, tnr - записей; нет файла - сказать
        JNZ  obad
        LXI  H,orname
        LXI  D,ofcbd
        LDA  oddrv
        MVI  B,0
        CALL ofcb
        CALL tsame              ; сам в себя - пропустить
        RZ
        LXI  D,ofcbd
        LDA  odusr
        CALL oexist
        JZ   tcp2
        LXI  D,ofcbd
        LDA  odusr
        CALL orask
        JNZ  oc1x
        LHLD tnr                ; не влезет - прежний файл не трогать
        SHLD offn
        CALL ofit1
        JC   tnof
        LXI  D,ofcbd
        CALL ordel
tcp2:   LDA  odusr
        CALL ouser
        LXI  D,ofcbd
        MVI  C,22
        CALL BDOS
        INR  A
        JZ   odfull
        LXI  H,0
        SHLD tdone
tcp3:   LHLD tdone              ; осталось записей
        XCHG
        LHLD tnr
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        ORA  L
        JZ   tcp7
        MOV  A,H                ; в этом блоке - до 16
        ORA  A
        JNZ  tcp4
        MOV  A,L
        CPI  16
        JC   tcp5
tcp4:   MVI  A,16
tcp5:   STA  tcnt
        CALL tblock             ; блок источника -> WBUF
        JNZ  tcp8
        LDA  odusr
        CALL ouser
        LXI  H,WBUF
tcp6:   PUSH H
        XCHG
        CALL odma
        LXI  D,ofcbd
        MVI  C,21
        CALL BDOS
        POP  H
        ORA  A
        JNZ  ofull
        LXI  D,128
        DAD  D
        XCHG
        LHLD tdone
        INX  H
        SHLD tdone
        LXI  H,tcnt
        DCR  M
        XCHG
        JNZ  tcp6
        CALL tprog
        JMP  tcp3
tcp8:   CALL obad               ; источник не читается - недописанный долой
        JMP  oc1d
tcp7:   LXI  D,ofcbd
        MVI  C,16
        CALL BDOS
        INR  A
        JZ   ofullw
        CALL overify
        LDA  tattr              ; признаки - как у источника
        ORA  A
        JZ   tcp9
        LXI  H,ofcbd+9
        RRC                     ; разряд 0 - R/O, 1 - SYS
        JNC  tcpa
        MOV  B,A
        MOV  A,M
        ORI  80h
        MOV  M,A
        MOV  A,B
tcpa:   INX  H
        RRC
        JNC  tcpb
        MOV  A,M
        ORI  80h
        MOV  M,A
tcpb:   LXI  D,ofcbd
        MVI  C,30
        CALL BDOS
tcp9:   CALL tdone1
        LHLD trec               ; скопирован - отметка долой
        LXI  D,14
        DAD  D
        MVI  M,0
oc1x:   LXI  D,0080h
        JMP  odma
; Не влез бы на место прежнего: прежний цел, группа - стоп.
tnof:   CALL oclr
        LXI  H,tnofit
        CALL oputs
        MVI  A,1
        STA  oabort
        CALL oc1x
        CALL SC_SHOW
        JMP  ogetk

; Z - приёмник - сама находка: её дискета стоит на диске oddrv, тот же
; пользователь.
tsame:  LDA  oddrv
        CPI  2
        JNC  tsf9
        MOV  E,A
        CALL OS_HDG
        JC   tsf9
        XCHG
        LHLD trec
        MOV  A,M
        CMP  E
        RNZ
        INX  H
        MOV  A,M
        CMP  D
        RNZ
        INX  H
        LDA  odusr
        CMP  M
        RET
tsf9:   ORI  1
        RET

; Блок источника с записи tdone -> WBUF. NZ - не читается.
tblock: LHLD tdone              ; экстент - tdone / 128
        MOV  A,L
        RLC
        ANI  1
        MOV  B,A
        MOV  A,H
        ADD  A
        ORA  B
        STA  text
        MVI  A,3
        CALL tscan              ; запись каталога этого экстента
        LHLD tent
        MOV  A,H
        ORA  L
        JZ   tbadr
        LXI  D,16
        DAD  D
        LDA  tdone              ; ссылка - (tdone и 7Fh) / 16
        ANI  70h
        RRC
        RRC
        RRC
        MOV  E,A
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        MOV  A,E                ; 2..TBLKS-1
        SUI  2
        MOV  A,D
        SBI  0
        JC   tbadr
        LXI  H,-TBLKS
        DAD  D
        JC   tbadr
        XCHG
        DAD  H                  ; 4 сектора на блок
        DAD  H
        XCHG
        CALL tlba
        LXI  H,WBUF
        MVI  C,4
; C секторов с HLBA -> HL. NZ - ошибка.
trdn:   PUSH B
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
        JNZ  trdn
        RET
tbadr:  ORI  1
        RET
; HLBA = начало дискеты + DE.
tlba:   LHLD tlb
        SHLD HLBA
        LDA  tlb+2
        STA  HLBA+2
        JMP  HDADD

; Каталог дискеты находки -> TDIR; tnr - записей в файле, tattr - признаки.
; NZ - не читается или файла уже нет.
tload:  LHLD trec
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD hwn
        CALL hpre               ; T-72: недописанное - на диск, читаем мимо неё
        LHLD hwn
        CALL HDSEEK
        LHLD HLBA
        SHLD tlb
        LDA  HLBA+2
        STA  tlb+2
        LXI  H,TDIR
        MVI  C,8
        CALL trdn
        RNZ
        LXI  H,0
        SHLD tnr
        SHLD tent
        XRA  A
        STA  tattr
        MVI  A,1
        CALL tscan
        LHLD tent
        MOV  A,H
        ORA  L
        JZ   tbadr
        XRA  A
        RET

; Записи каталога файла (пользователь и имя trec): A = 1 - сосчитать записи
; (tnr) и признаки, 2 - стереть (E5), 3 - найти экстент text (tent).
; Конец каталога - E5 E5, как в поиске.
tscan:  STA  tsop
        CPI  3
        JNZ  tsc0
        LXI  H,0
        SHLD tent
tsc0:   LXI  H,TDIR
        MVI  C,128
tsc1:   MOV  A,M
        CPI  0E5h
        JNZ  tsc2
        INX  H
        CMP  M
        DCX  H
        RZ
tsc2:   PUSH H
        PUSH B
        XCHG                    ; DE - запись каталога
        LHLD trec
        INX  H
        INX  H
        MVI  B,12               ; пользователь и имя
tsc3:   LDAX D
        ANI  7Fh                ; старшие разряды имени - признаки
        CMP  M
        JNZ  tsc9
        INX  D
        INX  H
        DCR  B
        JNZ  tsc3
        CALL tsfnd
tsc9:   POP  B
        POP  H
        LXI  D,32
        DAD  D
        DCR  C
        JNZ  tsc1
        RET
; Наша запись: DE - её байт 12.
tsfnd:  LXI  H,-12
        DAD  D
        SHLD tthis
        MOV  A,M                ; у пользователя 0E5h и 7Fh - 65h: не наша
        CPI  20h
        RNC
        LDA  tsop
        CPI  2
        JZ   tsf2
        LDAX D                  ; экстент: s2 * 32 + ex
        ANI  1Fh
        MOV  C,A
        INX  D
        INX  D
        LDAX D
        ANI  3Fh
        RRC
        RRC
        RRC
        MOV  B,A
        ANI  0E0h
        ORA  C
        MOV  C,A                ; C - экстент (до 48: дискета 784 КБ)
        LDA  tsop
        CPI  3
        JZ   tsf3
        LHLD tthis
        SHLD tent
        LXI  D,9                ; признаки
        DAD  D
        MOV  A,M
        RLC
        ANI  1
        MOV  B,A
        INX  H
        MOV  A,M
        RLC
        RLC
        ANI  2
        ORA  B
        MOV  B,A
        LDA  tattr
        ORA  B
        STA  tattr
        LXI  D,5                ; rc
        DAD  D
        MOV  E,M
        MOV  A,C                ; экстент * 128 + rc; больше прежнего - длина
        RAR
        MOV  H,A
        MVI  A,0
        RAR
        MOV  L,A
        MOV  A,H
        ANI  7Fh
        MOV  H,A
        MVI  D,0
        DAD  D
        XCHG
        LHLD tnr
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        RNC
        XCHG
        SHLD tnr
        RET
tsf3:   LDA  text
        CMP  C
        RNZ
        LHLD tthis
        SHLD tent
        RET
tsf2:   LHLD tthis
        MVI  M,0E5h
        MOV  A,H                ; сектор каталога - (адрес - TDIR) / 512
        SUI  TDIR >> 8
        RRC
        ANI  7
        MOV  E,A
        MVI  D,0
        LXI  H,tdirt
        DAD  D
        MVI  M,1
        RET

; ---- один файл: удаление ---------------------------------------------------------
tdl1:   CALL tfile
        CALL tload
        JNZ  obad
        LDA  tattr
        ORA  A
        JZ   tdl2
        CALL oclr               ; « Удалить файл ИМЯ.ТИП (защищен)? (Y/N) »
        LXI  H,tq3
        CALL oputs
        LXI  H,orname
        CALL onmput
        LDA  tattr
        CALL oatput
        LXI  H,tq4
        CALL oputs
        CALL oynp
        PUSH PSW
        CALL oclr
        CALL ohred
        POP  PSW
        RNZ
tdl2:   LXI  H,tdirt
        MVI  B,8
        CALL off0
        MVI  A,2
        CALL tscan
        XRA  A                  ; тронутые секторы - на место
tdl3:   STA  tsec
        MOV  E,A
        MVI  D,0
        LXI  H,tdirt
        DAD  D
        MOV  A,M
        ORA  A
        JZ   tdl4
        CALL tlba
        LDA  tsec
        ADD  A
        ADI  TDIR >> 8
        MOV  H,A
        MVI  L,0
        CALL HDWR
        JNZ  tdl8
tdl4:   LDA  tsec
        INR  A
        CPI  8
        JC   tdl3
        CALL hpost
        LHLD trec
        LXI  D,14
        DAD  D
        MVI  M,80h
        JMP  tdone1
tdl8:   CALL hpost
        LXI  H,terrd            ; «ИМЯ - Ошибка записи»
        JMP  obadm

; Удалённые - из списка долой; курсор - на прежнем месте, а нет его - в начало.
tpack:  LXI  H,FBUF
        SHLD trec
        SHLD tent
        LHLD H_N
        SHLD twn
        LXI  H,0
        SHLD H_N
        SHLD H_D
        SHLD tlb                ; дискета прошлой находки
tpk1:   LHLD twn
        MOV  A,H
        ORA  L
        JZ   tpk9
        DCX  H
        SHLD twn
        LHLD trec
        LXI  D,14
        DAD  D
        MOV  A,M
        ORA  A
        JM   tpk4
        LHLD tent               ; tent - куда
        XCHG
        LHLD trec
        PUSH H
        MVI  B,16
        CALL ocpy
        XCHG
        SHLD tent
        LHLD H_N
        INX  H
        SHLD H_N
        POP  H
        MOV  E,M                ; новая дискета - в счёт
        INX  H
        MOV  D,M
        LHLD tlb
        MOV  A,L
        CMP  E
        JNZ  tpk3
        MOV  A,H
        CMP  D
        JZ   tpk4
tpk3:   XCHG
        SHLD tlb
        LHLD H_D
        INX  H
        SHLD H_D
tpk4:   LHLD trec
        LXI  D,16
        DAD  D
        SHLD trec
        JMP  tpk1
tpk9:   LHLD H_N
        DCX  H
        SHLD HITST+1            ; hmax
        LHLD H_BASE
        LDA  H_CUR
        MOV  E,A
        MVI  D,0
        DAD  D
        XCHG                    ; номер под курсором, с 1
        LHLD H_N
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        RNC
        LXI  H,0
        SHLD H_BASE
        INR  L
        MOV  A,L
        STA  H_CUR
        RET

; ---- ход: « Копия NNN из NNN на C: ИМЯ.ТИП», справа градусник ---------------------
; Номер файла - tok и пропущенные: tnow; сделано - tbase (по 100 на файл).
tfile:  LDA  ohon
        ORA  A
        JNZ  tfl1
        LXI  H,0
        SHLD tnow
tfl1:   LHLD tnow
        INX  H
        SHLD tnow
        LXI  D,-100             ; tbase = (tnow - 1) * 100
        LXI  B,100
        XCHG
tfl2:   DAD  B
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  tfl2
        SHLD tbase
        LXI  H,0
        SHLD tdone
        LDA  ohon
        ORA  A
        JZ   thead
        LDA  tnumc
        STA  ocx
        LHLD tnow
        CALL tnum3
        CALL tname
        JMP  tprog0
thead:  MVI  A,3
        STA  ocx
        STA  ohon
        LHLD ttit
        CALL oputs
        LDA  ocx
        STA  tnumc
        LHLD tnow
        CALL tnum3
        LXI  H,tof
        CALL oputs
        LHLD tn
        CALL tnum3
        LHLD ttail
        CALL oputs
        LDA  ocx
        STA  tnamc
        CALL oclrf
        CALL pbinit
        CALL tname
tprog0: XRA  A
        JMP  tprg1
tname:  LDA  tnamc
        STA  ocx
        LXI  H,tsp
        CALL oputs
        LXI  H,orname
        CALL onmput
        LDA  ocx                ; хвост прежнего имени - долой
        MOV  E,A
        MVI  A,PBTXT
        SUB  E
        MOV  C,A
        MVI  D,ROWD
        MVI  B,1
        MVI  A,R_CMD
        JMP  SC_FILL
tprog:  LHLD tnr
        XCHG
        LHLD tdone
        CALL pbdiv              ; процент файла
tprg1:  MOV  E,A
        MVI  D,0
        LHLD tbase
        DAD  D
        PUSH H
        LHLD tn                 ; всего - tn * 100
        XCHG
        LXI  H,0
        LXI  B,100
tprg2:  DAD  B
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  tprg2
        XCHG
        POP  H
        CALL pbset
        JMP  SC_SHOW
tdone1: LHLD tok
        INX  H
        SHLD tok
        RET
; Число HL - до трёх знаков, без ведущих нулей.
tnum3:  XCHG
        LXI  H,tnbuf
        CALL NUMT
        MVI  M,0
        LXI  H,tnbuf
        JMP  oputs

tq1:    .db  ' Копировать ',0
tq2:    .db  ' на диск: ',0
tq3:    .db  ' Удалить ',0
tq4:    .db  '? (Y/N) ',0
tfls:   .db  ' файл(ов)',0
tcop:   .db  ' Копия ',0
tdel:   .db  ' Удаление ',0
tcopd:  .db  ' Скопировано ',0
tdeld:  .db  ' Удалено ',0
tof:    .db  ' из ',0
ton:    .db  ' на '
tonl:   .db  'C:'
tzero:  .db  0
tsp:    .db  ' ',0
tnofit: .db  'Мало места - прежний файл не тронут',0

tn:     .dw  0                  ; в деле
tok:    .dw  0                  ; сделано
tnow:   .dw  0                  ; номер текущего
tbase:  .dw  0
tone:   .db  0                  ; 1 - только tcurr
tcurr:  .dw  0
trec:   .dw  0
twfn:   .dw  0
twn:    .dw  0
ttit:   .dw  0
ttail:  .dw  0
tnumc:  .db  0
tnamc:  .db  0
tnbuf:  .ds  4
tnr:    .dw  0
tdone:  .dw  0
tcnt:   .db  0
text:   .db  0
tent:   .dw  0
tthis:  .dw  0
tattr:  .db  0
tsop:   .db  0
tsec:   .db  0
tlb:    .ds  3
tdirt:  .ds  8
hwn:    .dw  0
hrel:   .db  0
oabort: .db  0
oddrv:  .db  0
odusr:  .db  0
ofcbd:  .ds  36

        END
