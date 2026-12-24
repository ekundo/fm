; Быстрое копирование на квазидисках C: и D: (docs/fm-design.md, раздел 8;
; проба fm/probe/copy/kc7.asm). Данные файла FM гонит сам стеком через порт
; 10h (C:) или 11h (D:), каталог и размещение блоков ведёт БДОС. На время
; обмена с D: окно C: гасится (OUT 10h,0) - как в драйвере T-72: две платы
; разом на шине не работают. Так у обеих ОС: у T-72 сверху
; секторного драйвера обёртка BIOS и учёт БДОС, у RDS драйвер КД из окна
; прыгает в заглушку 0010h на каждое слово.
;
; Чтение: номера блоков - из ФУБ открытого экстента (у КД блок 1 КБ = одна
; дорожка, номер - байт). Сумма сектора не сошлась или номер блока странный
; - эти записи читает БДОС (ф. 33), ошибку отрабатывает ОС.
; Запись: на каждый блок ф. 34 одной записи - последней в блоке (иначе RC
; полного экстента выходит меньше 128), номер блока - из ФУБ сразу после неё,
; потом дорожка напрямую. На границе экстента запись 127 пишется ещё раз
; последовательно (ф. 21): T-72 тогда заводит следующий экстент сама, а не
; ищет его у пользователя 0 и на A:.

; Годится ли диск для прямого обмена: блок 1 КБ, номера - байтом, дорожка =
; блок. Источник и приёмник - каждый по своей букве: C: (2) или D: (3).
ofinit: XRA  A
        STA  ofr
        STA  ofw
        STA  fxe
        STA  fxi
        LXI  H,0
        SHLD owr
        LDA  ofcbs+15
        STA  fxrc
        LXI  H,ofcbs+1          ; RDS.SYS на квазидиске - образ памяти RDS
        LXI  D,onosn            ; без сумм секторов: БДОС его не прочтёт
        MVI  B,11
ofi2:   LDAX D
        XRA  M
        ANI  7Fh
        JNZ  ofi3
        INX  H
        INX  D
        DCR  B
        JNZ  ofi2
        INR  A
        JMP  ofi4
ofi3:   XRA  A
ofi4:   STA  onos
        LDA  osdrv
        CALL okdsk
        STA  ofr
        LDA  oddrv
        CALL okdsk
        STA  ofw
        RET

onos:   .db  0
onosn:  .db  'RDS     SYS'

; A - диск. A: 0 - не годится, иначе он же (2, 3). Проверка - раз на диск.
okdsk:  CPI  2
        JC   okd0
        CPI  4
        JNC  okd0
        CPI  3
        JNZ  okds1
        LDA  DRVD
        CPI  'Y'
        JNZ  okd0
        MVI  A,3
okds1:  STA  okdrv
        CALL okvar              ; HL - okd диска
        MOV  A,M
        ORA  A
        CZ   okdpb
        CALL okvar
        MOV  A,M
        CPI  'Y'
        JNZ  okd0
        LDA  okdrv
        RET
okd0:   XRA  A
        RET
; HL - три байта диска okdrv: годится, DSM, блоков каталога.
okvar:  LDA  okdrv
        LXI  H,okd
        CPI  2
        RZ
        LXI  H,okd3
        RET
okdpb:  MVI  C,25               ; текущий диск - вернуть потом
        CALL BDOS
        PUSH PSW
        LDA  okdrv
        MOV  E,A
        MVI  C,14
        CALL BDOS
        MVI  C,31
        CALL BDOS               ; HL - блок параметров диска
        XCHG
        CALL okvar
        XCHG                    ; DE - переменные диска
        MVI  B,'N'
        MOV  A,M                ; SPT = 8
        CPI  8
        JNZ  ofi1
        INX  H
        MOV  A,M
        ORA  A
        JNZ  ofi1
        INX  H                  ; BSH = 3 - блок 1 КБ
        MOV  A,M
        CPI  3
        JNZ  ofi1
        INX  H
        INX  H                  ; EXM = 0
        MOV  A,M
        ORA  A
        JNZ  ofi1
        INX  H                  ; DSM < 256 - номер блока байтом
        MOV  A,M
        INX  D
        STAX D
        DCX  D
        INX  H
        MOV  A,M
        ORA  A
        JNZ  ofi1
        INX  H
        INX  H
        INX  H                  ; AL0: блоки каталога
        MOV  A,M
        MVI  C,0
ofi0:   ADD  A
        JNC  ofi0a
        INR  C
ofi0a:  ORA  A
        JNZ  ofi0
        MOV  A,C
        INX  D
        INX  D
        STAX D
        DCX  D
        DCX  D
        INX  H
        INX  H
        INX  H
        INX  H                  ; OFF = 0
        MOV  A,M
        INX  H
        ORA  M
        JNZ  ofi1
        MVI  B,'Y'
