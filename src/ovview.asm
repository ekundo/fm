; Накладка M_VIEW: просмотр текста, как у CO (co.asm 2A17, 2F41-3540;
; koi.asm, viewtop.asm). Ф2 - меню кодировки (CO 27FE) - тоже здесь: им
; пользуются и панели.
;
; Просмотр - на весь экран, как правка (своё у FM; CO - в половине соседней
; панели): строка 0 - шапка «Просмотр  D:ИМЯ.ТИП ... Строка N  Колонка N»,
; строки 1-22 - текст, 23 - вопросы и сообщения, 24 - подсказка. Строки разделяет только 0Dh; 0Ah в начале строки съедается;
; длинная строка обрезается; ТАБ - по 8; прочие управляющие - «^X»; 1Ah -
; конец текста.
;
; Файл читается произвольным чтением БДОС (ф. 33) кусками по 8 записей в
; WBUF. CO держит две записи и листает их по кругу; FM для шага назад помнит
; начало каждой 16-й строки (таблица vcp) - видно это только по скорости.
;
; F5 - hex (своё у FM): строка - адрес, 8 байт (16 на всю ширину) и те же
; байты знаками. Верх - запись vhr, байт vhb (кратен байтам строки), с
; верхней строки текста; обратно F5 - к тексту, где он был.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  vview              ; 0 - «3» просмотр
        JMP  vview              ; 1 - (был СС+3 КОИ-7: теперь пункт «7 бит» в Ф2)
        JMP  venc               ; 2 - Ф2 кодировка
        JMP  vhelp              ; 3 - «1» помощь: FM.HLP тем же просмотром
        JMP  vprnt              ; 4 - СС+7 без НЖМД: печать файла (CO 31F1)
        JMP  vhexed             ; 5 - hex-правка из правки «4» (F5), место - HXA+1

VPATW   EQU  WVARS+0B00h        ; образец поиска между просмотрами
ROWD    EQU  23
        INCLUDE ovui.inc
        INCLUDE ovin.inc

CBUF    EQU  WBUF               ; 8 записей файла
VCP     EQU  WBUF+400h          ; начала строк 1, 17, 33... по 3 байта
VCPMAX  EQU  (ESCR-VCP)/3       ; за ними - модуль сдвига строк (M_ESCR)
VROWS   EQU  22
VROW0   EQU  1                  ; первая строка текста на экране

; ==== вход ==========================================================================
; Помощь (CO 2E4E): FM.HLP - где FM.EXT (C:, A:, B:); нет - ничего.
; В развёрнутой шапке вместо имени - « Помощь».
vhelp:  MVI  A,0FFh
        STA  vmask
        LXI  H,tfmhlp
        LXI  D,vfcb+1
        MVI  B,11
vh1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  vh1
        LXI  H,vfcb
        CALL FFIND
        RC
        MVI  C,32               ; FM.HLP - у пользователя 0: и длина, и чтение
        MVI  E,0                ; (с 16 КБ - второй экстент, его ищет БДОС у
        CALL BDOS               ; текущего), так до конца справки
        CALL vsz
        LXI  H,thlpn            ; шапка: « Помощь», без имени
        CALL vttl
        LXI  H,vname
        MVI  B,14
vh2:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  vh2
        JMP  vstart
tfmhlp: .db  'FM      HLP'
thlpn:  .db  ' Помощь    '
tvwn:   .db  ' Просмотр  '
; Заголовок шапки - 11 знаков с HL.
vttl:   LXI  D,vhdl
        MVI  B,11
vtt1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  vtt1
        RET

vhexed: MVI  A,1
        STA  vedf
        XRA  A                  ; выход - к панелям, пока F5 не скажет иначе
        STA  HXA
        JMP  vview
vprnt:  MVI  A,1
        STA  vprm
        MVI  A,0FFh
        JMP  vv00
vview:  MVI  A,0FFh
vv0:    PUSH PSW
        XRA  A
        STA  vprm
        POP  PSW
vv00:   STA  vmask
        CALL CURREC             ; файл под курсором; строка пользователя - нет
        RZ
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        RM
        PUSH H                  ; архив PK2 (печать - любой файл)
        LDA  vprm
        ORA  A
        JNZ  vv1                ; PK2 - свой список (CO 2A30): не делаем
        LDA  vedf
        ORA  A
        JNZ  vv1
        LXI  D,9
        DAD  D
        MOV  A,M
        ANI  7Fh
        CPI  'P'
        JNZ  vv1
        INX  H
        MOV  A,M
        ANI  7Fh
        CPI  'K'
        JNZ  vv1
        INX  H
        MOV  A,M
        ANI  7Fh
        CPI  '2'
        JNZ  vv1
        POP  H
        RET
vv1:    LXI  H,tvwn
        CALL vttl
        POP  H
        PUSH H
        CALL vmkname
        POP  H
        LXI  D,vfcb+1           ; ФУБ: имя без признаков
        MVI  B,8
vv2:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  vv2
        INX  H
        MVI  B,3
vv3:    MOV  A,M
        ANI  7Fh
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  vv3
        MVI  B,24
        XRA  A
vv4:    STAX D
        INX  D
        DCR  B
        JNZ  vv4
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M                ; диск
        INR  A
        STA  vfcb
        INX  H
        MOV  E,M                ; пользователь
        MVI  C,32
        CALL BDOS
        LXI  D,vfcb
        MVI  C,15
        CALL BDOS
        CPI  0FFh
        RZ
        CALL vsz
        LDA  vprm
        ORA  A
        JNZ  vpfile
vstart: MVI  A,M_ESCR           ; сдвиг строк - модуль в хвосте буфера
        CALL OVLOAD
        JNZ  OVBAD
        CALL CURHIDE
        LXI  H,vhsd             ; копии шапки нет - выведется вся
        MVI  B,80
vst9:   MVI  M,0
        INX  H
        DCR  B
        JNZ  vst9
        LDA  vedf               ; экран панелей - в подкачку, на выходе - оттуда
        ORA  A                  ; (hex-правка: после неё - правка или панели
        CZ   SCKEEP             ; заново)
        LXI  H,VPATW            ; образец поиска прошлого просмотра (CO 3646
        MOV  A,M                ; живёт, пока CO в памяти): «V», длина, знаки
        CPI  'V'
        JNZ  vst1
        INX  H
        MOV  A,M
        DCR  A
        CPI  35
        JNC  vst1
        INR  A
        STA  vplen
        MOV  B,A
        LXI  D,vpat
vst0:   INX  H
        MOV  A,M
        STAX D
        INX  D
        DCR  B
        JNZ  vst0
vst1:   LXI  H,0                ; всё - с начала
        SHLD vtop
        SHLD vlast
        XRA  A
        STA  vhs
        STA  vwide
        STA  vcval
        STA  vhex
        LXI  H,VCP              ; строка 1 - с начала файла
        MVI  M,0
        INX  H
        MVI  M,0
        INX  H
        MVI  M,0
        LXI  H,1
        SHLD vcpn
        SHLD vtop
        MVI  A,1                ; место: весь экран
        STA  vwide
        XRA  A
        STA  vbase
        MVI  A,80
        STA  vwid
        LDA  vedf
        ORA  A
        CNZ  xinit
        CALL oclr23
        CALL vbar
        CALL SC_SHOW            ; отклик сразу: подсказки - до чтения файла
        CALL vdraw
