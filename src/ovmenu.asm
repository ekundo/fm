; Накладка M_MENU: «2» - меню пользователя из FM.MNU, как CO (co.asm 3AAB,
; 39C9, 3A2A, 2CF0, 2C9E; правки mnutab, mnuout, extbuf).
;
; FM.MNU: строки до ВК (за ВК - ещё байт, ПС). Строка, у которой второй знак
; «)», - пункт; первый знак - его клавиша. Прочие строки - команды пункта.
; Строка «0)» - конец меню; на экране она первая (своё у FM), а курсор при
; открытии - на пункте под ней. Команда одна - запуск с возвратом;
; ни одной или больше - пакет C:FM.BAT, запуск «<FM.BAT» с C:, пользователь 0
; (вернуться и стереть FM.BAT должен сам пакет). В командах «!.!» - D:ИМЯ.ТИП,
; «!» - D:ИМЯ файла под курсором; «X:» в начале - диск, где нашлась
; программа (слово за «X:», .COM). Своё у FM: команда с приставкой «T72:»
; выполняется только под T-72, с «RDS:» - только под RDS.
;
; «@HDD A:ДИСКЕТА» (своё у FM) - дискету НЖМД на диск. В начале пункта FM
; ставит её сам, и остальное - как будто её строки нет; дальше - командой ОС.
;
; «@FDD A:ДИСКЕТА [ИМЯ.COM | /B]» (своё у FM) - дискету НЖМД в виртуальный дисковод
; платы, насовсем: каталог в панели, запуск файла с неё или загрузка. Только в
; начале пункта.
;
; Вложенные меню (своё у FM): пункт с единственной командой «>ИМЯ» открывает
; раздел - строки после «[ИМЯ]» до его «0)», а если такого раздела в файле
; нет, - файл ИМЯ.MNU (ищется как FM.MNU). Главное меню - от начала файла до
; первого «0)». «0» и АР2 в разделе - на уровень выше, до 4 уровней.
; «>ДИСК:ИМЯ» - файл ИМЯ.MNU (без имени - FM.MNU) там: ДИСК - буква A..D,
; номер дискеты НЖМД (16-ричный), её метка или номер и метка через пробел
; (метка не та - искать по метке). Дискету читаем портами, A: и B: те же;
; «>ИМЯ» в таком меню - раздел или файл там же.
;
; Меню - в активной панели (у CO - в соседней), курсор сразу в нём; ТАБ - в
; файлы соседней панели и обратно: активная панель всегда та, где курсор, и файл
; для «!» - её. Курсор (своё у FM): в меню стрелки вверх и
; вниз - по пунктам, ВК - выполнить, вправо - войти в раздел, влево - выйти из
; него. Клавиши пунктов, «0», АР2 и СТР (сразу в главное меню) работают, где бы
; курсор ни был. Нижняя строка на это время - своя (mbar).
;
; Где стояли, когда выполнили пункт, - в записи MMREC подкачки: следующая «2»
; откроет меню там же. Закрыли меню сами - с начала.
;
; Всё, что должно пережить вложенный вызов (Ф2 - накладка M_VIEW), лежит в
; WBUF: накладку после него грузят заново.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  mmenu              ; 0 - «2»

ROWD    EQU  23
        INCLUDE ovui.inc

MFILE   EQU  WBUF               ; FM.MNU, не больше 54 записей (у CO 48, extbuf)
MFMAX   EQU  54
MTAB    EQU  WBUF+1C00h         ; пункты: клавиша, число команд; с «0)» - MNTAB штук
MNTAB   EQU  63                 ; (у CO 26); больше - таблицы дойдут до MSAV
MTOK    EQU  WBUF+2000h         ; пакет, до 4 КБ
MLINE   EQU  WBUF+2F00h         ; строка (до 128 знаков и 0)
MBLANK  EQU  WBUF+2F90h         ; пустая запись каталога - для «!» на пустой
MFNAM   EQU  WBUF+2FA0h         ; «@FDD»: «A:ИМЯ» и 0; «/» - загрузка, 0 - файла нет
MFLET   EQU  MFNAM+12           ; «@FDD» поставила образ: диск + 1
MIPTR   EQU  MTAB+2*MNTAB       ; где в MFILE заголовок пункта, слова
; Где мы в меню - тоже в WBUF (переживает Ф2). Запись уровня - MOFF, MCURF,
; MDSK, MTITL, MCUR, MTOP подряд (MLVL байт); MSTK - записи уровней выше.
MSAV    EQU  WBUF+1CFFh         ; 'M' - место записано
MDEP    EQU  MSAV+1             ; глубина, 0 - главное меню
MOFF    EQU  MDEP+1             ; начало раздела - смещение от MFILE
MCURF   EQU  MDEP+3             ; имя файла меню (8 знаков)
MDSK    EQU  MDEP+11            ; где он: 0 - искать, FFxxh - диск xx, иначе дискета НЖМД
MTITL   EQU  MDEP+13            ; имя раздела в шапку (до 10 знаков и 0)
MCUR    EQU  MDEP+24            ; пункт под курсором; 0 - «0)»
MTOP    EQU  MDEP+25            ; первый видимый пункт
MLVL    EQU  25
MSTK    EQU  MDEP+1+MLVL        ; 4 уровня
MFOC    EQU  MSTK+4*MLVL        ; 1 - курсор в меню, 0 - в файлах соседней панели
MFEND   EQU  MFOC+1             ; конец файла в MFILE
MLOADF  EQU  MFEND+2            ; какой файл сейчас в MFILE (MCURF и MDSK)
MPAN    EQU  MLOADF+11          ; панель, где меню
MNI     EQU  MLOADF+10            ; пунктов (с «0)»)
MROWS   EQU  20                 ; видно пунктов: строки 2..21

mmenu:  XRA  A
        STA  MSAV
        LXI  H,MSAV
        LXI  D,MMREC
        MVI  B,1
        CALL SWRD
        LDA  MSAV
        CPI  'M'
        JNZ  mmn1
        XRA  A                  ; место - на один раз
        CALL mmwr
        MVI  B,3                ; и на плате
        CALL KVCALL
        LDA  MDEP
        CPI  5
        JNC  mmn1
        CALL mopen              ; нет того файла или раздела - главное меню
        JNC  mmn2
mmn1:   CALL mfrsh
        JC   mnf
mmn2:   MVI  A,1
        STA  MFOC
        LDA  ACTIVE
        STA  MPAN
        CALL mdraw
mkey:   MVI  A,3                ; щелчок - сюда (FEh, место - MSCELL)
        CALL GETKM
        CPI  0FEh
        JZ   mmclk
