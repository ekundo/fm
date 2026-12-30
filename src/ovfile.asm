; Накладка M_FILE: файловые операции, как у CO (разбор co.asm: 072E, 0AA2,
; 0A5B, 159A, 1638, 220A, 218A, 2840, 1527, 23FE, 213D, 2870/dsel.asm).
;
; Все диалоги - в строке 23 с колонки 3, как у CO; окон нет. Файлы - только
; через БДОС (CO копирует мимо БДОС, секторами и своей записью каталога: это не
; переносится между ОС). Поэтому «файл уже есть» узнаём поиском (CO - по
; отказу МикроДОС создать файл; CP/M 2.2 такого отказа не даёт).
;
; Имена ядра - из ../out/core.sym (сборка пишет его после ядра). Свои метки
; здесь - со строчной буквы, чтобы не встретиться с именами ядра.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  fcopy              ; 0 - «5» копия
        JMP  fkszi              ; 1 - СС+6 копия с именем/маской
        JMP  fren               ; 2 - «6» имя
        JMP  fdel               ; 3 - «8» убрать
        JMP  fattr              ; 4 - СС+2 атрибуты
        JMP  fnew               ; 5 - СС+3 новый файл
        JMP  fdisk              ; 6 - «7» диск

ROWD    EQU  23                 ; строка диалогов
NBUF    EQU  96                 ; записей буфера копирования (WBUF..9FFF)

        INCLUDE ovui.inc
        INCLUDE ovin.inc

        INCLUDE ovsel.inc


; onew = omask, «?» - знаками записи HL (имя 0-7, тип 9-11; CO 22AF).
oexpand:
        LXI  D,omask
        LXI  B,onew
        PUSH H
        MVI  A,11
        STA  ocnt
ox1:    LDAX D
        CPI  '?'
        JNZ  ox2
        MOV  A,M
ox2:    STAX B
        INX  B
        INX  D
        INX  H
        LDA  ocnt
        CPI  4                  ; после имени - мимо метки записи
        JNZ  ox3
        INX  H
ox3:    DCR  A
        STA  ocnt
        JNZ  ox1
        POP  H
        RET
; CY - onew начинается с пробела (или знака меньше): такого файла панель не покажет.
oblnk:  LDA  onew
        ANI  7Fh
        CPI  21h
        RET
ocnt:   .db  0
onew:   .ds  11

        INCLUDE ovcopy.inc
orerdu: PUSH PSW                ; диск сменился: пустой пользователь -> 0
        CALL DIRLDU
        JMP  orerd1
; ==== перечитать панели ===========================================================
; Панель A - каталог заново, нарисовать; у активной - курсор (на 1).
oreread:
        PUSH PSW
        CALL DIRLOAD
orerd1:
        POP  PSW
        PUSH PSW
        CALL DRAWPAN
        POP  PSW
        LXI  H,ACTIVE
        CMP  M
        RNZ
        STA  DPAN
        MVI  A,1
        JMP  HILITE
; Активную, а если у соседней тот же диск - и её (CO 0E93).
orerd2: LDA  ACTIVE
        CALL oreread
        CALL osamed
        RNZ
        LDA  ACTIVE
        XRI  1
        JMP  oreread
; Z - у панелей один диск.
osamed: LDA  PSTR+P_DRV
        MOV  B,A
        LDA  PSTR+PSZ+P_DRV
        CMP  B
        RET

; Диск и пользователь панели A -> B, C.
opdu:   CALL PANPTR
        MOV  B,M
        INX  H
        MOV  C,M
        RET

; ==== «5» копия и СС+6 (CO 072E, 220A) ===========================================
fkszi:  CALL ocango
        RNZ
        CALL CURHIDE
        CALL oclr
        LXI  H,tkszi
        CALL oputs
        CALL oinput
        ORA  A
        JZ   oclr
        CALL oparse
        CALL oclr
        MVI  A,1
        JMP  fc0
fcopy:  CALL ocango
        RNZ
        CALL CURHIDE
        XRA  A
