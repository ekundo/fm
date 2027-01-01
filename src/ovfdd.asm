; Накладка M_FDD: «@FDD» меню пользователя (ovmenu) - дискета НЖМД в виртуальном
; дисководе платы и загрузка с неё. Разбор строки, сообщения и панели - в ovmenu.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  fmnt               ; 0 - дискету MHARG - в виртуальный дисковод
        JMP  fboot              ; 1 - загрузиться с A:

FHI     EQU  0D000h             ; загрузчик: игра грузится не выше 7FFFh
FBUF    EQU  0E400h             ; первый сектор, как у ПЗУ
FTST    EQU  WBUF+2000h         ; он же - для проверки до ухода из ОС

; MHARG: диск и номер дискеты (0 - убрать образ с этого диска). A: 0 - есть,
; 1 - платы нет, 2 - образ не подключился.
fmnt:   CALL vcprb
        LHLD MHARG+1
        MOV  A,H
        JNZ  fm8
        ORA  L
        JZ   fej
        CALL fflush             ; несписанное - в прежний образ
        CALL vcopen
        LHLD MHARG+1
        CALL vcimg
        JC   fm9
        XRA  A                  ; тот же образ уже стоял - поставить заново
        CALL vclet
        LDA  MHARG
        INR  A
        CALL vclet
        JC   fm9
        LDA  MHARG
        STA  VFDL
        LHLD MHARG+1
fm7:    SHLD VFDN
fm6:    CALL vcclos
        CALL fflush             ; буфер ОС - от прежней дискеты
        XRA  A
        RET
fm8:    ORA  L                  ; без платы убирать нечего
        RZ
        MVI  A,1
        RET
fm9:    CALL vcclos
        MVI  A,2
        RET
fej:    CALL fflush
        CALL vcopen
        CALL vcgetl
        JC   fm6
        MOV  B,A                ; образ на другом диске не трогать
        LDA  MHARG
        INR  A
        CMP  B
        JNZ  fm6
        XRA  A
        CALL vclet
        JC   fm9
        LXI  H,0
        JMP  fm7

; T-72: буфер дисковода (1 КБ) - на диск и забыть (L_IFHD), как hmount в ovhdd.
fflush: LDA  OSKIND
        DCR  A
        CZ   0E203h
        RET

; Загрузка с A: как у ПЗУ. Возврат - только если загрузчика на дискете нет.
fboot:  CALL fflush
        DI
        MVI  C,80h              ; готов ли дисковод
        CALL fwait
        JC   fbad
        XRA  A
        OUT  1Bh
        MVI  C,1
        CALL fwait
        JC   fbad
        LXI  H,FTST
        MVI  C,1
        CALL rdsec
        JNZ  fbad
        LXI  H,FTST             ; сумма байт 0..1Eh + 66h = байт 1Fh
        MVI  C,1Fh
        MVI  A,66h
fb1:    ADD  M
        INX  H
        DCR  C
        JNZ  fb1
        SUB  M
        JNZ  fbad
        LDA  FTST+4             ; секторов - от 1 до 128
        DCR  A
        ANI  80h
        JNZ  fbad
        EI
        MVI  A,1                ; дальше - как RUNCMD: состояние FM, экран и ОС
        STA  STBUF+2            ; на место
        CALL STSAVE
        CALL SC_DONE
        CALL OS_DONE
        CALL fflush
        DI
        XRA  A                  ; ОС больше не нужна
        OUT  10h
        OUT  11h
        LXI  H,hicode
        LXI  D,FHI
        LXI  B,hiend-hibeg
fb2:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  fb2
        JMP  hibeg
fbad:   EI
        RET

; Ждать, пока разряды C состояния ВГ93 не снимутся, около 8 с. CY - не дождались.
fwait:  MVI  B,8
        LXI  D,0
fw1:    MVI  A,34h
        OUT  1Ch
        IN   1Bh
        ANA  C
        RZ
        DCX  D
        MOV  A,D
        ORA  E
        JNZ  fw1
        DCR  B
        JNZ  fw1
        STC
        RET
