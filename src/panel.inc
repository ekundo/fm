; Панели: вид и клавиши, как у CO (описание - по co-src/co.asm 0890-0F9A,
; 19E8-1D5B). Подключается в core.asm.
;
; Экран: строка 0 - шапки (панель 0 - колонки 0-39, панель 1 - 40-79),
; 1 - верхняя рамка, 2-21 - список, 22 - нижняя рамка (в ней - сколько
; отмечено), 23 - приглашение и командная строка, 24 - подсказка.
; Вид «K» - 60 файлов: колонки с 1, 14, 27 по 12 знаков, разделители │ в 13 и
; 26. Вид «P» - 40 файлов: колонки с 1 и 21, в каждой «имя.тип КБK»,
; разделитель ║ в 20. Вертикали CO проводит точками прямо в видеопамяти; здесь
; это знаки ║ и │ той же сетки.

; ---- переменные панели: блок PSZ байт с PSTR + p * PSZ -----------------------
P_DRV   EQU  0                  ; диск: 0 - A ...
P_USR   EQU  1                  ; пользователь
P_SORT  EQU  2                  ; 1 - по имени, 2 - по типу, 3 - по размеру, 4 - реально
P_SHOW  EQU  3                  ; системные: 1 - показаны, 0 - спрятаны
P_VIEW  EQU  4                  ; 'K' или 'P'
P_N     EQU  5                  ; строк в списке (с пользователями)
P_NU    EQU  6                  ; из них строк пользователей
P_HID   EQU  7                  ; спрятано системных (по экстентам)
P_FREE  EQU  8                  ; свободно, КБ (2 байта)
P_CUR   EQU  10                 ; курсор: номер строки списка с 1
P_TOP   EQU  11                 ; левая видимая колонка (по 20 строк)
P_BLM   EQU  12
P_NSEL  EQU  13                 ; отмечено
P_SSEL  EQU  14                 ; на сколько КБ (2 байта)
PSZ     EQU  16

PSTR:   .db  2, 0, 1, 1, 'K', 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0     ; C: (CO 3E91)
        .db  0, 0, 1, 1, 'K', 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0     ; A: (CO 3E92; системные
                                ; показаны - CO.PRM поставки: 3E96 = 11h)

; HL - блок панели A. Регистры, кроме HL, целы.
PANPTR: PUSH PSW
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        PUSH D
        MOV  E,A
        MVI  D,0
        LXI  H,PSTR
        DAD  D
        POP  D
        POP  PSW
        RET

; Поле E панели DPAN -> A.
PGVP:   MVI  E,P_VIEW           ; Z - вид панели «P» (полный)
        CALL PGET
        CPI  'P'
        RET
PGETN:  MVI  E,P_N
        JMP  PGET
PGETD:  MVI  E,P_DRV
PGET:   PUSH H
        PUSH D
        LDA  DPAN
        CALL PANPTR
        MVI  D,0
        DAD  D
        MOV  A,M
        POP  D
        POP  H
        RET

; Для чтения каталога: DLIST, DDRV, DUSR, DSORTM, DSHOW - по панели DPAN.
PANSET: LDA  DPAN
        ORA  A
        LXI  H,PANELS
        JZ   pss1
        LXI  H,PANELS+PLSIZE
pss1:   SHLD DLIST
        LDA  DPAN
        CALL PANPTR
        MOV  A,M
        STA  DDRV
        INX  H
        MOV  A,M
        STA  DUSR
        INX  H
        MOV  A,M
        STA  DSORTM
        INX  H
        MOV  A,M
        STA  DSHOW
        RET

; Итоги чтения - в панель DPAN; курсор - на первую строку.
PANPUT: LDA  DPAN
        CALL PANPTR
        PUSH H
        LXI  D,P_N
        DAD  D
        LDA  DCNT
        MOV  M,A
        INX  H
        LDA  DNUS
        MOV  M,A
        INX  H
        LDA  DHID
        MOV  M,A
        INX  H
        LDA  DFRE
        MOV  M,A
        INX  H
        LDA  DFRE+1
        MOV  M,A
        INX  H
        MVI  M,1                ; P_CUR
        INX  H
        MVI  M,0                ; P_TOP
        INX  H
        LDA  DBLM
        MOV  M,A
        INX  H
        XRA  A
        MOV  M,A                ; P_NSEL
        INX  H
        MOV  M,A
        INX  H
        MOV  M,A
        POP  H
        RET