fc0:    STA  okszi
        LDA  ACTIVE             ; откуда и куда (по умолчанию - соседняя)
        CALL opdu
        MOV  A,B
        STA  osdrv
        MOV  A,C
        STA  osusr
        LDA  ACTIVE
        XRI  1
        CALL opdu
        MOV  A,B
        STA  oddrv
        MOV  A,C
        STA  odusr
        CALL oclr
        CALL odst               ; диск и пользователь - спросить
        JNZ  oclr
        CALL oclr
        LDA  okszi              ; тот же диск и пользователь - ничего (у «5»)
        ORA  A
        JNZ  fc1
        LDA  osdrv
        MOV  B,A
        LDA  oddrv
        CMP  B
        JNZ  fc1
        LDA  osusr
        MOV  B,A
        LDA  odusr
        CMP  B
        JZ   oclr
fc1:    LDA  oddrv              ; дискета-приёмник защищена - не начинать
        CALL owprot
        RNZ
        LDA  ACTIVE             ; курсор - запомнить (CO A950)
        STA  DPAN
        MVI  E,P_CUR
        CALL PGET
        STA  ocur
        LXI  H,0                ; сколько файлов и записей (по КБ панели) -
        SHLD osum               ; для градусника всей копии
        SHLD oacc
        CALL ompon
        LXI  H,ocntf
        CALL owalk
        LDA  ocnum
        STA  otot
        XRA  A
        STA  ocnum
        CALL ohead
        LXI  H,ocopy1
        CALL owalk
        CALL oremap
        LDA  oddrv              ; перечитать панели диска-приёмника
        MOV  B,A
        LDA  PSTR+P_DRV
        CMP  B
        MVI  A,0
        CZ   oreread
        LDA  oddrv
        MOV  B,A
        LDA  PSTR+PSZ+P_DRV
        CMP  B
        MVI  A,1
        CZ   oreread
        LDA  ACTIVE             ; курсор - на место
        STA  DPAN
        CALL PANSET
        LDA  ocur
        CALL SETCUR
        CALL ompoff
        CALL oclr
        JMP  SC_SHOW
okszi:  .db  0
ocur:   .db  0

; Строка копии (у CO 10A5 - «Копируется NNN-й файл X:=>Y:»): «Копия NNN из
; MMM X:=>Y: ИМЯ.ТИП», справа - процент и градусник всей копии (ovprog.inc).
ohead:  LXI  H,ohead
        SHLD ohfn
        LXI  H,1A09h            ; колонки: номера - 9, имени - 26
        SHLD onumc
        MVI  A,3
        STA  ocx
        STA  ohon
        LXI  H,tcop1
        CALL oputs
        CALL ocnt3
        LXI  H,tcop2
        CALL oputs
        LDA  otot
        CALL onum3
        LDA  osdrv
        ADI  'A'
        STA  tcop3
        LDA  oddrv
        ADI  'A'
        STA  tcop3+4
        LXI  H,tsp1
        CALL oputs
        LXI  H,tcop3
        CALL oputs
        LDA  ocx
        CALL oclrf
        CALL pbinit
        CALL oprog
        JMP  oname
; Новый файл: номер и имя (градусник - как был).
ocount: LDA  onumc
        STA  ocx
        CALL ocnt3
oname:  LDA  onamc              ; « ИМЯ.ТИП», хвост прежнего - долой
        STA  ocx
        LXI  H,tsp1
        CALL oputs
        LXI  H,orname
        CALL onmput
        LDA  ocx                ; до процента
        MOV  E,A
        MVI  A,PBTXT
        SUB  E
        MOV  C,A
        MVI  D,ROWD
        MVI  B,1
        MVI  A,R_CMD
        CALL SC_FILL
        JMP  SC_SHOW
onumc:  .db  9                  ; рядом: SHLD onumc
onamc:  .db  26
; Ход группы (удаление, переименование, атрибуты): « ДЕЛО NNN из MMM ИМЯ.ТИП»,
; справа - процент и градусник по числу файлов. Один файл - без хода.
; omst: HL - ДЕЛО, перед обходом; ostep - в начале файла (имя - в orname).
omst:   SHLD otitl
        XRA  A
        STA  ohon
        LXI  H,omhead
        SHLD ohfn
        LDA  ACTIVE
        STA  DPAN
        MVI  E,P_NSEL
        CALL PGET
        STA  otot
        RET
ostep:  LDA  otot
        CPI  2
        RC
        LDA  ohon
        ORA  A
        JZ   omhead
        CALL ocount
        JMP  ostp1