; ---- клавиши (CO 2F64) -----------------------------------------------------------
vloop:  CALL SC_SHOW
        MVI  A,3                ; мышь: левая - подпись нижней строки (в
        CALL GETKM              ; тексте - ничего), правая - АР2
        CPI  0FEh
        CZ   vmbar
        LXI  H,vloop
        PUSH H
        CPI  04h                ; F5 - текст / hex
        JZ   khex
        MOV  B,A
        LDA  vhex
        ORA  A
        MOV  A,B
        JNZ  hkeys
        CPI  00h
        JZ   kf1
        CPI  03h
        JZ   kf4
        CPI  1Ah
        JZ   kdn
        CPI  19h
        JZ   kup
        CPI  18h
        JZ   krt
        CPI  08h
        JZ   klf
        CPI  0Ch
        JZ   kwide
        CPI  01h
        JZ   kenc
        CPI  1Fh
        JZ   kline
        CPI  0Ah
        JZ   kfind
        CPI  0Dh
        JZ   knext
        CPI  1Bh
        JZ   vexit
        CPI  02h
        JZ   kf3
        RET                     ; прочие - ничего

; Ф1, Ф4 - на строку. CO двигает видеопамять окна; FM - сдвигом экрана,
; если конца файла на экране нет, иначе - окно заново.
kf1:    LHLD vtop               ; Ф1: на строку вверх
        DCX  H
        MOV  A,H
        ORA  L
        RZ
        SHLD vtop
        CALL vfast
        JNZ  vdraw
        LHLD vtop
        CALL vseek
        MVI  A,2
        CALL vscrl
        MVI  A,VROW0
        JMP  vone
kf4:    LDA  veof               ; Ф4: на строку вниз
        ORA  A
        RNZ
        LHLD vtop
        INX  H
        SHLD vtop
        CALL vfast
        JNZ  vdraw
        LHLD vtop
        LXI  D,VROWS-1
        DAD  D
        CALL vseek
        MVI  A,1
        CALL vscrl
        MVI  A,VROW0+VROWS-1
; Строка файла с текущего места - в строку экрана A; шапка - заново.
vone:   STA  vrow
        CALL vhead
        MVI  A,1                ; Р/Л: строка прокрутки - с русского (CO 3259)
        STA  vrus
        CALL vline
        JNC  von1
        MVI  A,1
        STA  veof
von1:   LDA  vbase
        MOV  E,A
        LDA  vrow
        MOV  D,A
        LXI  H,vlb
        MVI  A,R_NORM
        JMP  SC_PUTS
; Z - можно двигать: конца на экране нет.
vfast:  LDA  veof
        ORA  A
        RET

; Сдвиг окна на строку: A=1 - вверх (Ф4), 2 - вниз (Ф1). Модуль M_ESCR (как
; у правки): без блиттера - портом 3, шапка и подвал не мигают; с блиттером
; - COPY. Строка, которая освободилась, - фоном: её выведет vone.
vscrl:  MVI  C,0
        MVI  B,VROWS-1
        JMP  ESCR
kdn:    LDA  veof               ; ↓: страница вперёд (нижняя - верхней)
        ORA  A
        RNZ
        LHLD vtop
        LXI  D,VROWS-1
        DAD  D
        SHLD vtop
        JMP  vdraw
kup:    LHLD vtop               ; ↑: страница назад, не выше начала
        LXI  D,-(VROWS-1)
        DAD  D
        JC   ku1
        LXI  H,1
ku1:    MOV  A,H
        ORA  L
        JNZ  ku2
        INX  H
ku2:    JMP  vtset
; Верх окна - строка HL; та же - ничего не рисовать (↑ на первой странице).
vtset:  XCHG
        LHLD vtop
        MOV  A,L
        CMP  E
        JNZ  vts1
        MOV  A,H
        CMP  D
        RZ
vts1:   XCHG
        SHLD vtop
        JMP  vdraw
krt:    LDA  vhs                ; →, ←: сдвиг по 16, по кругу 0..240
        ADI  16
        STA  vhs
        JMP  vdraw
klf:    LDA  vhs
        SUI  16
        STA  vhs
        JMP  vdraw
; ↖: в начало текста (на весь экран просмотр и так).
kwide:  LXI  H,1
        JMP  vtset
; Ф2: кодировка, затем перерисовать. В просмотре пятый пункт - «7 бит»
; (старший разряд долой, был СС+3 «Просм7» у CO; включён - пункт «8 бит»):
; строки другие - просмотр с начала.
kenc:   LDA  vmask
        CPI  7Fh
        MVI  A,'7'
        JNZ  ke1
        INR  A
ke1:    STA  menc7
        XRA  A
        STA  vtgf
        MVI  A,6
        STA  vencd
        CALL venc0
        MVI  A,5
        STA  vencd
        LDA  vtgf
        ORA  A
        JZ   vdraw
        LDA  vhex
        ORA  A
        JNZ  vdraw
        POP  H                  ; мимо vloop: vst1 входит в него сам
        JMP  vst1
vencd:  .db  5
vtgf:   .db  0

; СТР: к строке по номеру (CO 2EDB).
kline:  CALL oclrv
        LXI  H,tline
        CALL oputs
        MVI  A,4
        STA  oimax
        CALL oinput
        PUSH PSW
        CALL oclrv
        POP  PSW
        ORA  A
        RZ
        MOV  B,A
        LXI  D,obuf
        LXI  H,0
kl1:    LDAX D                  ; цифры не проверяются, как у CO
        SUI  '0'
        PUSH D
        DAD  H
        PUSH H
        DAD  H
        DAD  H
        POP  D
        DAD  D
        MOV  E,A
        MVI  D,0
        DAD  D
        POP  D
        INX  D
        DCR  B
        JNZ  kl1
        MOV  A,H
        ORA  L
        JNZ  kl2
        INX  H
kl2:    SHLD vtop
        JMP  vdraw
tline:  .db  'Номер строки - ',0

; ПС: поиск подстроки (CO 2FEA), дальше - как ВК.
kfind:  CALL oclrv
        LXI  H,tfind
        CALL oputs
        MVI  A,35
        STA  oimax
        CALL oinput
        PUSH PSW
        CALL oclrv
        POP  PSW
        ORA  A
        RZ                      ; пусто - образец прежний, искать не нужно
        STA  vplen
        MOV  B,A
        LXI  H,VPATW            ; и в окно КД - до следующего просмотра
        MVI  M,'V'
        INX  H
        MOV  M,A
        INX  H
        XCHG
        LXI  H,obuf
        PUSH B
kfi0:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  kfi0
        POP  B
        LXI  H,obuf
        LXI  D,vpat
kfi1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  kfi1
; ВК: следующее вхождение, со строки за верхней (CO 3007). Сравнение байтов
; как есть, без отката: «ab» в «aab» не найдётся - как у CO.
knext:  LDA  vhex
        ORA  A
        JNZ  hnext
        CALL oclrv
        LDA  veof
        ORA  A
        RNZ
        LHLD vtop
        INX  H
        SHLD vsl
        CALL vseek
        XCHG
        LHLD vsl
        CALL vcmp16
        JNZ  vdraw              ; за концом - нечего
; Пока ничего не совпало - быстрый круг в регистрах: HL - vptr, DE - vleft,
; B - vmask, C - первый знак образца.
knf:    LHLD vleft
        XCHG
        LHLD vptr
        LDA  vmask
        MOV  B,A
        LDA  vpat
        MOV  C,A
knf1:   MOV  A,D
        ORA  E
        JZ   knfr
        DCX  D
        MOV  A,M
        INX  H
        ANA  B
        CMP  C
        JZ   knfm
        CPI  0Dh
        JZ   knfc
        CPI  1Ah                ; не нашлось - наверх строка, где кончился
        JNZ  knf1               ; текст (CO 2FD0: 329C, 32C3)
        JMP  kn3
knfc:   PUSH H
        LHLD vsl
        INX  H
        SHLD vsl
        POP  H
        JMP  knf1
knfr:   SHLD vptr               ; кусок кончился: vgetc читает следующий, знак
        XCHG                    ; - обратно
        SHLD vleft
        CALL vgetc
        LHLD vptr
        DCX  H
        SHLD vptr
        LHLD vleft
        INX  H
        SHLD vleft
        JMP  knf
