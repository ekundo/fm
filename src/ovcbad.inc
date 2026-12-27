; Копия: проверка чтением и отказы. Общее для ovfile.asm и ovhit.asm: приёмник -
; ofcbd, имя - orname, стоп группы - oabort, выход - oc1x.
; «Р.копир. - Делать» (CO 1606, 161C): копию - прочитать целиком заново.
; Не читается - « - Файл не читается».
overify:
        LDA  VERIFY
        CPI  'Y'
        RNZ
        LXI  H,ofcbd+12
        MVI  B,24
ov1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  ov1
        LXI  D,ofcbd
        MVI  C,15
        CALL BDOS
        CPI  0FFh
        JZ   ov8
ov2:    LXI  H,WBUF
        LXI  D,ofcbd
        CALL ord20
        ORA  A
        JZ   ov2
        CPI  1
        RZ
ov8:
; «ИМЯ.ТИП - Файл не читается» (CO 1742) с начала строки: за градусником не
; помещается. Клавиша, шапка копии - снова.
obad:   LXI  H,tbad
obadm:  PUSH H
        CALL oclr
        LXI  H,orname
        CALL onmput
        POP  H
        CALL oputs
        CALL SC_SHOW
        CALL ogetk
        CALL oclr
        CALL ohred
        RET

odfull: LXI  H,tdfull           ; «Каталог заполнен»
        JMP  ofu1
ofull:  INR  A                  ; FFh - ошибка диска, прочее - места нет
        JZ   ofullw
        LXI  H,tfull            ; «Диск заполнен» (CO 17CF): приёмник - долой
ofu1:   PUSH H
        CALL oclr
        POP  H
        CALL oputs
        MVI  A,1
        STA  oabort
        CALL oc1d
        CALL SC_SHOW
        JMP  ogetk
oc1d:   LXI  D,ofcbd            ; закрыть, потом стереть: иначе блоки
        MVI  C,16               ; открытого экстента остаются занятыми
        CALL BDOS               ; в карте БДОС до сброса диска
        LXI  D,ofcbd
        MVI  C,19
        CALL BDOS
        JMP  oc1x
ofullw: LXI  H,terrw            ; «Ошибка записи»
        JMP  ofu1
terrd:  .db  ' - '
terrw:  .db  'Ошибка записи',0
tbad:   .db  ' - Файл не читается',0
tfull:  .db  'Диск заполнен',0
tdfull: .db  'Каталог заполнен',0
