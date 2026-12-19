; Накладка M_MENU: «2» -- меню пользователя из FM.MNU, как CO (co.asm 3AAB,
; 39C9, 3A2A, 2CF0, 2C9E; правки mnutab, mnuout, extbuf).
;
; FM.MNU: строки до ВК (за ВК -- ещё байт, ПС). Строка, у которой второй знак
; «)», -- пункт; первый знак -- его клавиша. Прочие строки -- команды пункта.
; Строка «0)» -- последний пункт и конец. Команда одна -- запуск с возвратом;
; ни одной или больше -- пакет C:FM.BAT, запуск «<FM.BAT» с C:, пользователь 0
; (вернуться и стереть FM.BAT должен сам пакет). В командах «!.!» -- D:ИМЯ.ТИП,
; «!» -- D:ИМЯ файла под курсором; «X:» в начале -- диск, где нашлась
; программа (слово за «X:», .COM). Своё у FM: команда с приставкой «T72:»
; выполняется только под T-72, с «RDS:» -- только под RDS.
;
; Всё, что должно пережить вложенный вызов (Ф2 -- накладка M_VIEW), лежит в
; WBUF: накладку после него грузят заново.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  mmenu              ; 0 -- «2»

ROWD    EQU  23
        INCLUDE ovui.inc

MFILE   EQU  WBUF               ; FM.MNU, не больше 48 записей (CO extbuf)
MFMAX   EQU  48
MTAB    EQU  WBUF+1C00h         ; пункты: клавиша, число команд; 26 штук
MNTAB   EQU  26
MTOK    EQU  WBUF+2000h         ; пакет, до 4 КБ
MLINE   EQU  WBUF+2F00h         ; строка (до 128 знаков и 0)
MBLANK  EQU  WBUF+2F90h         ; пустая запись каталога -- для «!» на пустой

mmenu:  LXI  H,mfcb             ; FM.MNU
        CALL FFIND
        JC   mnf
        CALL mload
        CALL mdraw
mkey:   CALL GETKEY
        CPI  '0'
        JZ   mout
        CPI  1Bh
        JZ   mout
        CPI  1Ah
        JZ   mdn
        CPI  19h
        JZ   mup
        CPI  18h
        JZ   mrt
        CPI  08h
        JZ   mlt
        CPI  01h                ; Ф2 -- кодировка
        JZ   menc
        CPI  0Ah                ; ПС -- протокол
        JZ   mptk
        ORA  A                  ; Ф1 (00h) -- не пункт: пустые ячейки MTAB --
        JZ   mkey               ; нули (у CO Ф1 в меню ничего не делает)
        MOV  C,A                ; пункт с этой клавишей?
        LXI  H,MTAB
        MVI  B,MNTAB
mk1:    MOV  A,M
        CMP  C
        JZ   mrun
        INX  H
        INX  H
        DCR  B
        JNZ  mk1
        JMP  mkey

mnf:    LXI  H,mfcb+1           ; «Файл FM      ?MNU не найден»
        MVI  A,03h
        JMP  NOTFND

; Выход: панель на месте меню -- заново (CO mnuout).
mout:   CALL mother
        CALL DRAWPAN
        JMP  SC_SHOW

; ---- клавиши панели, пока меню на экране ------------------------------------
mdn:    CALL CURGET
        INR  A
        JMP  mgo
mup:    CALL CURGET
        DCR  A
        JNZ  mgo
        INR  A
        JMP  mgo
mrt:    CALL CURGET
        ADI  20
        JNC  mgo
        MVI  A,0FFh
        JMP  mgo
mlt:    CALL CURGET
        CPI  21
        MVI  B,1
        JC   ml1
        SUI  20
        MOV  B,A
ml1:    MOV  A,B
mgo:    CALL SETCUR
        CALL SC_SHOW
        JMP  mkey
mptk:   LDA  PTK
        XRI  1
        STA  PTK
        CALL DRAWPTK
        CALL SC_SHOW
        JMP  mkey
menc:   MVI  A,M_VIEW
        MVI  B,2
        CALL OVLCALL            ; эту накладку потом грузят заново
        CALL mdraw              ; меню могли затереть
        JMP  mkey