knfm:   SHLD vptr               ; первый совпал - дальше по знаку
        XCHG
        SHLD vleft
        MVI  C,1
        JMP  kn4
kn1:    PUSH B
        CALL vgetc
        POP  B
        CPI  1Ah
        JZ   kn3
        CPI  0Dh
        JNZ  kn2
        LHLD vsl
        INX  H
        SHLD vsl
kn2:    MOV  B,A
        LXI  H,vpat
        MOV  E,C
        MVI  D,0
        DAD  D
        MOV  A,M
        CMP  B
        JNZ  knf                ; не совпал - знак мимо (без отката, как CO)
        MOV  C,E
        INR  C
kn4:    LDA  vplen
        CMP  C
        JNZ  kn1
kn3:    LHLD vsl                ; нашлось - эта строка наверх
        SHLD vtop
        JMP  vdraw
tfind:  .db  ' Поиск подстроки - ',0
vsl:    .dw  0
vplen:  .db  1                  ; образец (CO 3646): сначала « »
vpat:   .db  ' '
        .ds  35

; АР2: выход (CO 3165) - закрыть, вернуть экран.
vexit:  POP  H                  ; мимо vloop
        LXI  D,vfcb
        MVI  C,16
        CALL BDOS
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        CALL oclrv
        CALL ESCR+3             ; сдвиг экрана - снова FFh
        JMP  SCBACK


; ==== печать (CO 2F91, 31DC, 3099, 30E9, 30D5, 31F1) ============================
; Режим - меню в строке 23 (CO 3690): 1 - как есть, 2 - в набор 8, 3 -
; в альтернативный код ГОСТа (по умолчанию). Байт - в порт принтера
; напрямую, как монитор T-72 F87C: ВВ55 №2, порт 05 разряд 0 - «занят»,
; 07 - данные, разряд 4 порта 05 - строб. Пока принтер занят - опрос
; клавиатуры: АР2 прерывает (готов всё время - прервать нечем, как у CO).
vpmenu: CALL oclrv
        LXI  H,mprn
        LXI  D,0403h
        CALL omenu
        CPI  1Bh
        STC
        RZ
        STA  vpmode
        ORA  A
        RET
mprn:   .db  'Печать',0,'Прямой вывод',0,'В набор 8',0,'В альт. код ГОСТа',0

; Байт A - на принтер; A цел. CY - прервали (АР2).
vpbyte: STA  vpch
        PUSH H
        PUSH D
        PUSH B
        MOV  C,A
        LDA  vpmode
        CPI  1
        JZ   vpb5
        LDA  VENC               ; шаг 1 - по виду просмотра (CO 30E9)
        CPI  'L'
        JZ   vpb1
        CPI  'S'
        JNZ  vpb3
        MOV  A,C                ; РУС: 40-7F -> +80, C0-FF -> -80
        CPI  40h
        JC   vpb3
        CPI  80h
        JC   vpb0
        CPI  0C0h
        JC   vpb3
vpb0:   XRI  80h
        MOV  C,A
        JMP  vpb3
vpb1:   MOV  A,C                ; Р/Л: 60-7F -> +80, C0-DF -> -60, E0-FF -> -20
        CPI  60h
        JC   vpb3
        CPI  80h
        JC   vpb0
        CPI  0C0h
        JC   vpb3
        CPI  0E0h
        JNC  vpb2
        SUI  60h
        MOV  C,A
        JMP  vpb3
vpb2:   SUI  20h
        MOV  C,A
vpb3:   LDA  vpmode             ; шаг 2 - КОИ-8 -> альтернативный (CO 30D5)
        CPI  3
        JNZ  vpb5
        MOV  A,C
        ORA  A
        JP   vpb5
        ANI  7Fh
        MOV  E,A
        MVI  D,0
        LXI  H,tgost
        DAD  D
        MOV  C,M
vpb5:   IN   05h                ; занят - ждать, слушая АР2 (CO 3099)
        RRC
        JNC  vpb6
        CALL OS_KEY
        CPI  1Bh
        JNZ  vpb5
        STC
        JMP  vpb9
vpb6:   MVI  A,0FFh             ; монитор T-72 F87C
        OUT  05h
vpb7:   IN   05h
        RRC
        JC   vpb7
        MOV  A,C
        OUT  07h
        MVI  A,0EFh
        OUT  05h
        MVI  A,0FFh
        OUT  05h
        ORA  A
vpb9:   POP  B
        POP  D
        POP  H
        LDA  vpch
        RET
vpch:   .db  0
; КОИ-8 80h-FFh -> альтернативный код (CO 0103-0182, байт в байт).
tgost:  .db  0C0h,0C1h,0C2h,0C3h,0C4h,0C5h,0C6h,0C7h,0C8h,0C9h,0CAh,0CBh,0CCh,0CDh,0CEh,0CFh
        .db  0D0h,0D1h,0D2h,0D3h,0D4h,0D5h,0D6h,0D7h,0D8h,0D9h,0DAh,0DBh,0DCh,0DDh,0DEh,0DFh
        .db  0F0h,0F1h,0F2h,0F3h,0F4h,0F5h,0F6h,0F7h,0F8h,0F9h,0FAh,0FBh,0FCh,0FDh,0FEh,09Ah
        .db  0B0h,0B1h,0B2h,0B3h,0B4h,0B5h,0B6h,0B7h,0B8h,0B9h,0BAh,0BBh,0BCh,0BDh,0BEh,0BFh
        .db  0EEh,0A0h,0A1h,0E6h,0A4h,0A5h,0E4h,0A3h,0E5h,0A8h,0A9h,0AAh,0ABh,0ACh,0ADh,0AEh
        .db  0AFh,0EFh,0E0h,0E1h,0E2h,0E3h,0A6h,0A2h,0ECh,0EBh,0A7h,0E8h,0EDh,0E9h,0E7h,0EAh
        .db  09Eh,080h,081h,096h,084h,085h,094h,083h,095h,088h,089h,08Ah,08Bh,08Ch,08Dh,08Eh
        .db  08Fh,09Fh,090h,091h,092h,093h,086h,082h,09Ch,09Bh,087h,098h,09Dh,099h,097h,0FFh

; Ф3 в просмотре: N строк с верхней строки окна; потом окно - с первой
; ненапечатанной (CO 2F91-2FB8).
kf3:    CALL vpmenu
        JC   oclrv
        CALL oclrv
        LXI  H,tcnt
        CALL oputs
        MVI  A,5
        STA  oimax
        CALL oinput
        MVI  A,14
        STA  oimax
        LXI  H,0                ; первые 4 знака - десятичное (CO 207E)
        LXI  D,obuf
        LDA  olen
        CPI  5
        JC   kp1
        MVI  A,4
kp1:    ORA  A
        JZ   kp3
        MOV  B,A
kp2:    PUSH B
        PUSH D
        MOV  D,H
        MOV  E,L
        DAD  H
        DAD  H
        DAD  D
        DAD  H
        POP  D
        LDAX D
        INX  D
        SUI  '0'
        MOV  C,A
        MVI  B,0
        DAD  B
        POP  B
        DCR  B
        JNZ  kp2
kp3:    SHLD vpcnt
        CALL SC_SHOW
        LHLD vtop
        CALL vseek
        SHLD vtop
kp4:    LHLD vpcnt
        MOV  A,H
        ORA  L
        JZ   kp9
        DCX  H
        SHLD vpcnt
kp5:    CALL vgetc
        CPI  1Ah
        JZ   kp9                ; конец текста
        CALL vpbyte
        JC   kp8
        CPI  0Dh
        JNZ  kp5
        LHLD vtop
        INX  H
        SHLD vtop
        JMP  kp4
kp8:    LHLD vtop               ; прервали: строка - в счёт (CO 308F)
        INX  H
        SHLD vtop
kp9:    CALL vdraw
        JMP  oclrv
tcnt:   .db  ' Сколько строк печатать - ',0

