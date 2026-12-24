; Накладка M_KEYS: прочие клавиши CO над непустой панелью (таблица CO 0637):
; СС+4 MEDIT (у CO - «4»; «4» у FM - свой редактор), СС+6 магнитофон (CO 3ADA),
; «=» (CO 37AD), «/» (CO 3D69), «?» (CO 0682, 12DA), «+» (CO 22C7).
; Вход - номер клавиши в KOTAB ядра с конца.
;
; Чего у CO не повторяем: «?» считает длину по наибольшему экстенту (CO
; складывает RC до первого неполного и переполняется за 512 КБ), КБ считает
; сам (в списке панели - байт); «=» и «+» сравнивают имена без старших
; разрядов (у CO защищённый или системный файл не совпадал); строки
; пользователей не отмечаются; тип файла в командах - без признаков.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  kret               ; 0
        JMP  kplusn             ; 1 - «+» отметить по маске
        JMP  kquesn             ; 2 - «?» длина файла
        JMP  kinvn              ; 3 - «/» метки наоборот
        JMP  keqne              ; 4 - «=» есть на другой панели
        JMP  kret               ; 5 - свободен (был СС+9 SID: есть FM.MNU и FM.EXT)
        JMP  ktape              ; 6 - запись на магнитофон («@TAPE» в FM.MNU)
        JMP  kmedn              ; 7 - СС+4 MEDIT
        JMP  ksrch              ; 8 - СС+7 поиск файла на НЖМД
        JMP  knewf              ; 9 - СС+9 новый файл
        JMP  kundel             ; 10 - СС+8 восстановление удалённого
        JMP  kdcopy             ; 11 - СС+3 копия дискеты
        JMP  ktextn             ; 12 - СС+6 поиск текста

ROWD    EQU  23
        INCLUDE ovui.inc
        INCLUDE ovin.inc
        INCLUDE ovsel.inc
        INCLUDE ovprog.inc

kret:   RET

; Ядро шлёт сюда клавиши и с пустой панели: клавишам CO - только непустая (CO
; 05AA), иначе - мимо.
kplusn: CALL kne
        JMP  kplus
kquesn: CALL kne
        JMP  kquest
kinvn:  CALL kne
        JMP  kinv
keqne:  CALL kne
        JMP  keq
kmedn:  CALL kne
        JMP  kmedit
ktextn: CALL kne
        JMP  ktext
kne:    LDA  ACTIVE
        STA  DPAN
        MVI  E,P_N
        CALL PGET
        ORA  A
        RNZ
        POP  H
        RET
ksrch:  MVI  A,M_HDD
        MVI  B,3
        JMP  OVLCALL
kdcopy: MVI  A,M_DISK
        MVI  B,1
        JMP  OVLCALL
kundel: MVI  A,M_DISK
        MVI  B,0
        JMP  OVLCALL
knewf:  MVI  A,M_FILE
        MVI  B,5
        JMP  OVLCALL

; ==== СС+6 - поиск текста в файлах =================================================
; Текст до 30 знаков; латиница и русские КОИ-8 - без разницы строчных и
; заглавных. Ищется в отмеченных файлах, нет отмеченных - во всех файлах
; панели. После поиска отмечены файлы с находкой, прочие - нет. Файл читается
; по TCHNK записей в TBUF; хвост прочитанного (длина текста - 1) переносится
; перед следующей порцией, чтобы найти и текст на стыке. АР2 - стоп: файлы,
; до которых не дошли, остаются как были.
TCHNK   EQU  64
TBUF    EQU  WBUF+40h
ktext:  CALL CURHIDE
        CALL oclr
        LXI  H,xttxt
        CALL oputs
        MVI  A,30
        STA  oimax
        CALL oinput
        PUSH PSW
        MVI  A,14
        STA  oimax
        POP  PSW
        ORA  A
        JZ   oclr
        STA  xtlen
        LXI  H,obuf             ; образец - уже свёрнутым регистром
        LXI  D,xtpat
        MOV  B,A
xkt0:    MOV  A,M
        CALL xtfold
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  xkt0
        LDA  xtpat               ; первый знак - в обоих регистрах
        STA  xtc1
        STA  xtc2
        CPI  'A'
        JC   xkt0b
        CPI  'Z'+1
        JC   xkt0a
        CPI  0E0h
        JC   xkt0b
        CPI  0FFh
        JNC  xkt0b
        SUI  20h
        STA  xtc2
        JMP  xkt0b
xkt0a:  ORI  20h
        STA  xtc2