ofi1:   MOV  A,B
        STAX D
        POP  PSW
        MOV  E,A
        MVI  C,14
        JMP  BDOS

; A - номер блока диска okdrv: CY - прямо не трогать (каталог, за DSM, у
; RDS дорожки 180-195 - на C: там RDS.SYS, RDS их не пишет; D: - так же,
; на всякий случай: через БДОС они всё равно перепишутся).
okblk:  MOV  B,A
        PUSH H
        CALL okvar
        INX  H
        MOV  C,M                ; DSM
        INX  H
        MOV  A,M                ; блоков каталога
        POP  H
        DCR  A
        CMP  B
        CMC
        RC                      ; B < блоков каталога
        MOV  A,C
        CMP  B
        RC                      ; B > DSM
        LDA  OSKIND
        CPI  2
        MOV  A,B
        JZ   okb1
        ORA  A
        RET
okb1:   CPI  180
        CMC
        RNC
        CPI  196
        RET

; До NBUF записей источника в WBUF: onrec, oreof (0 - ещё есть, 1 - конец,
; 2 - не читается).
fread:  LXI  H,WBUF
        SHLD ofdst
        XRA  A
        STA  onrec
        STA  oreof
fr1:    LDA  onrec              ; места на блок нет - пока всё
        CPI  NBUF-7
        RNC
        LDA  fxi                ; записей экстента за этим блоком
        ADD  A
        ADD  A
        ADD  A
        MOV  B,A
        LDA  fxrc
        SUB  B
        JZ   frnx
        JC   frnx
        CPI  8
        JC   fr2
        MVI  A,8
fr2:    STA  ofn
        LDA  fxi
        MOV  E,A
        MVI  D,0
        LDA  ofr
        STA  okdrv
        LDA  onos               ; RDS.SYS - прямо и под RDS (дорожки 180-195
        ORA  A                  ; она не пишет, а читает с ошибкой)
        JNZ  fr2a
        LXI  H,ofcbs+16
        DAD  D
        MOV  A,M
        CALL okblk
        JC   frs
fr2a:   LDA  fxi
        LXI  H,ofcbs+16
        DAD  D
        MOV  A,M
        CALL otadr
        LHLD ofdst
        CALL otrd
        JNC  fr3
frs:    LDA  osusr              ; по записи через БДОС
        CALL ouser
        LHLD ofdst
        SHLD ofp
        LDA  fxe                ; запись = fxe*128 + fxi*8
        RAR
        MVI  A,0
        RAR
        MOV  L,A
        LDA  fxe
        ORA  A
        RAR
        MOV  H,A
        LDA  fxi
        ADD  A
        ADD  A
        ADD  A
        ORA  L
        MOV  L,A
        SHLD ofrr
        LDA  ofn
        STA  ofk
frs1:   LHLD ofp
        XCHG
        CALL odma
        LHLD ofrr
        SHLD ofcbs+33
        XRA  A
        STA  ofcbs+35
        LXI  D,ofcbs
        MVI  C,33
        CALL BDOS
        ORA  A
        JNZ  frbad
        LHLD ofp
        LXI  D,128
        DAD  D
        SHLD ofp
        LHLD ofrr
        INX  H
        SHLD ofrr
        LXI  H,ofk
        DCR  M
        JNZ  frs1
fr3:    LDA  ofn                ; дальше: буфер, счёт, блок
        MOV  B,A
        LXI  H,onrec
        ADD  M
        MOV  M,A
        LHLD ofdst
        LXI  D,128
fr4:    DAD  D
        DCR  B
        JNZ  fr4
        SHLD ofdst
        LXI  H,fxi
        INR  M
        JMP  fr1
frnx:   LDA  fxrc               ; экстент кончился: полный - открыть следующий
        CPI  128
        JNZ  freof
        LDA  osusr
        CALL ouser
        LXI  H,fxe
        INR  M
        MOV  A,M
        STA  ofcbs+12
        XRA  A
        STA  ofcbs+13
        STA  ofcbs+14
        STA  ofcbs+32
        LXI  D,0080h            ; ф.17 пишет запись каталога в ДМА - не в WBUF
        CALL odma
        LXI  D,ofcbs            ; есть ли экстент: ф.15 T-72, не найдя, ищет
        MVI  C,17               ; ещё и на A: (файл длиной в 16 КБ - ошибка
        CALL BDOS               ; диска A: без дисковода)
        CPI  0FFh
        JZ   freof
        LXI  D,ofcbs
        MVI  C,15
        CALL BDOS
        CPI  0FFh
        JZ   freof
        LDA  ofcbs+15
        STA  fxrc
        XRA  A
        STA  fxi
        JMP  fr1
