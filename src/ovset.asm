; Накладка M_SET: СС+7 - настройки, как у CO (co.asm 23AC, 2479, 2456, 23CF,
; 24E8, 249C). Меню - в строке 23 (общее меню CO 0CF1, ovui.inc). Значения
; - байты SETS ядра и поля панели; в подкачку их пишет ядро (STSAVE):
; после СС+7, при выходе и перед запуском программы, как CO пишет CO.PRM.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  fset               ; 0 - СС+7
        JMP  finst              ; 1 - поставить FM на C: (старт не с C:)
        JMP  osboot             ; 2 - «@BOOT ИМЯ» из меню пользователя

ROWD    EQU  23
        INCLUDE ovui.inc
        INCLUDE ovin.inc

fset:   CALL CURHIDE
        LXI  H,mmain
        LXI  D,0703h            ; выбран «Сорт.»
        LDA  SCKIND             ; «Файлы» - только с блиттером
        CPI  2
        JNZ  fse1
        INR  D
fse1:   CALL omenu
        CPI  1
        JZ   sverif
        CPI  2
        JZ   sdiskb
        CPI  3
        JZ   ssort
        CPI  4
        JZ   sscreen
        CPI  5
        JZ   sdir
        CPI  6
        JZ   shlst
        CPI  7
        JZ   sexth
sret:   CALL oclr
        CALL SC_SHOW
ssave:  XRA  A                  ; настройки - в FM.SWP и на плату сразу: по
        STA  STBUF+2            ; ВВОД+БЛК из FM не выходят
        JMP  STSAVE
mmain:  .db  0,'Реж.коп.',0,'Диск"B"',0,'Сорт.',0,'Экран',0,'Скрытые',0,'НЖМД',0,'Файлы',0

; ---- да/нет по байту HL: 'Y' - пункт 1, 'N' - 2 (CO 2479, 2456) -----------
syn:    PUSH H
        MOV  A,M
        MVI  E,1
        CPI  'Y'
        JZ   syn1
        INR  E
syn1:   MOV  H,B
        MOV  L,C
        MVI  D,3
        CALL omenu
        POP  H
        CPI  1
        JNZ  syn2
        MVI  M,'Y'
        JMP  sret
syn2:   CPI  2
        JNZ  sret
        MVI  M,'N'
        JMP  sret
sverif: LXI  H,VERIFY
        LXI  B,mverif
        JMP  syn
sdiskb: LXI  H,BENA
        LXI  B,mdiskb
        JMP  syn
; ---- список дискет НЖМД: с файлами и занятым местом или только номер и метка
; (каталоги дискет читаются, пока нет клавиш, и тормозят ход по списку) -------
shlst:  LDA  HDLST
        INR  A
        MOV  E,A
        LXI  H,mhlst
        MVI  D,3
        CALL omenu
        DCR  A
        CPI  2
        JNC  sret               ; АР2
        STA  HDLST
        JMP  sret
; ---- цвет файлов с блиттером: запускаемые (тип есть в FM.EXT) белые, прочие голубые
sexth:  LDA  EXTHL
        INR  A
        MOV  E,A
        LXI  H,mexth
        MVI  D,3
        CALL omenu
        DCR  A
        CPI  2
        JNC  sret               ; АР2
        STA  EXTHL
        CALL oclr
        CALL REDRAW
        JMP  ssave
mexth:  .db  'Запускаемые файлы',0,'Выделять цветом',0,'Не выделять',0
mhlst:  .db  'Список НЖМД',0,'С файлами и занятым местом',0,'Номер и метка',0
mverif: .db  'Проверку',0,'Делать',0,'Не делать',0
mdiskb: .db  'Диск "B"',0,'Доступен',0,'Отключен',0

; ---- сортировка активной панели (CO 23CF) -----------------------------------
ssort:  LDA  ACTIVE
        STA  DPAN
        MVI  E,P_SORT
        CALL PGET
        MOV  E,A
        LXI  H,msort
        MVI  D,5
        CALL omenu
        CPI  1Bh
        JZ   sret
        PUSH PSW
        LDA  ACTIVE
        CALL PANPTR
        INX  H
        INX  H                  ; P_SORT
        POP  PSW
        MOV  M,A
        LDA  ACTIVE             ; курсор - на том же месте
        STA  DPAN
        MVI  E,P_CUR
        CALL PGET
        STA  scur
        CALL sreread
        LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        LDA  scur
        CALL SETCUR
        JMP  sret
msort:  .db  0,'По имени',0,'По типу',0,'По размеру',0,'Реально',0
scur:   .db  0

; ---- системные файлы активной панели (CO 249C) -------------------------------
sdir:   LDA  ACTIVE
        STA  DPAN
        MVI  E,P_SHOW
        CALL PGET
        MOV  B,A
        MVI  E,1                ; 1 - показаны: пункт 1
        ORA  A
        JNZ  sd1
        INR  E
sd1:    LXI  H,mdir
        MVI  D,3
        CALL omenu
        CPI  1
        MVI  B,1
        JZ   sd2
        CPI  2
        JNZ  sret
        MVI  B,0
sd2:    PUSH B
        LDA  ACTIVE
        CALL PANPTR
        INX  H
        INX  H
        INX  H                  ; P_SHOW
        POP  B
        MOV  A,M
        CMP  B
        JZ   sret               ; не изменилось - просто выход
        MOV  M,B
        CALL sreread            ; курсор - на первый файл
        JMP  sret
mdir:   .db  'Системные файлы',0,'Показаны',0,'Спрятаны',0

; Активную панель - заново (каталог, рисунок, курсор на 1).
sreread:
        LDA  ACTIVE
        PUSH PSW
        CALL DIRLOAD
        POP  PSW
        PUSH PSW
        CALL DRAWPAN
        POP  PSW
        STA  DPAN
        MVI  A,1
        JMP  HILITE