; ---- отрисовка -------------------------------------------------------------------
; Панель A целиком: рамки, список, шапка, отмеченные.
DRAWPAN:
        STA  DPAN
        CALL PANSET
        CALL PCOL0
        MVI  B,B_TL             ; верх
        MVI  C,B_H
        MVI  D,B_TR
        CALL MKLINE
        LDA  PCOL
        MOV  E,A
        MVI  D,1
        LXI  H,LBUF
        MVI  A,R_FRAME
        CALL SC_PUTS
        MVI  B,B_BL             ; низ
        MVI  C,B_H
        MVI  D,B_BR
        CALL MKLINE
        LDA  PCOL
        MOV  E,A
        MVI  D,22
        LXI  H,LBUF
        MVI  A,R_FRAME
        CALL SC_PUTS
        CALL DRAWROWS
        CALL DRAWSEL
        LDA  DPAN               ; левая панель: признак протокола в рамке
        ORA  A
        CZ   DRAWPTK
        CALL HDINFO             ; дискета НЖМД - в рамке
        JMP  DRAWHD1

; PCOL = 40 * DPAN.
PCOL0:  LDA  DPAN
        ORA  A
        MVI  A,0
        JZ   pc01
        MVI  A,40
pc01:   STA  PCOL
        RET

; LBUF = B, 38 раз C, D, ноль.
MKLINE: LXI  H,LBUF
        MOV  M,B
        INX  H
        MVI  E,38
ml1:    MOV  M,C
        INX  H
        DCR  E
        JNZ  ml1
        MOV  M,D
        INX  H
        MVI  M,0
        RET

; Строки 2-21 списка панели DPAN (с левой видимой колонки), без курсора.
DRAWROWS:
        CALL PCOL0
        MVI  A,1                ; шаблон: рамка и разделители без имён
        STA  MKT
        CALL MKROW
        XRA  A
        STA  MKT
        STA  PROW
        LXI  H,LBUF             ; все 20 строк - одной заливкой: рамки в них
        LDA  PCOL               ; одни и те же
        MOV  E,A
        MVI  D,2
        MVI  B,20
        MVI  A,R_NORM
        CALL SC_PUTN
drw1:   CALL TXROW              ; имена - одними знаками по чистому фону
        LDA  PROW
        INR  A
        STA  PROW
        CPI  20
        JC   drw1
        RET
MKT:    .db  0

; Имена строки PROW списка панели DPAN - знаками (SC_TEXT) по фону шаблона.
TXROW:  MVI  C,0
tx1:    PUSH B
        CALL ROWENT
        POP  B
        CPI  0FFh
        JZ   tx5
        PUSH B
        MOV  B,A
        LXI  H,LBUF
        CALL ENTTXT
        CALL PGVP
        JNZ  tx2
        LXI  H,LBUF+12
        MOV  A,B
        CALL ENTKB
        INX  H
        MVI  M,0
        POP  B
        MOV  A,C                ; колонка: 1 + 20*C
        ORA  A
        MVI  A,1
        JZ   tx4
        MVI  A,21
        JMP  tx4
tx2:    XRA  A
        STA  LBUF+12
        POP  B
        MOV  E,C
        MVI  D,0
        LXI  H,KCOLS
        DAD  D
        MOV  A,M
tx4:    MOV  E,A
        LDA  PCOL
        ADD  E
        MOV  E,A
        LDA  PROW
        ADI  2
        MOV  D,A
        PUSH B
        LXI  H,LBUF
        MVI  A,R_NORM
        CALL SC_TEXT
        POP  B
tx5:    INR  C
        MVI  E,P_VIEW
        PUSH B
        CALL PGET
        POP  B
        CPI  'P'
        MVI  A,2
        JZ   tx6
        MVI  A,3
tx6:    CMP  C
        JNZ  tx1
        RET

; LBUF = строка PROW списка панели DPAN: ║, колонки, ║.
MKROW:  LXI  H,LBUF
        MVI  M,B_V
        INX  H
        MVI  B,38