xkt0b:   XRA  A
        STA  xtnf
        STA  xtstop
        LDA  ACTIVE
        STA  DPAN
        MVI  E,P_NSEL
        CALL PGET
        STA  xtall               ; 0 - во всех
        LXI  H,0                ; сколько файлов и записей (по КБ панели) - ход
        SHLD xtsum
        SHLD xtacc
        XRA  A
        STA  xttot
        STA  xtnum
        LXI  H,xtcf
        CALL kfiles
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M
        INR  A
        STA  xtfcb
        INX  H
        MOV  A,M
        STA  xtusr
        CALL USER0
        LDA  xtusr
        MOV  E,A
        MVI  C,32
        CALL BDOS
        MVI  A,0CDh             ; указатель - за мышью
        STA  MPSW
        LXI  H,xkt1
        CALL kfiles
        MVI  A,3Ah
        STA  MPSW
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        CALL USERBK
        CALL krecnt
        CALL oclr
        LDA  xtstop
        ORA  A
        LXI  H,xtstp
        JNZ  oputs
        LDA  xtnf
        ORA  A
        LXI  H,xtnone
        JZ   oputs
        LXI  H,xtfnd1
        CALL oputs
        XRA  A
        STA  xtlz
        LDA  xtnf
        CALL xtdec
        LXI  H,xtfnd2
        JMP  oputs

; Запись HL: искать, если ищем во всех или она отмечена; метка - по итогу.
xkt1:    LDA  xtstop
        ORA  A
        RNZ
        PUSH H
        CALL xtsel
        JNZ  xkt9
        POP  H
        PUSH H
        CALL xtrecs             ; начало файла в общем счёте - xtbas
        LHLD xtacc
        SHLD xtbas
        DAD  D
        SHLD xtacc
        POP  H
        PUSH H
        LXI  D,xtnm             ; имя.тип без признаков - строкой
        MVI  B,8
        CALL kcpy7
        INX  H
xkt3:   DCX  D                  ; хвостовые пробелы имени - долой
        LDAX D
        CPI  ' '
        JZ   xkt3
        INX  D
        MVI  A,'.'
        STAX D
        INX  D
        MVI  B,3
        CALL kcpy7
        XRA  A
        STAX D
        CALL xtprog
        POP  H
        PUSH H
        LXI  D,xtfcb+1
        MVI  B,8
        CALL kcpy7
        INX  H
        MVI  B,3
        CALL kcpy7
        LXI  H,xtfcb+12
        MVI  B,24
xkt5:    MVI  M,0
        INX  H
        DCR  B
        JNZ  xkt5
        CALL xtfile
        LHLD xtmk
        MVI  M,' '
        JNZ  xkt9
        MVI  M,B_MARK
        LXI  H,xtnf
        INR  M
xkt9:    POP  H
        RET

; Запись HL ищем? Z - да; xtmk - её метка.
xtsel:  LXI  D,E_MARK
        DAD  D
        SHLD xtmk
        LDA  xtall
        ORA  A
        RZ
        MOV  A,M
        CPI  B_MARK
        RET
; Записей в файле HL (по КБ панели) -> DE.
xtrecs: LXI  D,12
        DAD  D
        MOV  L,M
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        XCHG
        RET
; Счёт до поиска: файлов - xttot, записей - xtsum.
xtcf:   PUSH H
        CALL xtsel
        POP  H
        RNZ
        CALL xtrecs
        LHLD xtsum
        DAD  D
        SHLD xtsum
        LXI  H,xttot
        INR  M
        RET
; « Поиск NNN из MMM ИМЯ.ТИП АР2 - стоп», справа - процент и градусник по
; объёму. Первый раз - вся строка, дальше - номер, имя и новые клетки.
xtprog: LXI  H,xtnum
        INR  M
        MOV  A,M
        CPI  1
        JNZ  xtp1
        MVI  A,3
        STA  ocx
        LXI  H,xtsrch
        CALL oputs
        LDA  xtnum
        CALL xtn3
        LXI  H,xtof
        CALL oputs
        LDA  xttot
        CALL xtn3
        LDA  ocx
        CALL oclrf
        MVI  A,34
        STA  ocx
        LXI  H,xtesc
        CALL oputs
        CALL pbinit
xtp1:   MVI  A,10
        STA  ocx
        LDA  xtnum
        CALL xtn3
        MVI  A,21
        STA  ocx
        LXI  H,xtnm
        CALL oputs
        LDA  ocx                ; хвост прежнего имени - долой
        MOV  E,A
        MVI  A,34
        SUB  E
        MOV  C,A
        MVI  D,ROWD
        MVI  B,1
        MVI  A,R_CMD
        CALL SC_FILL
        CALL SC_SHOW
        LXI  H,0
        SHLD xtdon