; ---- «Экран»: фон, знаки, пауза (CO 24E8) ------------------------------------
; Поля « Фон:NN », « Символы:NN », « Пауза:ММ:С0 » с колонки 3, выбранное -
; негативом; ←→ - поле (по кругу), ↑ - +1, ↓ - -1, АР2 - выход. Цвета -
; сразу (CO 151F); отмены нет. Мышь: щелчок по полю - выбрать его, колесо
; над полем - выбрать и менять (от себя - +1), правая - выход. С блиттером цвета - свои четыре (COLORS,
; хранятся отдельно от цветов консоли ОС): фон, символы, сообщения, курсор.
; Поле таблицы: адрес байта, подпись до 0.
sscreen:
        LXI  H,tscrc
        LDA  SCKIND
        CPI  2
        JNZ  ss0
        LXI  H,tscrb
ss0:    SHLD stab
        CALL scount
        MOV  A,C
        STA  snf
        STA  sfld               ; выбрано последнее - «Пауза», как у CO
        MVI  A,1                ; в первый раз - все поля
        STA  sall
ss1:    MVI  A,3
        STA  ocx
        MVI  C,1
ss2:    PUSH B
        CALL sfind              ; HL - поле C
        LDA  sfld
        CMP  C
        MVI  A,R_CMD
        JNZ  ss3
        MVI  A,R_CURS
ss3:    STA  srol
        MOV  E,M                ; адрес значения
        INX  H
        MOV  D,M
        INX  H
        LDAX D
        PUSH PSW
        MVI  A,' '              ; « подпись:NN »
        STA  sbuf
        LXI  D,sbuf+1
ss4:    MOV  A,M
        STAX D
        INX  H
        INX  D
        ORA  A
        JNZ  ss4
        DCX  D
        MVI  A,':'
        STAX D
        INX  D
        POP  PSW                ; значение - двумя цифрами
        MOV  B,A
        LDA  snf                ; «Пауза» - последнее поле
        CMP  C
        JZ   stime
        MOV  A,B
        RRC
        RRC
        RRC
        RRC
        CALL HEXD1
        STAX D
        INX  D
        MOV  A,B
        CALL HEXD1
        STAX D
        INX  D
        JMP  sfin
; Пауза B шагов по 10 с - «ММ:С0», 0 - «нет» (короче: хвост прежнего стирает
; oclrf после полей).
stime:  LXI  H,tnet
        MOV  A,B
        ORA  A
        JZ   stm4
        MVI  H,0FFh             ; H - минут, A - десятков секунд
stm1:   INR  H
        SUI  6
        JNC  stm1
        ADI  6
        MOV  B,A
        MOV  A,H
        MVI  L,'0'-1            ; L - десятки минут
stm2:   INR  L
        SUI  10
        JNC  stm2
        ADI  10+'0'
        MOV  H,A
        MOV  A,L
        STAX D
        INX  D
        MOV  A,H
        STAX D
        INX  D
        MVI  A,':'
        STAX D
        INX  D
        MOV  A,B
        ADI  '0'
        STAX D
        INX  D
        MVI  A,'0'
        STAX D
        INX  D
        JMP  sfin
stm4:   MOV  A,M
        STAX D
        INX  D
        INX  H
        ORA  A
        JNZ  stm4
        DCX  D
sfin:   MVI  A,' '
        STAX D
        INX  D
        XRA  A
        STAX D
        POP  B                  ; начало поля - для мыши
        PUSH B
        MVI  B,0
        LXI  H,scl-1
        DAD  B
        LDA  ocx
        MOV  M,A
        LDA  sall               ; потом - только прежнее и новое выбранное:
        ORA  A                  ; вся строка не успевает за кадр, и луч
        JNZ  ss2d               ; застаёт нетронутые поля недорисованными
        LDA  sfld
        CMP  C
        JZ   ss2d
        LDA  sold
        CMP  C
        JZ   ss2d
        XCHG                    ; HL - конец подписи: колонку - за поле
        MOV  A,L
        SUI  sbuf & 0FFh
        MOV  B,A
        LDA  ocx
        ADD  B
        STA  ocx
        JMP  ss2e
; Пробел между полями один, общий: он в негативе у выбранного, поэтому поле
; сразу за выбранным рисуется без своего левого пробела.
ss2d:   LXI  H,sbuf
        LDA  sfld
        INR  A
        CMP  C
        JNZ  ss2f
        INX  H
        LDA  ocx
        INR  A
        STA  ocx
ss2f:   LDA  srol
        CALL oputr
ss2e:   LXI  H,ocx              ; следующее - с последнего пробела этого
        DCR  M
        POP  B
        INR  C
        LDA  snf
        CMP  C
        JNC  ss2
        MVI  B,0                ; и конец последнего
        LXI  H,scl-1
        DAD  B
        LDA  ocx
        INR  A
        MOV  M,A
        CALL oclrf              ; чисто до «K-8»
        XRA  A
        STA  sall
        LDA  sfld
        STA  sold
        LDA  SCKIND             ; цвета - сразу
        CPI  2
        JNZ  ssc
        XRA  A                  ; блиттер: палитра из COLORS
        CALL SC_BLNK
        JMP  ssw
ssc:    LDA  COLBG
        MOV  B,A
        LDA  COLFG
        MOV  C,A
        CALL OS_COLR
ssw:    CALL SC_SHOW
        XRA  A
        STA  MSWH
        MVI  A,3
        CALL GETKM
        CPI  0FEh
        JZ   ssclk
        CPI  19h
        JZ   sswh
        CPI  1Ah
        JZ   sswh
ssk:    LXI  H,sfld
        CPI  1Bh
        JZ   sret
        CPI  08h
        JNZ  ss5
        DCR  M
        JNZ  ss1
        LDA  snf
        MOV  M,A
        JMP  ss1
ss5:    CPI  18h
        JNZ  ss6
        INR  M
        LDA  snf
        CMP  M
        JNC  ss1
        MVI  M,1
        JMP  ss1
ss6:    PUSH PSW
        MOV  C,M
        CALL sfind
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        POP  PSW
        MVI  D,1
        CPI  19h
        JZ   ss7
        MVI  D,0FFh
        CPI  1Ah
        JNZ  ss1