mr1:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  mr1
        MVI  M,B_V
        INX  H
        MVI  M,0
        CALL PGVP
        JZ   mrp
        MVI  A,B_VS             ; вид «K»: 3 колонки
        STA  LBUF+13
        STA  LBUF+26
        LDA  MKT
        ORA  A
        RNZ
        MVI  C,0
mrk1:   PUSH B
        CALL ROWENT             ; A - номер строки списка или FFh
        POP  B
        CPI  0FFh
        JZ   mrk2
        PUSH B
        MOV  B,A
        MOV  E,C                ; куда: LBUF + 1, 14, 27
        MVI  D,0
        LXI  H,KCOLS
        DAD  D
        MOV  E,M
        MVI  D,0
        LXI  H,LBUF
        DAD  D
        MOV  A,B
        CALL ENTTXT
        POP  B
mrk2:   INR  C
        MOV  A,C
        CPI  3
        JC   mrk1
        RET
mrp:    MVI  A,B_V              ; вид «P»: 2 колонки
        STA  LBUF+20
        LDA  MKT
        ORA  A
        RNZ
        MVI  C,0
mrp1:   PUSH B
        CALL ROWENT
        POP  B
        CPI  0FFh
        JZ   mrp2
        PUSH B
        MOV  B,A
        MOV  A,C                ; LBUF + 1 + 20 * колонка
        ORA  A
        MVI  A,1
        JZ   mrp3
        MVI  A,21
mrp3:   MOV  E,A
        MVI  D,0
        LXI  H,LBUF
        DAD  D
        MOV  A,B
        PUSH H
        CALL ENTTXT
        POP  H
        LXI  D,12               ; « КБK»
        DAD  D
        MOV  A,B
        CALL ENTKB
        POP  B
mrp2:   INR  C
        MOV  A,C
        CPI  2
        JC   mrp1
        RET

; Номер строки списка в строке экрана PROW, колонке C окна панели DPAN -> A
; (с 0), FFh - пусто.
ROWENT: MVI  E,P_TOP
        CALL PGET
        ADD  C
        MOV  B,A                ; колонка списка
        ADD  A                  ; *20
        ADD  A
        ADD  B
        ADD  A
        ADD  A
        MOV  B,A
        LDA  PROW
        ADD  B
        MOV  B,A
        CALL PGETN
        SUI  1                  ; пусто - строк нет (DCR дал бы FFh)
        JC   re9
        CMP  B
        MOV  A,B
        RNC
re9:    MVI  A,0FFh
        RET

; 12 знаков строки A списка панели DPAN - в HL: «имя метка тип» или
; «. user N dir». B цел.
ENTTXT: PUSH B
        PUSH H
        LHLD DLIST
        CALL DLADR
        XCHG                    ; DE - запись
        POP  H
        PUSH D
        LXI  B,E_USR
        XCHG
        DAD  B
        MOV  A,M
        XCHG
        POP  D
        ORA  A
        JM   et2
        MVI  B,12               ; файл: 12 байт как есть, только 0 - пробелом:
et1:    LDAX D                  ; строка до нуля (имя из порченого каталога
        ORA  A                  ; обрывало строку панели)
        JNZ  et1a
        MVI  A,' '
et1a:   MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  et1
        POP  B
        RET
et2:    CPI  0C0h               ; «..»
        JC   et5
        MVI  M,'.'
        INX  H
        MVI  M,'.'
        INX  H
        MVI  B,10
et4:    MVI  M,' '
        INX  H
        DCR  B
        JNZ  et4
        POP  B
        RET
et5:    ANI  0Fh                ; пользователь
        CALL HEXD1
        PUSH PSW
        LXI  D,TUSER
        MVI  B,12
et3:    LDAX D
        MOV  M,A
        INX  H
        INX  D
        DCR  B
        JNZ  et3
        POP  PSW
        DCX  H                  ; номер - на место N (7-й знак)
        DCX  H
        DCX  H
        DCX  H
        DCX  H
        MOV  M,A
        POP  B
        RET
TUSER:  .db  '. user N dir'
KCOLS:  .db  1, 14, 27          ; колонки вида «K» от края панели