; A -- панель, где меню (не та, где курсор); PCOL0 по ней.
mother: LDA  ACTIVE
        XRI  1
        RET

; ---- чтение FM.MNU в MFILE; конец -- «ВК 0) ВК» --------------------------------
mload:  CALL USER0
        LXI  H,MFILE
        MVI  B,MFMAX
mld1:   PUSH B
        PUSH H
        XCHG
        MVI  C,26
        CALL BDOS
        LHLD FFCB
        XCHG
        MVI  C,20
        CALL BDOS
        POP  H
        POP  B
        ORA  A
        JNZ  mld2
        LXI  D,128
        DAD  D
        DCR  B
        JNZ  mld1
mld2:   LXI  D,MFILE            ; конец -- на первом 1Ah (или за прочитанным)
mld3:   MOV  A,E
        CMP  L
        JNZ  mld4
        MOV  A,D
        CMP  H
        JZ   mld5
mld4:   LDAX D
        CPI  1Ah
        JZ   mld5
        INX  D
        JMP  mld3
mld5:   XCHG
        MVI  M,0Dh
        INX  H
        MVI  M,0Ah
        INX  H
        MVI  M,'0'
        INX  H
        MVI  M,')'
        INX  H
        MVI  M,0Dh
        INX  H
        MVI  M,0Ah
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        CALL USERBK
; Таблица пунктов (CO 39DA, 3A1C).
        LXI  H,MTAB
        MVI  B,2*MNTAB
mt0:    MVI  M,0
        INX  H
        DCR  B
        JNZ  mt0
        LXI  H,MFILE
        SHLD mptr
        LXI  H,MTAB-2           ; до первого пункта -- «перед таблицей»
        SHLD mtp
mt1:    CALL mgetl
        RC
        LDA  MLINE+1
        CPI  ')'
        JNZ  mt3
        LHLD mtp                ; пункт
        INX  H
        INX  H
        LXI  D,-(MTAB+2*MNTAB)
        MOV  A,L
        ADD  E
        MOV  A,H
        ADC  D
        RC                      ; 27-й -- конец (CO mnutab)
        SHLD mtp
        LDA  MLINE
        MOV  M,A
        CPI  '0'
        RZ
        JMP  mt1
mt3:    CALL mfilt              ; команда для другой ОС -- не в счёт
        JC   mt1
        LHLD mtp                ; команда -- пункту
        LXI  D,MTAB
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JC   mt1                ; до первого пункта -- не в счёт
        INX  H
        INR  M
        JMP  mt1

; Строка из mptr в MLINE (до 128 знаков, до 0), за ВК -- ещё байт. C -- конец
; файла (за «0)» читать нечего: страховка от порчи).
mgetl:  LHLD mptr
        LXI  D,MLINE
        MVI  B,128
mg1:    MOV  A,M
        INX  H
        CPI  0Dh
        JZ   mg3
        DCR  B
        JZ   mg2
        STAX D
        INX  D
        JMP  mg1
mg2:    INR  B                  ; длиннее -- хвост мимо (до ВК)
        JMP  mg1
mg3:    INX  H                  ; ПС
        SHLD mptr
        XRA  A
        STAX D
        LXI  D,-(MLINE)         ; CY -- дочитали до MLINE: файл кончился
        DAD  D
        RET

; Следующая команда пункта для этой ОС -- в MLINE.
mcmdl:  CALL mgetl
        CALL mfilt
        JC   mcmdl
        RET

; Приставка ОС у команды (своё у FM, у CO нет): «T72:» -- только под T-72,
; «RDS:» -- только под RDS, без неё -- под обеими. Своя ОС -- приставка (и
; пробел за ней) долой, NC; чужая -- C.
mfilt:  LXI  H,MLINE
        LXI  D,tt72
        CALL mpref
        MVI  A,1
        JZ   mf2
        LXI  D,trds
        CALL mpref
        MVI  A,2
        JZ   mf2
        ORA  A                  ; приставки нет
        RET
mf2:    LXI  H,OSKIND
        CMP  M
        STC
        RNZ                     ; чужая ОС
        LXI  H,MLINE+4
        MOV  A,M
        CPI  ' '
        JNZ  mf3
        INX  H
