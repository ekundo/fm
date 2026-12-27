; СС+6 при НЖМД: поиск файла по каталогам всех дискет НЖМД (как HDIR). Своё у
; FM, у CO на СС+6 запись на магнитофон - она остаётся, когда НЖМД нет.
; Подключается в ovhdd.asm.
;
; Маска - как у «+» (oparse): без точки - любой тип, «*» - «?» до конца.
; Смотрятся нулевые экстенты всех пользователей (0..15) дискет 1..последняя
; (дисковод, дискета 0, - мимо). Находка - 16 байт в FBUF: дискета (2),
; пользователь (1), имя и тип без старших разрядов (11), запас (2). Больше
; FMAX - поиск кончается, в строке 23 об этом сказано. АР2 во время поиска
; - стоп, найденное показывается.
;
; Находки - в поле активной панели, как список СС+7 (из команд -
; «9», новый поиск, и «0»): номер дискеты, «ИМЯ     .ТИП», метка дискеты (20 знаков, длиннее -
; «...»). ВК - дискету на диск панели (с C: или D: панель сперва уходит на
; A:), пользователь - как у файла, курсор - на файл. АР2 - назад как было.

        INCLUDE ovmask.inc

hfind:  MVI  E,0
        CALL OS_HDG
        JNC  hfi0
        CALL oclr               ; НЖМД нет
        LXI  H,tnohd
        JMP  oputs
tnohd:  .db  ' НЖМД не обнаружен',0
hfi0:   XCHG
        SHLD hmax
        CALL hgmax
        LHLD hmax
        SHLD hfmax
        CALL CURHIDE
        CALL oclr
        LXI  H,tfind
        CALL oputs
        CALL oinput
        ORA  A
        JZ   oclr
        CALL oparse
        LXI  H,omask            ; строчные латинские - прописными
        MVI  B,11
hfu:    MOV  A,M
        CPI  'a'
        JC   hfu1
        CPI  'z'+1
        JNC  hfu1
        SUI  20h
        MOV  M,A
hfu1:   INX  H
        DCR  B
        JNZ  hfu
        LXI  H,0
        SHLD hfn
        SHLD hfd
        DCX  H
        SHLD hlabn
        LXI  H,FBUF
        SHLD hfp
        XRA  A
        STA  hftr
        STA  hfab
        LXI  H,1
        SHLD hno
        XRA  A
        STA  hpfl

hf1:    XCHG                    ; дальше последней - всё
        LHLD hfmax
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JC   hf9
        CALL hprog
        CALL OS_KEY
        CPI  1Bh
        JZ   hf8a
        CALL hrddir
        JNZ  hf8                ; не читается - дальше
        XRA  A
        STA  hfany
        LXI  H,DIRBUF
        MVI  C,128
hf2:    MOV  A,M                ; E5 E5 - конец каталога, как в списке
        CPI  0E5h               ; дискет (hcount) и панели (DIRLOAD)
        JNZ  hf2a
        INX  H
        CMP  M
        DCX  H
        JZ   hf7
hf2a:   CPI  16
        JNC  hf6
        INX  H                  ; имя с пробела или знака меньше - не файл
        MOV  A,M                ; (у 0001_Boot записи из нулей)
        DCX  H
        ANI  7Fh
        CPI  21h
        JC   hf6
        PUSH H
        PUSH B
        LXI  D,12               ; нулевой экстент: 12 (5 разрядов) и 14 - 0
        DAD  D
        MOV  A,M
        ANI  1Fh
        INX  H
        INX  H
        ORA  M
        JNZ  hf5
        POP  B
        POP  H
        PUSH H
        PUSH B
        CALL hmatch
        JNZ  hf5
        LHLD hfn                ; места нет - конец
        LXI  D,-FMAX
        DAD  D
        JC   hf4
        POP  B
        POP  H
        PUSH H
        PUSH B
        XCHG                    ; DE - запись каталога
        LHLD hfp
        LDA  hno
        MOV  M,A
        INX  H
        LDA  hno+1
        MOV  M,A
        INX  H
        LDAX D                  ; пользователь
        MOV  M,A
        INX  H
        INX  D
        MVI  B,11