; « КБK» строки A - в HL: пробел, 3 цифры (ведущие нули - пробелы), «K».
ENTKB:  PUSH B
        PUSH H
        LHLD DLIST
        CALL DLADR
        LXI  D,E_KB
        DAD  D
        MOV  A,M
        POP  H
        MVI  M,' '
        INX  H
        MOV  E,A
        MVI  D,0
        CALL NUM3
        MVI  M,'K'
        POP  B
        RET

; HL - куда, DE - число (до 999): 3 знака, ведущие нули - пробелами (не
; больше двух, как CO 0E00). HL - за ними.
NUMT:   MVI  A,80h              ; то же без ведущих нулей (не пробелами)
        .db  0FEh               ; CPI - съедает XRA
NUM3:   XRA  A                  ; ещё ведущие нули
        STA  NZERO
        PUSH B
        LXI  B,100
        CALL ndig
        LXI  B,10
        CALL ndig
        MOV  A,E
        ADI  '0'
        MOV  M,A
        INX  H
        POP  B
        RET
ndig:   MVI  A,'0'-1            ; цифра = DE / BC
nd1:    INR  A
        PUSH PSW
        MOV  A,E
        SUB  C
        MOV  E,A
        MOV  A,D
        SBB  B
        MOV  D,A
        JC   nd2
        POP  PSW
        JMP  nd1
nd2:    MOV  A,E                ; вернуть лишний вычет
        ADD  C
        MOV  E,A
        MOV  A,D
        ADC  B
        MOV  D,A
        POP  PSW
        CPI  '0'
        JNZ  nd3
        LDA  NZERO
        ORA  A
        MVI  A,' '
        JZ   nd4
        RM                      ; NUMT - ведущий ноль не пишется
        MVI  A,'0'
        JMP  nd4
nd3:    PUSH PSW
        MVI  A,1
        STA  NZERO
        POP  PSW
nd4:    MOV  M,A
        INX  H
        RET
NZERO:  .db  0

; Шапка панели DPAN: «Диск UA: NNN файлов, FFFK свободно» (U - пользователь,
; если не 0; спрятаны - «NNN+H»), у активной - негатив. Ширина - 40, у правой -
; 34: справа в строке 0 - часы. Не влезает - без слова «Диск».
DRAWHD1:
        CALL PCOL0
        LXI  H,LBUF
        LXI  D,TDSK
        CALL hdcpy
        MVI  E,P_USR
        CALL PGET
        ORA  A
        JZ   hd2
        CALL HEXD1
        MOV  M,A
        INX  H
hd2:    CALL PGETD
        ADI  'A'
        MOV  M,A
        INX  H
        MVI  M,':'
        INX  H
        MVI  M,' '
        INX  H
        CALL PGETN              ; файлов = строк - строк пользователей
        MOV  B,A
        MVI  E,P_NU
        CALL PGET
        CMA
        INR  A
        ADD  B
        MOV  C,A                ; C - число перед словом
        STA  HDZ
        CALL hdnum
        MVI  E,P_SHOW           ; спрятаны - «+N»
        CALL PGET
        ORA  A
        JNZ  hd3
        MVI  E,P_HID
        CALL PGET
        ORA  A
        JZ   hd3
        MVI  M,'+'
        INX  H
        MOV  C,A
        CALL hdnum
hd3:    LXI  D,TFIL             ; « файл» + окончание по C
        CALL hdcpy
        MOV  A,C
hd5:    SUI  100
        JNC  hd5
        ADI  100                ; A = C mod 100
        LXI  D,TFOV
        CPI  11
        JC   hd6
        CPI  15
        JC   hd8
hd6:    SUI  10
        JNC  hd6
        ADI  10                 ; mod 10
        ORA  A
        JZ   hd8
        CPI  5
        JNC  hd8
        LXI  D,TFA
        DCR  A
        JNZ  hd8
        LXI  D,TFOV+2           ; 1 - без окончания
