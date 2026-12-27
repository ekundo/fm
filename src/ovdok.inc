; Z - диск A (0 - A:) есть в «7». Подключается в ovfile.asm и ovhit.asm.
odok:   CPI  2
        RZ                      ; C: - всегда
        JNC  odk3
        PUSH PSW                ; A:, B: - если есть дисковод или НЖМД
        LDA  DRVAB
        CPI  'Y'
        JNZ  odk1
        POP  PSW
        ORA  A
        RZ                      ; A:
        LDA  BENA               ; B: - ещё и если разрешён (dsel.asm)
        CPI  'Y'
        RET
odk1:   POP  PSW
        ORI  1
        RET
odk3:   LDA  DRVD               ; D: - если второй квазидиск есть
        CPI  'Y'
        RET
