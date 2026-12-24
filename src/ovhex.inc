; Hex-правка (своё у FM): F5 в правке «4» - сюда, F5 здесь - назад в правку
; на то же место (HXA+1: байт от начала файла, 3 байта), АР2 - к панелям.
; Окно - hex просмотра на всю ширину (16 байт в строке); курсор - тетрада
; в hex или знак справа (ТАБ - другая сторона). Только замена байтов:
; длина файла та же. Правленые записи (по 128 байт) - в хранилище DSTO
; (за куском CBUF, место таблицы строк текста: в hex она не нужна), кусок
; при чтении их накрывает (dpatch). F2 - записи на место (ф. 34), только
; правленые.

DSTO    EQU  WBUF+400h          ; запись: номер (2 байта), 128 байт
DREC    EQU  130
DMAX    EQU  (ESCR-DSTO)/DREC     ; до модуля сдвига строк (M_ESCR)

xinit:  MVI  A,1
        STA  vhex
        LXI  H,thxn
        CALL vttl
        LHLD HXA+1              ; место: запись = место >> 7, байт = место & 7Fh
        MOV  A,L
        ANI  7Fh
        STA  vxb
        MOV  A,L
        RAL
        MOV  A,H
        RAL
        MOV  L,A
        LDA  HXA+3
        RAL
        MOV  H,A
        XCHG                    ; за концом - последняя запись
        LHLD vsize
        XCHG
        CALL vcmp16
        JC   xi1
        XCHG
        MOV  A,H
        ORA  L
        JZ   xi0
        DCX  H
xi0:    XRA  A
        STA  vxb
xi1:    SHLD vxr
        LDA  vxb                ; строка курсора - пятой сверху, если можно
        CALL halign
        MVI  C,4
xi2:    PUSH B
        CALL hup
        POP  B
        DCR  C
        JNZ  xi2
        RET

; ---- клавиши ----------------------------------------------------------------
xkeys:  PUSH PSW
        LDA  xmsgf              ; сообщение - до следующей клавиши
        ORA  A
        CNZ  xmclr
        POP  PSW
        CPI  0FEh
        JZ   xclick
        CPI  00h
        JZ   xpgu
        CPI  03h
        JZ   xpgd
        CPI  01h
        JZ   xsave
        CPI  19h
        JZ   xup
        CPI  1Ah
        JZ   xdn
        CPI  18h
        JZ   xrt
        CPI  08h
        JZ   xlf
        CPI  7Fh
        JZ   xlf
        CPI  09h
        JZ   xtab
        CPI  0Ch
        JZ   xhome
        CPI  1Fh
        JZ   haddr
        CPI  0Ah
        JZ   kfind
        CPI  0Dh
        JZ   knext
        CPI  1Bh
        JZ   xesc
        CPI  20h
        RC
; Знак: в hex - цифра в тетраду курсора, в знаках - байт как есть.
xtype:  MOV  B,A
        LDA  vxs
        ORA  A
        MOV  A,B
        JNZ  xt5
        SUI  '0'
        CPI  10
        JC   xt1
        MOV  A,B
        ANI  0DFh
        SUI  'A'
        CPI  6
        RNC
        ADI  10
xt1:    MOV  C,A
        PUSH B
        CALL xget
        POP  B
        MOV  B,A
        LDA  vxn
        ORA  A
        JNZ  xt2
        MOV  A,C                ; старшая
        RLC
        RLC
        RLC
        RLC
        MOV  C,A
        MOV  A,B
        ANI  0Fh
        ORA  C
        JMP  xt3
xt2:    MOV  A,B                ; младшая
        ANI  0F0h
        ORA  C
xt3:    CALL xset
        RC
        CALL xbeg
        LDA  vxn
        XRI  1
        STA  vxn
        JNZ  xmovb              ; к младшей - тот же байт
        MVI  C,1
        CALL xadd
        JNC  xmovb
        MVI  A,1                ; конец файла - остаёмся на младшей
        STA  vxn
        JMP  xmovb
xt5:    CALL xset
        RC
        CALL xbeg
        MVI  C,1
        CALL xadd
        JMP  xmovb

; ---- курсор -----------------------------------------------------------------
; ←→: в hex - по тетрадам, в знаках - по байтам; ↑↓ - по строке.
xrt:    CALL xbeg
        LDA  vxs
        ORA  A
        JNZ  xrt1
        LDA  vxn
        XRI  1
        STA  vxn
        JNZ  xmove
        MVI  C,1
        CALL xadd
        JNC  xmove
        MVI  A,1
        STA  vxn
        JMP  xmove
xrt1:   MVI  C,1
        CALL xadd
        JMP  xmove