hd8:    CALL hdcpy
        LXI  D,TFREE
        CALL hdcpy
        MVI  E,P_FREE+1
        CALL PGET
        MOV  B,A
        MVI  E,P_FREE
        CALL PGET
        MOV  E,A
        MOV  D,B
        ORA  B                  ; HDZ: 0 - ни файлов, ни места
        PUSH H
        LXI  H,HDZ
        ORA  M
        MOV  M,A
        POP  H
        CALL NUMT
        MVI  M,'K'
        INX  H
        LXI  D,TFRE2            ; « свободно»
        CALL hdcpy
        LDA  PCOL               ; пробелы до ширины
        ORA  A
        MVI  A,(LBUF+40) & 0FFh
        JZ   hd9
        MVI  A,(LBUF+34) & 0FFh
hd9:    LXI  D,LBUF             ; (LBUF - LBUF+45 в одной странице)
        CMP  L
        JNC  hd10
        ADI  5                  ; не влезла - начать за «Диск »
        LXI  D,LBUF+5
hd10:   CMP  L
        JZ   hd11
        MVI  M,' '
        INX  H
        JMP  hd10
hd11:   MVI  M,0
        LDA  ACTIVE
        MOV  B,A
        LDA  DPAN
        CMP  B
        MVI  A,R_HACT
        JZ   hd4
        MVI  A,R_HEAD
hd4:    MOV  C,A
        XCHG                    ; HL - начало строки
        LDA  PCOL
        MOV  E,A
        MVI  D,0
        MOV  A,C
        CALL SC_PUTS
        LDA  HDZ                ; файлов нет (строки «..» и пользователей - не
        ORA  A                  ; в счёт) и места нет - «Ошибка диска» в
        RNZ                     ; строке 8, колонке 14 панели (CO 0F33)
        LDA  PCOL
        ADI  14
        MOV  E,A
        MVI  D,8
        LXI  H,TDERR
        MVI  A,R_CURS
        JMP  SC_PUTS
TDERR:  .db  'Ошибка диска',0
HDZ:    .db  0
TDSK:   .db  'Диск ',0
TFIL:   .db  ' файл',0
TFA:    .db  'а',0
TFOV:   .db  'ов',0
TFREE:  .db  ', ',0
TFRE2:  .db  ' свободно',0
; C -> HL без ведущих нулей.
hdnum:  MOV  E,C
        MVI  D,0
        JMP  NUMT
; Строка DE (до 0) -> HL.
hdcpy:  LDAX D
        ORA  A
        RZ
        MOV  M,A
        INX  H
        INX  D
        JMP  hdcpy

; Нижняя рамка: отмеченные «NNN/MMM » негативом с колонки 29 панели, иначе ═.
DRAWSEL:
        CALL PCOL0
        MVI  E,P_NSEL
        CALL PGET
        ORA  A
        JZ   dsl2
        MOV  E,A
        MVI  D,0
        LXI  H,LBUF
        CALL NUM3
        MVI  M,'/'
        INX  H
        PUSH H
        MVI  E,P_SSEL
        CALL PGET
        MOV  C,A
        MVI  E,P_SSEL+1
        CALL PGET
        MOV  D,A
        MOV  E,C
        POP  H
        CALL NUM3
        MVI  M,' '
        INX  H
        MVI  M,0
        MVI  A,R_HACT
        JMP  dsl3
dsl2:   LXI  H,LBUF
        MVI  B,8
dsl1:   MVI  M,B_H
        INX  H
        DCR  B
        JNZ  dsl1
        MVI  M,0
        MVI  A,R_FRAME
dsl3:   PUSH PSW
        LDA  PCOL
        ADI  29
        MOV  E,A
        MVI  D,22
        LXI  H,LBUF
        POP  PSW
        JMP  SC_PUTS

; Курсор панели DPAN: A = 1 - показать (негатив), 0 - снять.
HILITE: STA  HION
        CALL PANSET
        CALL PCOL0
        CALL PGETN
        ORA  A
        RZ                      ; пусто - курсора нет
        MVI  E,P_CUR
        CALL PGET
        DCR  A
        MOV  B,A                ; строка списка с 0
        MVI  C,0                ; колонка окна: (B / 20) - TOP
        MOV  A,B
hl1:    CPI  20
        JC   hl2
        SUI  20
        INR  C
        JMP  hl1