omhead: MVI  A,3
        STA  ocx
        STA  ohon
        LHLD otitl
        CALL oputs
        LDA  ocx
        STA  onumc
        CALL ocnt3
        LXI  H,tcop2
        CALL oputs
        LDA  otot
        CALL onum3
        LDA  ocx
        STA  onamc
        CALL oclrf
        CALL pbinit
        CALL oname
ostp1:  LDA  otot               ; сделано - файлов до этого
        MOV  E,A
        MVI  D,0
        LDA  ocnum
        DCR  A
        MOV  L,A
        MOV  H,D
        JMP  pbset
otitl:  .dw  0
tdelt:  .db  'Удаление ',0
trent:  .db  'Переименование ',0
tatrt:  .db  'Атрибуты ',0
; Номер файла (ocnum, до первого - 1) - три знака.
ocnt3:  LDA  ocnum
        ORA  A
        JNZ  onum3
        INR  A
onum3:  MOV  E,A
        MVI  D,0
        LXI  H,ocntb
        CALL NUM3
        MVI  M,0
        LXI  H,ocntb
        JMP  oputs
ocntb:  .ds  4
tcop1:  .db  'Копия ',0
tcop2:  .db  ' из ',0
tcop3:  .db  'X:=>Y:',0
; Счёт до копии (owalk): файлов - ocnum, записей - по КБ панели.
ocntf:  LXI  D,12
        DAD  D
        MOV  L,M
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        XCHG
        LHLD osum
        DAD  D
        SHLD osum
        RET
otot:   .db  0
osum:   .dw  0
oacc:   .dw  0
obase:  .dw  0
ofrec:  .dw  0
tkszi:  .db  ' Имя копии или маска - ',0

; Диск и пользователь приёмника (CO 0AA2, 0A5B). NZ - отмена.
odst:   MVI  A,3
        STA  ocx
        LDA  osdrv
        ADI  'A'
        STA  tcop3
        LDA  oddrv
        ADI  'A'
        STA  tcop3+4
        LXI  H,tcop3
        CALL oputs
        MVI  A,7
        STA  ocx
        LDA  oddrv
        ADI  'A'
        CALL okeyc
        CPI  0Dh
        JZ   od2
        CPI  1Ah
        JZ   od2
        MOV  B,A                ; буква диска - если он есть в «7» (CO 0AE4,
        SUI  'A'                ; xdrive.asm)
        CPI  4
        MOV  A,B
        JNC  od0
        SUI  'A'
        CALL odok
        MOV  A,B
        JZ   od1
od0:    CPI  ' '                ; прочие знаки - эхом, и отмена
        JC   od9
        CALL oputc
        CALL SC_SHOW
od9:    ORI  1
        RET
od1:    PUSH PSW
        CALL oputc
        POP  PSW
        SUI  'A'
        STA  oddrv
od2:    MVI  A,8                ; «:» и «User N» (CO 10D7: «:», табуляция)
        STA  ocx
        LXI  H,tusr0
        CALL oputs
        MVI  A,16
        STA  ocx
        LXI  H,tusr1
        CALL oputs
        LDA  odusr
        CALL HEXD1
        CALL oputc
        MVI  A,21
        STA  ocx
        LDA  odusr
        CALL HEXD1
        CALL okeyc
        CPI  0Dh
        JZ   od8
        CPI  1Ah
        JZ   od8
        CPI  '0'
        JC   od9
        CPI  '9'+1
        JC   od5
        CPI  'A'
        JC   od9
        CPI  'F'+1
        JNC  od9
        SUI  7
od5:    SUI  '0'
        STA  odusr
od8:    XRA  A
        RET
tusr0:  .db  ':',0
tusr1:  .db  'User ',0
osdrv:  .db  0
osusr:  .db  0
oddrv:  .db  0
odusr:  .db  0

