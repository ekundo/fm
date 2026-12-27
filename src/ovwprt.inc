; Защита и готовность диска перед записью, с сообщением. Для накладок с ovcopy.inc
; (ovfile.asm, ovhit.asm).
        INCLUDE ovwp.inc
; Защищена или не готова (ovwp.inc owpchk, ordy) - сказано в строке 23,
; клавиша получена, NZ. Иначе Z.
owprot: PUSH PSW                ; не готов - «Ошибка диска», клавиша, NZ
        CALL ordy
        POP  B
        LXI  H,TDERR
        JC   owpm
        MOV  A,B
        CALL owpchk
        RZ
        LXI  H,twprot
owpm:   PUSH H
        CALL oclr
        POP  H
        CALL oputs
        CALL SC_SHOW
        CALL ogetk
        CALL oclr
        ORI  1
        RET
; Готов ли диск A к записи: CY - нет. Пустой дисковод или дискета НЖМД за
; концом винчестера (T-72 hx ставит на B: 0005 и при трёх дискетах): запись
; ОС кончается вопросом «Игнорировать?» поверх экрана FM, и копия встаёт.
; Число дискет - из заголовка винчестера (слово 84h); не прочитался или 0 -
; считаем готовой.
ordy:   CPI  2
        JC   ordy0
        ORA  A
        RET
ordy0:  PUSH PSW
        MOV  E,A
        CALL OS_HDG
        JC   ordy1
        MOV  A,H
        ORA  L
        JZ   ordy1
        POP  PSW
        PUSH H
        LXI  H,0
        SHLD HLBA
        XRA  A
        STA  HLBA+2
        LXI  H,HDBUF
        CALL HDRD
        POP  D
        RNZ                     ; Z сброшен - ошибка чтения, CY нет
        LHLD HDBUF+84h
        MOV  A,H
        ORA  L
        RZ
        MOV  A,L                ; число < номера - CY
        SUB  E
        MOV  A,H
        SBB  D
        RET
ordy1:  POP  PSW
        JMP  OS_DRDY