; «Пауза» (байт - десятки секунд): дальше 10 минут - по целой минуте.
ss7:    MOV  A,M
        ADD  D
        MOV  M,A
        LDA  snf
        CMP  C
        JNZ  ss1
        MOV  A,M
        CPI  61
        JC   ss1
ss8:    SUI  6
        JNC  ss8
        ADI  6
        JNZ  ss7                ; не целая минута - дальше
        JMP  ss1
; Щелчок левой: по полю - выбрать его, мимо - ничего.
ssclk:  LXI  H,MSHIT
        MOV  A,M
        ORA  A
        JZ   ss1
        MVI  M,0
        CALL ssat
        JNZ  ss1
        STA  sfld
        JMP  ss1
; Колесо над полем - сперва выбрать его; стрелки клавиатуры - как были.
sswh:   PUSH PSW
        LDA  MSWH
        ORA  A
        JZ   ssw1
        CALL ssat
        JNZ  ssw1
        STA  sfld
ssw1:   POP  PSW
        JMP  ssk
; Поле под указателем: Z и A - его номер; NZ - мимо.
ssat:   LHLD MSCELL             ; L - колонка, H - строка
        MOV  A,H
        CPI  ROWD
        RNZ
        MOV  A,L
        LXI  D,scl
        MVI  C,1
ssa1:   LDAX D                  ; [DE] - начало поля C, [DE+1] - следующего
        INX  D
        CMP  L
        JZ   ssa2
        JNC  ssa3               ; левее первого
        LDAX D
        CMP  L
        JZ   ssa4
        JC   ssa4
ssa2:   MOV  A,C
        CMP  A                  ; Z
        MOV  A,C
        RET
ssa4:   INR  C
        LDA  snf
        CMP  C
        JNC  ssa1
ssa3:   ORI  1                  ; NZ
        RET
; C - номер поля (с 1): HL - оно. B портит.
sfind:  LHLD stab
        MOV  B,C
sf1:    DCR  B
        RZ
        CALL sskip
        JMP  sf1
; HL - поле: HL - следующее.
sskip:  INX  H
        INX  H
ssk1:   MOV  A,M
        INX  H
        ORA  A
        JNZ  ssk1
        RET
; C - число полей.
scount: LHLD stab
        MVI  C,0
sc1:    MOV  A,M
        INX  H
        ORA  M
        DCX  H
        RZ
        INR  C
        CALL sskip
        JMP  sc1
tscrc:  .dw  COLBG
        .db  'Фон',0
        .dw  COLFG
        .db  'Символы',0
        .dw  SAVFG              ; заставка (ovsav.asm): звёзды
        .db  'Звезды',0
        .dw  SAVBG              ; и небо
        .db  'Небо',0
        .dw  PAUSE
        .db  'Пауза',0
        .dw  0
tscrb:  .dw  COLORS+3            ; подложка панелей
        .db  'Панели',0
        .dw  COLORS+1            ; рамки, курсор, подсказка
        .db  'Рамки',0
        .dw  COLORS+2            ; файлы, шапки, командная строка
        .db  'Символы',0
        .dw  COLORS              ; фон экрана вне панелей и бордюр, знаки курсора
        .db  'Фон',0
        .dw  SAVFG
        .db  'Звезды',0
        .dw  SAVBG
        .db  'Небо',0
        .dw  PAUSE
        .db  'Пауза',0
        .dw  0
tnet:   .db  'нет',0
stab:   .dw  0
snf:    .db  0
sfld:   .db  3
srol:   .db  0
sall:   .db  0
sold:   .db  0
sbuf:   .ds  16
scl:    .ds  10                 ; начала полей и конец последнего

; ---- установка FM ------------------------------------------------------------
; FM.OVL этой сборки нашёлся на диске FCBO, а дом FM - ARGH (3 - C:, 4 -
; D:). Скопировать оттуда туда FM.COM, FM.OVL, FM.HLP (пользователь 0; чего
; нет - пропустить) и FM.MNU, FM.EXT - только если их там ещё нет
; (свои меню и привязки владельца не затирать). До них - файлы из списка
; FM.ZGR там же, где FM.OVL (как CO.ZGR у CO): редакторы, утилиты. Открыть
; FM.OVL дома заново. Экрана ещё нет - сообщения через БДОС. Z - норма;
; места на свои файлы не хватило - сообщение и выход в ОС, на файлы списка -
; сообщение, остальной список - мимо.
finst:  LDA  ARGH
        STA  ifd
        LXI  D,mins             ; холодный запуск - баннер, как у CO (версия, автор)
        MVI  C,9
        CALL BDOS
        LDA  ARGH               ; ход установки: копирование с FM.ZGR идёт
        ADI  '@'                ; секунд 20, без вывода похоже на зависание
        STA  minsd
        LXI  D,minsh
        MVI  C,9
        CALL BDOS
        CALL USER0
        CALL ifmt
        CALL ires
        CALL izgr
        CALL izcp
        LXI  H,iname
        MVI  B,5
fi1:    PUSH B
        PUSH H
        MOV  A,B                ; последние два - только если нет
        CPI  3
        SBB  A
        STA  ikeep
        CALL icopy
        POP  H
        LXI  D,11
        DAD  D
        POP  B
        DCR  B
        JNZ  fi1
        CALL ihole
        CALL USERBK
        LDA  ARGH
        STA  FCBO
        JMP  OVOPEN
; Место под свои файлы: iown - сколько КБ займут те, что будем ставить. Прежние
; - долой заранее: список идёт до них, а FM.COM от установки 1.0 занимает
; первую запись каталога. Загрузчик в ПЗУ до BOOT26 грузит с квазидиска только
; OS.COM из этой записи, потому у CO она в списке последней.
ires:   LXI  D,izbuf
        MVI  C,26
        CALL BDOS
        LXI  H,iname
        MVI  B,5