; Ход: xtbas + записей файла xtdon, но не дальше его конца (xtacc).
xtpset: LHLD xtbas
        XCHG
        LHLD xtdon
        DAD  D
        XCHG
        LHLD xtacc
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JC   xtp2
        XCHG
xtp2:   XCHG
        LHLD xtsum
        XCHG
        JMP  pbset
xtn3:   MOV  E,A
        MVI  D,0
        LXI  H,xtnb
        CALL NUM3
        MVI  M,0
        LXI  H,xtnb
        JMP  oputs
xtnb:   .ds  4
xttot:  .db  0
xtnum:  .db  0
xtsum:  .dw  0
xtacc:  .dw  0
xtbas:  .dw  0
xtdon:  .dw  0

; Файл xtfcb: Z - текст нашёлся.
xtfile:  LXI  D,xtfcb
        MVI  C,15
        CALL BDOS
        INR  A
        JZ   xtnz
        LXI  H,0
        SHLD xtov
        SHLD xtdon
xtf1:    CALL OS_KEY             ; АР2 - стоп
        CPI  1Bh
        JNZ  xtf1a
        STA  xtstop
        JMP  xtnz
xtf1a:   LXI  H,TBUF             ; порция: до TCHNK записей
        SHLD xtdma
        MVI  A,TCHNK
        STA  xtcnt
xtf2:    LHLD xtdma
        XCHG
        MVI  C,26
        CALL BDOS
        LXI  D,xtfcb
        MVI  C,20
        CALL BDOS
        ORA  A
        JNZ  xtf3
        LHLD xtdma
        LXI  D,128
        DAD  D
        SHLD xtdma
        LXI  H,xtcnt
        DCR  M
        JNZ  xtf2
xtf3:    LHLD xtov                ; область: TBUF - xtov .. xtdma
        XCHG
        LXI  H,TBUF
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        SHLD xtst
        XCHG                    ; длина = xtdma - начало
        LHLD xtdma
        MOV  A,L
        SUB  E
        MOV  C,A
        MOV  A,H
        SBB  D
        MOV  B,A                ; BC - длина
        LDA  xtlen
        MOV  E,A
        MVI  D,0
        MOV  A,C                ; позиций = длина - xtlen + 1
        SUB  E
        MOV  E,A
        MOV  A,B
        SBB  D
        MOV  D,A
        JC   xtf5                ; короче образца
        INX  D
        LHLD xtst
        CALL xtscan
        RZ
xtf5:    LDA  xtcnt               ; конец файла - порция неполная
        ORA  A
        JNZ  xtnz
        LHLD xtdon              ; ход - после каждой порции
        LXI  D,TCHNK
        DAD  D
        SHLD xtdon
        CALL xtpset
        LDA  xtlen               ; хвост xtlen-1 - перед TBUF
        DCR  A
        MOV  C,A
        MVI  B,0
        MOV  L,A
        MVI  H,0
        SHLD xtov
        ORA  A
        JZ   xtf1
        LHLD xtdma
        MOV  A,L
        SUB  C
        MOV  L,A
        MOV  A,H
        SBB  B
        MOV  H,A
        LXI  D,TBUF
        MOV  A,E
        SUB  C
        MOV  E,A
        MOV  A,D
        SBB  B
        MOV  D,A
xtf6:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  C
        JNZ  xtf6
        JMP  xtf1
xtnz:    ORI  1
        RET

; DE позиций с HL: Z - образец нашёлся.
xtscan:  LDA  xtc1
        MOV  B,A
        LDA  xtc2
        MOV  C,A
xts1:    MOV  A,M
        CMP  B
        JZ   xts3
        CMP  C
        JZ   xts3
xts2:    INX  H
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  xts1
        ORI  1
        RET
xts3:    PUSH H
        PUSH D
        PUSH B
        LDA  xtlen
        MOV  B,A
        LXI  D,xtpat
xts4:    DCR  B
        JZ   xts5
        INX  H
        INX  D
        MOV  A,M
        CALL xtfold
        XCHG
        CMP  M
        XCHG
        JZ   xts4
        POP  B
        POP  D
        POP  H
        JMP  xts2
xts5:    POP  B
        POP  D
        POP  H
        XRA  A
        RET

; Строчные латиница и русские КОИ-8 (C0-DE) - в заглавные.
xtfold:  CPI  'a'
        RC
        CPI  'z'+1
        JC   xtfo1
        CPI  0C0h
        RC
        CPI  0DFh
        RNC
        ADI  20h
        RET
xtfo1:   SUI  20h
        RET

; A (до 255) - десятичным, без ведущих нулей.
xtdec:  MVI  C,100
        CALL xtd1
        MVI  C,10
        CALL xtd1
        ADI  '0'
        PUSH PSW
        CALL oputc
        POP  PSW
        RET