; Печать файла из панели (СС+7 без НЖМД, CO 31F1): весь файл потоком до 1Ah
; или конца файла; «Печать» в строке 23.
vpfile: CALL CURHIDE
        XRA  A
        STA  vcval
        CALL vpmenu
        JC   vpf9
        CALL oclrv
        LXI  H,tprn
        CALL oputs
        CALL SC_SHOW
        LXI  H,0
        XRA  A
        CALL vsetp
vpf1:   CALL vgetc
        CPI  1Ah
        JZ   vpf9
        CALL vpbyte
        JNC  vpf1
vpf9:   LXI  D,vfcb
        MVI  C,16
        CALL BDOS
        LXI  D,0080h
        MVI  C,26
        CALL BDOS
        CALL oclrv
        JMP  SC_SHOW
tprn:   .db  'Печать',0
vprm:   .db  0
vpmode: .db  3
vpcnt:  .dw  0

; ==== Ф2: кодировка (CO 27FE, 0CF1) ===============================================
venc:   CALL CURHIDE
        LHLD CLLEN              ; набранная команда переживает меню (CO 27F5
        PUSH H                  ; печатает DF14 заново): CLLEN, CLPOS, CLACT,
        LHLD CLLEN+2            ; HIDX - как были
        PUSH H
        CALL venc0
        POP  H
        SHLD CLLEN+2
        POP  H
        SHLD CLLEN
        CALL DRAWCMD
        JMP  SC_SHOW
venc0:  LDA  VENC               ; выбран - нынешний
        LXI  H,vencl
        MVI  E,1
ve1:    CMP  M
        JZ   ve2
        INX  H
        INR  E
        MOV  B,A
        MOV  A,E
        CPI  5
        MOV  A,B
        JC   ve1
        MVI  E,4
ve2:    LXI  H,menc
        LDA  vencd
        MOV  D,A
        CALL omenu
        CPI  1Bh
        JZ   ve9
        CPI  5
        JZ   vtog
        MOV  E,A
        MVI  D,0
        LXI  H,vencl-1
        DAD  D
        MOV  A,M
        STA  VENC
        MOV  A,E                ; метка - 3 знака пункта
        DCR  A
        MOV  L,A
        ADD  A
        ADD  L
        MOV  E,A
        LXI  H,vencn
        DAD  D
        LXI  D,TCLAB
        MVI  B,3
ve3:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ve3
ve9:    LXI  H,TCLAB            ; метка - в строке 23, колонке 76
        LXI  D,174Ch
        MVI  A,R_CMD
        JMP  SC_PUTS
vtog:   LXI  H,vmask
        MOV  A,M
        XRI  80h
        MOV  M,A
        STA  vtgf
        JMP  ve9
menc:   .db  0,'R/L',0,'RUS',0,'LAT',0,'K-8',0
menc7:  .db  '7 бит',0
vencl:  .db  'LST8'
vencn:  .db  'R/LRUSLATK-8'

; Строка 23 целиком - чисто, справа - метка кодировки.
oclr23: LXI  D,1700h
        MVI  B,1
        MVI  C,80
        MVI  A,R_CMD
        CALL SC_FILL
        JMP  ve9
; Строка 23 с колонки 3 - чисто; командная строка не трогается.
oclrv:  MVI  A,3
        CALL oclrf
        MVI  A,3
        STA  ocx
        RET

;==== hex ==========================================================================
khex:   LDA  vedf
        ORA  A
        JNZ  xback
        LDA  vhex
        XRI  1
        STA  vhex
        JZ   khx1               ; к тексту - где был
        LHLD vtop               ; в hex - с верхней строки текста
        CALL vseek
        CALL vgetp
        CALL halign
khx1:   CALL oclrv
        CALL vbar
        JMP  vdraw
; Байтов в строке: 8, на всю ширину - 16.
hbpl:   LDA  vwid
        CPI  80
        MVI  A,16
        RZ
        MVI  A,8
        RET
; Верх - запись HL, байт A вниз до начала строки.
halign: MOV  B,A
        CALL hbpl
        DCR  A
        CMA
        ANA  B
        STA  vhb
        SHLD vhr
        RET
; Клавиши hex.
hkeys:  MOV  B,A
        LDA  vedf
        ORA  A
        MOV  A,B
        JNZ  xkeys
        CPI  00h
        JZ   hup1
        CPI  03h
        JZ   hdn1
        CPI  1Ah
        JZ   hpgd
        CPI  19h
        JZ   hpgu
        CPI  0Ch
        JZ   hwide
        CPI  01h
        JZ   kenc
        CPI  1Fh
        JZ   haddr
        CPI  0Ah
        JZ   kfind
        CPI  0Dh
        JZ   knext
        CPI  1Bh
        JZ   vexit
        CPI  02h
        JZ   kf3
        RET
hwide:  CALL hsv                ; ↖: в начало
        LXI  H,0
        SHLD vhr
        XRA  A
        STA  vhb
        JMP  hpg9
; Ф1, Ф4 в hex - на строку сдвигом экрана (vscrl), новая строка - одна.
hup1:   CALL hsv
        CALL hup
        CALL hchg
        RZ
        MVI  A,2
        CALL vscrl
        XRA  A
        JMP  hone
hdn1:   CALL hsv
        CALL hdn
        CALL hchg
        RZ
        MVI  A,1
        CALL vscrl
        MVI  A,VROWS-1
hone:   PUSH PSW                ; строка A окна; байты - как есть (как hdraw)
        LDA  vmask
        STA  hsvm
        MVI  A,0FFh
        STA  vmask
        POP  PSW
        CALL hrowa
        LDA  hsvm
        STA  vmask
        JMP  hhdr
; Строка A окна - заново (hbpl байт в строке).
hrowa:  PUSH PSW
        CALL hbpl
        MOV  B,A
        POP  PSW
        MOV  C,A
        ADI  VROW0
        STA  vrow
        LHLD vhr
        LDA  vhb
hra1:   DCR  C
        JM   hra2
        ADD  B
        CPI  128
        JC   hra1
        SUI  128
        INX  H
        JMP  hra1
hra2:   CALL vsetp
        JMP  hrow
hsv:    LHLD vhr
        SHLD hsvr
        LDA  vhb
        STA  hsvb
        RET
; Z - верх окна не сдвинулся.
hchg:   LHLD vhr
        XCHG
        LHLD hsvr
        MOV  A,L
        XRA  E
        MOV  B,A
        MOV  A,H
        XRA  D
        ORA  B
        MOV  B,A
        LDA  vhb
        LXI  H,hsvb
        XRA  M
        ORA  B
        RET
hsvr:   .dw  0
hsvb:   .db  0
hsvm:   .db  0
hpgd:   CALL hsv                ; на краю файла окно то же - не рисовать
        MVI  C,VROWS-1
hpd1:   PUSH B
        CALL hdn
        POP  B
        DCR  C
        JNZ  hpd1
hpg9:   CALL hchg
        RZ
        JMP  vdraw
hpgu:   CALL hsv
        MVI  C,VROWS-1
hpu1:   PUSH B
        CALL hup
        POP  B
        DCR  C
        JNZ  hpu1
        JMP  hpg9
; Верх - на строку вниз, пока следующая строка в файле.
hdn:    CALL hbpl
        LXI  H,vhb
        ADD  M
        LHLD vhr
        CPI  128
        JC   hdn2
        SUI  128
        INX  H
hdn2:   PUSH PSW
        XCHG
        LHLD vsize
        XCHG
        CALL vcmp16             ; HL < vsize - можно
        JNC  hdn3
        POP  PSW
        STA  vhb
        SHLD vhr
        RET
hdn3:   POP  PSW
        RET
; На строку вверх, не выше начала.
hup:    LHLD vhr
        LDA  vhb
        MOV  B,A
        ORA  H
        ORA  L
        RZ
        CALL hbpl
        MOV  C,A
        MOV  A,B
        SUB  C
        JNC  hup2
        ADI  128
        DCX  H