; Сектор C - в HL, как ПЗУ. Z - без ошибок.
rdsec:  MOV  A,C
        OUT  19h
        LXI  D,0103h
        MVI  A,80h
        OUT  1Bh
rd1:    IN   1Bh
        RRC
        JNC  rd1
rd2:    IN   1Bh
        ANA  E
        SUB  D
        JZ   rd2
        IN   18h
        MOV  M,A
        INX  H
        JP   rd2
        IN   1Bh
        ANI  9Ch
        RET

        INCLUDE vchan.inc

; ---- загрузчик: работает с FHI, когда ОС и FM уже нет ------------------------
hicode:
        PHASE FHI
hibeg:  LXI  SP,0DCF0h
        LXI  H,0                ; память пуста, как после ВВОД
        CALL clr
        DCR  A                  ; 0FFh
        OUT  3
        MVI  A,0C9h
        STA  38h
        EI                      ; палитра загрузчика - на обратном ходе луча
        HLT
        DI
        LXI  H,2D80h
        LXI  D,100Fh
h1:     MOV  A,E
        OUT  2
        ANI  2
        MOV  A,L
        JZ   h2
        MOV  A,H
h2:     OUT  0Ch
        PUSH PSW
        POP  PSW
        PUSH PSW
        POP  PSW
        DCR  E
        DCR  D
        OUT  0Ch
        JNZ  h1
        XRA  A
        OUT  2
        STA  38h
        LXI  B,40A8h            ; ВИ53 молчит
        MOV  A,C
h3:     OUT  8
        SUB  B
        JNC  h3
h0:     MVI  A,34h
        STA  hvar1
        CALL hside
        XRA  A
        OUT  1Bh
        CALL hbusy
        MVI  C,1
        LXI  H,FBUF
        CALL hsec
        JNZ  h0
        LHLD FBUF                ; адрес загрузки; 0 - значит 0100h
        MOV  A,H
        ORA  L
        JNZ  h8
        INR  H
        SHLD FBUF
h8:     LHLD FBUF                ; с сектором идут 80h байт заголовка
        LXI  D,0FF80h
        DAD  D
        LDA  FBUF+4
        MOV  B,A
h4:     MVI  C,1
h5:     CALL hsec
        JNZ  h0
        DCR  B
        JZ   h6
        INR  C
        MVI  A,6
        CMP  C
        JNZ  h5
        LDA  hvar1
        XRI  4
        STA  hvar1
        CALL hside
        MOV  A,D
        ANI  4
        JZ   h4
        MVI  A,58h
        OUT  1Bh
        CALL hbusy
        JMP  h4
h6:     LHLD FBUF
        MVI  A,0FCh
        ANA  L
        ORA  H
        JZ   h7
        MVI  A,0C3h
        STA  0
        SHLD 1
h7:     JMP  0
clr:    XRA  A
c1:     MOV  M,A
        INX  H
        CMP  L
        JNZ  c1
        MOV  A,H
        CPI  FHI/256
        JNZ  c2
        MVI  H,FHI/256+2
c2:     CPI  0DCh               ; стек
        JNZ  c3
        INR  H
c3:     MOV  A,H
        ORA  A
        JNZ  clr
        RET
hside:  MOV  D,A
hs1:    OUT  1Ch
        IN   1Bh
        RLC
        MOV  A,D
        JC   hs1
        RET
hbusy:  LDA  hvar1
        OUT  1Ch
        IN   1Bh
        RRC
        JC   hbusy
        RET
hsec:   CALL hbusy
        MOV  A,C
        OUT  19h
        LXI  D,0103h
        MVI  A,80h
        OUT  1Bh
hr1:    IN   1Bh
        RRC
        JNC  hr1
hr2:    IN   1Bh
        ANA  E
        SUB  D
        JZ   hr2
        IN   18h
        MOV  M,A
        INX  H
        JP   hr2
        DCX  H
        IN   1Bh
        ANI  9Ch
        RET
hvar1:  .db  0
hiend:
        DEPHASE
        END