xtd1:   MVI  B,0
xtd2:   CMP  C
        JC   xtd3
        SUB  C
        INR  B
        JMP  xtd2
xtd3:   PUSH PSW
        LDA  xtlz
        ORA  B
        STA  xtlz
        JZ   xtd4
        MOV  A,B
        ADI  '0'
        CALL oputc
xtd4:   POP  PSW
        RET
xtlz:   .db  0
xtnm:   .ds  13

xttxt:   .db  '  текст - ',0
xtsrch:  .db  ' Поиск ',0
xtof:    .db  ' из ',0
xtesc:   .db  ' АР2 - стоп',0
xtnone:  .db  ' Текст не найден',0
xtstp:   .db  ' Поиск прерван',0
xtfnd1:  .db  ' Текст найден в файлах: ',0
xtfnd2:  .db  0
xtlen:   .db  0
xtc1:    .db  0
xtc2:    .db  0
xtnf:    .db  0
xtall:   .db  0
xtstop:  .db  0
xtusr:   .db  0
xtcnt:   .db  0
xtmk:    .dw  0
xtov:    .dw  0
xtst:    .dw  0
xtdma:   .dw  0
xtpat:   .ds  30
xtfcb:   .ds  36

; Запись HL - строка пользователя? NZ - да (HL цел).
kisusr: PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        RET

; B байт из HL в DE без старших разрядов.
kcpy7:  MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  kcpy7
        RET

; ==== запуск программы на файле (CO 3980) =========================================
; Программа ищется на C:, A:, B: (не нашлась - «Файл ... не найден»). Без УС
; - «P:ПРОГ    D:ИМЯ.ТИП» выполняется как набранная строка (CO 2CBF: имя
; программы - 8 знаков с пробелами). С УС - в командную строку идёт «P:» и
; шесть знаков имени программы, дальше набирает пользователь (CO 399C).
kmedit: LXI  H,tmedit
        JMP  krun
krun:   SHLD kpn
        LXI  D,kpfcb+1
        MVI  B,8
        CALL kcpy7
        LXI  H,kpfcb
        CALL FFIND
        JNC  kr1
        LXI  H,kpfcb+1
        MVI  A,' '
        JMP  NOTFND
kr1:    LDA  KMOD               ; УС нажата - разряд 6 в нуле
        ANI  40h
        JZ   kru
        CALL CURREC
        RZ
        CALL kisusr
        RNZ                     ; строка пользователя - имени нет
        SHLD EXREC
        LXI  H,CLBUF
        LDA  FDRV
        ADI  'A'
        MOV  M,A
        INX  H
        MVI  M,':'
        INX  H
        XCHG
        LHLD kpn
        MVI  B,8
        CALL kcpy7
        MVI  C,CLMAX-10
        MVI  A,1
        CALL EXNAME             ; «D:ИМЯ.ТИП»
        LXI  H,CLBUF
        MOV  A,E
        SUB  L
        STA  CLLEN
        STA  CLPOS
        JMP  CLRUN
kru:    CALL CLNEW
        LDA  FDRV
        ADI  'A'
        CALL CLINS
        MVI  A,':'
        CALL CLINS
        LHLD kpn
        MVI  B,6
kru1:   MOV  A,M
        PUSH H
        PUSH B
        CALL CLINS
        POP  B
        POP  H
        INX  H
        DCR  B
        JNZ  kru1
        XRA  A
        CALL CLDRAW
        JMP  CURSHOW

tmedit: .db  'MEDIT   '
kpn:    .dw  0
kpfcb:  .db  0,'        COM'
        .ds  24

; ==== метки ===========================================================================
; Пересчитать отмеченные активной панели (P_NSEL, P_SSEL) и перерисовать её.
krecnt: LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        MVI  E,P_N
        CALL PGET
        MOV  C,A
        LXI  H,0
        SHLD ksum
        MVI  B,0
        LHLD DLIST
krc1:   MOV  A,C
        ORA  A
        JZ   krc3
        PUSH H
        LXI  D,E_MARK
        DAD  D
        MOV  A,M
        CPI  B_MARK
        JNZ  krc2
        INR  B
        LXI  D,E_KB-E_MARK
        DAD  D
        MOV  E,M
        MVI  D,0
        PUSH H
        LHLD ksum
        DAD  D
        SHLD ksum
        POP  H
krc2:   POP  H
        LXI  D,DENT
        DAD  D
        DCR  C
        JMP  krc1