hup2:   STA  vhb
        SHLD vhr
        RET

; Окно hex: шапка «Адрес XXXXX  Длина XXXXX», 22 строки с vhr/vhb.
hdraw:  CALL hhdr
        LDA  vmask              ; байты - как есть, и для КОИ-7
        PUSH PSW
        MVI  A,0FFh
        STA  vmask
        LHLD vhr
        LDA  vhb
        CALL vsetp
        MVI  A,VROW0
        STA  vrow
hd0:    CALL hrow
        LDA  vrow
        INR  A
        STA  vrow
        CPI  VROW0+VROWS
        JC   hd0
        POP  PSW
        STA  vmask
        LDA  vedf
        ORA  A
        RZ
        JMP  xmark
; Шапка: адрес верха (в правке - курсора), длина, «*» - есть незаписанные.
hhdr:   LDA  vedf
        ORA  A
        LHLD vhr
        LDA  vhb
        JZ   hh1
        LHLD vxr
        LDA  vxb
hh1:    LXI  D,hhad
        CALL hx5
        LXI  H,hhln
        XCHG
        LHLD vsize
        XRA  A
        CALL hx5
        LDA  vdn
        ORA  A
        MVI  A,' '
        JZ   hh2
        MVI  A,'*'
hh2:    STA  hhln+7
        LXI  H,hhead
        JMP  vhput
; Строка vrow с места чтения (за концом файла - пустая).
hrow:   LXI  H,vlb              ; строка - пробелами
        LDA  vwid
        MOV  B,A
hd2:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  hd2
        MVI  M,0
        CALL vgetp              ; за концом файла - пустая
        PUSH H
        PUSH PSW
        XCHG
        LHLD vsize
        XCHG
        CALL vcmp16
        JNC  hd8
        POP  PSW
        POP  H
        LXI  D,vlb
        CALL hx5                ; адрес
        CALL hbpl
        MOV  C,A                ; C - байтов, B - номер байта
        MVI  B,0
hd3:    PUSH B
        CALL vgetc
        POP  B
        PUSH PSW
        MOV  A,B                ; hex: колонка 6 + 3i (16: 10 + 3i, +1 после 8-го:
        ADD  A                  ; после адреса 5 пробелов, перед знаками 6)
        ADD  B
        ADI  6
        MOV  E,A
        MOV  A,C
        CPI  16
        JNZ  hd4
        MOV  A,E
        ADI  4
        MOV  E,A
        MOV  A,B
        CPI  8
        JC   hd4
        INR  E
hd4:    MVI  D,0
        LXI  H,vlb
        DAD  D
        POP  PSW
        PUSH PSW
        CALL hxb
        MOV  A,C                ; знак: к правому краю, колонка 32 (16: 64) + i
        CPI  16
        MVI  A,32
        JNZ  hd5
        MVI  A,64
hd5:    ADD  B
        MOV  E,A
        MVI  D,0
        LXI  H,vlb
        DAD  D
        POP  PSW
        CPI  20h
        JC   hd6
        CPI  7Fh
        JNZ  hd7
hd6:    MVI  A,'.'
hd7:    MOV  M,A
        INR  B
        MOV  A,B
        CMP  C
        JNZ  hd3
        JMP  hd9
hd8:    POP  PSW
        POP  H
hd9:    LDA  vbase
        MOV  E,A
        LDA  vrow
        MOV  D,A
        LXI  H,vlb
        MVI  A,R_NORM
        JMP  SC_PUTS
hhead:  .db  'Адрес '
hhad:   .db  '00000  Длина '
hhln:   .db  '00000      ',0
; Адрес записи HL, байта A - 5 цифр в DE..; DE - за ними.
hx5:    MOV  C,A
        MOV  A,H                ; разряды 16-19: H >> 1
        RAR
        CALL hxn
        MOV  A,H                ; 12-15: (HL >> 5)
        RLC
        RLC
        RLC
        ANI  08h
        MOV  B,A
        MOV  A,L
        RLC
        RLC
        RLC
        ANI  07h
        ORA  B
        CALL hxn
        MOV  A,L                ; 8-11: L >> 1
        RAR
        CALL hxn
        MOV  A,L                ; 4-7: (L & 1) << 3 | b >> 4
        ANI  1
        RLC
        RLC
        RLC
        MOV  B,A
        MOV  A,C
        RRC
        RRC
        RRC
        RRC
        ANI  07h
        ORA  B
        CALL hxn
        MOV  A,C
        JMP  hxn
; Байт A - две цифры в (HL), (HL+1).
hxb:    PUSH PSW
        RRC
        RRC
        RRC
        RRC
        CALL hxd
        MOV  M,A
        INX  H
        POP  PSW
        CALL hxd
        MOV  M,A
        RET
; Цифра младшей тетрады A - в (DE)++.
hxn:    CALL hxd
        STAX D
        INX  D
        RET
hxd:    ANI  0Fh
        ADI  90h                ; 0-9 -> '0'-'9', A-F -> 'A'-'F'
        DAA
        ACI  40h
        DAA
        RET

; СТР: к адресу (hex, до 5 цифр).
haddr:  LHLD vsize              ; пустой файл - некуда
        MOV  A,H
        ORA  L
        RZ
        CALL oclrv
        LXI  H,taddr
        CALL oputs
        MVI  A,5
        STA  oimax
        CALL oinput
        PUSH PSW
        CALL oclrv
        POP  PSW
        ORA  A
        RZ
        MOV  B,A
        LXI  D,obuf
        LXI  H,0                ; HL:C - 20 разрядов: HL - старшие 16, C - младшие 4
        MVI  C,0
ha1:    LDAX D
        CPI  'a'                ; a-f - как A-F
        JC   ha0
        ANI  0DFh
ha0:    SUI  '0'
        CPI  10
        JC   ha2
        SUI  'A'-'0'-10
        CPI  16
        RNC                     ; не цифра - ничего
ha2:    PUSH PSW                ; (HL:C) << 4 | цифра
        MOV  A,C
        PUSH PSW
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        POP  PSW
        ORA  L
        MOV  L,A
        POP  PSW
        MOV  C,A
        INX  D
        DCR  B
        JNZ  ha1
        ; адрес = HL*16 + C: запись = адрес >> 7 = HL >> 3, байт = (L & 7) << 4 | C
        MOV  A,L
        ANI  07h
        RLC
        RLC
        RLC
        RLC
        ORA  C
        PUSH PSW
        MVI  B,3
ha3:    MOV  A,H
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        DCR  B
        JNZ  ha3
        XCHG                    ; за концом - на последнюю запись
        LHLD vsize
        DCX  H
        XCHG
        CALL vcmp16
        JC   ha4
        JZ   ha4
        XCHG
        POP  PSW
        XRA  A
        PUSH PSW
ha4:    POP  PSW
        CALL xseta
        CALL halign
        JMP  vdraw
taddr:  .db  'Адрес (hex) - ',0

; ВК в hex: образец со строки за верхней (как в тексте), байты как есть, с
; откатом; нашёлся - его строка наверх. Нет - верх прежний.
hnext:  CALL oclrv
        LDA  vmask
        PUSH PSW
        MVI  A,0FFh
        STA  vmask
        CALL hbpl
        LXI  H,vhb
        ADD  M
        LHLD vhr
        CPI  128
        JC   hn1
        SUI  128
        INX  H
hn1:    CALL vsetp
hn2:    CALL vgetp              ; кандидат
        SHLD hcr
        STA  hcb
        XCHG
        LHLD vsize
        XCHG
        CALL vcmp16
        JNC  hn9                ; конец файла - нет
        CALL vgetc
        LXI  H,vpat
        CMP  M
        JNZ  hn2
        MVI  C,1