ir1:    PUSH B
        PUSH H
        CALL ifcbs
        LXI  D,ifs
        MVI  C,17
        CALL BDOS
        INR  A
        JZ   ir3                ; на дискете нет - прежний цел
        POP  H
        POP  B
        PUSH B
        PUSH H
        MOV  A,B                ; последние два - только если нет
        CPI  3
        LXI  D,ifd
        MVI  C,19
        JNC  ir2
        MVI  C,17
        CALL BDOS
        INR  A
        JZ   ir2a
        JMP  ir3
ir2:    CALL BDOS
ir2a:   CALL isize
        LXI  H,iown
        ADD  M
        MOV  M,A
ir3:    POP  H
        LXI  D,11
        DAD  D
        POP  B
        DCR  B
        JNZ  ir1
        RET
; A - КБ в файле ifs (255 - и больше)
isize:  LXI  D,ifs
        MVI  C,35
        CALL BDOS
        LHLD ifs+33
        LXI  D,7
        DAD  D
        MOV  A,H
        CPI  8
        MVI  A,255
        RNC
        DAD  H                  ; (записей + 7) / 8 = H после сдвига на 5
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        MOV  A,H
        RET
; Список - с конца к началу, как CO.
izcp:   LDA  izcnt
        ORA  A
        RZ
        LXI  H,0
        DAD  SP
        SHLD isp
        MVI  A,1
        STA  izon
izc1:   XRA  A
        STA  ikeep
        LHLD izlp               ; имя на доме, следом - на дискете
        PUSH H
        LXI  D,11
        DAD  D
        CALL ifcbs
        POP  H
        LXI  D,ifd+1
        CALL icp11
        CALL ic00
        LHLD izlp
        LXI  D,-22
        DAD  D
        SHLD izlp
        LXI  H,izcnt
        DCR  M
        JNZ  izc1
iz9:    XRA  A
        STA  izon
        RET
; Список FM.ZGR - в izlst: имя в строке («ИМЯ.ТИП», пробелы мимо), конец -
; строка «.» или конец файла. izcnt - сколько, izlp - последнее. Файла с диска нет - при копии мимо.
; «НОВОЕ=ИМЯ» - файл ИМЯ с дискеты на доме зовётся НОВОЕ: у RDS автозапуск и
; на A:, и на C: - AUTOEXEC.BAT, а команды в них разные (A:FM и FM).
izgr:   LXI  H,izlst-22
        SHLD izlp
        LXI  H,izf
        MVI  B,36
iz0:    MVI  M,0
        INX  H
        DCR  B
        JNZ  iz0
        LDA  FCBO
        STA  izf
        LXI  H,tzgr
        LXI  D,izf+1
        CALL icp11
        LXI  D,izf
        MVI  C,15
        CALL BDOS
        INR  A
        RZ                      ; списка нет
        MVI  A,128
        STA  izp
iz1:    LXI  H,izsrc            ; имена - пробелами
        CALL iz1a
        LXI  H,iznm
        CALL iz1a               ; B = 0 - знаков в строке
        LXI  H,iznm
iz2b:   SHLD izb
        MVI  C,8                ; сколько ещё влезет в эту часть
iz3:    CALL izgetc
        CPI  1Ah
        JZ   iz3e
        CPI  0Ah
        JZ   iz3a
        CPI  0Dh
        JZ   iz3a
        CPI  21h                ; пробелы, ТАБ - мимо
        JC   iz3
        INR  B
        CPI  '='
        JNZ  iz3b
        LXI  H,izsrc
        JMP  iz2b
iz3b:   CPI  '.'
        JNZ  iz4
        LHLD izb                ; тип
        LXI  D,8
        DAD  D
        MVI  C,3
        JMP  iz3
iz4:    CPI  'a'
        JC   iz5
        CPI  'z'+1
        JNC  iz5
        ANI  5Fh
iz5:    MOV  D,A
        MOV  A,C
        ORA  A
        JZ   iz3
        MOV  M,D
        INX  H
        DCR  C
        JMP  iz3
iz3e:   STA  izeof              ; последняя строка может быть без ВК
        MOV  A,B
        ORA  A
        RZ
iz3a:   MOV  A,B                ; строка кончилась
        ORA  A
        JZ   iz3                ; пустая
        LDA  iznm
        CPI  ' '
        RZ                      ; «.» - конец списка
        LHLD izlp
        LXI  D,22
        DAD  D
        SHLD izlp
        XCHG
        LXI  H,iznm
        CALL icp11
        LXI  H,izsrc
        MOV  A,M
        CPI  ' '
        JNZ  iz3c
        LXI  H,iznm             ; «=» нет - имя то же
iz3c:   CALL icp11
        LXI  H,izcnt
        INR  M
        MOV  A,M
        CPI  IZMAX
        RNC
        LDA  izeof
        ORA  A
        JZ   iz1
        RET
; HL - 11 пробелов; B = 0
iz1a:   MVI  B,11
iz2:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  iz2
        RET
; Знак списка; конец - 1Ah.
izgetc: PUSH H
        PUSH B
        LDA  izp
        CPI  128
        JC   izg1
        LXI  D,izbuf
        MVI  C,26
        CALL BDOS
        LXI  D,izf
        MVI  C,20
        CALL BDOS
        ORA  A
        MVI  A,1Ah
        JNZ  izg2
        XRA  A
izg1:   MOV  E,A
        INR  A
        STA  izp
        MVI  D,0
        LXI  H,izbuf
        DAD  D
        MOV  A,M
izg2:   POP  B
        POP  H
        RET
; HL - имя (11 знаков): скопировать с диска FCBO на диск ifd (ikeep - не
; трогать, если там такой уже есть).
icopy:  CALL ifcbs
        JMP  ic00
; HL - имя: ifs - ФУБ его на FCBO, ifd - на доме
ifcbs:  PUSH H
        LXI  H,ifs              ; ФУБ источника и приёмника, признак конца
        MVI  B,73