mf3:    LXI  D,MLINE            ; сдвинуть влево
mf4:    MOV  A,M
        STAX D
        INX  H
        INX  D
        ORA  A
        JNZ  mf4
        RET                     ; NC (ORA A)
; Z -- строка HL начинается с 4 знаков DE.
mpref:  PUSH H
        MVI  B,4
mp1:    LDAX D
        CMP  M
        JNZ  mp2
        INX  H
        INX  D
        DCR  B
        JNZ  mp1
mp2:    POP  H
        RET
tt72:   .db  'T72:'
trds:   .db  'RDS:'

; ---- отрисовка (CO 347D, 39CF, 3A0B) -----------------------------------------
mdraw:  CALL mother
        STA  DPAN
        CALL PCOL0
        LDA  PCOL
        MOV  E,A
        MVI  D,0
        MVI  B,1
        MVI  C,40
        MVI  A,R_NORM
        CALL SC_FILL
        LDA  PCOL
        MOV  E,A
        MVI  D,2
        MVI  B,20
        MVI  C,40
        MVI  A,R_NORM
        CALL SC_FILL
        LDA  PCOL               ; CO 39D3: ТАБ (колонка 8) и 4 пробела --
        ADI  8                  ; «М» в колонке 12 панели
        MOV  E,A
        MVI  D,0
        LXI  H,thead
        MVI  A,R_NORM
        CALL SC_PUTS
        LXI  H,MFILE
        SHLD mptr
        MVI  A,2
        STA  mrow
        MVI  A,MNTAB+1
        STA  mcnt
md1:    CALL mgetl
        LDA  MLINE+1
        CPI  ')'
        JNZ  md1
        LDA  mrow               ; пункт: не дальше 40 знаков (CO 3A01) и
        CPI  22                 ; строки 21 -- дальше рамка
        JNC  md2
        MOV  D,A
        INR  A
        STA  mrow
        XRA  A
        STA  MLINE+40
        LDA  PCOL
        MOV  E,A
        LXI  H,MLINE
        MVI  A,R_NORM
        CALL SC_PUTS
md2:    LDA  MLINE
        CPI  '0'
        JZ   md9
        LXI  H,mcnt
        DCR  M
        JNZ  md1
md9:    JMP  SC_SHOW
thead:  .db  '    Меню пользователя',0

; ---- пункт HL (запись MTAB) -- выполнить ---------------------------------------
mrun:   MOV  A,M
        STA  mkeyc
        INX  H
        MOV  A,M
        STA  mncmd
        CALL CURREC             ; файл для «!»: под курсором, нет -- пусто
        JNZ  mr0
        LXI  H,MBLANK
        MVI  B,DENT
mr00:   MVI  M,' '
        INX  H
        DCR  B
        JNZ  mr00
        LXI  H,MBLANK
mr0:    SHLD EXREC
        LXI  H,MFILE            ; заголовок пункта -- первый с этой клавишей
        SHLD mptr
mr1:    CALL mgetl
        JC   mkey
        LDA  MLINE+1
        CPI  ')'
        JNZ  mr1
        LDA  mkeyc
        LXI  H,MLINE
        CMP  M
        JNZ  mr1
        LDA  mncmd
        CPI  1
        JNZ  mbatch
        CALL mcmdl              ; одна команда: запуск с возвратом (CO 2CF0)
        LXI  D,CMDBUF
        MVI  C,CLMAX
        CALL msub
        RC
        XRA  A
        STAX D
        LDA  ACTIVE
        STA  DPAN
        MVI  E,P_DRV
        CALL PGET
        STA  RUNDRV
        LXI  H,CMDBUF
        JMP  RUNCMD

; Пакет: команды -- в MTOK с ВК ПС, конец -- 1Ah; C:FM.BAT (CO 2C9E, 3C07).
mbatch: LXI  D,MTOK
mb1:    LDA  mncmd
        ORA  A
        JZ   mb2
        MOV  A,D                ; ещё строка (до 129 байт) не влезет до MLINE --
        CPI  (MTOK+0E00h) >> 8  ; остальные команды мимо
        JNC  mb2
        DCR  A
        STA  mncmd
        PUSH D
        CALL mcmdl
        POP  D
        MVI  C,127
        CALL msub
        RC
        MVI  A,0Dh
        STAX D
        INX  D
        MVI  A,0Ah
        STAX D
        INX  D
        JMP  mb1