hn3:    LDA  vplen
        CMP  C
        JZ   hn8                ; весь совпал
        PUSH B
        CALL vgetp              ; хвост за концом файла - не совпадение
        XCHG
        LHLD vsize
        XCHG
        CALL vcmp16
        POP  B
        JNC  hn9
        PUSH B
        CALL vgetc
        POP  B
        LXI  H,vpat
        MOV  E,C
        MVI  D,0
        DAD  D
        CMP  M
        JNZ  hn4
        INR  C
        JMP  hn3
hn4:    LHLD hcr                ; откат: кандидат + 1
        LDA  hcb
        CALL vsetp
        CALL vgetc
        JMP  hn2
hn8:    LHLD hcr
        LDA  hcb
        CALL xseta
        CALL halign
hn9:    POP  PSW
        STA  vmask
        JMP  vdraw
hcr:    .dw  0
hcb:    .db  0
vhex:   .db  0
vhr:    .dw  0
vhb:    .db  0

; ==== экран =========================================================================
; Подсказка просмотра (CO VWBAR 05AD): 80 знаков, без негатива.
; Как строка функций панелей (NC): клавиша - белым на чёрном, подпись -
; чёрным на голубом (BARDRW).
vbar:   CALL vbsel
        LXI  D,1800h
        JMP  BARDRW
vmbar:  CALL vbsel              ; подписи - те, что на экране (у hex
        JMP  obar               ; длины слов другие)
vbsel:  LXI  H,tvbar
        LXI  D,tvk
        LDA  vhex
        ORA  A
        RZ
        LXI  H,thbar
        LDA  vedf
        ORA  A
        RZ
        LXI  H,txbar
        LXI  D,txk
        RET
tvk:    .db  00h,01h,02h,03h,04h,1Fh,0Ah,0Dh,1Bh   ; клавиши подписей tvbar, thbar
txk:    .db  00h,01h,03h,04h,1Fh,09h,0Ah,0Dh,1Bh   ; ... txbar
        INCLUDE ovbar.inc
; Ф1, Ф4 - «Строк↑↓» (на строку), в редакторе те же клавиши - «Лист↑↓» (на
; экран). Строка - 80 колонок, поэтому между подписями один пробел.
tvbar:  .db  1,'F1',2,'Строк',18h
        .db  1,' F2',2,'Шрифт'
        .db  1,' F3',2,'Печать'
        .db  1,' F4',2,'Строк',19h
        .db  1,' F5',2,'Hex'
        .db  1,' CTP',2,'Номер'
        .db  1,' ПС',2,'Поиск'
        .db  1,' ВК',2,'Следующий'
        .db  1,' АР2',2,'Выход  '
        .db  0
thbar:  .db  1,'F1',2,'Строк',18h
        .db  1,' F2',2,'Шрифт'
        .db  1,' F3',2,'Печать'
        .db  1,' F4',2,'Строк',19h
        .db  1,' F5',2,'Текст'
        .db  1,' CTP',2,'Адрес'
        .db  1,' ПС',2,'Поиск'
        .db  1,' ВК',2,'Следующий'
        .db  1,' АР2',2,'Выход'
        .db  0
txbar:  .db  1,'F1',2,'Лист',18h
        .db  1,' F2',2,'Запись'
        .db  1,' F4',2,'Лист',19h
        .db  1,' F5',2,'Текст'
        .db  1,' CTP',2,'Адрес'
        .db  1,' ТАБ',2,'Знаки'
        .db  1,' ПС',2,'Поиск'
        .db  1,' ВК',2,'Следующий'
        .db  1,' АР2',2,'Выход'
        .db  0

; Окно целиком: шапка и 20 строк с vtop (за концом - vtop на последней).
vdraw:  LDA  vhex
        ORA  A
        JNZ  hdraw
        LHLD vtop
        CALL vseek
        SHLD vtop
        XRA  A
        STA  veof
        CALL vhead
        MVI  A,1                ; Р/Л: окно целиком - с русского (CO 33C9)
        STA  vrus
        MVI  A,VROW0
        STA  vrow
vd1:    LDA  veof
        ORA  A
        JZ   vd2
        LDA  vbase              ; за концом - пусто, все строки разом
        MOV  E,A
        LDA  vrow
        MOV  D,A
        CMA
        ADI  VROW0+VROWS+1
        MOV  B,A
        LDA  vwid
        MOV  C,A
        MVI  A,R_NORM
        JMP  SC_FILL
vd2:    CALL vline
        JNC  vd2a
        MVI  A,1
        STA  veof
vd2a:   LDA  vbase
        MOV  E,A
        LDA  vrow
        MOV  D,A
        LXI  H,vlb
        MVI  A,R_NORM
        CALL SC_PUTS
vd3:    LDA  vrow
        INR  A
        STA  vrow
        CPI  VROW0+VROWS
        JC   vd1
        RET
vrow:   .db  0

; Шапка, как у правки: заголовок, имя, «Строка N  Колонка N» (верхняя строка
; окна и первая видимая колонка).
vhead:  LXI  H,vhnum
        SHLD vdp
        LHLD vtop
        LXI  D,-10000
        CALL vdig
        LXI  D,-1000
        CALL vdig
        LXI  D,-100
        CALL vdig
        LXI  D,-10
        CALL vdig
        LXI  D,-1
        CALL vdig
        LXI  H,vhsh
        SHLD vdp
        LDA  vhs
        MOV  L,A
        MVI  H,0
        INX  H
        LXI  D,-100
        CALL vdig
        LXI  D,-10
        CALL vdig
        LXI  D,-1
        CALL vdig
        LXI  H,vhnum
        MVI  B,4
        CALL vblank
        LXI  H,vhsh
        MVI  B,2
        CALL vblank
        LXI  H,thead
; Шапка: левая часть (заголовок, имя) и правая HL с колонки 50.
; Шапка - только изменившиеся знаки (копия строки 0 - vhsd), сразу за
; лучом: драйвер заливает фон куска, потом рисует знаки, и вся строка из 80
; знаков рисуется дольше кадра - луч застаёт её пустой. Левая часть - vhdl
; (колонки 0..49), правая - HL (50..79).
vhput:  SHLD vhr2
        MVI  A,0FFh
        STA  vfc
        LXI  H,vhdl
        MVI  E,0
        CALL vcmp
        LHLD vhr2
        MVI  E,50
        CALL vcmp
        LDA  vfc
        INR  A
        RZ
        CALL HSYNC
        LXI  H,vhdl
        MVI  E,0
        MVI  B,50
        CALL vout
        LHLD vhr2
        MVI  E,50
        MVI  B,80
; Колонки vfc..vlc куска HL (колонки E..B-1) - на экран, если там есть.
vout:   LDA  vlc
        CMP  B
        JC   vo1
        MOV  A,B
        DCR  A
vo1:    MOV  C,A                ; последняя
        LDA  vfc
        CMP  E
        JNC  vo2
        MOV  A,E
vo2:    CMP  C
        JZ   vo3
        RNC
vo3:    STA  volo
        SUB  E
        MOV  E,A
        MVI  D,0
        DAD  D                  ; HL - первый знак
        LDA  volo
        MOV  B,A
        MOV  A,C
        SUB  B
        INR  A
        MOV  E,A
        PUSH H
        DAD  D                  ; за последним - 0 на время вывода
        MOV  A,M
        MVI  M,0
        POP  D
        PUSH H
        PUSH PSW
        XCHG
        LDA  volo
        MOV  E,A
        MVI  D,0
        MVI  A,R_HACT
        CALL SC_PUTS
        POP  PSW
        POP  H
        MOV  M,A
        RET
; Кусок HL с колонки E - с копией vhsd, копию - обновить; отличия - в vfc
; (первая колонка, FFh - нет) и vlc (последняя).
vcmp:   MOV  C,E
        MVI  D,0
        PUSH H
        LXI  H,vhsd
        DAD  D
        XCHG
        POP  H