hl2:    ADI  2
        STA  PROW               ; строка экрана
        MVI  E,P_TOP
        CALL PGET
        MOV  D,A
        MOV  A,C
        SUB  D
        MOV  C,A
        LXI  H,LBUF
        MOV  A,B
        PUSH B
        CALL ENTTXT             ; 12 знаков
        POP  B
        CALL PGVP
        MVI  A,1                ; колонка экрана: 1 + 13*C (K) или 1 + 20*C (P)
        JNZ  hl3
        MOV  A,C
        ORA  A
        MVI  A,1
        JZ   hl4
        MVI  A,21
        JMP  hl4
hl3:    PUSH H
        MOV  E,C
        MVI  D,0
        LXI  H,KCOLS
        DAD  D
        MOV  A,M
        POP  H
hl4:    MOV  E,A
        LDA  PCOL
        ADD  E
        MOV  E,A
        PUSH D
        CALL PGVP               ; «P»: ещё « КБK»
        JNZ  hl5
        LXI  H,LBUF+12
        MOV  A,B
        CALL ENTKB
        INX  H                  ; «K» - тоже под курсор
        MVI  M,0
        JMP  hl6
hl5:    XRA  A
        STA  LBUF+12
hl6:    POP  D
        LDA  PROW
        MOV  D,A
        LDA  HION
        ORA  A
        MVI  A,R_CURS
        JNZ  hl7
        MVI  A,R_NORM
hl7:    LXI  H,LBUF
HLOUT:  JMP  SC_PUTS            ; блиттер ставит сюда свой вход (B_INIT)
HION:   .db  0

; Приглашение «UD>» в строке 23 (панель ACTIVE), командная строка чистая,
; кодировка - в 76-78.
DRAWCMD:
        LDA  ACTIVE
        STA  DPAN
        MVI  E,P_USR
        CALL PGET
        ORA  A
        MVI  B,' '
        JZ   dc1x
        CALL HEXD1
        MOV  B,A
dc1x:   MOV  A,B
        STA  LBUF
        CALL PGETD
        ADI  'A'
        STA  LBUF+1
        MVI  A,'>'
        STA  LBUF+2
        XRA  A
        STA  LBUF+3
        LXI  H,LBUF
        LXI  D,1700h
        MVI  A,R_CMD
        CALL SC_PUTS
        XRA  A                  ; строка - как есть, курсор
        STA  CVIS
        STA  MSG23              ; поле нарисовано заново - сообщения нет
        CALL CLDRAW
        CALL CURSHOW
        LXI  H,TCPAGE
        LXI  D,174Ah
        MVI  A,R_CMD
        JMP  SC_PUTS
TCPAGE: .db  '  '
; Настройки - подряд, так они и лежат в записи состояния (STREC):
SETS:
TCLAB:  .db  'K-8 ',0           ; метка кодировки (CO 3E8C), меняет Ф2
HDNA:   .dw  0                  ; дискеты НЖМД, выбранные в FM (номер + 1;
HDNB:   .dw  0                  ; 0 - не выбирали): восстановить на старте
VENC:   .db  '8'                ; режим: '8' K-8, 'S' RUS, 'T' LAT, 'L' R/L (CO 3E8F)
VERIFY: .db  'Y'                ; проверять копию: 'Y'/'N' (CO 3E90; CO.PRM поставки)
BENA:   .db  'Y'                ; диск B доступен: 'Y'/'N' (CO 3E97)
COLBG:  .db  00h                ; цвет фона (CO 1F7D)
COLFG:  .db  38h                ; цвет знаков (CO 1F7E; CO.PRM поставки)
PAUSE:  .db  0Fh                ; пауза до гашения, 0 - не гасить (CO 1F7F; CO.PRM поставки)
SETSZ   EQU  $-SETS
; Цвета заставки (ovsav.asm) - в записи состояния за COLORS, с меткой 'Z'
; (в записи старой сборки там нули - тогда эти умолчания).
SAVMK:  .db  'Z'
SAVFG:  .db  0FFh               ; звёзды
SAVBG:  .db  00h                ; небо
HDLST:  .db  0                  ; список дискет НЖМД: 0 - с файлами и занятым, 1 - номер и метка
EXTHL:  .db  0                  ; с блиттером: 0 - файлы с типом из FM.EXT белые, прочие голубые; 1 - все белые
SAVSD:  .dw  0ACE1h             ; затравка случайных чисел заставки

