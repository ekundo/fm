; Пробная накладка 1: проверка загрузчика накладок и вложенного вызова.
; Рисует окно, по клавише зовёт накладку 2 (K_OVL), после возврата -- снова
; своё: ядро должно прочитать накладку 1 заново. PHASE: 11, затем 13.

        INCLUDE layout.inc
        ORG  OVLWIN
        JMP  ENT0

ENT0:   MVI  A,11
        STA  PHASE
        LXI  D,0814h
        MVI  B,5
        MVI  C,40
        MVI  A,R_MSG
        CALL K_FILL
        LXI  H,T1
        LXI  D,0915h
        MVI  A,R_MSG
        CALL K_PUTS
        CALL K_SHOW
        CALL K_KEY
        MVI  A,M_OVT2
        MVI  B,0
        CALL K_OVL
        MVI  A,13
        STA  PHASE
        LXI  H,T2
        LXI  D,0B15h
        MVI  A,R_MSG
        CALL K_PUTS
        CALL K_SHOW
        JMP  K_KEY

T1:     .db  'Накладка 1. Клавиша -- накладка 2',0
T2:     .db  'Накладка 1 снова здесь. Клавиша',0
        END