; Один файл: запись HL -> приёмник (CO 159A, по смыслу).
ocopy1: SHLD orec
        LXI  D,12               ; записей файла - по КБ панели; до него
        DAD  D                  ; сделано oacc
        MOV  L,M
        MVI  H,0
        DAD  H
        DAD  H
        DAD  H
        SHLD ofrec
        XCHG
        LHLD oacc
        SHLD obase
        DAD  D
        SHLD oacc
        LXI  H,0
        SHLD odone
        LHLD orec
        CALL orecnm
        LDA  okszi
        ORA  A
        JZ   oc1n
        CALL ohead              ; СС+6: шапка целиком на каждом файле
        LHLD orec
        CALL oexpand            ; имя - по маске
        CALL oblnk
        JC   oc1x
        CALL osame              ; в самого себя - пропустить (у CO 1638 там
        JZ   oc1x               ; файл стирается и создаётся пустым)
        LXI  H,onew
        JMP  oc1m
oc1n:   CALL ocount
        LXI  H,orname
oc1m:   PUSH H                  ; источник открыть до замены: нет его (сменили
        LHLD orec               ; дискету) - прежний файл приёмника цел
        CALL orecnm
        LXI  H,orname
        LXI  D,ofcbs
        LDA  osdrv
        MVI  B,0
        CALL ofcb
        LDA  osusr
        CALL ouser
        LXI  D,ofcbs
        MVI  C,15
        CALL BDOS
        CPI  0FFh
        POP  H
        JZ   obad
        PUSH H                  ; ФУБ приёмника: имя без признаков
        LXI  D,ofcbd
        LDA  oddrv
        MVI  B,0
        CALL ofcb
        POP  H
        LXI  D,ofcbd
        LDA  odusr
        CALL oexist
        JZ   oc1a
        LXI  D,ofcbd
        LDA  odusr
        CALL orask
        JNZ  oc1x
        CALL ofits              ; не влезет - прежний файл не трогать
        JC   onofit
        LXI  D,ofcbd
        CALL ordel
oc1a:   LDA  odusr
        CALL ouser
        LXI  D,ofcbd
        MVI  C,22
        CALL BDOS
        CPI  0FFh
        JZ   odfull             ; каталог полон (CO молчит: группа «скопирована» не вся)
        CALL oprog
        LDA  odusr
        CALL ouser
        CALL ofinit
oc1r:   LDA  ofr                ; источник на КД - читать напрямую
        ORA  A
        JZ   oc1rb
        CALL fread
        JMP  oc1wb
oc1rb:  LDA  osusr              ; читать до NBUF записей
        CALL ouser
        LXI  H,WBUF
        MVI  B,0
oc1r1:  PUSH B
        PUSH H
        LXI  D,ofcbs
        CALL ord20
        POP  H
        POP  B
        ORA  A
        JNZ  oc1r2
        LXI  D,128
        DAD  D
        INR  B
        MOV  A,B
        CPI  NBUF
        JC   oc1r1
        XRA  A
oc1r2:  STA  oreof              ; 0 - ещё есть, 1 - конец, прочее - ошибка
        MOV  A,B
        STA  onrec
oc1wb:  LDA  onrec              ; сколько записей в этом заходе - для процента
        STA  onlast
        LDA  ofw                ; приёмник на КД - писать напрямую
        ORA  A
        JZ   oc1wc
        CALL fwrite
        JNZ  ofull
        JMP  oc1w9
oc1wc:  LDA  odusr              ; писать
        CALL ouser
        LXI  H,WBUF
oc1w:   LDA  onrec
        ORA  A
        JZ   oc1w9
        DCR  A
        STA  onrec
        PUSH H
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
        JMP  oc1w
oc1w9:  LHLD odone              ; записано - процент
        LDA  onlast
        ADD  L
        MOV  L,A
        JNC  oc1w8
        INR  H
oc1w8:  SHLD odone
        CALL oprog
        LDA  oreof
        ORA  A
        JZ   oc1r
        CPI  1
        JZ   oc1c
        CALL obad               ; источник не читается - недописанный долой
        JMP  oc1d
oc1c:   LXI  D,ofcbd            ; закрыть
        MVI  C,16
        CALL BDOS
        INR  A
        JZ   ofullw             ; последний сектор или каталог не записались
        CALL overify
        LHLD orec               ; признаки - как у источника
        LXI  D,9
        DAD  D
        MOV  A,M
        ANI  80h
        MOV  B,A
        INX  H
        MOV  A,M
        ANI  80h
        ORA  B
        JZ   oc1x
        LHLD orec
        LXI  D,9
        DAD  D
        MOV  A,M
        ANI  80h
        LXI  H,ofcbd+9
        ORA  M
        MOV  M,A
        LHLD orec
        LXI  D,10
        DAD  D
        MOV  A,M
        ANI  80h
        LXI  H,ofcbd+10
        ORA  M
        MOV  M,A
        LXI  D,ofcbd
        MVI  C,30
        CALL BDOS