krc3:   LDA  ACTIVE
        CALL PANPTR
        LXI  D,P_NSEL
        DAD  D
        MOV  M,B
        INX  H
        LDA  ksum
        MOV  M,A
        INX  H
        LDA  ksum+1
        MOV  M,A
        CALL DRAWROWS
        CALL DRAWSEL
        MVI  A,1
        JMP  HILITE
ksum:   .dw  0

; Обойти файлы активной панели (без строк пользователей): обработчик HL -
; на каждой записи (HL - запись).
kfiles: SHLD kffn
        LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        MVI  E,P_N
        CALL PGET
        MOV  C,A
        LHLD DLIST
kf1:    MOV  A,C
        ORA  A
        RZ
        CALL kisusr
        JNZ  kf2
        PUSH H
        PUSH B
        LXI  D,kf2r
        PUSH D
        PUSH H
        LHLD kffn
        XTHL
        RET
kf2r:   POP  B
        POP  H
kf2:    LXI  D,DENT
        DAD  D
        DCR  C
        JMP  kf1
kffn:   .dw  0

; Отметить запись HL.
kmark:  LXI  D,E_MARK
        DAD  D
        MVI  M,B_MARK
        RET

; «/» - отмеченные снять, прочие отметить (CO 3D69).
kinv:   LXI  H,kinv1
        CALL kfiles
        JMP  krecnt
kinv1:  LXI  D,E_MARK
        DAD  D
        MOV  A,M
        CPI  B_MARK
        MVI  M,B_MARK
        RNZ
        MVI  M,' '
        RET

; «=» - отметить файлы, которые есть и на другой панели (CO 37AD).
keq:    LDA  ACTIVE
        XRI  1
        STA  DPAN
        CALL PANSET
        MVI  E,P_N
        CALL PGET
        STA  keqn
        LHLD DLIST
        SHLD keql
        LXI  H,keq1
        CALL kfiles
        JMP  krecnt
keq1:   SHLD keqr               ; запись - по списку другой панели
        LHLD keql
        LDA  keqn
        MOV  C,A
ke1:    MOV  A,C
        ORA  A
        RZ
        CALL kisusr
        JNZ  ke3
        PUSH H
        XCHG
        LHLD keqr
        CALL kname              ; Z - имена совпали
        POP  H
        JNZ  ke3
        LHLD keqr
        JMP  kmark
ke3:    LXI  D,DENT
        DAD  D
        DCR  C
        JMP  ke1
keqn:   .db  0
keql:   .dw  0
keqr:   .dw  0

; Имя и тип записей HL и DE без старших разрядов: Z - одинаковы.
kname:  MVI  B,12
kn1:    MOV  A,B
        CPI  4                  ; мимо метки
        JZ   kn2
        LDAX D
        XRA  M
        ANI  7Fh
        RNZ
kn2:    INX  H
        INX  D
        DCR  B
        JNZ  kn1
        RET

; «+» - отметить по маске (CO 22C7, 231E).
kplus:  CALL CURHIDE
        CALL oclr
        LXI  H,tmask
        CALL oputs
        CALL oinput
        ORA  A
        JZ   oclr
        CALL oparse
        CALL oclr
        LXI  H,kplus1
        CALL kfiles
        JMP  krecnt
kplus1: PUSH H                  ; «?» маски - любой знак (CO 20DC)
        LXI  D,omask
        MVI  B,12
kp1:    MOV  A,B
        CPI  4
        JZ   kp2
        LDAX D
        INX  D
        CPI  '?'
        JZ   kp2
        XRA  M
        ANI  7Fh
        JZ   kp2
        POP  H
        RET
kp2:    INX  H
        DCR  B
        JNZ  kp1
        POP  H
        JMP  kmark
tmask:  .db  '  маска - ',0

; ==== «?» - длина файла (CO 12DA) ===================================================
; « [d]ddd ddd Байт   (kkk Кб) » в строке 23 с колонки 3; клавиша - строку
; на место. Записей - наибольшее (экстент * 128 + RC) по всем экстентам.
kquest: CALL CURREC
        RZ
        CALL kisusr
        RNZ
        PUSH H
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M                ; диск
        INR  A
        STA  qfcb
        INX  H
        MOV  A,M                ; пользователь
        STA  qusr
        LXI  D,P_BLM-1
        DAD  D
        MOV  A,M
        STA  qblm
        POP  H
        LXI  D,qfcb+1
        MVI  B,8
        CALL kcpy7
        INX  H
        MVI  B,3
        CALL kcpy7
        XCHG                    ; экстент и S2 - любые
        MVI  M,'?'
        INX  H
        MVI  M,0
        INX  H
        MVI  M,'?'
        INX  H
        MVI  B,21
