; ---------------------------------------------------------------------------
; Мышь: контроллер KTSerg на порту D4h (ComboLite, Emu80) - как мышь CO
; этого проекта (co-src/mouse.asm). Запись в порт выбирает регистр (разряды
; 3:0) и включает контроллер; чтение отдаёт регистр:
;   1, 2 - X и Y, 0..255, Y растёт вверх (верх экрана - FFh);
;   3    - шаги колеса с прошлого чтения, со знаком, от себя - плюс;
;   8    - кнопки: разряд 0 левая, 1 правая;
;   15   - 6Dh, если контроллер есть (без него на шине FFh).
; Опрос - в ожиданиях клавиши, раз в кадр (MPOLL). Мышь отдаёт обычные коды:
;   правая - АР2, над файлом в панели - курсор на него и отметка (как СТР,
;     но курсор не уходит дальше; как правая у NC); колесо - стрелки вверх/вниз;
;   левая над панелями (ждём в главном цикле): над файлом - курсор на него,
;     второй щелчок по нему вскоре - ВК; над файлом другой панели - ТАБ, а
;     кадром позже - курсор на файл; над нижней строкой - цифра подписи;
;   левая в прочих ожиданиях - ВК; в наборе командной строки и в просмотре -
;     ничего; в списке дискет и в редакторе (режимы 3, 4) - FEh с MSHIT, место
;     щелчка - MSCELL; правая в редакторе - ничего.
; Указатель рисует драйвер экрана (SC_PTR): процессором - выворотка
; знакоместа, блиттером - его курсор-стрелка.
; ---------------------------------------------------------------------------
MPORT   EQU  0D4h
MDBLN   EQU  25                 ; кадров на двойной щелчок

; Есть ли мышь - MOUSE = 1.
MINIT:  MVI  A,0Fh
        OUT  MPORT
        IN   MPORT
        CPI  6Dh
        RNZ
        MVI  A,1
        STA  MOUSE
        RET

ms_mreg:   OUT  MPORT
        IN   MPORT
        RET

; A - режим ожидания (0 - прочее, 1 - панели, 2 - командная строка).
MPMODE: STA  MPM
        RET

; Опрос, раз в кадр. A - код клавиши или FFh. Регистры B, C, D, E, H, L целы.
MPOLL:  LDA  MOUSE
        ORA  A
        MVI  A,0FFh
        RZ
        PUSH B
        PUSH D
        PUSH H
        CALL ms_mread
        POP  H
        POP  D
        POP  B
        RET

ms_mread:  LXI  H,MSDBL             ; окно двойного щелчка тикает
        MOV  A,M
        ORA  A
        JZ   msmr0
        DCR  M
msmr0:  CALL ms_mpos
        JMP  msmbt

; Только указатель - за мышью, кнопки и колесо не трогает: между секторами
; винта (HDRD), где кадр опроса не наступает - сектор 9-12 мс, каталог
; дискеты 8 секторов, иначе указатель стоит и прыгает. До SC_INIT - ничего.
MPTR:   LDA  MPTRON
        ORA  A
        RZ
        PUSH B
        PUSH D
        PUSH H
        CALL ms_mpos
        POP  H
        POP  D
        POP  B
        RET

ms_mpos:  MVI  A,1
        CALL ms_mreg
        MOV  B,A
        MVI  A,2
        CALL ms_mreg
        MOV  C,A
        LHLD msmxy                ; сдвинулась - это тоже не простой
        MOV  A,L
        CMP  B
        JNZ  msmr1
        MOV  A,H
        CMP  C
        JZ   msmr2
msmr1:  MVI  A,1                ; первое чтение (было FFFFh) - не движение:
        INR  L                  ; мышь Emu80 до входа в окно стоит в углу,
        JZ   msmr1a             ; указатель там - лишний курсор
        STA  MSEEN