xlf:    CALL xbeg
        LDA  vxs
        ORA  A
        JNZ  xlf1
        LDA  vxn
        XRI  1
        STA  vxn
        JZ   xmove
        MVI  C,1
        CALL xsub
        JNC  xmove
        XRA  A
        STA  vxn
        JMP  xmove
xlf1:   MVI  C,1
        CALL xsub
        JMP  xmove
xdn:    CALL xbeg
        MVI  C,16
        CALL xadd
        JMP  xmove
xup:    CALL xbeg
        MVI  C,16
        CALL xsub
        JMP  xmove
xtab:   CALL xbeg
        LDA  vxs
        XRI  1
        STA  vxs
        XRA  A
        STA  vxn
        JMP  xmove
xhome:  CALL xbeg               ; не hwide: окно и так в начале - он не рисует
        LXI  H,0
        SHLD vxr
        XRA  A
        STA  vxb
        STA  vxn
        JMP  xmove
; F1, F4 - курсор и окно на экран.
xpgd:   MVI  C,VROWS-1
xpd1:   PUSH B
        MVI  C,16
        CALL xadd
        POP  B
        JC   xpd2
        DCR  C
        JNZ  xpd1
xpd2:   MVI  C,VROWS-1
xpd3:   PUSH B
        CALL hdn
        POP  B
        DCR  C
        JNZ  xpd3
        JMP  xpgx
xpgu:   MVI  C,VROWS-1
xpu1:   PUSH B
        MVI  C,16
        CALL xsub
        POP  B
        JC   xpu2
        DCR  C
        JNZ  xpu1
xpu2:   MVI  C,VROWS-1
xpu3:   PUSH B
        CALL hup
        POP  B
        DCR  C
        JNZ  xpu3
xpgx:   CALL xrowc
        JC   xfull
        JMP  vdraw
; Щелчок левой по байту: курсор - на него (в hex - на тетраду под указателем).
xclick: LXI  H,MSHIT
        MOV  A,M
        ORA  A
        MVI  A,0FEh             ; «Ч» с клавиатуры
        JZ   xtype
        MVI  M,0
        LHLD MSCELL             ; L - колонка, H - строка
        MOV  A,H
        SUI  VROW0
        CPI  VROWS
        RNC
        MOV  B,A
        MOV  A,L
        CPI  64
        JC   xc1
        SUI  64                 ; знаки: колонка 64 + i
        CPI  16
        RNC
        MOV  C,A
        LXI  D,0100h
        JMP  xc3
xc1:    SUI  10                 ; hex: колонка 10 + 3i, с 8-го - на одну правее
        RC
        CPI  25
        JC   xc2
        DCR  A
xc2:    MVI  C,0
xc2a:   CPI  3
        JC   xc2b
        SUI  3
        INR  C
        JMP  xc2a
xc2b:   LXI  D,0
        ORA  A
        JZ   xc2c
        INR  E                  ; вторая цифра и пробел за ней - младшая
xc2c:   MOV  A,C
        CPI  16
        RNC
xc3:    PUSH D                  ; D - сторона, E - тетрада
        LHLD vhr                ; место = верх + 16 * строка + i
        LDA  vhb
xc4:    DCR  B
        JM   xc5
        ADI  16
        CPI  128
        JC   xc4
        SUI  128
        INX  H
        JMP  xc4
xc5:    ADD  C
        CPI  128
        JC   xc6
        SUI  128
        INX  H
xc6:    MOV  B,A
        XCHG
        LHLD vsize
        XCHG
        CALL vcmp16
        POP  D
        RNC                     ; за концом файла
        PUSH H
        PUSH B
        PUSH D
        CALL xbeg
        POP  D
        POP  B
        POP  H
        SHLD vxr
        MOV  A,B
        STA  vxb
        MOV  A,D
        STA  vxs
        MOV  A,E
        STA  vxn
        JMP  xmove
; Найденное поиском, место «Адреса» (HL - запись, A - байт) - и курсор.
xseta:  PUSH PSW
        LDA  vedf
        ORA  A
        JZ   xsa1
        SHLD vxr
        POP  PSW
        STA  vxb
        PUSH PSW
        XRA  A
        STA  vxn
xsa1:   POP  PSW
        RET

; Курсор на C байт вперёд / назад. CY - нельзя (конец, начало): курсор прежний.
xadd:   LHLD vxr
        LDA  vxb
        ADD  C
        CPI  128
        JC   xa1
        SUI  128
        INX  H
xa1:    PUSH PSW
        XCHG
        LHLD vsize
        XCHG
        CALL vcmp16
        JNC  xa9
        POP  PSW
        STA  vxb
        SHLD vxr
        ORA  A
        RET