q0:     MVI  M,0
        INX  H
        DCR  B
        JNZ  q0
        CALL USER0
        LDA  qusr
        MOV  E,A
        MVI  C,32
        CALL BDOS
        LXI  D,qbuf
        MVI  C,26
        CALL BDOS
        LXI  H,0
        SHLD qrec
        MVI  C,17
q1:     LXI  D,qfcb
        CALL BDOS
        CPI  0FFh
        JZ   q3
        RRC                     ; запись каталога: qbuf + 32 * A
        RRC
        RRC
        MOV  E,A
        MVI  D,0
        LXI  H,qbuf+12
        DAD  D
        MOV  A,M                ; экстент
        ANI  1Fh
        MOV  C,A
        INX  H
        INX  H
        MOV  A,M                ; S2
        RRC
        RRC
        RRC
        ANI  0E0h
        ORA  C                  ; номер экстента
        ORA  A
        RAR                     ; * 128
        MOV  D,A
        MVI  A,0
        RAR
        MOV  E,A
        INX  H
        MOV  A,M                ; + RC
        ADD  E
        MOV  E,A
        MVI  A,0
        ADC  D
        MOV  D,A
        LHLD qrec
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JNC  q2
        XCHG
        SHLD qrec
q2:     MVI  C,18
        JMP  q1
q3:     LXI  D,0080h
        MVI  C,26
        CALL BDOS
        CALL USERBK
        LHLD qrec               ; байт = записей * 128
        XRA  A
        MOV  A,H
        RAR
        STA  qv+2
        MOV  A,L
        RAR
        STA  qv+1
        MVI  A,0
        RAR
        STA  qv
        LXI  H,qdg
        CALL q24
        LXI  H,qline
        MVI  M,' '
        INX  H
        LDA  qdg                ; миллионы - если есть
        CPI  '0'
        JZ   q4
        MOV  M,A
        INX  H
        LDA  qdg+1              ; и тогда без гашения нулей
        MOV  M,A
        INX  H
        LDA  qdg+2
        MOV  M,A
        INX  H
        LDA  qdg+3
        MOV  M,A
        INX  H
        JMP  q6
q4:     LXI  D,qdg+1            ; ведущие нули тысяч - пробелами (CO 1385)
        MVI  B,3
        MVI  C,0
q5:     LDAX D
        CPI  '0'
        JNZ  q5a
        INR  C
        DCR  C
        JNZ  q5a
        MVI  A,' '
        JMP  q5b
q5a:    MVI  C,1
q5b:    MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  q5
q6:     MVI  M,' '
        INX  H
        XCHG
        LXI  H,qdg+4
        MVI  B,3
        CALL ocpy3
        LXI  H,tbyte
        CALL ocpyz
        PUSH D                  ; КБ = ((записей + BLM) & ~BLM) / 8
        LHLD qrec
        LDA  qblm
        MOV  E,A
        MVI  D,0
        DAD  D
        CMA
        ANA  L
        MOV  L,A
        MVI  B,3
q7:     XRA  A
        MOV  A,H
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        DCR  B
        JNZ  q7
        SHLD qv
        XRA  A
        STA  qv+2
        LXI  H,qdg
        CALL q24
        POP  D
        LXI  H,tkb1
        CALL ocpyz
        LDA  qdg+3              ; тысяча КБ и больше - 4 знака
        CPI  '0'
        JZ   q8
        STAX D
        INX  D
        LXI  H,qdg+4
        MVI  B,3
        CALL ocpy3
        JMP  q9
q8:     LXI  H,qdg+4            ; иначе 3, нули слева - пробелами (CO 0E1B)
        MVI  B,2
q8a:    MOV  A,M
        CPI  '0'
        JNZ  q8b
        MVI  A,' '
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  q8a
q8b:    INR  B
        CALL ocpy3
q9:     LXI  H,tkb2
        CALL ocpyz
        XRA  A
        STAX D
        CALL CURHIDE
        CALL oclr
        LXI  H,qline
        CALL oputs
        CALL SC_SHOW
        CALL GETKEY
        JMP  oclr

; B байт из HL в DE; ocpyz - до 0 (0 не переносится).
ocpy3:  MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ocpy3
        RET
ocpyz:  MOV  A,M
        ORA  A
        RZ
        STAX D
        INX  H
        INX  D
        JMP  ocpyz

; qv (3 байта, младший первым) -> 7 десятичных цифр с HL.
q24:    LXI  D,qpow
        MVI  C,7