msmr1a: MOV  L,B
        MOV  H,C
        SHLD msmxy
        STA  MACT
        CALL IDL0               ; мышь двигали - простой заново
msmr2:    MOV  A,B                ; колонка: (X-8)/3, 0..79
        SUI  8
        JNC  msmr3
        XRA  A
msmr3:    MVI  D,3
        CALL ms_mdiv
        CPI  80
        JC   msmr4
        MVI  A,79
msmr4:    MOV  E,A
        MOV  A,C                ; строка: (255-Y)/10, 0..24
        CMA
        MVI  D,10
        CALL ms_mdiv
        CPI  25
        JC   msmr5
        MVI  A,24
msmr5:    MOV  D,A
        XCHG
        SHLD MSCELL              ; L - колонка, H - строка
        XCHG
        LDA  MSEEN              ; указатель - на место, если мышь двигали
        ORA  A
        RZ
        JMP  SC_PTR
msmbt:  MVI  A,8                ; кнопки: нажатые с прошлого раза
        CALL ms_mreg
        MOV  C,A
        LDA  msmbtn
        CMA
        ANA  C
        MOV  B,A
        MOV  A,C
        STA  msmbtn
        MOV  A,B
        ORA  A
        JZ   msmr6
        STA  MACT               ; не 0 - шевелилась
        ANI  2
        STA  msmrt              ; щелчок правой (держится до отложенного)
msmr6:    MVI  A,3                ; колесо копим, за кадр - шаг
        CALL ms_mreg
        LXI  H,msmwhl
        ADD  M
        MOV  M,A
        MOV  A,B
        ANI  2
        JZ   msmr9
        LDA  MPM                ; правая: над панелями - отметить файл
        CPI  4                  ; (как NC), в редакторе - ничего, иначе - АР2
        JZ   ms_mnone
        DCR  A
        MVI  A,1Bh
        RNZ
        LHLD MSCELL            ; вне списка (строки 2..21) - тоже АР2
        MOV  A,H
        SUI  2
        CPI  20
        MVI  A,1Bh
        RNC
        JMP  ms_mpanel
msmr9:        MOV  A,B
        RRC
        JC   ms_mleft
        MOV  A,M
        ORA  A
        JZ   msmr7
        JM   msmr8
        DCR  M
        MVI  A,19h              ; от себя - вверх
        JMP  msmw
msmr8:    INR  M
        MVI  A,1Ah
msmw:   STA  MSWH
        RET
msmr7:    LXI  H,msmpend            ; щелчок, отложенный до смены панели
        MOV  A,M
        ORA  A
        MVI  A,0FFh
        RZ
        MVI  M,0
        LDA  MPM
        CPI  1
        LHLD msmpcell
        JZ   ms_mpanel
ms_mnone:  MVI  A,0FFh
        RET
msml3:  MVI  A,0FEh
        STA  MSHIT
        RET
ms_mleft:  LDA  MPM
        MOV  B,A
        CPI  3                  ; список дискет, редактор: щелчок - им самим
        JNC  msml3              ; (FEh, место - MSCELL; MSHIT отличает от «Ч»)
        ORA  A
        MVI  A,0Dh              ; прочие ожидания - ВК
        RZ
        DCR  B
        JNZ  ms_mnone           ; командная строка, просмотр - ничего
        LHLD MSCELL

; ---- щелчок над панелями: L - колонка, H - строка ---------------------------
ms_mpanel: MOV  A,H
        CPI  24
        JZ   MSBAR
        SUI  2                  ; список - строки 2..21
        CPI  20
        JNC  ms_mnone
        MOV  D,A
        MOV  A,L
        MVI  C,0
        CPI  40
        JC   msmp1
        SUI  40
        INR  C
msmp1:    MOV  E,A                ; колонка внутри панели
        LDA  ACTIVE
        CMP  C
        JZ   msmp2
        SHLD msmpcell             ; другая панель: сперва ТАБ
        MVI  A,1
        STA  msmpend
        MVI  A,09h
        RET