hf3:    LDAX D
        ANI  7Fh
        MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  hf3
        MVI  M,0                ; байт 14 - отметка
        INX  H
        INX  H
        SHLD hfp
        LHLD hfn
        INX  H
        SHLD hfn
        MVI  A,1
        STA  hfany
hf5:    POP  B
        POP  H
hf6:    LXI  D,32
        DAD  D
        DCR  C
        JNZ  hf2
        JMP  hf7
hf4:    POP  B
        POP  H
        MVI  A,1
        STA  hftr
hf7:    LDA  hfany              ; дискета с находками - в счёт
        ORA  A
        JZ   hf7a
        LHLD hfd
        INX  H
        SHLD hfd
hf7a:   LDA  hftr
        ORA  A
        JNZ  hf9
hf8:    LHLD hno
        INX  H
        SHLD hno
        JMP  hf1
hf8a:   MVI  A,1                ; АР2
        STA  hfab
hf9:    LHLD hfn
        MOV  A,H
        ORA  L
        JNZ  hfa
        CALL oclr
        LDA  hfab               ; прервали - молча
        ORA  A
        RNZ
        LXI  H,omask
        MVI  A,'.'
        JMP  NOTFND
hfa:    MVI  A,1
        STA  hmode
        DCX  H
        SHLD hmax
        LDA  ACTIVE
        STA  DPAN
        CALL PCOL0
        CALL hmsg
        LXI  H,0
        MVI  A,1
        CALL hpage
        CALL hbar
        JMP  hloop

; Имя записи каталога HL - под маску? Z - да; HL цел.
hmatch: PUSH H
        INX  H
        LXI  D,omask
        MVI  B,11
hxm1:   LDAX D
        CPI  '?'
        JZ   hxm2
        MOV  C,A
        MOV  A,M
        ANI  7Fh
        CMP  C
        JNZ  hxm3
hxm2:   INX  H
        INX  D
        DCR  B
        JNZ  hxm1
hxm3:   POP  H
        RET

; Строка 23 во время поиска: « Поиск 0012 из 0150 АР2 - стоп», градусник
; справа (ovprog.inc). Текст - один раз (hpfl), потом - номер и
; новые клетки: перепечатанный текст мигает, когда луч застаёт его.
hprog:  LHLD hno
        LXI  D,hpno
        CALL hhex4
        LDA  hpfl
        ORA  A
        JNZ  hfpg1
        INR  A
        STA  hpfl
        LHLD hfmax
        LXI  D,hpmax
        CALL hhex4
        MVI  A,3
        STA  ocx
        LXI  H,tprog
        CALL oputs
        LXI  H,hpno
        CALL oputs
        LXI  H,tpof
        CALL oputs
        LXI  H,tstop
        CALL oputs
        LDA  ocx
        CALL oclrf
        CALL pbinit
        JMP  hfpg2
hfpg1:  MVI  A,10
        STA  ocx
        LXI  H,hpno
        CALL oputs
hfpg2:  LHLD hfmax              ; сделано - дискет до этой
        XCHG
        LHLD hno
        DCX  H
        JMP  pbset

; Строка 23 после поиска: сколько нашлось.
hmsg:   LXI  D,hmbuf
        LXI  H,tfm1
        CALL hcpz
        LHLD hfn
        CALL hdecz
        LXI  H,tfm2
        CALL hcpz
        LHLD hfd
        CALL hdecz
        LXI  H,tfm3
        CALL hcpz
        LDA  hftr
        ORA  A
        JZ   hms1
        LXI  H,tfm4
        CALL hcpz
hms1:   XRA  A
        STAX D
        CALL oclr
        LXI  H,hmbuf
        JMP  oputs