qz1:    MVI  B,'0'
qz2:    PUSH D
        PUSH H
        LXI  H,qv
        XCHG                    ; HL - степень, DE - qv
        LDAX D
        SUB  M
        STA  qt
        INX  H
        INX  D
        LDAX D
        SBB  M
        STA  qt+1
        INX  H
        INX  D
        LDAX D
        SBB  M
        STA  qt+2
        POP  H
        POP  D
        JC   qz3
        PUSH H
        LHLD qt
        SHLD qv
        LDA  qt+2
        STA  qv+2
        POP  H
        INR  B
        JMP  qz2
qz3:    MOV  M,B
        INX  H
        INX  D
        INX  D
        INX  D
        DCR  C
        JNZ  qz1
        RET
qpow:   .db  40h,42h,0Fh, 0A0h,86h,01h, 10h,27h,0, 0E8h,03h,0, 64h,0,0, 0Ah,0,0, 1,0,0
tbyte:  .db  ' Байт ',0
tkb1:   .db  '   (',0
tkb2:   .db  ' Кб) ',0
qv:     .ds  3
qt:     .ds  3
qdg:    .ds  7
qrec:   .dw  0
qusr:   .db  0
qblm:   .db  0
qline:  .ds  40
qfcb:   .ds  36
qbuf:   .ds  128

; ==== СС+6 - запись на магнитофон (CO 3ADA, 29AC, 3B51, 3B06, 3824, 2C6A) ==========
; «По типу»: BAS, COM, ASM, MON - SAVEBAS, SAVEROM, SAVEASM, SAVEMON; прочие
; и «С указанием» - меню форматов на каждый файл. Строки «P:SAVEXXX D:ИМЯ.ТИП»
; (у ROM - « 102», у BAS, ASM, MON - «"ИМЯ"» вплотную) собираются в C:FM.BAT,
; за ними - стереть FM.BAT и снова FM; запуск - как пакет меню «2».
TTOK    EQU  WBUF+2000h

ktape:  CALL ocango
        RNZ
        CALL CURHIDE
        CALL oclr
        LXI  H,ttm
        LXI  D,0301h
        CALL omenu
        CPI  1Bh
        RZ
        STA  tchoice
        XRA  A
        STA  tcnt
        LXI  H,TTOK
        SHLD tptr
        LXI  H,tfile
        CALL owalk
        LDA  tcnt
        ORA  A
        RZ
        CALL oclr
        LXI  H,tpress
        CALL oputs
        CALL SC_SHOW
        CALL GETKEY
        CPI  1Bh
        JZ   oclr
        LDA  HOME               ; буква дома FM - в строки и ФУБ пакета
        STA  tfcb
        ADI  'A'-1
        STA  tera+2
        STA  terar+4
        STA  tfm
        LHLD tptr               ; хвост пакета
        XCHG
        LXI  H,tera
        LDA  OSKIND
        CPI  2
        JNZ  kt1
        LXI  H,terar
kt1:    CALL tline
        LXI  H,tfm
        CALL tline
kt2:    MVI  A,1Ah              ; до конца записи - 1Ah
        STAX D
        INX  D
        MOV  A,E
        ANI  7Fh
        JNZ  kt2
        XCHG
        SHLD tptr
        CALL USER0              ; C:FM.BAT (как пакет меню, CO 3C07)
        LXI  H,tfcb
        CALL tfclr
        LXI  D,tfcb
        MVI  C,19
        CALL BDOS
        LXI  H,tfcb
        CALL tfclr
        LXI  D,tfcb
        MVI  C,22
        CALL BDOS
        LXI  H,TTOK
kt3:    PUSH H
        XCHG
        MVI  C,26
        CALL BDOS
        LXI  D,tfcb
        MVI  C,21
        CALL BDOS
        POP  H
        LXI  D,128
        DAD  D
        XCHG
        LHLD tptr
        MOV  A,E
        CMP  L
        JNZ  kt4
        MOV  A,D
        CMP  H
kt4:    XCHG
        JNZ  kt3
        LXI  D,tfcb
        MVI  C,16
        CALL BDOS
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        CALL USERBK
        LDA  HOME               ; с дома FM, пользователь 0
        DCR  A
        STA  RUNDRV
        XRA  A
        STA  RUNUSR
        LXI  H,tbat
        JMP  RUNCMD
tfclr:  LXI  D,12
        DAD  D
        MVI  B,24
tf1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  tf1
        RET
; Строка HL (до 0) и ВК ПС -> DE.
tline:  CALL ocpyz
tcrlf:  MVI  A,0Dh
        STAX D
        INX  D
        MVI  A,0Ah
        STAX D
        INX  D
        RET

; Один файл (HL - запись).
tfile:  LDA  tptr+1             ; ещё строка (до 40 байт) и хвост пакета не
        CPI  (WBUFEND >> 8) - 1 ; влезут до A000 (за ним кольцо блиттера) -
        JC   tf0                ; дальше не идём
        STA  oabort
        RET