vc1:    MOV  A,M
        ORA  A
        RZ
        XCHG
        CMP  M
        MOV  M,A
        XCHG
        JZ   vc2
        MOV  A,C
        STA  vlc
        LDA  vfc
        INR  A
        JNZ  vc2
        MOV  A,C
        STA  vfc
vc2:    INX  H
        INX  D
        INR  C
        JMP  vc1
vhr2:   .dw  0
vfc:    .db  0
vlc:    .db  0
volo:   .db  0
vhsd:   .ds  80
; Кадровое прерывание - за 7680 тактов до строки 0 экрана, строка - 192
; такта: ждём ~13000 (шапка - 10 строк), и до следующего прохода луча кусок
; шапки готов.
HSYNC:  LDA  SCKIND
        DCR  A
        RNZ
        EI
        HLT
        LXI  B,420              ; 32 такта на круг
hsy1:   DCX  B
        MOV  A,B
        ORA  C
        JNZ  hsy1
        RET
; Нули впереди - пробелами, B знаков (последняя цифра остаётся).
vblank: MOV  A,M
        CPI  '0'
        RNZ
        MVI  M,' '
        INX  H
        DCR  B
        JNZ  vblank
        RET
; Цифра HL / -DE -> знак в (vdp)++, HL - остаток.
vdig:   MVI  B,'0'
vdg1:   DAD  D
        JNC  vdg2
        INR  B
        JMP  vdg1
vdg2:   MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        PUSH H
        LHLD vdp
        MOV  M,B
        INX  H
        SHLD vdp
        POP  H
        RET
vdp:    .dw  0
thead:  .db  'Строка '
vhnum:  .db  '00000  Колонка '
vhsh:   .db  '000     ',0
vhdl:   .db  ' Просмотр  '
vname:  .db  '              '
        .db  '                         ',0

; Имя в шапку: «D:ИМЯ.ТИП» без пробелов, до 14 знаков; HL - запись каталога.
vmkname:
        PUSH H
        LXI  H,vname
        MVI  B,14
vm0:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  vm0
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M
        ADI  'A'
        LXI  D,vname
        STAX D
        INX  D
        MVI  A,':'
        STAX D
        INX  D
        POP  H
        MVI  B,8
        CALL vm1
        INX  H                  ; мимо метки
        MOV  A,M
        ANI  7Fh
        CPI  ' '
        RZ
        MVI  A,'.'
        STAX D
        INX  D
        MVI  B,3
vm1:    MOV  A,M
        ANI  7Fh
        CPI  ' '
        JZ   vm2
        STAX D
        INX  D
vm2:    INX  H
        DCR  B
        JNZ  vm1
        RET


; ==== строка текста -> vlb (vwid знаков), позиция - на следующую ===========
; CY - встретился конец текста (1Ah).
vline:  LXI  H,vlb              ; пробелами
        LDA  vwid
        MOV  B,A
vl0:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  vl0
        MVI  M,0
        LXI  H,0
        SHLD vcol
        CALL vgetc
        CPI  0Ah                ; 0Ah в начале строки - съесть
        CZ   vgetc
vl1:    CPI  0Dh
        RZ                      ; (CY = 0)
        CPI  1Ah
        STC
        RZ
        CPI  09h
        JNZ  vl3
vl2:    MVI  A,' '              ; ТАБ: до колонки, кратной 8
        CALL vemit
        LDA  vcol
        ANI  7
        JNZ  vl2
        JMP  vl8
vl3:    CPI  0Eh                ; Р/Л: переключатель - в регистр и на экран
        JNZ  vl4                ; как есть: консоль T-72 рисует его (♫ и ✱,
        MVI  B,1                ; снято с CO); регистр живёт от строки к
        JMP  vl4a               ; строке до нового просмотра (co-src/koi.asm)
vl4:    CPI  0Fh
        JNZ  vl5
        MVI  B,0
vl4a:   PUSH PSW
        MOV  A,B
        STA  vrus
        POP  PSW
        CALL vemit
        JMP  vl8
vl5:    CPI  20h                ; прочие управляющие - «^X»
        JNC  vl6
        ADI  40h
        PUSH PSW
        MVI  A,'^'
        CALL vemit
        POP  PSW
        CALL vemit
        JMP  vl8
vl6:    CALL vmap
        CALL vemit
        LDA  vhs                ; без сдвига и перекодировки - дальше разом:
        ORA  A                  ; знаки от 20h, пока строка и кусок не кончатся
        JNZ  vl8
        LDA  VENC
        CPI  '8'
        JNZ  vl8
        LDA  vcol+1
        ORA  A
        JNZ  vl8
        LDA  vwid
        LXI  H,vcol
        SUB  M
        JZ   vl8
        JC   vl8
        MOV  B,A
        CALL vfcnt
        JZ   vl8
        LHLD vcol
        LXI  D,vlb
        DAD  D
        XCHG
        LHLD vptr
vf1:    MOV  A,M
        ANA  C
        CPI  20h
        JC   vf2
        STAX D
        INX  D
        INX  H
        DCR  B
        JNZ  vf1
vf2:    CALL vfend
        LHLD vcol
        DAD  D
        SHLD vcol
vl8:    LDA  vwid               ; строка полна - остаток до 0Dh мимо
        MOV  E,A
        LDA  vhs
        ADD  E
        MOV  E,A
        MVI  A,0
        ACI  0
        MOV  D,A
        LHLD vcol
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JNC  vl9
        CALL vgetc
        JMP  vl1
vl9:    MVI  B,0FFh             ; хвост строки - до 0Dh/1Ah разом
        CALL vfcnt
        JZ   vl9a
        LHLD vptr
vf9:    MOV  A,M
        ANA  C
        CPI  0Dh
        JZ   vf9a
        CPI  1Ah
        JZ   vf9a
        INX  H
        DCR  B
        JNZ  vf9
vf9a:   CALL vfend
vl9a:   CALL vgetc
        CPI  0Dh
        RZ
        CPI  1Ah
        STC
        RZ
        JMP  vl9
; B = min(B, vleft), C = vmask, B -> vfcn; Z - куска нет.
vfcnt:  LHLD vleft
        MOV  A,H
        ORA  A
        JNZ  vfc1
        MOV  A,L
        CMP  B
        JNC  vfc1
        MOV  B,A
vfc1:   MOV  A,B
        STA  vfcn
        LDA  vmask
        MOV  C,A
        MOV  A,B
        ORA  A
        RET
; Конец разом: vptr = HL, взято n = vfcn - B -> DE, vleft -= n.
vfend:  SHLD vptr
        LDA  vfcn
        SUB  B
        MOV  E,A
        MVI  D,0
        LHLD vleft
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        SHLD vleft
        RET
vfcn:   .db  0
; Знак A - в колонку vcol (если она в окне), vcol + 1.
vemit:  MOV  C,A
        LHLD vcol
        PUSH H
        INX  H
        SHLD vcol
        POP  H
        LDA  vhs
        MOV  E,A
        MVI  D,0
        MOV  A,L                ; HL - vhs
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        RC
        ORA  A
        RNZ
        LDA  vwid
        MOV  B,A
        MOV  A,L
        CMP  B
        RNC
        LXI  D,vlb
        DAD  D
        MOV  M,C
        RET
; Знак от 20h по режиму Ф2 (koi.asm): 'S' - 40-7F +80h, 'T' - C0-FF -80h,
; 'L' - как 'S', пока русский регистр (0Eh), '8' - как есть.
vmap:   MOV  B,A
        LDA  VENC
        CPI  'T'
        JZ   vmt
        CPI  'S'
        JZ   vms
        CPI  'L'
        MOV  A,B
        RNZ
        LDA  vrus
        ORA  A
        JZ   vmt                ; латиница: C0-FF -> 40-7F (koi.asm lat)