mkey1:  CPI  '0'
        JZ   mback
        CPI  1Bh
        JZ   mback
        CPI  1Fh                ; СТР
        JZ   mroot
        CPI  09h                ; ТАБ и «влево-вверх», как между панелями
        JZ   mtab
        CPI  0Ch
        JZ   mtab
        MOV  C,A
        LDA  MFOC
        ORA  A
        MOV  A,C
        JZ   mkey2
        CPI  1Ah                ; курсор в меню
        JZ   fdn
        CPI  19h
        JZ   fup
        CPI  18h
        JZ   frt
        CPI  08h
        JZ   flt
        CPI  0Dh
        JZ   fcr
mkey2:  CPI  1Ah
        JZ   mdn
        CPI  19h
        JZ   mup
        CPI  18h
        JZ   mrt
        CPI  08h
        JZ   mlt
        CPI  01h                ; Ф2 - кодировка
        JZ   menc
        CPI  0Ah                ; ПС - протокол
        JZ   mptk
        ORA  A                  ; Ф1 (00h) - не пункт: пустые ячейки MTAB -
        JZ   mkey               ; нули (у CO Ф1 в меню ничего не делает)
        CPI  ' '                ; « )» - пункт без клавиши: только курсор и мышь
        JZ   mkey
        MOV  C,A                ; пункт с этой клавишей?
        LXI  H,MTAB
        MVI  B,MNTAB
mk1:    MOV  A,M
        CMP  C
        JZ   mk2
        INX  H
        INX  H
        DCR  B
        JNZ  mk1
        JMP  mkey
mk2:    MVI  A,MNTAB
        SUB  B
        JMP  mrun

; Щелчок по пункту - как его клавиша; мимо пунктов - ничего.
mmclk:  LXI  H,MSHIT
        MOV  A,M
        ORA  A
        JZ   mkey               ; «Ч» с клавиатуры
        MVI  M,0
        CALL mpcol              ; (курсор файлов ставил PCOL своей панели)
        LHLD MSCELL             ; L - колонка, H - строка
        MOV  A,H
        CPI  24
        JZ   mbclk
        LDA  PCOL
        MOV  B,A
        MOV  A,L
        SUB  B
        DCR  A
        CPI  38
        JNC  mkey
        MOV  A,H                ; пункты - со строки 2
        SUI  2
        CPI  MROWS
        JNC  mkey
        LXI  H,MTOP
        ADD  M
        LXI  H,MNI
        CMP  M
        JNC  mkey
        JMP  mitgo
; Щелчок по нижней строке: колонка L - клавиша (места - как в mbar).
mbclk:  MOV  A,L
        LXI  H,tbkey
mbc1:   CMP  M
        INX  H
        JC   mbc2
        INX  H
        JMP  mbc1
mbc2:   MOV  A,M
        JMP  mkey1
tbkey:  .db  63,00h, 71,1Fh, 255,'0'

; Нижняя строка: места - как у панелей, но без цифр (цифры тут - пункты меню);
; подписаны только СТР (в разделе) и «0». Рисуется, когда меняется.
mbar:   LDA  MDEP
        ORA  A
        JZ   mbr1
        MVI  A,1
mbr1:   LXI  H,mbst
        CMP  M
        RZ
        MOV  M,A
        PUSH PSW
        LXI  D,1800h
        LXI  H,tbno1            ; 1-8 (у первого пробел один)
        MVI  B,8
mbr2:   PUSH B
        CALL BARDRW             ; (E - дальше по строке)
        POP  B
        LXI  H,tbno
        DCR  B
        JNZ  mbr2
        POP  PSW
        ORA  A
        JZ   mbr3
        LXI  H,tbtop            ; СТР - на месте 9
        CALL BARDRW
        LXI  H,tbup
        JMP  BARDRW
mbr3:   CALL BARDRW
        LXI  H,tbext
        JMP  BARDRW
mbst:   .db  0FFh               ; что на экране; FFh - строка панелей
; Строка панелей - обратно.
mbarx:  LXI  H,mbst
        MOV  A,M
        INR  A
        RZ
        MVI  M,0FFh
        JMP  DRAWBAR
tbno:   .db  1,'  ',2,'      ',0
tbno1:  .db  1,' ',2,'      ',0
tbtop:  .db  1,' СТР',2,'Меню',0
tbup:   .db  1,' 0',2,'Назад ',0
tbext:  .db  1,' 0',2,'Выход ',0

; Пункт A выполнить; «0)» - то же, что клавиша «0».
mitgo:  MOV  C,A
        CALL mtent
        MOV  A,M
        CPI  '0'
        JZ   mback
        MOV  A,C
        JMP  mrun

; ---- курсор в меню --------------------------------------------------------------
mtab:   LXI  H,MFOC
        MOV  A,M
        XRI  1
        MOV  M,A
        LDA  ACTIVE
        XRI  1
        STA  ACTIVE
        LDA  MPAN               ; соседняя панель: шапка и курсор
        XRI  1
        STA  DPAN
        LDA  MFOC
        XRI  1
        CALL HILITE
        CALL DRAWHD1
        CALL DRAWCMD
        CALL mpcol
        CALL mhead
        CALL mvis
        JC   mtab1
        CALL mcurd
        CALL mbar
        CALL SC_SHOW
        JMP  mkey
mtab1:  CALL mdraw
        JMP  mkey
fcr:    LDA  MCUR
        JMP  mitgo
frt:    LDA  MCUR               ; вправо - только в раздел
        CALL mtent
        INX  H
        MOV  A,M
        DCR  A
        JNZ  mkey
        LDA  MCUR
        CALL miget
        CALL mcmdl
        LDA  MLINE
        CPI  '>'
        JZ   fcr
        JMP  mkey
flt:    LDA  MDEP               ; влево - из раздела; из главного - некуда
        ORA  A
        JNZ  mback
        JMP  mkey
fdn:    LDA  MCUR
        MOV  C,A
fdn1:   INR  C
        LDA  MNI
        DCR  A
        CMP  C
        JC   mkey
        CALL mitok
        JZ   fdn1
        JMP  fgo
fup:    LDA  MCUR
        MOV  C,A
fup1:   DCR  C
        JM   mkey
        CALL mitok
        JZ   fup1
fgo:    MOV  A,C
        CALL mmove
        JMP  mkey

; Курсор - на пункт A; в файлах (MFOC = 0) его не видно, но место помнится.
mmove:  LXI  H,MCUR
        CMP  M
        RZ
        MOV  C,M
        MOV  M,A
        LDA  MFOC
        ORA  A
        RZ
        CALL mpcol
        PUSH B
        CALL mvis
        POP  B
        JC   mdraw              ; окно сдвинулось
        LXI  H,MTOP             ; обе строки - за лучом, как CSYNC
        LDA  MCUR
        CMP  C
        JNC  mmv1
        MOV  A,C
