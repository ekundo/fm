; Дискета защищена от записи? Отход от CO (решение владельца 2026-12-21):
; T-72 на запись в защищённую дискету печатает поверх экрана «Ошибка БСВВ
; ... Игнорировать (Y/N)?» на каждый сектор (Y - данные молча теряются, N -
; тёплый перезапуск, FM обрывается); CO так и жил. Спрашиваем ВГ93 до
; записи: поиск на ту же дорожку (головка не двигается) даёт состояние
; типа I, разряд 6 - защита.
; A - диск (0 A:, 1 B:, дальше - не дискета). Z - писать можно (или не
; знаем: дискета НЖМД, дисковод не готов - тогда скажет ОС), NZ - защищена:
; сказано в строке 23, клавиша получена. owpchk - то же молча.
owprot: CALL owpchk
        RZ
        CALL oclr
        LXI  H,twprot
        CALL oputs
        CALL SC_SHOW
        CALL GETKEY
        CALL oclr
        ORI  1
        RET
owpchk: CPI  2
        JNC  owp9
        PUSH PSW
        MOV  E,A
        CALL OS_HDG             ; дискета НЖМД - не дисковод
        JC   owp1
        MOV  A,H
        ORA  L
        JZ   owp1
        POP  PSW
owp9:   XRA  A
        RET
owp1:   POP  PSW
        PUSH PSW
        CALL OS_DRDY            ; выбран (1Ch), раскручен; не готов - мимо
        POP  B
        JC   owp9
        MOV  A,B
        ANI  1
        ORI  04h
        OUT  1Ch
        IN   1Ah                ; поиск на ту же дорожку: 10h - без загрузки
        OUT  18h                ; головки и проверки
        MVI  A,10h
        OUT  1Bh
        LXI  H,DRDYN
owp2:   XTHL                    ; ВГ93 ставит «занят» не сразу
        XTHL
        IN   1Bh
        RRC
        JNC  owp3
        DCX  H
        MOV  A,H
        ORA  L
        JNZ  owp2
owp3:   IN   1Bh
        ANI  40h
        RET
twprot: .db  'Дискета защищена от записи',0