ic1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  ic1
        POP  H
        PUSH H
        LXI  D,ifs+1
        CALL icp11
        POP  H
        LXI  D,ifd+1
        CALL icp11
        LDA  FCBO
        STA  ifs
        LDA  ARGH
        STA  ifd
        RET
ic00:   LDA  ikeep
        ORA  A
        JZ   ic0
        LXI  D,ifd              ; есть - оставить как есть
        MVI  C,17
        CALL BDOS
        INR  A
        RNZ
ic0:    LXI  D,ifs
        MVI  C,15
        CALL BDOS
        INR  A
        RZ                      ; нет такого - пропустить
        LXI  H,ifs+1            ; «  ИМЯ.ТИП», дальше - точка на каждые 12 КБ
        MVI  B,11
        MVI  E,' '
        CALL ichr
        CALL ichr
ic01:   MOV  A,B
        CPI  3
        MVI  E,'.'
        CZ   ichr
        MOV  A,M
        ANI  7Fh
        MOV  E,A
        CPI  ' '
        CNZ  ichr
        INX  H
        DCR  B
        JNZ  ic01
        LXI  D,ifd
        MVI  C,19
        CALL BDOS
        LDA  izon
        ORA  A
        JZ   ic02
        CALL ilchk
        JMP  ic03
ic02:   LDA  ifd                ; на C: - мимо блоков RDS
        CPI  3
        CZ   irsv
ic03:
        LXI  D,ifd
        MVI  C,22
        CALL BDOS
        INR  A
        JZ   ifull
ic2:    LXI  H,WBUF             ; до 96 записей - в WBUF
        MVI  B,0
ic3:    CALL idma
        LXI  D,ifs
        MVI  C,20
        CALL BDOS
        POP  H
        POP  B
        ORA  A
        JNZ  ic4
        CALL inext
        INR  B
        MOV  A,B
        CPI  96
        JC   ic3
        JMP  ic4a
ic4:    INR  A                  ; FFh - ошибка диска
        JZ   ierr
        MVI  A,1                ; файл кончился
        STA  ieof
ic4a:   MOV  A,B                ; прочитано B - записать
        ORA  A
        JZ   ic6
        LXI  H,WBUF
ic5:    CALL idma
        LXI  D,ifd
        MVI  C,21
        CALL BDOS
        POP  H
        POP  B
        ORA  A
        JNZ  ifull
        CALL inext
        DCR  B
        JNZ  ic5
        MVI  E,'.'
        CALL ichr
        LDA  ieof
        ORA  A
        JZ   ic2
ic6:    MVI  E,13
        CALL ichr
        MVI  E,10
        CALL ichr
        LXI  D,ifd
        MVI  C,16
        CALL BDOS
        INR  A
        JNZ  unrsv
; Файл не прочитался или не записался: недописанный - долой, сообщение, в ОС.
ierr:   CALL unrsv
        LXI  D,ifd
        MVI  C,16
        CALL BDOS
        LXI  D,ifd
        MVI  C,19
        CALL BDOS
        LXI  D,mierr
        MVI  C,9
        CALL BDOS
        JMP  0
mierr:  .db  13,10,'Ошибка диска, FM не установлен',13,10,'$'
; Знак E - на консоль. Регистры целы.
ichr:   PUSH H
        PUSH B
        PUSH D
        PUSH PSW
        MVI  C,2
        CALL BDOS
        POP  PSW
        POP  D
        POP  B
        POP  H
        RET
; ДМА = HL; B, HL - на стек (их снимает зовущий после ф. 20/21).
idma:   POP  D
        PUSH B
        PUSH H
        PUSH D
        XCHG
        MVI  C,26
        JMP  BDOS
; Блоки RDS - занять, если файл ifs поместится и без них. Размер спрашиваем
; только на тесном диске: ф. 35 перечитывает каталог дискеты.
irsv:   MVI  A,IBIG
        CALL rsv
        LDA  rson
        ORA  A
        RNZ
        CALL isize
        JMP  rsv
; Файл списка: после него на доме должно остаться место под свои. T-72 на
; полном диске пишет молча, поэтому считаем до записи. Под T-72 на C: -
; только мимо блоков RDS: она затёрла бы его при запуске.
ilchk:  LDA  ifs+15             ; записей в первых 16 КБ: 80h - длину
        CPI  80h                ; спросить (ф. 35 перечитывает каталог)
        JC   ilc1
        CALL isize
        JMP  ilc2
ilc1:   ADI  7
        RRC
        RRC
        RRC
        ANI  1Fh
ilc2:   LXI  H,iown
        ADD  M
        JNC  ilc3
        MVI  A,255
ilc3:   MOV  B,A
        LDA  ifd
        CPI  3
        JNZ  ilc4
        LDA  OSKIND
        DCR  A
        JNZ  ilc4
        MOV  A,B
        CALL rsv
        LDA  rson
        ORA  A
        RNZ
        JMP  izfull
ilc4:   PUSH B
        CALL ralv1
        CALL rsfree
        POP  B
        CMP  B
        RNC
        JMP  izfull
IBIG    EQU  64                 ; КБ: больше любого файла установки
; Блоки RDS - занять, если без них на C: остаётся не меньше A блоков; иначе -
; ничего (файл ляжет, где есть место).
rsv:    STA  rsneed
        LDA  OSKIND
        DCR  A
        RNZ
        CALL ralv1
        PUSH H
        LXI  D,RDSB1/8
        DAD  D
        LXI  D,rs3b
        MVI  B,3
rs1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  rs1
        POP  H
        PUSH H
        CALL rsset
        MVI  A,1
        STA  rson
        POP  H
        CALL rsfree
        LXI  H,rsneed
        CMP  M
        RNC
unrsv:  LDA  rson
        ORA  A
        RZ
        XRA  A
        STA  rson
        CALL ralv1
        LXI  D,RDSB1/8
        DAD  D
        LXI  D,rs3b
        MVI  B,0Fh
        CALL rsb1
        MVI  B,0FFh
        CALL rsb1
        MVI  B,0F0h