freof:  MVI  A,1
        STA  oreof
        RET
frbad:  MVI  A,2
        STA  oreof
        RET

; onrec записей из WBUF в приёмник. NZ - места нет.
fwrite: LDA  odusr
        CALL ouser
        LXI  H,WBUF
        SHLD ofdst
fw1:    LDA  onrec
        ORA  A
        RZ
        CPI  8
        JC   fw2
        MVI  A,8
fw2:    STA  ofn
        LHLD owr                ; граница экстента - запись 127 ещё раз
        MOV  A,L
        ANI  7Fh
        JNZ  fw3
        MOV  A,L
        ORA  H
        JZ   fw3
        LXI  D,ofsv
        CALL odma
        MVI  A,127
        STA  ofcbd+32
        LXI  D,ofcbd
        MVI  C,21
        CALL BDOS
        ORA  A
        RNZ
fw3:    LDA  ofn                ; последняя запись блока - ф. 34
        DCR  A
        MOV  C,A
        MVI  B,0
        LHLD owr
        DAD  B
        SHLD ofrr
        LHLD ofdst
        LXI  D,128
        INR  C
fw4:    DCR  C
        JZ   fw5
        DAD  D
        JMP  fw4
fw5:    SHLD ofp                ; ДМА - эта запись
        CALL owr34
        RNZ
        LDA  ofrr               ; конец экстента - запись сберечь для ф. 21
        ANI  7Fh
        CPI  7Fh
        JNZ  fw6
        LHLD ofp
        LXI  D,ofsv
        MVI  B,128
fw5a:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  fw5a
fw6:    LDA  ofrr               ; блок - из ФУБ: (r >> 3) & 15
        RRC
        RRC
        RRC
        ANI  0Fh
        MOV  E,A
        MVI  D,0
        LDA  ofw
        STA  okdrv
        LXI  H,ofcbd+16
        DAD  D
        MOV  A,M
        CALL okblk
        JC   fws
        LXI  H,ofcbd+16
        DAD  D
        MOV  A,M
        CALL otadr
        LHLD ofdst
        CALL otwr
        JMP  fw8
fws:    LHLD owr                ; блок странный - остальные записи через БДОС
        SHLD ofrr
        LHLD ofdst
        SHLD ofp
        LDA  ofn
fws1:   DCR  A
        JZ   fw8
        STA  ofk
        CALL owr34
        RNZ
        LHLD ofp
        LXI  D,128
        DAD  D
        SHLD ofp
        LHLD ofrr
        INX  H
        SHLD ofrr
        LDA  ofk
        JMP  fws1
fw8:    LDA  ofn                ; дальше
        MOV  C,A
        MVI  B,0
        LHLD owr
        DAD  B
        SHLD owr
        LXI  H,onrec
        MOV  A,M
        SUB  C
        MOV  M,A
        LHLD ofdst
        LXI  D,1024
        DAD  D
        SHLD ofdst
        JMP  fw1
; Запись ofrr из ofp - ф. 34. NZ - места нет.
owr34:  LHLD ofp
        XCHG
        CALL odma
        LHLD ofrr
        SHLD ofcbd+33
        XRA  A
        STA  ofcbd+35
        LXI  D,ofcbd
        MVI  C,34
        CALL BDOS
        ORA  A
        RET

; A - дорожка (блок) диска okdrv: okport, ostop (верх дорожки), ocrc (её
; суммы); порт платы (10h, 11h) - в команды обмена.
otadr:  STA  otrk
        LDA  okdrv
        ADI  0Eh
        STA  otrp1+1
        STA  otrp2+1
        STA  otwp1+1
        STA  otwp2+1
        LDA  otrk
        MOV  B,A
        MVI  A,0FBh
        SUB  B
        CPI  0F8h
        JNC  ota1
        SUI  10h
ota1:   RRC
        RRC
        RRC
        RRC
        MOV  H,A
        ANI  0Ch
        ORI  10h
        STA  okport
        MOV  A,H
        RRC
        RRC
        ORI  3
        INR  A
        MOV  H,A
        MVI  L,0
        SHLD ostop
        LDA  otrk
        MOV  L,A
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        LXI  D,0F000h
        DAD  D
        SHLD ocrc
        RET

; Дорожка -> 1 КБ с HL, по сектору за заход (между ними - прерывания).
; CY - сумма какого-то сектора не сошлась.
otrd:   SHLD ofp
        LHLD ostop              ; сектор 0 - вверху дорожки
        LXI  D,-128
        DAD  D
        SHLD ossp
        MVI  A,8
        STA  osc