xa9:    POP  PSW
        STC
        RET
xsub:   LHLD vxr
        LDA  vxb
        SUB  C
        JNC  xs1
        ADI  128
        MOV  B,A
        MOV  A,H
        ORA  L
        STC
        RZ
        DCX  H
        MOV  A,B
xs1:    STA  vxb
        SHLD vxr
        ORA  A
        RET

; ---- вывод ------------------------------------------------------------------
; До хода: строка курсора в окне - в xod (вне окна - FFh).
xbeg:   LHLD vxr                ; место курсора - для xmove
        SHLD xor
        LHLD vxb                ; vxb, vxn
        SHLD xob
        LDA  vxs
        STA  xos
        CALL xrowc
        JNC  xb1
        MVI  A,0FFh
xb1:    STA  xod
        RET
; A - строка курсора в окне (0..VROWS-1); CY - вне окна, HL - разность строк.
xrowc:  LHLD vxr
        LDA  vxb
        CALL xrown
        PUSH H
        LHLD vhr
        LDA  vhb
        CALL xrown
        XCHG
        POP  H
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        RC
        ORA  A
        STC
        RNZ
        MOV  A,L
        CPI  VROWS
        CMC
        RET
; Строка файла места HL:A - HL * 8 + A / 16.
xrown:  DAD  H
        DAD  H
        DAD  H
        RRC
        RRC
        RRC
        RRC
        ANI  07h
        ADD  L
        MOV  L,A
        MOV  A,H
        ACI  0
        MOV  H,A
        RET
; После хода: курсор в окне - строки прежняя и новая, иначе - окно заново
; (курсор выше - его строка вверху, ниже - внизу).
xupd:   CALL xrowc
        JC   xfull
        PUSH PSW
        LDA  xod
        CPI  0FFh
        JZ   xu1
        MOV  B,A
        POP  PSW
        PUSH PSW
        CMP  B
        MOV  A,B
        CNZ  xrow
xu1:    POP  PSW
        CALL xrow
        CALL xmark
        JMP  hhdr
xfull:  MOV  A,H                ; на строку ниже окна - сдвиг вверх
        ORA  A
        JNZ  xfu
        MOV  A,L
        CPI  VROWS
        JNZ  xfo
        CALL hdn
        MVI  A,1
        CALL vscrl
        LDA  xod                ; прежняя строка курсора (уже выше на одну)
        DCR  A
        CP   xrow
        MVI  A,VROWS-1
        JMP  xu1+1
xfu:    MOV  A,H                ; на строку выше - сдвиг вниз
        ANA  L
        INR  A
        JNZ  xfo
        CALL hup
        MVI  A,2
        CALL vscrl
        LDA  xod
        CPI  VROWS-1
        INR  A
        CC   xrow
        XRA  A
        JMP  xu1+1
xfo:    MOV  A,H
        ORA  A
        PUSH PSW
        LHLD vxr
        LDA  vxb
        CALL halign
        POP  PSW
        JM   vdraw
        MVI  C,VROWS-1
xf1:    PUSH B
        CALL hup
        POP  B
        DCR  C
        JNZ  xf1
        JMP  vdraw
; Ход, прежнее и новое место в окне: только клетки - прежняя (обычной) и
; новая (негативом). Строка целиком не успевает за кадр и мигает под лучом.
; После правки (xmovb) прежний байт - заново весь: обе тетрады и знак.
xmovb:  MVI  A,1
        STA  xedt
xmove:  CALL xrowc
        JC   xmv9
        LDA  xod
        INR  A
        JNZ  xmv0
xmv9:   XRA  A
        STA  xedt
        JMP  xupd
xmv0:   LHLD vxr                ; новое место - в стек, прежнее - на время
        PUSH H
        LHLD vxb
        PUSH H
        LDA  vxs
        PUSH PSW
        LHLD xor
        SHLD vxr
        LHLD xob
        SHLD vxb
        LDA  xos
        STA  vxs
        LDA  xedt
        ORA  A
        JZ   xmv1
        XRA  A                  ; после правки: тетрады и знак
        STA  xedt
        STA  vxs
        STA  vxn
        MVI  A,R_NORM
        CALL xmk
        MVI  A,1
        STA  vxn
        MVI  A,R_NORM
        CALL xmk
        MVI  A,1
        STA  vxs
xmv1:   MVI  A,R_NORM
        CALL xmk
        POP  PSW
        STA  vxs
        POP  H
        SHLD vxb
        POP  H
        SHLD vxr
        CALL xmark
        JMP  hhdr