mmv1:   SUB  M
        ADI  2
        MOV  D,A
        PUSH B
        CALL RSYNC
        POP  B
        MOV  A,C
        MVI  B,R_NORM
        CALL mitem
        CALL mcurd
        JMP  SC_SHOW
; Пункт MCUR - ролью курсора, если он в меню.
mcurd:  LDA  MFOC
        ORA  A
        MVI  B,R_NORM
        JZ   mcd1
        MVI  B,R_CURS
mcd1:   LDA  MCUR
; Пункт A - ролью B, на всю ширину (38 знаков).
mitem:  PUSH PSW
        PUSH B
        CALL miget
        LXI  H,MLINE
        MVI  C,38
mit1:   MOV  A,M
        ORA  A
        JZ   mit2
        INX  H
        DCR  C
        JNZ  mit1
        JMP  mit3
mit2:   MVI  M,' '
        INX  H
        DCR  C
        JNZ  mit2
mit3:   MVI  M,0
        POP  B
        POP  PSW
; MLINE - в строку пункта A, роль B.
mitpu:  LXI  H,MTOP
        SUB  M
        ADI  2
        MOV  D,A
        LDA  PCOL
        INR  A
        MOV  E,A
        LXI  H,MLINE
        MOV  A,B
        JMP  SC_PUTS
; Заголовок пункта A - в MLINE, mptr - за ним.
miget:  MOV  L,A
        MVI  H,0
        DAD  H
        LXI  D,MIPTR
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD mptr
        JMP  mgetl
; HL - запись MTAB пункта A. C цел.
mtent:  MOV  L,A
        MVI  H,0
        DAD  H
        LXI  D,MTAB
        DAD  D
        RET
; Пункт C: Z - выполнять нечего (команд для этой ОС нет). C цел.
mitok:  MOV  A,C
        CALL mtent
        MOV  A,M
        INX  H
        CPI  '0'
        JNZ  mio1
        ORA  A                  ; «0)» - всегда
        RET
mio1:   MOV  A,M
        ORA  A
        RET
; MTOP - чтобы MCUR был виден. C - сдвинулся.
mvis:   LXI  H,MTOP
        LDA  MCUR
        CMP  M
        JC   mvs1
        SUI  MROWS-1
        JC   mvs2
        CMP  M
        JZ   mvs2
        JC   mvs2
mvs1:   MOV  M,A
        STC
        RET
mvs2:   ORA  A
        RET
mpcol:  CALL mother             ; PCOL - снова меню
        STA  DPAN
        JMP  PCOL0
mnf:    LXI  H,mfcb+1           ; «Файл FM      ?MNU не найден»
        MVI  A,03h
        JMP  NOTFND

; Выход: панель на месте меню - заново (CO mnuout).
mout:   CALL mbarx
        CALL CLKFLD
        CALL mother
        CALL DRAWPAN
        LDA  ACTIVE
        STA  DPAN
        MVI  A,1
        CALL HILITE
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
mgo:    CALL SETCK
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

; Место - в подкачку: A = 'M' - записать, 0 - забыть.
msave:  MVI  A,'M'
mmwr:   STA  MSAV
        LXI  H,MSAV
        LXI  D,MMREC
        MVI  B,1
        JMP  SWWR
; Главное меню FM.MNU с начала. C - нет его.
mfrsh:  XRA  A
        STA  MDEP
        STA  MTITL
        LXI  H,0
        SHLD MOFF
        SHLD MDSK
        INX  H                  ; курсор - под «0)», MTOP = 0
        SHLD MCUR
        LXI  H,tfm
        LXI  D,MCURF
        MVI  B,8
        CALL CPYB
        JMP  mopen
tfm:    .db  'FM      '
; MOFF - начало раздела MTITL в прочитанном файле? C - нет (файл изменили).
mchk:   LHLD MOFF
        MOV  A,H
        ORA  L
        RZ                      ; с начала файла
        LXI  D,MFILE
        DAD  D
        XCHG
        LHLD MFEND
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        RC
        XCHG                    ; назад к началу строки «[ИМЯ]»
        DCX  H
        DCX  H
mch1:   DCX  H
        MOV  A,H
        CPI  MFILE >> 8
        JC   mch2
        MOV  A,M
        CPI  0Ah
        JNZ  mch1
mch2:   INX  H
        MOV  A,M
        CPI  '['
        JNZ  mch9
        INX  H
        LXI  D,MTITL            ; в ней первые 10 знаков имени
        MVI  B,10
mch3:   LDAX D
        ORA  A
        JZ   mch4
        CMP  M
        JNZ  mch9
        INX  H
        INX  D
        DCR  B
        JNZ  mch3
        RET                     ; NC
mch4:   MOV  A,M
        CPI  ']'
        RZ
mch9:   STC
        RET

; Найти и прочитать файл меню MCURF, таблица - с раздела MOFF. C - нет.
mopen:  LXI  H,MCURF
        LXI  D,mfcb+1
        MVI  B,8
        CALL CPYB
        LHLD MDSK
        MOV  A,H
        ORA  L
        JZ   mop2
        INR  H
        JNZ  mhload             ; дискета НЖМД
        LXI  H,mfcb             ; диск назван
        SHLD FFCB
        CALL USER0
        LDA  MDSK
        CALL FFONE
        CALL USERBK
        JMP  mop3
mop2:   LXI  H,mfcb
        CALL FFIND
mop3:   RC
        CALL mload
mop4:   LXI  H,MCURF
        LXI  D,MLOADF
        MVI  B,10
        CALL CPYB
        JMP  mchk
; HL - начало раздела в MFILE.
msecp:  LHLD MOFF
        LXI  D,MFILE
        DAD  D
        RET

; СТР: сразу в главное меню, курсор там - на пункте, с которого ушли.
mroot:  LDA  MDEP
        ORA  A
        JZ   mkey
        MVI  A,1
        STA  MDEP
; «0», АР2: в разделе - на уровень выше (файл другой - прочитать заново).
mback:  LDA  MDEP
        ORA  A
        JZ   mout
        CALL mpop
        LXI  H,MCURF
        LXI  D,MLOADF
        MVI  B,10
mbk1:   LDAX D
        CMP  M
        JNZ  mbk2
        INX  H
        INX  D
        DCR  B
        JNZ  mbk1
        CALL mchk               ; тот же файл
        JC   mbk4
        CALL mtabb
        JMP  mbk3