tf0:    SHLD trec
        LXI  D,tname            ; «ИМЯ.ТИП» без старших разрядов
        MVI  B,8
tn1:    MOV  A,M
        ANI  7Fh
        CPI  ' '
        JZ   tn2
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  tn1
tn2:    LXI  H,tname
        MOV  A,E
        SUB  L
        STA  tnlen
        MVI  A,'.'
        STAX D
        INX  D
        LHLD trec
        LXI  B,9
        DAD  B
        MVI  B,3
        CALL kcpy7
        XRA  A
        STAX D
        LDA  tchoice
        CPI  2
        JZ   tmenu
        LHLD trec               ; «По типу» (CO 3B51)
        LXI  D,9
        DAD  D
        XCHG
        LXI  H,ttypes
        MVI  C,4
tt1:    PUSH H
        PUSH D
        MVI  B,3
tt2:    LDAX D
        ANI  7Fh
        CMP  M
        JNZ  tt3
        INX  H
        INX  D
        DCR  B
        JNZ  tt2
        POP  D
        POP  H
        LXI  D,12               ; суффикс - через 12 байт (COM -> ROM)
        DAD  D
        JMP  tgo
tt3:    POP  D
        POP  H
        INX  H
        INX  H
        INX  H
        DCR  C
        JNZ  tt1
tmenu:  CALL oclr               ; меню форматов (CO 3B06)
        LXI  H,thead+5          ; «Файл ИМЯ.ТИП», до 13 знаков пробелами
        LXI  D,tname
        MVI  B,13
tm1:    LDAX D
        ORA  A
        JZ   tm2
        MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  tm1
        JMP  tm3
tm2:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  tm2
tm3:    LXI  H,thead
        LXI  D,0601h
        CALL omenu
        CPI  1Bh
        RZ                      ; АР2 - этот файл мимо
        DCR  A
        ADD  A
        ADD  A
        MOV  E,A
        MVI  D,0
        LXI  H,tsuf
        DAD  D
tgo:    SHLD tsfx               ; суффикс программы
        LXI  D,tpfcb+5
        MVI  B,3
        CALL ocpy3
        LXI  H,tpfcb
        CALL FFIND
        JNC  tg1
        LXI  H,tpfcb+1
        MVI  A,' '
        JMP  NOTFND
tg1:    LHLD tptr               ; «P:SAVEXXX D:ИМЯ.ТИП»
        XCHG
        LDA  FDRV
        ADI  'A'
        STAX D
        INX  D
        MVI  A,':'
        STAX D
        INX  D
        LXI  H,tpfcb+1
        MVI  B,7
        CALL ocpy3
        MVI  A,' '
        STAX D
        INX  D
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M
        ADI  'A'
        STAX D
        INX  D
        MVI  A,':'
        STAX D
        INX  D
        LXI  H,tname
        CALL ocpyz
        LHLD tsfx
        MOV  A,M
        CPI  'D'
        JZ   tg3
        CPI  'R'
        JNZ  tg2
        LXI  H,t102             ; ROM - адрес « 102»
        CALL ocpyz
        JMP  tg3
tg2:    MVI  A,'"'              ; прочие - «"ИМЯ"»
        STAX D
        INX  D
        LXI  H,tname
        LDA  tnlen
        MOV  B,A
        ORA  A
        CNZ  ocpy3
        MVI  A,'"'
        STAX D
        INX  D
tg3:    CALL tcrlf
        XCHG
        SHLD tptr
        LXI  H,tcnt
        INR  M
        RET

ttm:    .db  0,'По типу',0,'С указанием',0
thead:  .db  'Файл              ',0
        .db  'DOS',0,'ROM',0,'BAS',0,'ASM',0,'MON',0
tsuf:   .db  'DOS',0,'ROM',0,'BAS',0,'ASM',0,'MON',0
ttypes: .db  'BASCOMASMMON'
        .db  'BASROMASMMON'
t102:   .db  ' 102',0
tpress: .db  ' Для записи нажмите любую клавишу',0
tera:   .db  'E C:FM.BAT',0
terar:  .db  'ERA C:FM.BAT',0
tfm:    .db  'C:FM',0
tbat:   .db  '<FM.BAT',0
tfcb:   .db  3,'FM      BAT'
        .ds  24
tpfcb:  .db  0,'SAVE    COM'
        .ds  24
tchoice:.db  0
tcnt:   .db  0
tptr:   .dw  0
trec:   .dw  0
tsfx:   .dw  0
tnlen:  .db  0
tname:  .ds  14

        END