; Строка A окна - заново.
xrow:   MOV  C,A
        ADI  VROW0
        STA  vrow
        LHLD vhr
        LDA  vhb
xr1:    DCR  C
        JM   xr2
        ADI  16
        CPI  128
        JC   xr1
        SUI  128
        INX  H
        JMP  xr1
xr2:    CALL vsetp
        JMP  hrow
; Курсор - негативом: тетрада в hex или знак; указатель мыши его не прячет
; (PNOC).
xmark:  MVI  A,R_CURS
xmk:    STA  xmrol              ; A - роль
        LHLD vsize
        XCHG
        LHLD vxr
        CALL vcmp16
        RNC                     ; пустой файл
        CALL xrowc
        RC
        ADI  VROW0
        STA  xmrow
        CALL xget
        MOV  B,A
        LDA  vxb
        ANI  0Fh
        MOV  C,A                ; i
        LDA  vxs
        ORA  A
        JZ   xm1
        MOV  A,B                ; знаки: колонка 64 + i
        CPI  20h
        JC   xm0
        CPI  7Fh
        JNZ  xm0a
xm0:    MVI  A,'.'
xm0a:   STA  xmch
        MOV  A,C
        ADI  64
        JMP  xm3
xm1:    LDA  vxn                ; hex: колонка 10 + 3i (с 8-го +1) + тетрада
        ORA  A
        MOV  A,B
        JNZ  xm2
        RRC
        RRC
        RRC
        RRC
xm2:    CALL hxd
        STA  xmch
        MOV  A,C
        ADD  A
        ADD  C
        ADI  10
        MOV  E,A
        MOV  A,C
        CPI  8
        CMC
        MOV  A,E
        ACI  0
        LXI  H,vxn
        ADD  M
xm3:    MOV  E,A
        LDA  xmrow
        MOV  D,A
        XCHG
        SHLD PNOC
        XCHG
        LXI  H,xmch
        LDA  xmrol
        JMP  SC_PUTS
xmch:   .db  0,0
xmrow:  .db  0
xmrol:  .db  0

; ---- байты ------------------------------------------------------------------
; Байт под курсором.
xget:   LHLD vxr
        LDA  vxb
        CALL vsetp
        JMP  vgetc
; Байт под курсором - A: в хранилище (запись - туда, если её там нет) и в
; кусок. CY - нет (за концом файла; хранилище полно - сказано).
xset:   STA  xval
        LHLD vsize
        XCHG
        LHLD vxr
        CALL vcmp16
        CMC
        RC
        CALL dfind
        JNC  xs2
        LDA  vdn
        CPI  DMAX
        JNC  xsful
        CALL dptr
        PUSH H
        XCHG
        LHLD vxr
        MOV  A,L
        STAX D
        INX  D
        MOV  A,H
        STAX D
        INX  D
        PUSH D
        XRA  A
        CALL vsetp
        LHLD vptr
        POP  D
        MVI  B,128
xsc:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  xsc
        LXI  H,vdn
        INR  M
        POP  H
        INX  H
        INX  H
xs2:    LDA  vxb
        MOV  E,A
        MVI  D,0
        DAD  D
        LDA  xval
        MOV  M,A
        LHLD vxr
        LDA  vxb
        CALL vsetp
        LHLD vptr
        LDA  xval
        MOV  M,A
        ORA  A
        RET
xsful:  LXI  H,tmany
        CALL xmsg
        STC
        RET
; HL - DSTO + A * DREC.
dptr:   MOV  L,A
        MVI  H,0
        DAD  H
        MOV  D,H
        MOV  E,L
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        DAD  D
        LXI  D,DSTO
        DAD  D
        RET
; Запись HL в хранилище: HL - её байты (NC); CY - нет.
dfind:  XCHG
        LXI  H,DSTO
        LDA  vdn
        MOV  B,A
df1:    DCR  B
        JM   df9
        MOV  A,M
        CMP  E
        JNZ  df2
        INX  H
        MOV  A,M
        DCX  H
        CMP  D
        JNZ  df2
        INX  H
        INX  H
        RET
df2:    PUSH D
        LXI  D,DREC
        DAD  D
        POP  D
        JMP  df1
df9:    STC
        RET
; Кусок прочитан: правленые записи - поверх (vload).
dpatch: LDA  vdn
        ORA  A
        RZ
        MOV  B,A
        LXI  H,DSTO
