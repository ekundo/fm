; Список дискет НЖМД: «5» - копия дискеты на другой номер, «6» - поиск файла
; (как СС+6), «7» - новая дискета (только плата ComboLite), «8» - очистка
; каталога. Подключается в ovhdd.asm.
;
; Дискета N на винчестере - 1570 секторов с HDSEEK(N): 0..1567 - файловая
; система, 1568 - метка, 1569 - запас (v06c-combolite fw/hdd_fold.h). Копия
; переносит все 1570, с меткой. Очистка - 8 секторов каталога в E5, метка
; остаётся.
;
; Дискета-приёмник может стоять на A: или B:. Перед записью T-72 сбрасывает
; свой буфер дисковода на диск (иначе он лёг бы поверх новой записи), после -
; ещё раз и дискета назначается на ту же букву заново (ОС перечитывает
; каталог), а каталоги панелей FM перечитывает при выходе из списка (hrel).

HCHUNK  EQU  12                 ; секторов за раз: FBUF 8800h..A000h (ROWBUF цел; за A000h - кольцо блиттера)

; A - клавиша: Z - цифра-команда списка (не начинает набор номера).
hcmdk:  CPI  '1'
        RZ
        CPI  '2'
        RZ
        CPI  '5'
        RZ
        CPI  '6'
        RZ
        CPI  '7'
        RZ
        CPI  '8'
        RET

; ---- «6»: поиск файла по дискетам (СС+6) --------------------------------------
hsrch:  LDA  hmode
        ORA  A
        JNZ  hloop
        CALL hquit
        JMP  hfind

; ---- «8»: очистить каталог дискеты ------------------------------------------
hclear: CALL hcmd0              ; HL - дискета под курсором, не 0000
        SHLD hwn
        CALL oclr
        LXI  H,tclr1
        CALL oputs
        CALL hputw
        LXI  H,tclr2
        CALL oputs
        CALL oyn
        JNZ  hcanc
        CALL hpre
        LHLD hwn
        CALL HDSEEK
        LXI  H,FBUF
        LXI  B,512
hcl1:   MVI  M,0E5h
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  hcl1
        MVI  C,8
hcl2:   PUSH B
        LXI  H,FBUF
        CALL HDWR
        POP  B
        JNZ  hcerr
        PUSH B
        LXI  D,1
        CALL HDADD
        POP  B
        DCR  C
        JNZ  hcl2
        CALL hpost
        LDA  hcur
        DCR  A
        STA  hrow
        CALL hmkrow
        CALL oclr
        LXI  H,tclr3
        CALL oputs
        CALL hputw
        LXI  H,tclr4
        CALL oputs
        JMP  hl9

; ---- «7»: новая дискета - только плата ComboLite ------------------------------
; Винчестер платы собран из папки .fdd на карте, его заголовок плата пишет
; сама: новую дискету создаёт команда канала NEWDISK (18h, метка КОИ-8 до 32
; байт -> статус, номер). Число дискет ОС читала при загрузке: T-72 - заново
; входом E200 (L_IHDD: [FFCA] и предел команды «9»), RDS - как RDSH при
; загрузке: слово по адресу из CBIOS+41h в банке 3 = NOT(число).
hnew:   LDA  hmode
        ORA  A
        JNZ  hloop
        LDA  hvnone
        ORA  A
        JNZ  hloop
        CALL oclr
        LXI  H,tnw1
        CALL oputs
        MVI  A,24
        STA  oimax
        CALL oinput
        PUSH PSW
        MVI  A,14
        STA  oimax
        POP  PSW
        ORA  A
        JZ   hcanc
        STA  hvql
        MOV  B,A                ; метка - в кадр
        LXI  H,obuf
        LXI  D,hvq
hnw1:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  hnw1
        CALL oclr
        LXI  H,tnw2
        CALL oputs
        CALL SC_SHOW
        CALL vcopen
        LDA  hvql
        MOV  B,A
        MVI  A,18h
        CALL hvreq
        PUSH PSW
        CALL vcclos
        POP  PSW
        JC   hnwerr
        LHLD hvr+1
        SHLD hwn
        CALL hosnew
        CALL hprep              ; число дискет - из заголовка заново
        JC   hloop
        CALL oclr
        LXI  H,tnw3
        CALL oputs
        CALL hputw
        LHLD hwn                ; список заново, курсор - на новую
        JMP  hlgo