mbk2:   CALL mopen
        JNC  mbk3
mbk4:   CALL mfrsh              ; того меню больше нет - главное
        JC   mout
mbk3:   CALL mdraw
        JMP  mkey
; Уровень - в MSTK / из MSTK.
mpush:  CALL mlvl
        XCHG
        LXI  H,MOFF
        MVI  B,MLVL
        CALL CPYB
        LXI  H,1
        SHLD MCUR
        LXI  H,MDEP
        INR  M
        RET
mpop:   LXI  H,MDEP
        DCR  M
        CALL mlvl
        LXI  D,MOFF
        MVI  B,MLVL
        JMP  CPYB
mlvl:   LDA  MDEP               ; HL - запись уровня MDEP в MSTK
        LXI  H,MSTK
        LXI  D,MLVL
ml9:    ORA  A
        RZ
        DAD  D
        DCR  A
        JMP  ml9

; «>ИМЯ» (в MLINE): раздел [ИМЯ] этого файла, нет - файл ИМЯ.MNU.
msubm:  LDA  MDEP
        CPI  4
        JNC  mkey               ; глубже - ничего
        LXI  H,MLINE+1          ; последнее «:» - перед ним диск
        MVI  D,0
msl1:   MOV  A,M
        ORA  A
        JZ   msl2
        CPI  ':'
        JNZ  msl3
        MOV  D,H
        MOV  E,L
msl3:   INX  H
        JMP  msl1
msl2:   ORA  D
        JNZ  mslk
        LXI  H,MLINE+1
        CALL mgnam
        CALL mpush
        LXI  H,mname
        CALL mstit
        LXI  H,MFILE
        SHLD mptr
msc1:   LHLD MFEND              ; дошли до конца файла - раздела нет
        XCHG
        LHLD mptr
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JNC  msf
        CALL mgetl
        LDA  MLINE
        CPI  '['
        JNZ  msc1
        LXI  H,MLINE+1
        LXI  D,mname
msc2:   LDAX D
        ORA  A
        JZ   msc3
        CMP  M
        JNZ  msc1
        INX  H
        INX  D
        JMP  msc2
msc3:   MOV  A,M
        CPI  ']'
        JNZ  msc1
        LHLD mptr               ; раздел - со строки за «[ИМЯ]»
        LXI  D,-MFILE
        DAD  D
        SHLD MOFF
        CALL mtabb
        CALL mdraw
        JMP  mkey
msf:    LXI  H,mname            ; файл ИМЯ.MNU
        LXI  D,MCURF
        MVI  B,8
msf1:   MOV  A,M
        ORA  A
        JZ   msf2
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  msf1
msf2:   MOV  A,B
        ORA  A
        JZ   msf3
        MVI  A,' '
        STAX D
        INX  D
        DCR  B
        JMP  msf2
msf3:   LXI  H,0
        SHLD MOFF
        CALL mopen
        JNC  mbk3
        LXI  H,mfcb+1           ; «Файл ИМЯ.MNU не найден», уровень - прежний
        MVI  A,'.'
        CALL NOTFND
msf4:   CALL mpop               ; (MFILE мог быть испорчен - прочитать заново)
        JMP  mbk2
; Имя HL до пробела, не длиннее 15 -> mname.
mgnam:  LXI  D,mname
        MVI  B,15
msn1:   MOV  A,M
        ORA  A
        JZ   msn2
        CPI  ' '
        JZ   msn2
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  msn1
msn2:   XRA  A
        STAX D
        RET
; HL - в шапку, первые 10 знаков.
mstit:  LXI  D,MTITL
        MVI  B,10
        CALL CPYB
        XRA  A
        STAX D
        RET
; Ссылка с диском; DE - её «:».
mslk:   XCHG
        MVI  M,0
        INX  H
        CALL mgnam
        CALL mpush
        CALL mdisk
        JC   msf4
        LXI  H,mname            ; в шапку - имя, нет его - диск
        MOV  A,M
        ORA  A
        PUSH PSW
        JNZ  msk1
        LHLD mlab
msk1:   CALL mstit
        POP  PSW
        JNZ  msf
        LXI  H,'M'*256+'F'
        SHLD mname
        STA  mname+2
        JMP  msf

; Диск ссылки (MLINE+1, до 0) -> MDSK, mlab - что от него в шапку. C - нет
; такого (сообщение уже было).
mdisk:  LXI  H,MLINE+1
        SHLD mlab
        MOV  A,M
        ORA  A
        JZ   mdnf
        INX  H
        MOV  A,M
        ORA  A
        JNZ  mdk1
        DCX  H                  ; одна буква - диск
        MOV  A,M
        SUI  'A'
        CPI  4
        JNC  mdk1
        MOV  L,A
        MVI  H,0FFh
        SHLD MDSK
        CPI  3
        CMC
        RNC
        LDA  DRVD
        CPI  'Y'
        RZ
        JMP  mdnf
mdk1:   MVI  E,0                ; НЖМД: сколько дискет - слово 84h (как hgmax
        CALL OS_HDG             ; в ovhdd)
        JC   mdnf
        XCHG
        SHLD mhmax
        CALL mhfl
        LXI  H,0
        SHLD mnum
        SHLD HLBA
        XRA  A
        STA  HLBA+2
        LXI  H,HDBUF
        CALL HDRD
        JNZ  mdk2
        LHLD HDBUF+84h
        MOV  A,H
        ORA  L
        JZ   mdk2
        SHLD mhmax
mdk2:   LXI  H,MLINE+1          ; до 4 16-ричных и конец - номер
        LXI  D,0
        MVI  B,4
mdk3:   MOV  A,M
        INX  H
        ORA  A
        JZ   mdk5
        CPI  ' '
        JZ   mdk4
        SUI  '0'
        CPI  10
        JC   mdk9
        SUI  7
        CPI  10
        JC   mdk6
        CPI  16
        JNC  mdk6
mdk9:   XCHG
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        ADD  L
        MOV  L,A
        XCHG
        DCR  B
        JP   mdk3
        JMP  mdk6
mdk4:   MOV  A,B                ; пробел - только за четырьмя: дальше метка,
        ORA  A                  ; проверить, та же ли дискета
        JNZ  mdk6
        SHLD mlab
        XCHG
        SHLD mnum
        CALL mnchk
        JC   mdk6
        CALL mlcmp
        JNZ  mdk6
        LHLD mnum
        SHLD MDSK
        RET
mdk5:   XCHG                    ; только номер; такой нет - вдруг это метка
        SHLD MDSK
        CALL mnchk
        RNC