hcpz:   MOV  A,M
        ORA  A
        RZ
        STAX D
        INX  H
        INX  D
        JMP  hcpz
hdecz:  PUSH D                  ; HL десятично без ведущих пробелов -> DE
        LXI  D,hdtmp
        CALL hdec3
        POP  D
        LXI  H,hdtmp
        MVI  B,3
hdz1:   MOV  A,M
        INX  H
        CPI  ' '
        JZ   hdz2
        STAX D
        INX  D
hdz2:   DCR  B
        JNZ  hdz1
        RET

; Клавиши находок: СТР - отметить, «+» - все, «-» - ни одной, «5» - копия, «8» -
; удалить отмеченные (нет - под курсором): накладка M_HIT.
hfkey:  CPI  1Fh
        JZ   hfmrk
        CPI  '+'
        MVI  C,1
        JZ   hfall
        CPI  '-'
        MVI  C,0
        JZ   hfall
        CPI  '5'
        MVI  B,0
        JZ   hfact
        CPI  '8'
        MVI  B,1
        JNZ  hlk1
; Место списка - в HITST и обратно: после M_HIT ядро читает эту накладку заново.
hfact:  PUSH B
        LXI  H,hdisk            ; hdisk, hmax, hbase, hcur
        LXI  D,HITST
        MVI  B,6
        CALL hcpyb
        LXI  H,hfn              ; hfn, hfd, hftr
        MVI  B,5
        CALL hcpyb
        LDA  hrel
        STAX D
        POP  B
        MVI  A,M_HIT
        CALL OVLCALL
        LXI  H,HITST
        LXI  D,hdisk
        MVI  B,6
        CALL hcpyb
        LXI  D,hfn
        MVI  B,5
        CALL hcpyb
        MOV  A,M
        STA  hrel
        MVI  A,1
        STA  hmode
        LHLD hfn                ; все удалены - список закрыть
        MOV  A,H
        ORA  L
        JZ   hquit
        CALL hbar
hfrdr:  LHLD hbase
        LDA  hcur
        CALL hpage
        JMP  hloop
hfall:  LHLD hfn
        XCHG
        LXI  H,FBUF+14
hfa1:   MOV  M,C
        PUSH D
        LXI  D,16
        DAD  D
        POP  D
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  hfa1
        JMP  hfrdr
hfmrk:  CALL hcurno
        CALL hfrec
        LXI  D,14
        DAD  D
        MOV  A,M
        XRI  1
        MOV  M,A
        LDA  hcur
        DCR  A
        STA  hrow
        CALL hmkrow
        CALL hhi
        JMP  hdn

; HL - номер находки: HL -> она в FBUF.
hfrec:  DAD  H
        DAD  H
        DAD  H
        DAD  H
        LXI  D,FBUF
        DAD  D
        RET

; Строка находки hno в DE (уже пробелы): дискета, имя, тип, метка.
hfrow:  PUSH D
        LHLD hno
        CALL hfrec
        POP  D
        PUSH H
        MOV  A,M
        INX  H
        MOV  H,M
        MOV  L,A
        CALL hhex4
        INX  D
        POP  H
        PUSH H
        INX  H
        INX  H
        INX  H
        MVI  B,8
        CALL hcpyb
        INX  H                  ; между именем и типом - пробел, как в панелях, или отметка
        INX  H
        INX  H
        MOV  A,M
        DCX  H
        DCX  H
        DCX  H
        ORA  A
        MVI  A,' '
        JZ   hfw1
        MVI  A,B_MARK
hfw1:   STAX D
        INX  D
        MVI  B,3
        CALL hcpyb
        INX  D
        POP  H
        MOV  A,M
        INX  H
        MOV  H,M
        MOV  L,A
        PUSH D                  ; строка
        XCHG                    ; метка - та же, что у прошлой строки?
        LHLD hlabn
        MOV  A,L
        CMP  E
        JNZ  hfr1
        MOV  A,H
        CMP  D
        JZ   hfr3