hnwerr: LDA  hvrl               ; статус: 1 - прошивка без NEWDISK, 8 -
        ORA  A                  ; занята, 9 - 1023 дискеты, 11 - нет места
        LXI  H,tverr
        JZ   hnwe1
        LDA  hvr
        LXI  H,tnwop
        CPI  1
        JZ   hnwe1
        LXI  H,tnwbsy
        CPI  8
        JZ   hnwe1
        LXI  H,tnwful
        CPI  9
        JZ   hnwe1
        LXI  H,tnwio
        CPI  11
        JZ   hnwe1
        LXI  H,tverr
hnwe1:  PUSH H
        CALL oclr
        POP  H
        CALL oputs
        JMP  hloop

; Число дискет ОС - из заголовка винчестера (слово 84h), как при загрузке.
hosnew: LXI  H,0
        SHLD HLBA
        XRA  A
        STA  HLBA+2
        LXI  H,HDBUF
        CALL HDRD
        RNZ
        LDA  OSKIND
        DCR  A
        JNZ  hosr
        CALL 0E203h             ; T-72: буфер - на диск (L_IHDD его бросает)
        JMP  0E200h             ; и заголовок заново
hosr:   LHLD HDBUF+84h          ; RDS: NOT(число) - в BIOS (банк 3)
        MOV  A,H
        CMA
        MOV  D,A
        MOV  A,L
        CMA
        MOV  E,A
        DI
        MVI  A,20h
        OUT  10h
        LHLD 0A000h             ; CBIOS
        LXI  B,41h
        DAD  B
        MOV  A,M                ; HDDAT+1
        INX  H
        MOV  H,M
        MOV  L,A
        MOV  M,E
        INX  H
        MOV  M,D
        MVI  A,WIN
        OUT  10h
        EI
        RET

; ---- «5»: копия дискеты ------------------------------------------------------
hcopy:  CALL hcmd0
        SHLD hcsrc
        CALL oclr
        LXI  H,tcp1
        CALL oputs
        LHLD hcsrc
        SHLD hwn
        CALL hputw
        LXI  H,tcp2
        CALL oputs
        MVI  A,4
        STA  oimax
        CALL oinput
        PUSH PSW
        MVI  A,14
        STA  oimax
        POP  PSW
        ORA  A
        JZ   hcanc
        MOV  C,A                ; 16-ричный номер из obuf
        LXI  H,0
        LXI  D,obuf
hcp1:   LDAX D
        INX  D
        CPI  'a'
        JC   hcp2
        SUI  20h
hcp2:   PUSH H
        CALL hhex
        POP  H
        JC   hcbad
        DAD  H
        DAD  H
        DAD  H
        DAD  H
        ORA  L
        MOV  L,A
        DCR  C
        JNZ  hcp1
        MOV  A,H                ; 1..hmax и не сама
        ORA  L
        JZ   hcbad
        XCHG
        LHLD hmax
        MOV  A,L
        SUB  E
        MOV  A,H
        SBB  D
        JC   hcbad
        LHLD hcsrc
        MOV  A,L
        CMP  E
        JNZ  hcp3
        MOV  A,H
        CMP  D
        JZ   hcbad
hcp3:   XCHG
        SHLD hwn
        CALL oclr
        LXI  H,tcp3             ; « Копировать 0002 на 0005? Данные на
        CALL oputs              ; 0005 будут потеряны (Y/N) »
        LHLD hcsrc
        CALL hputn
        LXI  H,tcp9
        CALL oputs
        CALL hputw
        LXI  H,tcp4
        CALL oputs
        CALL hputw
        LXI  H,tcp5
        CALL oputs
        CALL oyn
        JNZ  hcanc
        CALL hpre
        LXI  H,0
        SHLD hcoff
        XRA  A
        STA  hpcol
        DCR  A
        STA  hplast
hcp4:   LHLD hcoff              ; осталось секторов
        XCHG
        LXI  H,1570
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        ORA  L
        JZ   hcp9
        PUSH H
        CALL hcprog
        POP  H
        MOV  A,H
        ORA  A
        MVI  A,HCHUNK
        JNZ  hcp5
        MOV  A,L
        CPI  HCHUNK
        JC   hcp5
        MVI  A,HCHUNK