oc1x:   LXI  D,0080h
        JMP  odma
; Новый файл не влез бы и на место прежнего: прежний цел, группа - стоп.
onofit: CALL oclr
        LXI  H,tnofit
        CALL oputs
        MVI  A,1
        STA  oabort
        CALL oc1x
        CALL SC_SHOW
        JMP  ogetk
tnofit: .db  'Мало места - прежний файл не тронут',0

; Влезет ли источник ofcbs в приёмник, если удалить там файл ofcbd: CY - нет.
; Карта блоков - по каталогу, как DIRLOAD (вектор ОС не годится, см. DFREE), без
; записей прежнего файла. WBUF между файлами свободен.
ofits:  LXI  D,ofcbs            ; длина источника - ф. 35 на чистом ФУБ
        LXI  H,FCBQ
        MVI  B,12
off1:   LDAX D
        MOV  M,A
        INX  D
        INX  H
        DCR  B
        JNZ  off1
        MVI  B,24
        CALL off0
        LDA  osusr
        CALL ouser
        LXI  D,FCBQ
        MVI  C,35
        CALL BDOS
        LHLD FCBQ+33
        SHLD offn
        INCLUDE ovfits.inc
; Градусник всей копии: до файла - obase, в нём - odone (не больше его
; записей по панели), всего - osum.
oprog:  LHLD odone
        XCHG
        LHLD ofrec
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JC   opg1
        XCHG
opg1:   XCHG                    ; DE - сделано в файле
        LHLD obase
        DAD  D
        XCHG
        LHLD osum
        XCHG
        JMP  pbset
odone:  .dw  0
onlast: .db  0

; Z - приёмник СС+6 (onew на oddrv, odusr) - сам источник.
osame:  LXI  H,osdrv
        LDA  oddrv
        CMP  M
        RNZ
        LXI  H,osusr
        LDA  odusr
        CMP  M
        RNZ
        LHLD orec
        CALL orecnm
        LXI  H,orname
        LXI  D,onew
        MVI  B,11
osm1:   LDAX D
        XRA  M
        ANI  7Fh
        RNZ
        INX  H
        INX  D
        DCR  B
        JNZ  osm1
        RET
        INCLUDE ovcbad.inc
orec:   .dw  0
oreof:  .db  0
onrec:  .db  0
ofcbs:  .ds  36
ofcbd:  .ds  36

; ==== «6» имя (CO 218A) ===========================================================
fren:   CALL ocango
        RNZ
        CALL owpact
        RNZ
        CALL CURHIDE
        CALL oclr
        LXI  H,tren
        CALL oputs
        CALL oinput
        ORA  A
        JZ   oclr
        CALL oparse
        LDA  ACTIVE
        CALL opdu
        MOV  A,B
        STA  osdrv
        MOV  A,C
        STA  osusr
        LXI  H,trent
        CALL omst
        CALL ompon
        LXI  H,oren1
        CALL owalk
        CALL oremap
        CALL orerd2             ; активная (курсор - на 1) и соседняя, если
        CALL ompoff             ; там тот же диск: в ней старое имя
        CALL oclr
        JMP  SC_SHOW
tren:   .db  ' Новое имя или маска - ',0

oren1:  SHLD orec
        CALL oexpand            ; новое имя -> onew
        CALL oblnk              ; пустое - файл пропал бы из панели
        RC
        LHLD orec
        CALL orecnm             ; старое -> orname
        CALL ostep
        LXI  H,orname           ; то же имя - нечего делать
        LXI  D,onew
        MVI  B,11
orn0:   LDAX D
        ANI  7Fh
        MOV  C,A
        MOV  A,M
        ANI  7Fh
        CMP  C
        JNZ  orn1
        INX  H
        INX  D
        DCR  B
        JNZ  orn0
        RET