; ---- движение курсора -------------------------------------------------------------
; Курсор активной панели -> A (с 1 до N). Окно сдвигается целыми колонками,
; если курсор из него вышел; тогда список перерисовывается.
; SETCK - то же с клавиш: курсор не сдвинулся (вверх на первом, вниз на
; последнем) - не трогать, иначе он мигнёт. Прочие (после перечитывания
; панели) рисуют его всегда.
SETCK:  MVI  C,1
        .db  21h                ; LXI H - мимо MVI C,0
SETCUR: MVI  C,0
        STA  NCUR               ; C - до sc2 цел (PGET его не трогает)
        LDA  ACTIVE
        STA  DPAN
        CALL PGETN
        MOV  B,A
        LDA  NCUR
        CMP  B                  ; не дальше последней
        JC   sc1
        JZ   sc1
        MOV  A,B
sc1:    ORA  A
        JNZ  sc2
        MVI  A,1
sc2:    STA  NCUR
        DCR  C
        JNZ  sc2a
        MVI  E,P_CUR
        CALL PGET
        LXI  H,NCUR
        CMP  M
        RZ
sc2a:   CALL CSYNC              ; клетки курсора - по лучу
        XRA  A                  ; старый - снять
        CALL HILITE
        LDA  ACTIVE
        STA  DPAN
        CALL PANPTR
        LXI  D,P_CUR
        DAD  D
        LDA  NCUR
        MOV  M,A
        DCR  A                  ; колонка списка = (курсор-1) / 20
        MVI  C,0
sc3:    CPI  20
        JC   sc4
        SUI  20
        INR  C
        JMP  sc3
sc4:    INX  H                  ; P_TOP
        CALL PGVP
        MVI  B,3                ; видно колонок
        JNZ  sc5
        MVI  B,2
sc5:    MOV  A,C
        CMP  M
        JC   sc6                ; левее окна
        MOV  A,M
        ADD  B
        DCR  A                  ; последняя видимая
        CMP  C
        JNC  sc8                ; в окне
        MOV  A,C                ; правее: TOP = C - видно + 1
        SUB  B
        INR  A
        MOV  M,A
        JMP  sc7
sc6:    MOV  M,C
sc7:    CALL PANSET
        CALL DRAWROWS
sc8:    MVI  A,1
        JMP  HILITE
NCUR:   .db  0
; Клетки курсора - прежняя и новая - рисуются одна за другой (каждая - около
; четверти кадра) после одного ожидания луча. Строки рядом (до 12) - луч
; ниже нижней, обе готовы до его возврата. Далеко (переход в другую колонку)
; - луч ниже верхней: верхняя - за ним, нижняя - до него.
CSYNC:  MVI  E,P_CUR
        CALL PGET
        CALL crow
        MOV  C,A
        LDA  NCUR
        CALL crow
        CMP  C                  ; A - нижняя, C - верхняя
        JNC  cs1
        MOV  B,A
        MOV  A,C
        MOV  C,B
cs1:    MOV  D,A
        SUB  C
        CPI  13
        JC   RSYNC
        MOV  D,C
        JMP  RSYNC
; Курсор A (с 1) - строка экрана: 2 + (A - 1) mod 20.
crow:   DCR  A
crw1:   CPI  20
        JC   crw2
        SUI  20
        JMP  crw1
crw2:   ADI  2
        RET
; Клетка в строке экрана D - сразу за лучом (без блиттера): драйвер заливает
; фон клетки, потом рисует знаки, и клетка курсора (12 знаков) рисуется около
; полукадра - луч застаёт её пустой. Ждём кадровое прерывание и ещё 60*D+10
; кругов по 32 такта (строка - 1920 тактов; обработчик T-72 после HLT - около
; 10000, подобрано на стенде): луч уже ниже строки D и вернётся к ней через
; кадр.
RSYNC:  LDA  SCKIND
        DCR  A
        RNZ
        PUSH D
        EI
        HLT
        LXI  H,10
        LXI  B,60
rsy0:   DCR  D
        JM   rsy1
        DAD  B
        JMP  rsy0
rsy1:   MOV  B,H
        MOV  C,L
rsy2:   DCX  B
        MOV  A,B
        ORA  C
        JNZ  rsy2
        POP  D
        RET