; M: биты B - из (DE), прочие - как есть
rsb1:   LDAX D
        XRA  M
        ANA  B
        XRA  M
        MOV  M,A
        INX  H
        INX  D
        RET
; Карта HL: 180-195 - заняты
rsset:  LXI  D,RDSB1/8
        DAD  D
        MOV  A,M
        ORI  0Fh
        MOV  M,A
        INX  H
        MVI  M,0FFh
        INX  H
        MOV  A,M
        ORI  0F0h
        MOV  M,A
        RET
; A - свободных блоков в карте HL
rsfree: LXI  D,236              ; E - осталось, D - свободных
rs2:    MOV  A,M
        INX  H
        MVI  B,8
rs3:    RLC
        JC   rs4
        INR  D
rs4:    DCR  E
        JZ   rs5
        DCR  B
        JNZ  rs3
        JMP  rs2
rs5:    MOV  A,D
        RET
; После установки под T-72 на C: занять блоки RDS началом FM.SWP (остальное
; допишет SWINIT). На весь FM.SWP места нет - файлом RDS.SYS, как сделает сама
; RDS.
ihole:  LDA  OSKIND
        DCR  A
        RNZ
        LDA  ifd
        CPI  3
        RNZ
        LXI  D,WBUF
        MVI  C,26
        CALL BDOS
        LXI  D,FCBS             ; FM.SWP уже есть - не наше дело
        LDA  ifd
        STAX D
        MVI  C,17
        CALL BDOS
        INR  A
        RNZ
        LXI  D,rsfcb            ; RDS тут уже была - блоки её
        MVI  C,17
        CALL BDOS
        INR  A
        RNZ
        CALL ralv1
        CALL rsfree
        CPI  SWNB
        LXI  H,FCBS
        JNC  stub
        LXI  H,rsfcb
        JMP  stub
; Карта дома - адрес спросить один раз (у БДОС он постоянный).
ralv1:  LHLD rsalv
        MOV  A,H
        ORA  L
        RNZ
        LDA  ARGH
        DCR  A
        STA  ralvd
        CALL ralv
        SHLD rsalv
        RET
rsalv:  .dw  0
rsneed: .db  0
rson:   .db  0
rs3b:   .ds  3
rsfcb:  .db  3,'RDS     SYS'
        .ds  24
        INCLUDE rdsblk.inc
inext:  LXI  D,128
        DAD  D
        RET
icp11:  MVI  B,11
icp1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  icp1
        RET
; Дом не размечен: каталог из нулей (квазидиск после включения в эмуляторе
; без образа - T-72 его не размечает, в каталоге ни одной свободной записи, и
; копия упала бы с «нет места»). Первая запись каталога с именем не из знаков
; - сообщение и выход в ОС.
ifmt:   CALL ifirst
        RNC                     ; файлов нет - размечен
        MOV  A,M
        ANI  7Fh
        CPI  '!'
        RNC
        LXI  D,mnofm
        MVI  C,9
        CALL BDOS
        JMP  0
; Первый файл дома: C - есть, HL - имя (в izbuf)
ifirst: LXI  D,izbuf
        MVI  C,26
        CALL BDOS
        LXI  H,izf
        LDA  ifd
        MOV  M,A
        ADI  'A'-1
        STA  mnofd
        MVI  B,11
ifm1:   INX  H
        MVI  M,'?'
        DCR  B
        JNZ  ifm1
        MVI  B,24
ifm2:   INX  H
        MVI  M,0
        DCR  B
        JNZ  ifm2
        LXI  D,izf
        MVI  C,17
        CALL BDOS
        CPI  4
        RNC
        RRC
        RRC
        RRC
        MOV  E,A
        MVI  D,0
        LXI  H,izbuf+1
        DAD  D
        STC
        RET
ifull:  CALL unrsv
        LDA  izon
        ORA  A
        JNZ  izfull
        LXI  D,mfull
        MVI  C,9
        CALL BDOS
        JMP  0
izfull: LHLD isp                ; файл списка не влез: его долой, список -
        SPHL                    ; мимо, FM - работать
        LXI  D,ifd
        MVI  C,16
        CALL BDOS
        LXI  D,ifd
        MVI  C,19
        CALL BDOS
        LXI  D,mzful
        MVI  C,9
        CALL BDOS
        JMP  iz9
; ---- «@BOOT ИМЯ.COM [/S]» ---------------------------------------------------
; Файл (диск A:-D:, без него C:, пользователь 0) - вместо C:OS.COM; «X:» - поиск
; по дискам, как в EXT (FFIND); берём первый найденный, какой есть. /S - потом
; и образ квазидиска (накладка M_DISK, вход 2). Файл сперва весь в памяти:
; дискета может и не прочитаться, а прежней OS.COM тогда уже не было бы.
; Прежняя OS.COM стирается, и новая получает её же запись каталога: загрузчик
; в ПЗУ до BOOT26 грузит только первую, и длиной не больше 16 КБ. Копия через
; ПКК или FM легла бы в любую свободную. Всё, что может не выйти (нет файла,
; велик, не читается, нет места), проверяется до стирания: T-72 на полном
; диске пишет молча.
BTLIN   EQU  WBUF+2F00h         ; MLINE накладки меню: «@BOOT ...», 0
OSMAX   EQU  16
osboot: CALL CURHIDE
        CALL USER0
        LXI  H,osnam
        CALL ifcbs
        MVI  A,3
        STA  ifs
        STA  ifd
        LXI  H,0
        SHLD obx
        XRA  A
        STA  obpnl
        LXI  H,iznm             ; имя - пробелами, тип - COM
        MVI  B,8
ob0:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  ob0
        LXI  H,'O'*256+'C'      ; тип - прежний вызов мог сменить
        SHLD iznm+8
        MVI  A,'M'
        STA  iznm+10
        LXI  D,BTLIN+1
ob1:    LDAX D
        INX  D
        ORA  A
        JZ   obnon
        CPI  ' '
        JNZ  ob1
