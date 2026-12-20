; Щелчок левой в нижней строке (редактор, просмотр): клавиша той подписи,
; в которую попали. Подписи - как у BARDRW (1 - начало подписи, 2 - текст),
; щелчок - FEh с MSHIT и клеткой MSCELL (режим мыши 3 или 4).
; HL - подписи, DE - коды клавиш по подписям. A = FEh - щелчок не по строке
; подписей (MSHIT цел); иначе код клавиши, 0Bh - правее подписей (0Bh не
; занят ни у кого).
obar:   LDA  MSHIT
        ORA  A
        MVI  A,0FEh
        RZ
        LDA  MSCELL+1
        CPI  24
        MVI  A,0FEh
        RNZ
        XRA  A
        STA  MSHIT
        LDA  MSCELL
        MOV  C,A
        MVI  B,0FFh
ob1:    MOV  A,M
        ORA  A
        MVI  A,0Bh
        RZ
        MOV  A,M
        INX  H
        CPI  3
        JNC  ob2
        DCR  A
        JNZ  ob1
        INR  B
        JMP  ob1
ob2:    MOV  A,C
        ORA  A
        JZ   ob9
        DCR  C
        JMP  ob1
ob9:    MOV  L,B
        MVI  H,0
        DAD  D
        MOV  A,M
        RET