vms:    MOV  A,B
        CPI  40h
        RC
        CPI  80h
        RNC
        ORI  80h
        RET
vmt:    MOV  A,B
        CPI  0C0h
        RC
        ANI  7Fh
        RET
vcol:   .dw  0
vrus:   .db  1
vlb:    .ds  81

; ==== строки ======================================================================
; На начало строки HL (с 1); за концом - на последнюю. HL - номер строки.
; Каждая 16-я строка запоминается в vcp.
vseek:  SHLD vwant
        DCX  H                  ; k = (n - 1) / 16, не дальше известных
        MVI  B,4
vs1:    MOV  A,H
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        DCR  B
        JNZ  vs1
        XCHG
        LHLD vcpn
        DCX  H
        CALL vcmp16             ; DE > vcpn-1 - взять vcpn-1
        JNC  vs2
        XCHG
vs2:    XCHG                    ; HL = k
        PUSH H
        MOV  D,H                ; позиция - из vcp + 3k
        MOV  E,L
        DAD  H
        DAD  D
        LXI  D,VCP
        DAD  D
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        MOV  A,M
        XCHG
        CALL vsetp
        POP  H                  ; строка = 16k + 1
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        INX  H
        SHLD vcur
vs3:    LHLD vwant              ; vcur < vwant - дальше
        XCHG
        LHLD vcur
        CALL vcmp16
        JNC  vs9
        CALL vgetp              ; начало этой строки - на случай конца
        SHLD vsrec
        STA  vsoff
        CALL vskip
        JC   vs8
        LHLD vcur
        INX  H
        SHLD vcur
        DCX  H                  ; новая строка 16k+1 - в таблицу
        MOV  A,L
        ANI  0Fh
        JNZ  vs3
        MVI  B,4
vs4:    MOV  A,H
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        DCR  B
        JNZ  vs4
        XCHG                    ; DE = номер записи таблицы
        LHLD vcpn
        MOV  A,L
        CMP  E
        JNZ  vs3
        MOV  A,H
        CMP  D
        JNZ  vs3
        LXI  B,VCPMAX
        MOV  A,L
        SUB  C
        MOV  A,H
        SBB  B
        JNC  vs3
        INX  H
        SHLD vcpn
        DCX  H
        MOV  D,H
        MOV  E,L
        DAD  H
        DAD  D
        LXI  D,VCP
        DAD  D
        PUSH H
        CALL vgetp
        XCHG
        POP  H
        MOV  M,E
        INX  H
        MOV  M,D
        INX  H
        MOV  M,A
        JMP  vs3
vs8:    LHLD vsrec              ; конец текста в этой строке - она последняя
        LDA  vsoff
        CALL vsetp
vs9:    LHLD vcur
        RET
vwant:  .dw  0
vcur:   .dw  0
vsrec:  .dw  0
vsoff:  .db  0

; Строку - мимо: до 0Dh включительно. CY - 1Ah.
vskip:  CALL vgetc
        CPI  0Dh
        RZ
        CPI  1Ah
        JNZ  vskip
        STC
        RET

; CY - HL < DE (без знака); Z - равны.
vcmp16: MOV  A,H
        CMP  D
        RNZ
        MOV  A,L
        CMP  E
        RET

; ==== чтение ======================================================================
; Позиция в файле - указатель vptr в CBUF (запись vcbase с начала CBUF) и
; сколько байт куска за ним (vleft). Ошибка чтения и конец файла - 1Ah.
vgetc:  LHLD vleft
        MOV  A,H
        ORA  L
        JNZ  vg1
        LHLD vcbase             ; кусок кончился - следующий
        LXI  D,8
        DAD  D
        XRA  A
        CALL vsetp
vg1:    LHLD vleft
        DCX  H
        SHLD vleft
        LHLD vptr
        MOV  A,M
        INX  H
        SHLD vptr
        LXI  H,vmask
        ANA  M
        RET

; Позиция: запись HL, байт A -> vptr/vleft (кусок - прочитать, если не тот).
vsetp:  STA  vsoffa
        PUSH H
        XCHG                    ; rel = HL - vcbase, 0..7 - кусок тот
        LHLD vcbase
        MOV  A,E
        SUB  L
        MOV  L,A
        MOV  A,D
        SBB  H
        JC   vsp1
        JNZ  vsp1
        LDA  vcval
        ORA  A
        JZ   vsp1
        MOV  A,L
        CPI  8
        JC   vsp2
vsp1:   POP  H
        PUSH H
        CALL vload
        POP  H
        PUSH H
        MOV  A,L
        ANI  7
        MOV  L,A
vsp2:   POP  D
        MOV  H,L                ; смещение = rel * 128 + байт
        MVI  L,0
        MOV  A,H
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        LDA  vsoffa
        ORA  L
        MOV  L,A
        PUSH H
        LXI  D,CBUF
        DAD  D
        SHLD vptr
        POP  D                  ; vleft = 1024 - смещение
        LXI  H,1024
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        SHLD vleft
        RET
vsoffa: .db  0

; Позиция сейчас: HL - запись, A - байт.
vgetp:  LHLD vptr
        LXI  D,-CBUF
        DAD  D
        MOV  A,L
        ANI  7Fh
        PUSH PSW
        DAD  H                  ; запись = смещение / 128
        MOV  L,H
        MVI  H,0
        XCHG
        LHLD vcbase
        DAD  D
        POP  PSW
        RET

; 8 записей с vrec & ~7 -> CBUF; не прочлась - она и дальше 1Ah.
vload:  MOV  A,L
        ANI  0F8h
        MOV  L,A
        SHLD vcbase
        SHLD vldr
        MVI  A,1
        STA  vcval
        LXI  H,CBUF
        MVI  B,8
vld1:   PUSH B
        PUSH H
        LHLD vsize              ; за концом файла не читать: ф.33 открыла бы
        XCHG                    ; следующий экстент, а T-72, не найдя, ищет
        LHLD vldr               ; на A: (файл ровно в 16 КБ)
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        MVI  A,1
        JNC  vld6
        POP  H
        PUSH H
        XCHG
        MVI  C,26
        CALL BDOS
        LHLD vldr
        SHLD vfcb+33
        XRA  A
        STA  vfcb+35
        LXI  D,vfcb
        MVI  C,33
        CALL BDOS
vld6:   POP  H
        POP  B
        ORA  A
        JNZ  vld8
        LXI  D,128
        DAD  D
        PUSH H
        LHLD vldr
        INX  H
        SHLD vldr
        POP  H
        DCR  B
        JNZ  vld1
        JMP  vld9
vld8:   MVI  M,1Ah              ; остаток куска - 1Ah
        INX  H
        MOV  A,H
        CPI  (CBUF >> 8) + 4
        JC   vld8
vld9:   CALL dpatch
        LXI  D,0080h
        MVI  C,26
        JMP  BDOS

; Длина файла в записях - в vsize. Экстент 0 не полон (RC < 80h) - файл в
; нём и кончается, длина - RC открытого ФУБ. Иначе ф.35: она обходит каталог,
; на дискете это 0,3 с до первой строки просмотра.
vsz:    LDA  vfcb+15
        CPI  80h
        JNC  vsz1
        MOV  L,A
        MVI  H,0
        SHLD vsize
        RET
vsz1:   LXI  D,vfcb
        MVI  C,35
        CALL BDOS
        LHLD vfcb+33
        SHLD vsize
        RET
vsize:  .dw  0
vmask:  .db  0FFh
vtop:   .dw  1
vlast:  .dw  0
vhs:    .db  0
vwide:  .db  0
vbase:  .db  40
vwid:   .db  40
veof:   .db  0
vptr:   .dw  CBUF
vleft:  .dw  0
vcbase: .dw  0
vcval:  .db  0
vldr:   .dw  0
vcpn:   .dw  1
vfcb:   .ds  36

        INCLUDE ovhex.inc
        INCLUDE ovwp.inc

        END