orn1:   LXI  H,onew             ; новое занято?
        LXI  D,ofcbd
        LDA  osdrv
        MVI  B,0
        CALL ofcb
        LDA  osusr
        CALL oexist
        JZ   orn2
        LXI  D,ofcbd
        LDA  osusr
        CALL oreplace
        RNZ
orn2:   LXI  H,orname           ; у исходного признаки - долой (CO 0C2F)
        LXI  D,ofcbs
        LDA  osdrv
        MVI  B,0
        CALL ofcb
        LDA  osusr
        CALL oself              ; FM.SWP, FM.OVL дома - не переименовать
        JZ   oselfm
        LDA  osusr
        CALL ouser
        LXI  D,ofcbs
        MVI  C,30
        CALL BDOS
        LXI  H,ofcbd+1          ; ФУБ: старое, с 16-го - новое
        LXI  D,ofcbs+17
        MVI  B,11
        CALL ocpy
        XRA  A
        STA  ofcbs+16
        LXI  D,ofcbs
        MVI  C,23
        CALL BDOS
        INR  A
        RZ
        LXI  H,orname           ; признаки - новому имени, как были (CO их
        LXI  D,ofcbd+1          ; теряла: «только чтение» и «системный»)
        MVI  B,11
orn3:   MOV  A,M
        ANI  80h
        MOV  C,A
        LDAX D
        ANI  7Fh
        ORA  C
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  orn3
        LXI  D,ofcbd
        MVI  C,30
        JMP  BDOS

; ==== «8» убрать (CO 2840, 1527) ===================================================
fdel:   CALL ocango
        RNZ
        CALL owpact
        RNZ
        CALL CURHIDE
        LXI  H,mdel
        LXI  D,0402h            ; 4 строки, выбран «Отмена»
        CALL omenu
        CPI  1
        JZ   fd1
        CPI  3
        JZ   fd3
        RET
fd1:    CALL ompon
        LDA  ACTIVE
        CALL opdu
        MOV  A,B
        STA  osdrv
        MOV  A,C
        STA  osusr
        LXI  H,tdelt
        CALL omst
        LXI  H,odel1
        CALL owalk
        JMP  fd9
fd3:    CALL ompon
        LDA  ACTIVE             ; все «BAK» панели, без меток
        CALL opdu
        MOV  A,B
        STA  osdrv
        MOV  A,C
        STA  osusr
        LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        MVI  E,P_N
        CALL PGET
        ORA  A
        JZ   fd9
        STA  own
        LXI  H,tdelt
        CALL omst
        XRA  A                  ; сперва сосчитать их, потом удалять
        STA  otot
        STA  obdel
        CALL fd4s
        INR  A
        STA  obdel
        LXI  H,odel1
        SHLD owfn
        CALL fd4s
        JMP  fd9
fd4s:   XRA  A
        STA  ocnum
        STA  oabort
        STA  ow1n
fd4:    LDA  ow1n
        LHLD DLIST
        CALL DLADR
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        JM   fd5
        PUSH H
        LXI  D,9
        DAD  D
        LXI  D,tbak
        MVI  B,3
fd4a:   LDAX D
        MOV  C,A
        MOV  A,M
        ANI  7Fh
        CMP  C
        JNZ  fd4b
        INX  H
        INX  D
        DCR  B
        JNZ  fd4a
fd4b:   POP  H
        JNZ  fd5
        LDA  obdel
        ORA  A
        JZ   fd4c
        CALL owone              ; как обход: номер, АР2 - стоп
        LDA  oabort
        ORA  A
        RNZ
        JMP  fd5
fd4c:   LXI  H,otot
        INR  M
fd5:    LDA  own
        MOV  B,A
        LDA  ow1n
        INR  A
        STA  ow1n
        CMP  B
        JC   fd4
        XRA  A
        RET
obdel:  .db  0
fd9:    CALL oremap
        CALL orerd2
        CALL ompoff
        CALL oclr
        JMP  SC_SHOW
; Каталог поменялся (удаление, переименование, копия, запись): карты блоков
; FM.SWP и FM.OVL - заново. FM пишет подкачку и читает накладки прямо по
; ним; стёртый или переименованный FM.SWP иначе писался бы в блоки, которые
; уже отданы другому файлу. Нет FM.SWP - SWINIT сделает новый; нет FM.OVL -
; карты нет (OVDIRF = 0), накладки - через БДОС.
oremap:  XRA  A
        STA  OVDIRF
        CALL OVOPEN
        JMP  SWINIT