mdk6:   CALL oclr               ; по метке - подряд
        LXI  H,tfnd
        CALL oputs
        LHLD mlab
        CALL oputs
        CALL SC_SHOW
        LXI  H,0
mdk7:   INX  H
        SHLD mnum
        CALL mnchk
        JC   mdnf
        CALL mlcmp
        JZ   mdk8
        CALL OS_KEY             ; АР2 - стоп
        LHLD mnum
        CPI  1Bh
        JNZ  mdk7
        CALL oclr
        STC
        RET
mdk8:   LHLD mnum
        SHLD MDSK
        CALL oclr
        ORA  A
        RET
mdnf:   CALL oclr               ; «Дискета ... не найдена»
        LXI  H,tdnf
        CALL oputs
        LHLD mlab
        CALL oputs
        LXI  H,tdnf2
        CALL oputs
        CALL SC_SHOW
        CALL GETKEY
        CALL oclr
        STC
        RET
tfnd:   .db  'Поиск дискеты ',0
tdnf:   .db  'Дискета ',0
tdnf2:  .db  ' не найдена',0
; HL - дискета: C - 0 или больше mhmax. HL цел.
mnchk:  MOV  A,H
        ORA  L
        STC
        RZ
        LDA  mhmax
        SUB  L
        LDA  mhmax+1
        SBB  H
        RET
; Метка дискеты HL - та же, что в mlab? Z - да.
mlcmp:  CALL HDGLAB
        MOV  B,A
        LHLD mlab
        LXI  D,HDBUF+4
        INR  B
mlc1:   DCR  B
        JZ   mlc2
        LDAX D
        CMP  M
        RNZ
        INX  H
        INX  D
        JMP  mlc1
mlc2:   MOV  A,M
        ORA  A
        RET
; Мимо БДОС: последний сектор T-72 держит у себя - на диск (как dhopen).
mhfl:   LDA  OSKIND
        DCR  A
        CZ   0E203h
        RET

; Файл mfcb с дискеты НЖМД MDSK -> MFILE. C - нет его или не прочитался.
; До 54 записей - это первый экстент, блоки по 2 КБ, номера 16-битные.
mhload: CALL mhfl
        LHLD MDSK
        CALL HDSEEK
        MVI  C,8
mh1:    PUSH B
        LXI  H,HDBUF
        CALL HDRD
        POP  B
        STC
        RNZ
        LXI  H,HDBUF
mh2:    PUSH H
        MOV  A,M                ; пользователь 0
        ORA  A
        JNZ  mh4
        LXI  D,mfcb+1
        MVI  B,11
mh3:    INX  H
        LDAX D
        XRA  M
        ANI  7Fh
        JNZ  mh4
        INX  D
        DCR  B
        JNZ  mh3
        INX  H
        ORA  M                  ; экстент
        JZ   mh5
mh4:    POP  H
        LXI  D,32
        DAD  D
        MOV  A,H
        CPI  (HDBUF+512) >> 8
        JNZ  mh2
        PUSH B
        LXI  D,1
        CALL HDADD
        POP  B
        DCR  C
        JNZ  mh1
        STC
        RET
mh5:    POP  D
        INX  H
        INX  H
        INX  H
        MOV  A,M                ; записей
        CPI  MFMAX
        JC   mh6
        MVI  A,MFMAX
mh6:    STA  mhrec
        ADI  3
        RRC
        RRC
        ANI  3Fh
        STA  mhsec
        INX  H
        SHLD mhblk
        LXI  H,MFILE
        SHLD mptr
mh7:    LHLD mhblk
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        SHLD mhblk
        XCHG
        DAD  H
        DAD  H
        PUSH H
        LHLD MDSK
        CALL HDSEEK
        POP  D
        CALL HDADD
        MVI  C,4
mh8:    LXI  H,mhsec
        MOV  A,M
        ORA  A
        JZ   mh9
        DCR  M
        PUSH B
        LHLD mptr
        CALL HDRD
        STC
        POP  B
        RNZ
        LXI  H,mptr+1           ; + 512
        INR  M
        INR  M
        PUSH B
        LXI  D,1
        CALL HDADD
        POP  B
        DCR  C
        JNZ  mh8
        JMP  mh7
mh9:    LDA  mhrec              ; конец прочитанного
        ORA  A
        RAR
        MOV  D,A
        MVI  A,0
        RAR
        MOV  E,A
        LXI  H,MFILE
        DAD  D
        CALL USER0
        CALL mld2
        JMP  mop4

; A - панель, где меню.
mother: LDA  MPAN
        RET

; ---- чтение FM.MNU в MFILE; конец - «ВК 0) ВК» --------------------------------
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
mld2:   LXI  D,MFILE            ; конец - на первом 1Ah (или за прочитанным)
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
        SHLD MFEND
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
; Таблица пунктов (CO 39DA, 3A1C) раздела MOFF.
mtabb:  LXI  H,MTAB
        MVI  B,2*MNTAB
mt0:    MVI  M,0
        INX  H
        DCR  B
        JNZ  mt0
        CALL msecp
        SHLD mptr
        LXI  H,MTAB             ; место 0 - «0)»; пока её нет - та, что в конце файла
        MVI  M,'0'
        SHLD mtp
        LHLD MFEND
        INX  H
        INX  H
        SHLD MIPTR
        MVI  A,1
        STA  MNI
mt1:    LHLD mptr
        PUSH H
        CALL mgetl
        POP  B                  ; BC - начало строки
        RC
        LDA  MLINE+1
        CPI  ')'
        JNZ  mt3
        LDA  MLINE
        CPI  '0'
        JZ   mt4
        LHLD mtp                ; пункт
        INX  H
        INX  H
        LXI  D,-(MTAB+2*MNTAB)
        MOV  A,L
        ADD  E
        MOV  A,H
        ADC  D
        RC                      ; лишний - конец (CO mnutab)
        SHLD mtp
        LXI  D,MIPTR-MTAB
        PUSH H
        DAD  D
        MOV  M,C
        INX  H
        MOV  M,B
        LXI  H,MNI
        INR  M
        POP  H
        LDA  MLINE
        MOV  M,A
        JMP  mt1
mt4:    MOV  H,B                ; «0)» - конец; видна первой
        MOV  L,C
        SHLD MIPTR
        RET
mt3:    CALL mfilt              ; команда для другой ОС - не в счёт
        JC   mt1
        LHLD mtp                ; команда - пункту
        MOV  A,L
        CPI  MTAB & 0FFh
        JZ   mt1                ; до первого пункта - не в счёт
        INX  H
        INR  M
        JMP  mt1

; Строка из mptr в MLINE (до 128 знаков, до 0), за ВК - ещё байт. C - конец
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
mg2:    INR  B                  ; длиннее - хвост мимо (до ВК)
        JMP  mg1
