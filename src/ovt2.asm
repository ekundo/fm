; Пробная накладка 2: проверка загрузчика накладок и вложенного вызова.
; Строка в окне накладки 1, ждёт клавишу и возвращается. PHASE: 12.

        INCLUDE layout.inc
        ORG  OVLWIN
        JMP  ENT0

ENT0:   MVI  A,12
        STA  PHASE
        LXI  H,T1
        LXI  D,0A15h
        MVI  A,R_MSG
        CALL K_PUTS
        CALL K_SHOW
        JMP  K_KEY

T1:     .db  'Накладка 2 работает. Клавиша',0
        END