msmp2:    STA  DPAN
        MOV  A,E                ; колонка 0 - рамка
        SUI  1
        JNC  msmp3
        XRA  A
msmp3:    MOV  B,A
        PUSH D
        MVI  E,P_VIEW           ; K: колонки по 13, P: по 20
        CALL PGET
        POP  D
        CPI  'P'
        MOV  A,B
        MVI  B,2
        MVI  D,13
        JNZ  msmp4
        MVI  B,1
        MVI  D,20
msmp4:    PUSH H
        CALL ms_mdiv
        POP  H
        CMP  B
        JC   msmp5
        MOV  A,B
msmp5:    MOV  C,A
        MOV  A,H                ; D испорчен ms_mdiv - строку заново
        SUI  2
        MOV  D,A
        PUSH D
        MVI  E,P_TOP            ; номер = (P_TOP + колонка) * 20 + строка + 1
        CALL PGET
        POP  D
        ADD  C
        MOV  C,A
        ADD  A
        ADD  A
        ADD  C
        ADD  A
        ADD  A
        ADD  D
        INR  A
        MOV  C,A
        PUSH B
        CALL PGETN
        POP  B
        CMP  C                  ; ниже последнего файла - мимо
        JC   ms_mnone
        LDA  msmrt              ; правая: курсор на файл и отметка
        ORA  A
        JNZ  msmp7
        PUSH B
        MVI  E,P_CUR
        CALL PGET
        POP  B
        CMP  C
        JNZ  msmp6
        LDA  MSDBL               ; тот же файл, окно открыто - ВК
        ORA  A
        MVI  A,0Dh
        RNZ
msmp6:    MVI  A,MDBLN
        STA  MSDBL
        MOV  A,C
        CALL SETCUR
        CALL SC_SHOW
        JMP  ms_mnone
msmp7:  MOV  A,C                ; курсор остаётся на файле (СТР с клавиатуры
        CALL SETCUR             ; ушёл бы на следующий)
        MVI  A,1
        STA  MRMARK
        MVI  A,1Fh
        RET

; Нижняя строка: цифра той подписи, в которую попали. Идём по строке до
; колонки щелчка (и на знак дальше: щелчок по самой цифре берёт её подпись),
; запоминая знак перед каждой разметкой 2 (цифру).
MSBAR:   MOV  C,L
        INR  C
        INR  C
        LDA  BARSET
        CPI  2
        LXI  H,BAR1
        JNZ  msmb0
        LXI  H,BAR2
msmb0:    MVI  B,0FFh
msmb1:    MOV  A,M
        ORA  A
        JZ   msmb3
        INX  H
        CPI  3                  ; разметка места не занимает; 2 - за цифрой
        JNC  msmb2
        CPI  2
        JNZ  msmb1
        DCX  H
        DCX  H
        MOV  B,M
        INX  H
        INX  H
        JMP  msmb1
msmb2:    DCR  C
        JNZ  msmb1
msmb3:    MOV  A,B
        RET

; A := A / D (D > 0).
ms_mdiv:   MVI  L,0FFh
msmd1:    INR  L
        SUB  D
        JNC  msmd1
        MOV  A,L
        RET

MOUSE:  .db  0
MPM:    .db  0
MPTRON: .db  0                  ; 1 - мышь есть и экран FM готов (MPTR)
MACT:   .db  0                  ; 1 - мышь шевелилась (будит гашение)
MSEEN:  .db  0                  ; 1 - мышь сдвигали с запуска: виден указатель
MSDBL:   .db  0
MSHIT:  .db  0
MSWH:   .db  0                  ; не 0 - стрелку дало колесо (сбрасывает ждущий)
msmbtn:   .db  0
msmwhl:   .db  0
msmpend:  .db  0
msmrt:  .db  0
msmxy:    .dw  0FFFFh
MSCELL:  .dw  0
msmpcell: .dw  0