mg3:    INX  H                  ; ПС
        SHLD mptr
        XRA  A
        STAX D
        INX  D                  ; и за нулём: у пустой строки второй знак
        STAX D                  ; остался бы от прошлой - «)»
        LXI  D,-(MLINE)         ; CY - дочитали до MLINE: файл кончился
        DAD  D
        RET

; Следующая команда пункта для этой ОС - в MLINE.
mcmdl:  CALL mgetl
        CALL mfilt
        JC   mcmdl
        RET

; Приставка ОС у команды (своё у FM, у CO нет): «T72:» - только под T-72,
; «RDS:» - только под RDS, без неё - под обеими. Своя ОС - приставка (и
; пробел за ней) долой, NC; чужая - C.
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
; Z - строка HL начинается с 4 знаков DE.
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
        LDA  PCOL               ; внутри рамки панели (своё у FM: CO пишет
        INR  A                  ; поверх рамки от края до края)
        MOV  E,A
        MVI  D,2
        MVI  B,20
        MVI  C,38
        MVI  A,R_NORM
        CALL SC_FILL
        CALL mhead
        LDA  MCUR               ; (файл могли сократить)
        LXI  H,MNI
        CMP  M
        JC   mdv
        XRA  A
        STA  MCUR
mdv:    LDA  MCUR               ; под курсором - то, что можно выполнить
        MOV  C,A
        CALL mitok
        JNZ  mdv1
        LXI  H,MCUR
        INR  M
        LDA  MNI
        CMP  M
        JNZ  mdv
        MVI  M,0
mdv1:   CALL mvis
        LDA  MTOP
md1:    STA  mcnt               ; пункт: не дальше 38 знаков (у CO 40, 3A01)
        LXI  H,MNI              ; и строки 21 - дальше рамка
        CMP  M
        JNC  md9
        LXI  H,MTOP
        SUB  M
        CPI  MROWS
        JNC  md9
        LDA  mcnt
        CALL miget
        XRA  A
        STA  MLINE+38
        LDA  mcnt
        MVI  B,R_NORM
        CALL mitpu
        LDA  mcnt
        INR  A
        JMP  md1
md9:    LDA  MFOC
        ORA  A
        CNZ  mcurd
        CALL mbar
        JMP  SC_SHOW
; Шапка меню; курсор в нём - негативом (место часов справа не трогать).
mhead:  LDA  MFOC
        ORA  A
        MVI  A,R_NORM
        JZ   mhd1
        MVI  A,R_HACT
mhd1:   STA  mhrol
        LDA  PCOL
        MOV  E,A
        ORA  A
        MVI  C,40
        JZ   mhd2
        MVI  C,34
mhd2:   MVI  D,0
        MVI  B,1
        LDA  mhrol
        CALL SC_FILL
        LDA  PCOL               ; CO 39D3: ТАБ (колонка 8) и 4 пробела -
        ADI  8                  ; «М» в колонке 12 панели
        MOV  E,A
        MVI  D,0
        LXI  H,thead
        LDA  MDEP
        ORA  A
        JZ   mdh
        LXI  H,tsub             ; раздел: «Меню / ИМЯ»
        PUSH D
        LDA  mhrol
        CALL SC_PUTS
        POP  D
        MOV  A,E
        ADI  11
        MOV  E,A
        LXI  H,MTITL
mdh:    LDA  mhrol
        JMP  SC_PUTS
thead:  .db  '    Меню пользователя',0
tsub:   .db  '    Меню / ',0

; ---- пункт A (номер с 0) - выполнить -------------------------------------------
mrun:   STA  mitm
        CALL mtent
        INX  H
        MOV  A,M
        STA  mncmd
        ORA  A                  ; команд для этой ОС нет (или пункт - разделитель):
        JZ   mkey               ; пустой пакет выбросил бы из FM в систему
        LDA  mitm               ; курсор - на него: сюда вернутся из раздела
        CALL mmove
        CALL CURREC             ; файл для «!»: под курсором; нет его, «..»
        JZ   mrb                ; или строка пользователя - пусто
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        JP   mr0
mrb:    LXI  H,MBLANK
        MVI  B,DENT
mr00:   MVI  M,' '
        INX  H
        DCR  B
        JNZ  mr00
        LXI  H,MBLANK
mr0:    SHLD EXREC
        LDA  mitm
        CALL miget
        XRA  A
        STA  MFNAM
        STA  MFLET
        CALL mhsv
mrh:    LHLD mptr               ; «@HDD» в начале пункта - сразу, до программы
        PUSH H
        CALL mcmdl
        CALL mishd
        POP  H
        JNZ  mfdd
        CALL mhdag
        JC   mbk2               ; (меню - заново: окно накладки могло смениться)
        CALL mhdrd
        JNZ  mrh1
        LHLD mptr               ; mptr и mncmd - в окне накладки: оно сменится
        PUSH H
        LDA  mncmd
        PUSH PSW
        MVI  A,M_HDD
        MVI  B,4
        CALL OVLCALL
        POP  PSW
        STA  mncmd
        POP  H
        SHLD mptr
        MVI  A,1
        STA  MHSV
mrh1:   LXI  H,mncmd
        DCR  M
        JNZ  mrh
        CALL msave
        LDA  MFLET              ; «@FDD»: активная панель - на её диск
        DCR  A
        JM   mrh3
        PUSH PSW
        LDA  ACTIVE
        CALL PANPTR
        POP  PSW
        CMP  M
        MOV  M,A
        JZ   mrh3
        INX  H
        MVI  M,0                ; пользователь 0
mrh3:   XRA  A                  ; пункт - только «@HDD»: панели на A:, B: - заново
        CALL mrel
        MVI  A,1
        CALL mrel
        JMP  REDRAW
; «@FDD» в начале пункта; HL - его строка.
mfdd:   CALL misfd
        JNZ  mrh2
        CALL mfopt
        CALL mhdag
        JC   mbk2
        LDA  MFNAM
        ORA  A
        JZ   mfd2
        CPI  '/'
        JZ   mfd1
        LDA  MHARG
        ADI  'A'
        STA  MFNAM
        JMP  mfd2
mfd1:   XRA  A                  ; загрузка - всегда с A:
        STA  MHARG
mfd2:   LHLD mptr
        PUSH H
        LDA  mncmd
        PUSH PSW
        MVI  A,M_FDD
        MVI  B,0
        CALL OVLCALL
        LXI  H,tfno
        DCR  A
        JZ   mfd8
        LXI  H,tferr
        DCR  A
        JZ   mfd8
        LHLD MHARG+1
        MOV  A,H
        ORA  L
        JZ   mfd3
        LDA  MHARG
        INR  A
        STA  MFLET
        CALL mhdst              ; дискета была на другом диске - обмен
        LXI  H,0
        SHLD MHARG+1