tbak:   .db  'BAK'
mdel:   .db  0,'Удалить',0,'Отмена',0,'Удалить "BAK"',0

; Один файл (CO 1527): защищённый или системный - спросить, одним вопросом
; «Удалить файл ИМЯ.ТИП (защищен, системный)? (Y/N)».
odel1:  SHLD orec
        CALL orecnm
        CALL ostep
        LHLD orec
        LXI  D,9
        DAD  D
        MOV  A,M                ; R/O - разряд 7 типа[0] -> разряд 0
        RLC
        ANI  1
        MOV  B,A
        INX  H
        MOV  A,M                ; SYS - разряд 7 типа[1] -> разряд 1
        RLC
        RLC
        ANI  2
        ORA  B
        JZ   odl3
        CALL odlq
        RNZ
odl3:   LXI  H,orname
        LXI  D,ofcbs
        LDA  osdrv
        MVI  B,0
        CALL ofcb
        LDA  osusr
        CALL oself              ; FM.SWP, FM.OVL дома - не удалять
        JZ   oselfm
        LDA  osusr
        CALL ouser
        LXI  D,ofcbs
        MVI  C,30               ; признаки - долой
        CALL BDOS
        LXI  D,ofcbs
        MVI  C,19
        CALL BDOS
        INR  A
        RNZ                     ; каталог не записался: «ИМЯ - Ошибка записи»
        LXI  H,terrd
        JMP  obadm
; «Удалить файл ИМЯ.ТИП» + признаки A + «? (Y/N)», ответ. Z - да.
odlq:   PUSH PSW
        CALL oclr
        CALL CURHIDE
        LXI  H,tdf
        CALL oputs
        LXI  H,orname
        CALL onmput
        POP  PSW
        CALL oatput
        LXI  H,tdq
        CALL oputs
        CALL SC_SHOW
        CALL oynp
        PUSH PSW
        CALL oclr
        CALL CURHIDE
        CALL ohred
        POP  PSW
        RET
tdf:    .db  ' Удалить файл ',0
tdq:    .db  '? (Y/N) ',0

; ==== СС+2 атрибуты (CO 23FE, 0C2F) ================================================
fattr:  CALL ocango
        RNZ
        CALL owpact
        RNZ
        CALL CURHIDE
        LXI  H,matr
        LXI  D,0403h
        CALL omenu
        CPI  1Bh
        RZ
        STA  oamode
        LDA  ACTIVE
        CALL opdu
        MOV  A,B
        STA  osdrv
        MOV  A,C
        STA  osusr
        LXI  H,tatrt
        CALL omst
        LXI  H,oatr1
        CALL owalk
        CALL osamed             ; тот же диск у соседней - и в ней новые признаки
        JNZ  fa1
        LDA  ACTIVE
        XRI  1
        CALL oreread
fa1:    LDA  ACTIVE             ; строки - заново, курсор
        STA  DPAN
        CALL PANSET
        CALL DRAWROWS
        MVI  A,1
        CALL HILITE
        CALL oclr
        JMP  SC_SHOW
matr:   .db  0,'Защищен',0,'Системный',0,'Сброс атр.',0
oamode: .db  0

oatr1:  SHLD orec
        LXI  D,9
        DAD  D
        LDA  oamode
        CPI  1
        JNZ  oa2
        MOV  A,M                ; R/O - добавить
        ORI  80h
        MOV  M,A
        JMP  oa4
oa2:    CPI  2
        JNZ  oa3
        INX  H                  ; SYS - добавить
        MOV  A,M
        ORI  80h
        MOV  M,A
        JMP  oa4
oa3:    MOV  A,M                ; оба - снять
        ANI  7Fh
        MOV  M,A
        INX  H
        MOV  A,M
        ANI  7Fh
        MOV  M,A
oa4:    LHLD orec
        CALL orecnm
        CALL ostep
        LXI  H,orname
        LXI  D,ofcbs
        LDA  osdrv
        MVI  B,1                ; с признаками
        CALL ofcb
        LDA  osusr
        CALL ouser
        LXI  D,ofcbs
        MVI  C,30
        JMP  BDOS

