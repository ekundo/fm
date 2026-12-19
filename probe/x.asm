; Подопытная программа для пробы 4: печатает строку через БДОС, ждёт 2 с,
; выходит в ОС. PHASE (0103h) = 5, пока работает.

        ORG  100h
        JMP  START
PHASE:  .db  0
START:  MVI  A,5
        STA  PHASE
        LXI  D,MSG
        MVI  C,9
        CALL 5
        MVI  B,100
w1:     EI
        HLT
        DCR  B
        JNZ  w1
        JMP  0
MSG:    .db  13,10,'Программа X работает',13,10,'$'
        END