mfd3:   CALL mhdst              ; на букве - дисковод
        LXI  H,1                ; и после программы тоже
        LDA  MHARG
        ORA  A
        JNZ  mfd4
        SHLD MHSV+1
        JMP  mfd5
mfd4:   SHLD MHSV+3
mfd5:   POP  PSW
        STA  mncmd
        POP  H
        SHLD mptr
        LDA  MFNAM
        ORA  A
        JZ   mrh1
        CPI  '/'
        JZ   mfd7
        LXI  H,mncmd
        DCR  M
        JNZ  mbatch             ; за файлом ещё команды
        LXI  D,CMDBUF
        CALL mfput
        XRA  A
        STAX D
        STA  RUNUSR             ; программе - её диск, пользователь 0
        LDA  MHARG
        STA  RUNDRV
        CALL mhrs
        LXI  H,CMDBUF
        JMP  RUNCMD
mfd7:   CALL mhrs
        MVI  A,M_FDD
        MVI  B,1
        CALL OVLCALL
        LXI  H,tfnb             ; вернулись - загрузчика нет
        CALL mfmsg
        MVI  A,1
        STA  mncmd
        JMP  mrh1
mfd8:   POP  PSW
        POP  PSW
        CALL mfmsg
        JMP  mbk2
mfmsg:  PUSH H
        CALL oclr
        POP  H
        CALL oputs
        CALL SC_SHOW
        CALL GETKEY
        JMP  oclr
tfno:   .db  'Нет платы с виртуальным НГМД',0
tferr:  .db  'Не удалось подключить образ к НГМД',0
tfnb:   .db  'На дискете нет загрузчика',0
tfmid:  .db  '@FDD - только в начале пункта',0
; MHARG - на диск, если НЖМД есть.
mhdst:  CALL mhdrd
        RNZ
        MVI  A,M_HDD
        MVI  B,4
        JMP  OVLCALL
; MFNAM -> DE.
mfput:  LXI  H,MFNAM
mfp1:   MOV  A,M
        ORA  A
        RZ
        STAX D
        INX  H
        INX  D
        JMP  mfp1
; MLINE - «@FDD ...»? Z - да. HL, DE целы.
misfd:  PUSH H
        PUSH D
        LXI  H,MLINE
        LXI  D,tfdd
        CALL mpref
        POP  D
        POP  H
        RET
tfdd:   .db  '@FDD'
; Последнее слово MLINE - «/B» или «ИМЯ.COM» - в MFNAM и долой из строки.
mfopt:  LXI  H,MLINE
mfo1:   MOV  A,M
        INX  H
        ORA  A
        JNZ  mfo1
        DCX  H
        CALL mfcut
        LDA  MLINE+4
        CPI  ' '
        RNZ
mfo3:   DCX  H
        MOV  A,M
        CPI  ' '
        JNZ  mfo3
        INX  H                  ; слово
        PUSH H
        MOV  A,M
        INX  H
        CPI  '/'
        JNZ  mfo4
        MOV  A,M
        CPI  'B'
        JNZ  mfo8
        MVI  A,'/'
        JMP  mfo7
mfo4:   MOV  A,M                ; «A:...» - сам диск
        CPI  ':'
        JZ   mfo8
        DCX  H
        LXI  D,MFNAM+2
        MVI  B,9
mfo5:   MOV  A,M
        INX  H
        ORA  A
        JZ   mfo8
        CPI  '.'
        JZ   mfo6
        STAX D
        INX  D
        DCR  B
        JNZ  mfo5
mfo8:   POP  H
        RET
mfo6:   XRA  A
        STAX D
        LXI  D,tcom
        CALL mpref              ; «COM» и конец строки
        JNZ  mfo8
        MVI  A,':'
        STA  MFNAM+1
mfo7:   STA  MFNAM
        POP  H
; Конец строки - HL, пробелы перед ним - долой.
mfcut:  MVI  M,0
        DCX  H
        MOV  A,M
        CPI  ' '
        JZ   mfcut
        INX  H
        RET
tcom:   .db  'COM',0
mrh2:   SHLD mptr
        LDA  mncmd
        CPI  1
        JNZ  mbatch
        CALL mcmdl              ; одна команда: запуск с возвратом (CO 2CF0)
        LDA  MLINE              ; «>ИМЯ» - вложенное меню
        CPI  '>'
        JZ   msubm
        CPI  '@'                ; «@TAPE», «@PRINT», «@KDSAVE» - свои функции FM
        JZ   mintr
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
        CALL mhrs
        LXI  H,CMDBUF
        JMP  RUNCMD

; «@HDD» перед программой - на время: на старте (после программы или сброса)
; FM вернёт дискеты из HDNA/HDNB, поэтому там - те, что были, а в HDTA/HDTB -
; что стоит сейчас (hb2 в ovhdd). Пункт из одних
; «@HDD» - насовсем. mhsv - запомнить, mhrs - вернуть в HDNA/HDNB (и место в
; меню - записать).
mhsv:   XRA  A
        STA  MHSV
        MOV  E,A
        CALL mhs1
        SHLD MHSV+1
        MVI  E,1
        CALL mhs1
        SHLD MHSV+3
        LXI  H,0
        SHLD MHSV+5
        SHLD MHSV+7
        RET
mhs1:   CALL OS_HDG
        INX  H
        RNC
        LXI  H,0
        RET
mhrs:   CALL msave
        LDA  MHSV
        ORA  A
        RZ
        LHLD MHSV+1
        SHLD HDNA
        LHLD MHSV+3
        SHLD HDNB
        LHLD MHSV+5             ; что стоит на время: из середины пакета или
        MVI  E,0                ; то, что уже на диске
        CALL mhr1
        SHLD HDTA
        LHLD MHSV+7
        MVI  E,1
        CALL mhr1
        SHLD HDTB
        RET
mhr1:   MOV  A,H
        ORA  L
        RNZ
        JMP  mhs1
mrel:   PUSH PSW
        CALL PANPTR
        MOV  A,M
        CPI  2
        JNC  mrl1
        POP  PSW
        JMP  DIRLDU
mrl1:   POP  PSW
        RET
; MLINE - «@HDD ...»? Z - да.
mishd:  LXI  H,MLINE
        LXI  D,thdd
        JMP  mpref
thdd:   .db  '@HDD'
; НЖМД есть? Z - да.
mhdrd:  MVI  E,0
        CALL OS_HDG
        SBB  A
        RET