hfr1:   XCHG
        SHLD hlabn
        CALL HDGLAB
        STA  hlabl
        LXI  H,HDBUF+4
        LXI  D,hlabt
        MVI  B,20
        CALL hcpyb
hfr3:   POP  D
        LDA  hlabl
        ORA  A
        RZ
        MOV  C,A
        LXI  H,hlabt
        MVI  B,20
        CALL hcpyb
        MOV  A,C
        CPI  21
        RC
        DCX  D
        DCX  D
        DCX  D
        MVI  A,'.'
        STAX D
        INX  D
        STAX D
        INX  D
        STAX D
        RET
hcpyb:  MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  hcpyb
        RET

; ВК на находке: дискету - на диск активной панели, курсор - на файл.
hfsel:  CALL hcurno
        CALL hfrec
        SHLD hfr
        LDA  ACTIVE
        CALL PANPTR             ; HL - P_DRV
        MOV  A,M
        CPI  2
        JC   hfs1
        LDA  DRVAB              ; C:/D: - на A:, если A: есть
        CPI  'Y'
        JNZ  hloop
        MVI  M,0
        XRA  A
hfs1:   STA  hdisk
        LHLD hfr                ; пользователь - как у файла
        INX  H
        INX  H
        MOV  B,M
        LDA  ACTIVE
        CALL PANPTR
        INX  H
        MOV  M,B
        LHLD hfr
        MOV  A,M
        INX  H
        MOV  H,M
        MOV  L,A
        CALL hset
        CALL DRAWCMD            ; диск панели мог смениться (C: -> A:): «A>»
        LDA  ACTIVE             ; соседняя на том же диске - тоже заново
        XRI  1
        PUSH PSW
        CALL PANPTR
        LDA  hdisk
        CMP  M
        JNZ  hfs1a
        POP  PSW
        PUSH PSW
        CALL DIRLOAD
        POP  PSW
        PUSH PSW
        CALL DRAWPAN
hfs1a:  POP  PSW
        LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        MVI  E,P_N
        CALL PGET
        ORA  A
        RZ
        MOV  B,A
        MVI  C,0
hfs2:   PUSH B
        MOV  A,C
        LHLD DLIST
        CALL DLADR
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  D                  ; DE - запись списка
        ORA  A
        JNZ  hfs3               ; строка пользователя
        LHLD hfr
        INX  H
        INX  H
        INX  H
        MVI  B,8
        CALL hcmp
        JNZ  hfs3
        INX  D                  ; метка
        MVI  B,3
        CALL hcmp
        JNZ  hfs3
        POP  B
        MOV  A,C
        INR  A
        CALL SETCUR
        JMP  SC_SHOW
hfs3:   POP  B
        INR  C
        DCR  B
        JNZ  hfs2
        RET
hcmp:   LDAX D
        ANI  7Fh
        CMP  M
        RNZ
        INX  D
        INX  H
        DCR  B
        JNZ  hcmp
        RET

tfind:  .db  ' Найти на НЖМД - ',0
tprog:  .db  ' Поиск ',0
hpno:   .db  '0000',0
tpof:   .db  ' из '
hpmax:  .db  '0000',0
tstop:  .db  ' АР2 - стоп',0
hpfl:   .db  0
tfm1:   .db  ' Найдено ',0
tfm2:   .db  ' файл(ов) на ',0
tfm3:   .db  ' дискете(ах)',0
tfm4:   .db  ', список неполный',0
hmbuf:  .ds  80
hdtmp:  .ds  3
hfmax:  .dw  0
hfn:    .dw  0
hfd:    .dw  0
hftr:   .db  0                  ; hfn, hfd, hftr - подряд (hfact)
hfp:    .dw  0
hfr:    .dw  0
hfab:   .db  0
hfany:  .db  0
hlabn:  .dw  0
hlabl:  .db  0
hlabt:  .ds  20