ob2:    LDAX D
        INX  D
        CPI  ' '
        JZ   ob2
        MOV  B,A
        LDAX D
        CPI  ':'
        JNZ  ob3
        MOV  A,B
        ANI  5Fh
        CPI  'X'
        JNZ  ob2a
        LXI  H,obord            ; дом FM, другой квазидиск, A:, B:
        LDA  HOME
        CPI  4
        JNZ  ob2b
        LXI  H,obord4
ob2b:   MOV  A,M
        INX  H
        SHLD obx
        JMP  ob2c
ob2a:   SUI  'A'
        CPI  4
        JNC  obnon
        INR  A
ob2c:   STA  ifs
        INX  D
        INX  D
ob3:    DCX  D                  ; DE - имя
        LXI  H,iznm
        MVI  C,8
ob4:    LDAX D
        INX  D
        ORA  A
        JZ   ob7
        CPI  ' '
        JZ   ob7
        CPI  '.'
        JZ   ob6
        CPI  'a'
        JC   ob5
        CPI  'z'+1
        JNC  ob5
        ANI  5Fh
ob5:    MOV  B,A
        MOV  A,C
        ORA  A
        JZ   ob4
        MOV  M,B
        INX  H
        DCR  C
        JMP  ob4
ob6:    LXI  H,iznm+8
        MVI  C,3
        MVI  A,' '
        MOV  M,A
        INX  H
        MOV  M,A
        INX  H
        MOV  M,A
        DCX  H
        DCX  H
        JMP  ob4
ob7:    MOV  B,A                ; за именем - «/S» или ничего
        XRA  A
        STA  obsv
        MOV  A,B
ob7a:   ORA  A
        JZ   ob7c
        CPI  ' '
        JNZ  ob7b
        LDAX D
        INX  D
        JMP  ob7a
ob7b:   CPI  '/'
        JNZ  obnon
        LDAX D
        INX  D
        ANI  5Fh
        CPI  'S'
        JNZ  obnon
        STA  obsv
        LDAX D
        INX  D
        JMP  ob7a
ob7c:   LDA  iznm
        CPI  ' '
        JZ   obnon
        LXI  H,iznm
        LXI  D,ifs+1
        CALL icp11
ob7g:   LDA  ifs                ; есть ли такой диск и готов ли
        MOV  C,A
        LXI  H,DRVAB
        CPI  3
        JC   ob7d
        JZ   ob7f
        LXI  H,DRVD
ob7d:   MOV  A,M
        CPI  'Y'
        LXI  H,tobdr
        JNZ  obnxd
        MOV  A,C
        CPI  2
        JNZ  ob7e
        LDA  BENA
        CPI  'Y'
        JNZ  obnxd
ob7e:   MOV  A,C
        DCR  A
        CPI  2
        JNC  ob7f
        CALL OS_DRDY
        LXI  H,tobdr
        JC   obnxd
ob7f:   LXI  H,0
        DAD  SP
        SHLD obsp
        LXI  H,obtrn            ; ошибка диска - сюда, без вопроса ОС
        CALL OS_ETRP
        CALL obopn
        LXI  H,tobnf
        JZ   obnxd
        LXI  H,obtrp
        CALL OS_ETRP
        CALL isize
        STA  obsz
        ORA  A
        LXI  H,tobzr
        JZ   oberr
        CPI  OSMAX+1
        LXI  H,tobbg
        JNC  oberr
        LDA  ifs
        CPI  3
        JNZ  ob9
        LXI  H,osnam            ; сама OS.COM - только в образ
        LXI  D,iznm
        MVI  B,11
ob8:    LDAX D
        CMP  M
        JNZ  ob9
        INX  H
        INX  D
        DCR  B
        JNZ  ob8
        CALL USERBK
        LDA  obsv
        ORA  A
        LXI  H,tobsm
        JZ   obmsg
        MVI  A,'C'
        JMP  obsav
ob9:    CALL oclr               ; под RDS дело секунд на восемь
        LXI  H,tobgo
        CALL oputs
        CALL SC_SHOW
        LXI  H,WBUF
        SHLD obptr
        XRA  A
        STA  obrec
ob10:   CALL obdma
        LXI  D,ifs
        MVI  C,20
        CALL BDOS
        ORA  A
        JNZ  ob10a
        CALL obnxt
        JMP  ob10
ob10a:  DCR  A
        LXI  H,tobrd
        JNZ  oberr
        CALL obtof
        LXI  D,ifd              ; сколько вернёт прежняя (мимо блоков RDS)
        MVI  C,15
        CALL BDOS
        MVI  C,0
        INR  A
        JZ   ob13
        LXI  H,ifd+16
        MVI  B,16
ob11:   MOV  A,M
        INX  H
        ORA  A
        JZ   ob12
        SUI  RDSB1
        CPI  RDSBN
        JC   ob12
        INR  C
ob12:   DCR  B
        JNZ  ob11
ob13:   LDA  obsz
        SUB  C
        JNC  ob14
        XRA  A
ob14:   STA  obneed
        XRA  A
        STA  rson
        MVI  A,2
        STA  ralvd
        CALL ralv
        SHLD rsalv
        LDA  OSKIND
        DCR  A
        JNZ  ob15
        LDA  obneed
        CALL rsv
        LDA  rson
        ORA  A
        JNZ  ob16
        JMP  obful
ob15:   CALL rsfree
        LXI  H,obneed
        CMP  M
        JC   obful
ob16:   MVI  A,1
        STA  obpnl
        CALL obclr              ; прежняя - долой, и защищённая
        LXI  D,ifd
        MVI  C,30
        CALL BDOS
        CALL obclr
        LXI  D,ifd
        MVI  C,19
        CALL BDOS
        LDA  rson               ; её блоки среди 180-195 - снова заняты
        ORA  A
        JZ   ob17
        LHLD rsalv
        CALL rsset
