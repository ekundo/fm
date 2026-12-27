; Дискету НЖМД hwn переписали мимо ОС: до и после. Подключается в ovhcp.inc и
; ovhit.asm; hrel <> 0 - дискета стоит на A: или B:.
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