; «@HDD A:ДИСКЕТА» (MLINE) -> MHARG: номер, метка или номер и метка, как в
; ссылке; 0 или пусто - НГМД. C - нет такой (сообщение уже было).
mhdag:  LXI  H,MLINE+4
        CALL mskp
        SHLD mlab
        SUI  'A'
        CPI  2
        JNC  mdnf
        STA  MHARG
        INX  H
        MOV  A,M
        CPI  ':'
        JNZ  mdnf
        INX  H
        CALL mskp
        SHLD mlab
        LXI  D,MLINE+1          ; туда, где её ищет mdisk
        PUSH D
mha1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        ORA  A
        JNZ  mha1
        POP  H
        SHLD mlab
mha2:   MOV  A,M                ; одни нули или пусто - НГМД
        INX  H
        CPI  '0'
        JZ   mha2
        ORA  A
        LXI  H,0
        JZ   mha3
        LHLD MDSK               ; где само меню - не менять
        PUSH H
        CALL mdk1
        LHLD MDSK
        XCHG
        POP  H
        SHLD MDSK
        RC
        XCHG
mha3:   SHLD MHARG+1
        ORA  A
        RET
mskp0:  INX  H
mskp:   MOV  A,M
        CPI  ' '
        JZ   mskp0
        RET
; «@HDD» в середине пакета - команда самой ОС: «9 A:0012» или «HDD A:0012».
; DE - куда. C - нет дискеты.
mhdtx:  PUSH D
        CALL mhdag
        POP  D
        RC
        MVI  A,1
        STA  MHSV
        LHLD MHARG+1
        INX  H
        LDA  MHARG
        ORA  A
        JNZ  mht1
        SHLD MHSV+5
        JMP  mht2
mht1:   SHLD MHSV+7
mht2:   LDA  OSKIND
        DCR  A
        MVI  A,'9'
        STAX D
        JZ   mht3
        LXI  H,thdd+1
        MVI  B,3
        CALL CPYB
        DCX  D
mht3:   INX  D
        MVI  A,' '
        STAX D
        INX  D
        LDA  MHARG
        ADI  'A'
        STAX D
        INX  D
        MVI  A,':'
        STAX D
        INX  D
        LDA  MHARG+2
        CALL HDHEX
        LDA  MHARG+1
        CALL HDHEX
        ORA  A
        RET

; Функции FM без своей клавиши (были СС+6 и СС+7 у CO без НЖМД): «@TAPE» -
; запись отмеченных или выделенного на магнитофон, «@PRINT» - печать
; выделенного файла, «@KDSAVE [D:]» - квазидиск в его образ (плата).
; Прочее после «@» - ничего.
; «@BOOT ИМЯ [/S]» - файл на место C:OS.COM, /S - и в образ (ovset).
mintr:  LDA  MLINE+1
        CPI  'B'
        MVI  A,M_SET
        MVI  B,2
        JZ   mi1
        LDA  MLINE+1
        CPI  'K'
        JNZ  mi0
        LXI  H,MLINE+2
mik:    MOV  A,M                ; ARGK - последняя буква, как у ARGS ядра
        INX  H
        CPI  ' '
        JZ   mik
        CPI  ':'
        JZ   mik
        ORA  A
        JZ   mik1
        STA  ARGK
        JMP  mik
mik1:   MVI  A,M_DISK
        MVI  B,2
        JMP  mi1
mi0:    LDA  MLINE+1
        CPI  'T'
        MVI  A,M_KEYS
        MVI  B,6
        JZ   mi1
        LDA  MLINE+1
        CPI  'P'
        MVI  A,M_VIEW
        MVI  B,4
        JNZ  mout
mi1:    PUSH PSW
        PUSH B
        CALL msave
        CALL mout               ; меню - долой: файлы под ним
        POP  B
        POP  PSW
        CALL OVLCALL
        JMP  SC_SHOW

; Пакет: команды - в MTOK с ВК ПС, конец - 1Ah; C:FM.BAT (CO 2C9E, 3C07).
mbatch: LXI  D,MTOK
        LDA  MFNAM              ; файл из «@FDD» - первой командой
        ORA  A
        JZ   mb1
        CALL mfput
        MVI  A,0Dh
        STAX D
        INX  D
        MVI  A,0Ah
        STAX D
        INX  D
mb1:    LDA  mncmd
        ORA  A
        JZ   mb2
        MOV  A,D                ; ещё строка (до 129 байт) не влезет до MLINE -
        CPI  (MTOK+0E00h) >> 8  ; остальные команды мимо
        JNC  mb2
        LXI  H,mncmd
        DCR  M
        PUSH D
        CALL mcmdl
        CALL mishd
        POP  D
        JNZ  mb5
        CALL mhdtx
        JC   mbk2
        JMP  mb6
mb5:    CALL misfd
        JNZ  mb7
        LXI  H,tfmid
        CALL mfmsg
        JMP  mbk2
mb7:    MVI  C,127
        CALL msub
        RC
mb6:
        MVI  A,0Dh
        STAX D
        INX  D
        MVI  A,0Ah
        STAX D
        INX  D
        JMP  mb1
mb2:    MVI  A,1Ah              ; хвост записи - 1Ah
        STAX D
        INX  D
        MOV  A,E
        ANI  7Fh
        JNZ  mb2
        XCHG
        SHLD mend
        CALL USER0
        LDA  HOME               ; FM.BAT - на доме FM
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
        LDA  HOME               ; с дома FM (у CO - C:), пользователь 0 (CO 3579)
        DCR  A
        STA  RUNDRV
        XRA  A
        STA  RUNUSR
        CALL mhrs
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
; C - «X:» не нашлась (сообщение уже было, экран - на место).
msub:   LDA  MLINE              ; «X:слово» - диск, где «слово.COM»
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
; Пакет - C:FM.BAT для обеих ОС. T-72: «<FM.BAT» - ввод ПКК из файла,
; ПКК читает из него команды. У RDS «<» - только ввод программы
; («ПРОГ <ФАЙЛ»), строка из одного «<ФАЙЛ» ничего не делает; BAT-файл
; запускается по имени - R_RUN снимает «<».
tbat:   .db  '<FM.BAT',0
mptr:   .dw  0
mtp:    .dw  0
mend:   .dw  0
mitm:   .db  0
mhrol:  .db  0
mname:  .ds  16
mcnt:   .db  0
mlab:   .dw  0
mnum:   .dw  0
mhmax:  .dw  0
mhblk:  .dw  0
mhrec:  .db  0
mhsec:  .db  0
mncmd:  .db  0

        END