ob17:   CALL obclr
        LXI  D,ifd
        MVI  C,22
        CALL BDOS
        INR  A
        LXI  H,tober
        JZ   oberr
        LXI  H,WBUF
        SHLD obptr
        LDA  obrec
        STA  obcnt
        XRA  A
        STA  obrec
ob18:   CALL obdma
        LXI  D,ifd
        MVI  C,21
        CALL BDOS
        ORA  A
        LXI  H,tober
        JNZ  oberr
        CALL obnxt
        LXI  H,obcnt
        DCR  M
        JNZ  ob18
ob19:   LXI  D,ifd
        MVI  C,16
        CALL BDOS
        INR  A
        LXI  H,tober
        JZ   oberr
        CALL unrsv
obdon:  CALL USERBK
        CALL obrel
        LDA  obsv
        ORA  A
        LXI  H,tobok
        JZ   obmsg
        MVI  A,1                ; ARGK = 1 - образ C: после «@BOOT»
obsav:  STA  ARGK
        MVI  A,M_DISK
        MVI  B,2
        JMP  OVLCALL
obrel:  XRA  A                  ; панели - с новым каталогом
        CALL obpan
        MVI  A,1
        CALL obpan
        LDA  ACTIVE
        STA  DPAN
        MVI  A,1
        JMP  HILITE
obpan:  PUSH PSW
        CALL DIRLOAD
        POP  PSW
        JMP  DRAWPAN
obnon:  LXI  H,tobno
        JMP  oberr
obful:  LXI  H,tobfl
; На этом диске файла нет (HL - почему): при «X:» - следующий диск.
obnxd:  PUSH H
        CALL obtof
        POP  D
        LHLD obx
        MOV  A,H
        ORA  L
        XCHG
        JZ   oberr
        XCHG
        MOV  A,M
        INX  H
        SHLD obx
        STA  ifs
        ORA  A
        JNZ  ob7g
        LXI  H,tobnf
        JMP  oberr
obord:  .db  3,4,1,2,0
obord4: .db  4,3,1,2,0
obx:    .dw  0
oberr:  PUSH H
        CALL obtof
        CALL unrsv
        CALL USERBK
        LDA  obpnl
        ORA  A
        CNZ  obrel
        POP  H
obmsg:  PUSH H
        CALL oclr
        POP  H
        JMP  oputs
obtrn:  LHLD obsp
        SPHL
        LXI  H,tobdr
        JMP  obnxd
obtrp:  LHLD obsp
        SPHL
        LXI  H,tobrd
        JMP  oberr
obtof:  LXI  H,0
        JMP  OS_ETRP
; Буфер: 96 записей в WBUF, прочие (до 32) - за накладкой; списки панелей там
; могут пострадать, их читаем заново.
obdma:  LHLD obptr
        XCHG
        MVI  C,26
        JMP  BDOS
obnxt:  LHLD obptr
        LXI  D,128
        DAD  D
        LDA  obrec
        INR  A
        STA  obrec
        CPI  96
        JNZ  obn1
        MVI  A,1
        STA  obpnl
        LXI  H,izlst
obn1:   SHLD obptr
        RET
; ifs - открыть с начала; Z - нет
obopn:  LXI  H,ifs+12
        CALL obc0
        LXI  D,ifs
        MVI  C,15
        CALL BDOS
        INR  A
        RET
obclr:  LXI  H,ifd+12
obc0:   MVI  B,24
obc1:   MVI  M,0
        INX  H
        DCR  B
        JNZ  obc1
        RET
osnam:  .db  'OS      COM'
obsz:   .db  0
obneed: .db  0
obsv:   .db  0
obsp:   .dw  0
obptr:  .dw  0
obrec:  .db  0
obpnl:  .db  0                  ; 1 - списки панелей или каталог C: уже не те
obcnt:  .db  0
tobgo:  .db  ' Замена C:OS.COM...',0
tobok:  .db  ' C:OS.COM заменена',0
tobsm:  .db  ' @BOOT: это и есть C:OS.COM',0
tobno:  .db  ' @BOOT: нужно имя файла и, если надо, /S',0
tobnf:  .db  ' @BOOT: такого файла нет',0
tobdr:  .db  ' @BOOT: диск не готов',0
tobrd:  .db  ' @BOOT: файл не читается, OS.COM прежняя',0
tobzr:  .db  ' @BOOT: файл пустой',0
tobbg:  .db  ' @BOOT: файл больше 16 КБ',0
tobfl:  .db  ' @BOOT: нет места, OS.COM прежняя',0
tober:  .db  ' @BOOT: ошибка диска',0

iname:  .db  'FM      COM','FM      OVL','FM      HLP'
        .db  'FM      MNU','FM      EXT'
; Версия - та же, что в tools/release.py и в шапке doc/FM.HLP.txt (release.py
; сверяет)
mins:   .db  13,10,'File Manager 1.2.0',13,10
        .db  'Е. Кундо, 2026',13,10,13,10,'$'
minsh:  .db  'Установка FM на '
minsd:  .db  'C:',13,10,'$'
mfull:  .db  13,10,'FM: нет места, установка не выполнена',13,10,'$'
mnofm:  .db  'FM: диск '
mnofd:  .db  'C: не размечен (каталог из нулей), FM не ставится',13,10,'$'
mzful:  .db  13,10,'Нет места: скопированы не все файлы из FM.ZGR',13,10,'$'
tzgr:   .db  'FM      ZGR'
izf:    .ds  36
izbuf:  .ds  128
iznm:   .ds  8
        .db  'COM'
izp:    .db  0
izon:   .db  0
isp:    .dw  0
iown:   .db  0                  ; КБ под свои файлы
izcnt:  .db  0
izeof:  .db  0
izlp:   .dw  0
ifs:    .ds  36
ifd:    .ds  36
ieof:   .db  0
ikeep:  .db  0
IZMAX   EQU  64                 ; больше в каталог C: не войдёт
izsrc   EQU  $                  ; имя справа от «=»
izb     EQU  $+11               ; начало имени, которое читаем
izlst   EQU  $+13               ; IZMAX пар имён по 22, за концом накладки

        END