mb2:    MVI  A,1Ah              ; хвост записи -- 1Ah
        STAX D
        INX  D
        MOV  A,E
        ANI  7Fh
        JNZ  mb2
        XCHG
        SHLD mend
        CALL USER0
        LDA  HOME               ; FM.BAT -- на доме FM
        STA  tfcb
        LXI  H,tfcb
        CALL mfclr
        LXI  D,tfcb
        MVI  C,19
        CALL BDOS
        LXI  H,tfcb
        CALL mfclr
        LXI  D,tfcb
        MVI  C,22
        CALL BDOS
        LXI  H,MTOK
mb3:    PUSH H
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
        LHLD mend
        MOV  A,E
        CMP  L
        JNZ  mb4
        MOV  A,D
        CMP  H
mb4:    XCHG
        JNZ  mb3
        LXI  D,tfcb
        MVI  C,16
        CALL BDOS
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        CALL USERBK
        LDA  HOME               ; с дома FM (у CO -- C:), пользователь 0 (CO 3579)
        DCR  A
        STA  RUNDRV
        XRA  A
        STA  RUNUSR
        LXI  H,tbat
        JMP  RUNCMD
mfclr:  LXI  D,12
        DAD  D
        MVI  B,24
mf1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  mf1
        RET

; Строка MLINE -> DE (не больше C знаков): «X:» и подстановки (CO 3D24).
; C -- «X:» не нашлась (сообщение уже было, экран -- на место).
msub:   LDA  MLINE              ; «X:слово» -- диск, где «слово.COM»
        CPI  'X'
        JNZ  ms5
        LDA  MLINE+1
        CPI  ':'
        JNZ  ms5
        PUSH D
        PUSH B
        LXI  H,MLINE+2
        LXI  D,pfcb+1
        MVI  B,8
ms1:    MOV  A,M
        CPI  ' '
        JZ   ms2
        ORA  A
        JZ   ms2
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ms1
ms2:    MOV  A,B
        ORA  A
        JZ   ms3
        MVI  A,' '
        STAX D
        INX  D
        DCR  B
        JMP  ms2
ms3:    LXI  H,pfcb
        CALL FFIND
        POP  B
        POP  D
        JNC  ms4
        LXI  H,pfcb+1           ; не нашлась (CO 3D57)
        MVI  A,'.'
        CALL NOTFND
        CALL mout
        STC
        RET
ms4:    LDA  FDRV
        ADI  'A'
        STA  MLINE
ms5:    LXI  H,MLINE
ms6:    MOV  A,M
        ORA  A
        RZ                      ; NC
        CPI  '!'
        JNZ  ms8
        INX  H                  ; «!.!»?
        MOV  A,M
        CPI  '.'
        JNZ  ms7
        INX  H
        MOV  A,M
        CPI  '!'
        JZ   ms7x
        DCX  H
ms7:    XRA  A
        CALL EXNAME
        JMP  ms6
ms7x:   INX  H
        MVI  A,1
        CALL EXNAME
        JMP  ms6
ms8:    CALL EXPUT
        INX  H
        JMP  ms6

mfcb:   .db  0,'FM      MNU'
        .ds  24
tfcb:   .db  3,'FM      BAT'
        .ds  24
pfcb:   .db  0,'        COM'
        .ds  24
; Пакет -- C:FM.BAT для обеих ОС. T-72: «<FM.BAT» -- ввод ПКК из файла,
; ПКК читает из него команды. У RDS «<» -- только ввод программы
; («ПРОГ <ФАЙЛ»), строка из одного «<ФАЙЛ» ничего не делает; BAT-файл
; запускается по имени -- R_RUN снимает «<».
tbat:   .db  '<FM.BAT',0
mptr:   .dw  0
mtp:    .dw  0
mend:   .dw  0
mrow:   .db  0
mcnt:   .db  0
mkeyc:  .db  0
mncmd:  .db  0

        END