dp1:    PUSH B
        PUSH H
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        PUSH H
        LHLD vcbase
        XCHG
        MOV  A,L                ; запись - vcbase: 0..7 - в куске
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        POP  D
        JNZ  dp2
        MOV  A,L
        CPI  8
        JNC  dp2
        RRC                     ; CBUF + 128 * A
        MOV  H,A
        ANI  80h
        MOV  L,A
        MOV  A,H
        ANI  7Fh
        MOV  H,A
        LXI  B,CBUF
        DAD  B
        MVI  C,128
dp3:    LDAX D
        MOV  M,A
        INX  D
        INX  H
        DCR  C
        JNZ  dp3
dp2:    POP  H
        LXI  D,DREC
        DAD  D
        POP  B
        DCR  B
        JNZ  dp1
        RET

; ---- запись, выход ----------------------------------------------------------
; F2: правленые записи - на место. Дискета защищена - не писать (ovwp.inc).
; Потом файл - закрыть и открыть: ОС читает каталог, её буфер сектора
; уходит на диск.
xsave:  LDA  vdn
        ORA  A
        RZ
        LDA  vfcb
        DCR  A
        CALL owpchk
        LXI  H,twprot
        JNZ  xmsg
        LXI  H,tsav
        CALL xmsg
        CALL SC_SHOW
        LXI  H,DSTO
        LDA  vdn
        MOV  B,A
xw1:    PUSH B
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        XCHG
        SHLD vfcb+33
        XRA  A
        STA  vfcb+35
        LXI  H,DREC-2
        DAD  D
        PUSH H
        MVI  C,26
        CALL BDOS
        LXI  D,vfcb
        MVI  C,34
        CALL BDOS
        POP  H
        POP  B
        ORA  A
        JNZ  xw8
        DCR  B
        JNZ  xw1
        CALL xw9
        LXI  D,vfcb
        MVI  C,16
        CALL BDOS
        PUSH PSW
        XRA  A
        STA  vfcb+12
        LXI  D,vfcb
        MVI  C,15
        CALL BDOS
        POP  B
        INR  A                  ; буфер сектора ушёл на диск только сейчас
        JZ   xw8
        INR  B
        JZ   xw8
        XRA  A
        STA  vdn
        CALL xmclr
        JMP  hhdr
xw8:    CALL xw9
        LXI  H,terr
        JMP  xmsg
xw9:    LXI  D,0080h
        MVI  C,26
        JMP  BDOS
; Сообщение HL в строке 23 - до следующей клавиши.
xmsg:   PUSH H
        CALL oclrv
        POP  H
        CALL oputs
        MVI  A,1
        STA  xmsgf
        RET
xmclr:  XRA  A
        STA  xmsgf
        JMP  oclrv
; АР2: к панелям (правки - спросить).
xesc:   LDA  vdn
        ORA  A
        JZ   xq
        LXI  H,tquit
        CALL xmsg
        CALL oyn
        RNZ
xq:     XRA  A
        STA  HXA
        JMP  xexit
; F5: назад в правку на место курсора (правки - записать, иначе остаёмся).
xback:  LDA  vdn
        ORA  A
        JZ   xbk2
        LXI  H,thsav
        CALL xmsg
        CALL oyn
        RNZ
        CALL xsave
        LDA  vdn
        ORA  A
        RNZ
xbk2:   LHLD vxr                ; место = запись * 128 + байт
        LDA  vxb
        MOV  B,A
        MOV  A,H
        ORA  A
        RAR
        STA  HXA+3
        MOV  A,L
        RAR
        STA  HXA+2
        MVI  A,0
        RAR
        ORA  B
        STA  HXA+1
        MVI  A,1
        STA  HXA
xexit:  POP  H                  ; мимо vloop
        CALL ESCR+3             ; сдвиг экрана - снова FFh: панели и правка
        LXI  H,0FFFFh
        SHLD PNOC
        LXI  D,vfcb
        MVI  C,16
        CALL BDOS
        JMP  xw9

thxn:   .db  ' Hex       '
tquit:  .db  'Правки не записаны. Выйти? (Y/N) ',0
thsav:  .db  'Правки не записаны. Записать? (Y/N) ',0
tsav:   .db  'Запись...',0
terr:   .db  'Ошибка записи',0
tmany:  .db  'Много правок: сохрани (F2)',0
vedf:   .db  0                  ; 1 - hex-правка
vxr:    .dw  0                  ; курсор: запись, байт
vxb:    .db  0
vxn:    .db  0                  ; тетрада: 0 - старшая
vxs:    .db  0                  ; 0 - hex, 1 - знаки
vdn:    .db  0                  ; записей в хранилище
xod:    .db  0
xedt:   .db  0
xor:    .dw  0                  ; курсор до хода: vxr, vxb и vxn, vxs
xob:    .dw  0
xos:    .db  0
xmsgf:  .db  0
xval:   .db  0
