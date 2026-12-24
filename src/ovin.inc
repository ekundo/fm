; Ввод строки и горизонтальное меню строки 23 - для накладок, которым они
; нужны (редактору - нет: ему места в окне накладок впритык).

; ==== ввод строки (CO 28D2): до oimax знаков, ЗБ, ВК, АР2 ========================
; Знаки от 20h (кроме 7Fh) - в obuf с эхом; ВК - конец, предел - конец.
; Выход: A = длина (0 - отмена).
oinput: XRA  A
        STA  olen
oi1:    CALL okey
        CPI  0Dh
        JZ   oi9
        CPI  1Bh
        JZ   oi8
        CPI  7Fh
        JZ   oi5
        CPI  ' '
        JC   oi1
        MOV  B,A
        LDA  olen
        MOV  E,A
        MVI  D,0
        LXI  H,obuf
        DAD  D
        MOV  M,B
        INR  A
        STA  olen
        MOV  A,B
        CALL oputc
        CALL SC_SHOW
        LDA  oimax
        MOV  B,A
        LDA  olen
        CMP  B
        JC   oi1
        JMP  oi9
oi5:    LDA  olen
        ORA  A
        JZ   oi1
        DCR  A
        STA  olen
        LXI  H,ocx
        DCR  M
        JMP  oi1
oi8:    XRA  A
        STA  olen
oi9:    LDA  olen
        RET
olen:   .db  0
oimax:  .db  14              ; предел ввода (CO 28D2 - 14)
obuf:   .ds  40


; ==== горизонтальное меню (CO 0CF1) ================================================
; HL - строки подряд (первая - заголовок, « заголовок »; пустой - два пробела), D -
; сколько строк, E - выбранная (1..D-1). Пункт - « строка », выбранный -
; негативом. ←/→ - по кругу, ВК и ↓ - выбрать (A = номер), АР2 - A = 1Bh.
; На выходе строка 23 - чисто.
omenu:  SHLD omtab
        MOV  A,D
        STA  omn
        MOV  A,E
        STA  omsel
om1:    MVI  A,3
        STA  ocx
        LXI  H,tsp1             ; « заголовок » (CO 0CF9: тоже через 0D13)
        CALL oputs
        LHLD omtab
        CALL oputs
        LXI  H,tsp1
        CALL oputs
        LHLD omtab
        CALL oskip
        MVI  C,1
om2:    PUSH B
        PUSH H
        LXI  H,omcl-1           ; где пункт C начинается - для щелчка
        MVI  B,0
        DAD  B
        LDA  ocx
        MOV  M,A
        LDA  omsel
        CMP  C
        MVI  A,R_CMD
        JNZ  om3
        MVI  A,R_CURS
om3:    STA  omrol
        LXI  H,tsp1
        CALL oputr
        POP  H
        PUSH H
        LDA  omrol
        CALL oputr
        LXI  H,tsp1
        LDA  omrol
        CALL oputr
        POP  H
        CALL oskip
        POP  B
        INR  C
        LDA  omn
        CMP  C
        JNZ  om2
        LXI  H,omcl-1           ; конец последнего; B здесь - чужой (от
        MVI  B,0                ; oputr), без нуля запись ушла бы в код ядра
        DAD  B
        LDA  ocx
        MOV  M,A
        CALL SC_SHOW
        MVI  A,3                ; мышь: щелчок - сюда (FEh), а не ВК
        CALL GETKM
        CPI  0FEh
        JZ   omclk
        CPI  0Dh
        JZ   om9
        CPI  1Ah
        JZ   om9
        CPI  1Bh
        JZ   om8
        CPI  08h
        JZ   omlf
        CPI  18h
        JNZ  om1
        LDA  omn                ; вправо
        MOV  B,A
        LDA  omsel
        INR  A
        CMP  B
        JC   om4
        MVI  A,1
om4:    STA  omsel
        JMP  om1
omlf:   LDA  omsel
        DCR  A
        JNZ  om4
        LDA  omn
        DCR  A
        JMP  om4
om8:    CALL oclr
        MVI  A,1Bh
        RET
; Щелчок левой: по пункту в строке 23 - выбрать его, мимо - ничего.
omclk:  LXI  H,MSHIT
        MOV  A,M
        ORA  A
        JZ   om1
        MVI  M,0
        LHLD MSCELL             ; L - колонка, H - строка
        MOV  A,H
        CPI  ROWD
        JNZ  om1
        LXI  D,omcl
        MVI  C,1
omc1:   LDA  omn                ; C - пункт, [DE] - его начало
        CMP  C
        JZ   om1
        LDAX D
        INX  D
        CMP  L
        JZ   omc2               ; начало (пробел перед пунктом)
        JNC  om1                ; левее
        LDAX D                  ; до начала следующего
        CMP  L
        JZ   omc3
        JNC  omc2
omc3:   INR  C
        JMP  omc1
omc2:   MOV  A,C
        STA  omsel
        JMP  om9
om9:    CALL oclr
        LDA  omsel
        RET
oskip:  MOV  A,M
        INX  H
        ORA  A
        JNZ  oskip
        RET
omtab:  .dw  0
omn:    .db  0
omsel:  .db  0
omrol:  .db  0
omcl:   .ds  12             ; колонки начала пунктов 1..omn-1 и конец
tsp1:   .db  ' ',0