; ==== СС+3 новый файл (CO 213D) ====================================================
fnew:   CALL owpact             ; защищена или не готова - не создавать
        RNZ
        CALL CURHIDE
        CALL oclr
        LXI  H,tnew
        CALL oputs
        CALL oinput
        ORA  A
        JZ   oclr
        CALL oparse
        CALL CURREC             ; «?» - по файлу под курсором (пусто - пробелы)
        JNZ  fn0
        LXI  H,oblank
        JMP  fn1
fn0:    PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        JP   fn1
        LXI  H,oblank
fn1:    CALL oexpand
        LDA  onew               ; имя вышло пустым («*» на «..» или пустой
        ANI  7Fh                ; панели) - такого файла панель не покажет
        CPI  21h
        JC   oclr
        LDA  ACTIVE
        CALL opdu
        MOV  A,B
        STA  osdrv
        MOV  A,C
        STA  osusr
        LXI  H,onew
        LXI  D,ofcbd
        LDA  osdrv
        MVI  B,0
        CALL ofcb
        LDA  osusr
        CALL oexist
        JZ   fn2
        XRA  A                  ; шапки копии нет
        STA  ohon
        LXI  D,ofcbd
        LDA  osusr
        CALL oreplace
        JNZ  fn9
fn2:    LDA  osusr
        CALL ouser
        LXI  D,ofcbd
        MVI  C,22
        CALL BDOS
        CPI  0FFh
        JZ   fn9
        LXI  D,ofcbd
        MVI  C,16
        CALL BDOS
fn9:    CALL orerd2
        CALL oclr
        JMP  SC_SHOW
tnew:   .db  ' Имя нового файла - ',0
oblank: .db  '        ',' ','   ',0,0

; ==== «7» диск (CO 2870, dsel.asm MENU) ==============================================
; Пункты «"A"», «"B"» (если разрешён), «"C"», «"D"» (если есть); выбран диск
; панели. Пользователь панели не меняется.
fdisk:  CALL CURHIDE
        LDA  ACTIVE
        CALL PANPTR
        MOV  A,M
        STA  odcur
        MVI  A,1
        STA  odsel
        LXI  H,omdsk            ; меню - из доступных дисков
        MVI  M,0
        INX  H
        LXI  D,odlet
        MVI  C,1                ; строк (с заголовком)
        MVI  B,0                ; диск
fk1:    MOV  A,B
        CALL odok
        JNZ  fk3
        MOV  A,B                ; пункт «"X"»
        STAX D
        INX  D
        LDA  odcur
        CMP  B
        JNZ  fk2
        MOV  A,C
        STA  odsel
fk2:    INR  C
        MVI  M,'"'
        INX  H
        MOV  A,B
        ADI  'A'
        MOV  M,A
        INX  H
        MVI  M,'"'
        INX  H
        MVI  M,0
        INX  H
fk3:    INR  B
        MOV  A,B
        CPI  4
        JC   fk1
        LXI  H,omdsk
        MOV  D,C
        LDA  odsel
        MOV  E,A
        CALL omenu
        CPI  1Bh
        RZ
        DCR  A                  ; номер пункта -> диск
        MOV  E,A
        MVI  D,0
        LXI  H,odlet
        DAD  D
        MOV  B,M
        LDA  ACTIVE
        CALL PANPTR
        MOV  M,B
        INX  H                  ; P_SORT..: как были; P_CUR/P_TOP - DIRLOAD
        LDA  ACTIVE
        CALL orerdu
        CALL DRAWCMD
        CALL oclr
        JMP  SC_SHOW
; Диск (0..3) есть в меню? Z - да. Признаки DRVAB и DRVD ставит проба
; оборудования на старте (ovhdd.asm, вход 2).
        INCLUDE ovdok.inc
odcur:  .db  0
odsel:  .db  0
odlet:  .ds  4
omdsk:  .ds  20

        INCLUDE ovwprt.inc
; Дискета активной панели защищена? (для «6», «8», атрибутов)
owpact: LDA  ACTIVE
        CALL opdu
        MOV  A,B
        JMP  owprot
        INCLUDE ovfast.inc
        INCLUDE ovprog.inc

        END