otr1:   DI
        LXI  H,0
        DAD  SP
        SHLD osvsp
        LHLD ossp
        SPHL
        LHLD ofp
        XRA  A                  ; C: - долой (для D:; для C: - без вреда)
        OUT  10h
        LDA  okport
otrp1:  OUT  10h
        XRA  A
        MVI  B,16
otr2:   POP  D
        MOV  M,E
        ADD  E
        INX  H
        MOV  M,D
        ADD  D
        INX  H
        POP  D
        MOV  M,E
        ADD  E
        INX  H
        MOV  M,D
        ADD  D
        INX  H
        POP  D
        MOV  M,E
        ADD  E
        INX  H
        MOV  M,D
        ADD  D
        INX  H
        POP  D
        MOV  M,E
        ADD  E
        INX  H
        MOV  M,D
        ADD  D
        INX  H
        DCR  B
        JNZ  otr2
        SHLD ofp
        MOV  C,A
        MVI  A,1Ch              ; суммы - в странице 3
otrp2:  OUT  10h
        LHLD ocrc
        SPHL
        POP  D
        XRA  A                  ; D: - долой (так и драйвер T-72), C: - окно
        OUT  11h
        MVI  A,WIN
        OUT  10h
        LHLD osvsp
        SPHL
        EI
        LDA  onos               ; RDS.SYS - без сумм
        ORA  A
        JNZ  otr3
        MOV  A,E
        CMP  D
        STC
        RNZ
        CMP  C
        STC
        RNZ
otr3:   LHLD ossp
        LXI  D,-128
        DAD  D
        SHLD ossp
        LHLD ocrc
        INX  H
        INX  H
        SHLD ocrc
        LXI  H,osc
        DCR  M
        JNZ  otr1
        ORA  A
        RET

; 1 КБ с HL -> дорожка, по сектору за заход, с суммами.
otwr:   LXI  D,128              ; данные сектора 0 - с конца его 128 байт
        DAD  D
        SHLD ofp
        LHLD ostop
        SHLD ossp
        MVI  A,8
        STA  osc
otw1:   DI
        LXI  H,0
        DAD  SP
        SHLD osvsp
        LHLD ossp
        SPHL
        LHLD ofp
        XRA  A
        OUT  10h
        LDA  okport
otwp1:  OUT  10h
        XRA  A
        MVI  B,16
otw2:   DCX  H
        MOV  D,M
        ADD  D
        DCX  H
        MOV  E,M
        ADD  E
        PUSH D
        DCX  H
        MOV  D,M
        ADD  D
        DCX  H
        MOV  E,M
        ADD  E
        PUSH D
        DCX  H
        MOV  D,M
        ADD  D
        DCX  H
        MOV  E,M
        ADD  E
        PUSH D
        DCX  H
        MOV  D,M
        ADD  D
        DCX  H
        MOV  E,M
        ADD  E
        PUSH D
        DCR  B
        JNZ  otw2
        MOV  D,A
        MOV  E,A
        MVI  A,1Ch
otwp2:  OUT  10h
        LHLD ocrc
        INX  H
        INX  H
        SPHL
        PUSH D
        XRA  A
        OUT  11h
        MVI  A,WIN
        OUT  10h
        LHLD osvsp
        SPHL
        EI
        LHLD ofp                ; следующий сектор: данные +128, место -128
        LXI  D,128
        DAD  D
        SHLD ofp
        LHLD ossp
        LXI  D,-128
        DAD  D
        SHLD ossp
        LHLD ocrc
        INX  H
        INX  H
        SHLD ocrc
        LXI  H,osc
        DCR  M
        JNZ  otw1
        RET

okd:    .db  0                  ; C: годится: 'Y'/'N', 0 - не проверяли,
        .db  0                  ; ... DSM,
        .db  0                  ; ... блоков каталога
okd3:   .db  0,0,0              ; то же для D:
okdrv:  .db  0                  ; диск обмена: 2, 3
ofr:    .db  0                  ; источник напрямую: 0 или диск
ofw:    .db  0                  ; приёмник напрямую: 0 или диск
fxe:    .db  0                  ; чтение: экстент,
fxi:    .db  0                  ; ... блок в нём,
fxrc:   .db  0                  ; ... записей в нём
owr:    .dw  0                  ; запись: номер первой записи порции
ofrr:   .dw  0
ofn:    .db  0
ofk:    .db  0
ofdst:  .dw  0
ofp:    .dw  0
otrk:   .db  0
okport: .db  0
ostop:  .dw  0
ocrc:   .dw  0
ossp:   .dw  0
osvsp:  .dw  0
osc:    .db  0
ofsv:   .ds  128