hcp5:   STA  hccnt
        CALL OS_KEY             ; АР2 - стоп (приёмник - наполовину)
        CPI  1Bh
        JZ   hcstop
        LHLD hcsrc
        CALL hcseek
        LXI  H,FBUF
        LDA  hccnt
        MOV  C,A
hcp6:   PUSH B
        PUSH H
        CALL HDRD
        POP  H
        POP  B
        JNZ  hcerr
        CALL hcnext
        JNZ  hcp6
        LHLD hwn
        CALL hcseek
        LXI  H,FBUF
        LDA  hccnt
        MOV  C,A
hcp7:   PUSH B
        PUSH H
        CALL HDWR
        POP  H
        POP  B
        JNZ  hcerr
        CALL hcnext
        JNZ  hcp7
        LHLD hcoff
        LDA  hccnt
        MOV  E,A
        MVI  D,0
        DAD  D
        SHLD hcoff
        JMP  hcp4
hcp9:   CALL hpost
        CALL hcrow
        CALL oclr
        LXI  H,tcp6
        CALL oputs
        JMP  hl9
hcstop: CALL hpost
        CALL hcrow
        CALL oclr
        LXI  H,tcp7
        CALL oputs
        JMP  hl9
; HLBA = HDSEEK(HL) + hcoff.
hcseek: CALL HDSEEK
        LHLD hcoff
        XCHG
        JMP  HDADD
; HL += 512, HLBA += 1, C -= 1 (Z - всё).
hcnext: LXI  D,512
        DAD  D
        PUSH H
        PUSH B
        LXI  D,1
        CALL HDADD
        POP  B
        POP  H
        DCR  C
        RET
; Строка 23: « Копия 0001 на 0003: готово 37%». HL - сколько секторов осталось.
hcprog: XCHG                    ; процент = (1570 - осталось) * 10 / 157
        LXI  H,1570
        MOV  A,L
        SUB  E
        MOV  L,A
        MOV  A,H
        SBB  D
        MOV  H,A
        DAD  H
        MOV  B,H
        MOV  C,L
        DAD  H
        DAD  H
        DAD  B
        XCHG                    ; DE - сделано * 10
        LXI  H,0
        MVI  A,0FFh
hpc1:   INR  A
        CPI  100
        JZ   hpc2
        LXI  B,157
        DAD  B
        MOV  C,A
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        MOV  A,C
        JNC  hpc1
hpc2:   LXI  H,hplast           ; тот же процент - не трогать
        CMP  M
        RZ
        MOV  M,A
        MOV  L,A
        MVI  H,0
        PUSH H
        LDA  hpcol              ; потом - только число: перепечатанный текст
        ORA  A                  ; мигает, когда луч застает его на полпути
        JNZ  hpc0
        MVI  A,3                ; первый раз - поверх прежней, без стирания
        STA  ocx
        LXI  H,tcp8
        CALL oputs
        LHLD hcsrc
        CALL hputn
        LXI  H,tcp9
        CALL oputs
        CALL hputw
        LXI  H,tcp10
        CALL oputs
        LDA  ocx
        STA  hpcol
hpc0:   STA  ocx
        POP  H
        CALL hdec4
        LXI  H,hnbuf-1
hpc3:   INX  H                  ; без ведущих нулей
        MOV  A,M
        CPI  '0'
        JNZ  hpc4
        INX  H
        MOV  A,M
        DCX  H
        ORA  A
        JNZ  hpc3
hpc4:
        CALL oputs
        LXI  H,tcp11
        CALL oputs
        LDA  ocx                ; хвост прежнего текста - пробелами
        CALL oclrf
        JMP  SC_SHOW
; Строка приёмника на странице - заново (метка и каталог), если она видна.
hcrow:  LHLD hwn
        XCHG
        LHLD hbase
        MOV  A,E
        SUB  L
        MOV  E,A
        MOV  A,D
        SBB  H
        RNZ                     ; выше страницы
        MOV  A,E
        CPI  NROWS
        RNC
        STA  hrow
        CALL hmkrow             ; собрать и показать: курсор - на источнике
        MVI  B,R_NORM
        JMP  hdrow

; HL - дискета под курсором; 0000, находки, пустая строка - назад в hloop.
hcmd0:  LDA  hmode
        ORA  A
        JNZ  hcmdx
        CALL hnrows
        MOV  B,A
        LDA  hcur
        CMP  B
        JZ   hcm1
        JNC  hcmdx
hcm1:   CALL hcurno
        MOV  A,H
        ORA  L
        RNZ
hcmdx:  POP  H
        JMP  hloop
hcbad:  CALL oclr
        LXI  H,tcpbad
        CALL oputs
        JMP  hloop
hcerr:  CALL hpost
        CALL oclr
        LXI  H,tcerr
        CALL oputs
        JMP  hl9
hcanc:  CALL oclr
        JMP  hloop

; Перед записью на дискету hwn: T-72 - буфер дисковода на диск и долой.
hpre:   LDA  OSKIND
        DCR  A
        CZ   0E203h
        RET
; После: буфер ещё раз долой, дискету - на её букву заново, панели - при выходе.
hpost:  CALL hpre
        MVI  E,0
        CALL hpost1
        MVI  E,1
hpost1: PUSH D
        CALL OS_HDG
        POP  D
        RC
        LDA  hwn
        CMP  L
        RNZ
        LDA  hwn+1
        CMP  H
        RNZ
        MVI  A,1
        STA  hrel
        PUSH D
        CALL OS_HDS
        POP  D
        LXI  H,1                ; и сброс диска в БДОС (ф. 37), как ovdisk:
        MOV  A,E                ; иначе T-72 отдаёт старый каталог
        ORA  A
        JZ   hpo2
        DAD  H
hpo2:   XCHG
        MVI  C,37
        JMP  BDOS

; Номер hwn (hputw) или HL (hputn) - четыре 16-ричных знака в строку 23.
hputw:  LHLD hwn
hputn:  LXI  D,hnbuf
        CALL hhex4
        XRA  A
        STAX D
        LXI  H,hnbuf
        JMP  oputs
; HL десятичным (до 9999) -> hnbuf, четыре цифры с ведущими нулями, с нулём в конце.
hdec4:  LXI  D,hnbuf
        LXI  B,-1000
        CALL hdd1
        LXI  B,-100
        CALL hdd1
        LXI  B,-10
        CALL hdd1
        MOV  A,L
        ADI  '0'
        STAX D
        INX  D
        XRA  A
        STAX D
        RET
hdd1:   MVI  A,'0'-1
hdd2:   INR  A
        DAD  B
        JC   hdd2
        PUSH PSW
        MOV  A,L                ; на шаг назад
        SUB  C
        MOV  L,A
        MOV  A,H
        SBB  B
        MOV  H,A
        POP  PSW
        STAX D
        INX  D
        RET

hcsrc:  .dw  0
hcoff:  .dw  0
hccnt:  .db  0
hrel:   .db  0
hnbuf:  .ds  6
tclr1:  .db  ' Очистить дискету ',0
tclr2:  .db  '? Все данные на ней будут потеряны (Y/N) ',0
tclr3:  .db  ' Дискета ',0
tclr4:  .db  ' очищена',0
tcp1:   .db  ' Копия дискеты ',0
tcp2:   .db  ' на дискету: ',0
tcp3:   .db  ' Копировать ',0
tcp4:   .db  '? Данные на ',0
tcp5:   .db  ' будут потеряны (Y/N) ',0
tcp6:   .db  ' Дискета скопирована',0
tcp7:   .db  ' Копия прервана: дискета-приемник испорчена',0
tcp8:   .db  ' Копия ',0
tcp9:   .db  ' на ',0
tcp10:  .db  ': готово ',0
tcp11:  .db  '%',0
hpcol:  .db  0
hplast: .db  0FFh
tcpbad: .db  ' Нет такой дискеты',0
tcerr:  .db  ' Ошибка НЖМД',0
tnw1:   .db  ' Метка новой дискеты - ',0
tnw2:   .db  ' Создание новой дискеты...',0
tnw3:   .db  ' Новая дискета ',0
tnwop:  .db  ' Новые дискеты не поддерживаются, обновите прошивку',0
tnwbsy: .db  ' НЖМД занят, повторите',0
tnwful: .db  ' Дискет уже 1023, больше нельзя',0
tnwio:  .db  ' Нет места для новой дискеты',0
