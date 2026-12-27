; Влезет ли файл в offn записей на диск oddrv, если удалить там ofcbd (пользователь
; odusr): CY - нет. Продолжение ofits (ovfile.asm), вход ofit1 - ovhit.asm.
ofit1:  MVI  C,25               ; диск приёмника; текущий вернуть
        CALL BDOS
        PUSH PSW
        LDA  oddrv
        MOV  E,A
        MVI  C,14
        CALL BDOS
        MVI  C,31
        CALL BDOS
        INX  H
        INX  H
        MOV  A,M
        STA  DBSH
        INX  H
        INX  H
        INX  H
        MOV  E,M
        INX  H
        MOV  D,M
        XCHG
        SHLD DDSM
        XCHG
        INX  H
        INX  H
        INX  H
        MOV  A,M                ; AL0, AL1 - блоки каталога
        INX  H
        MOV  D,M
        MOV  E,A
        PUSH D
        LXI  H,DBMP             ; карта - нули, до 512 байт
        MVI  B,0
        CALL off0
        MVI  B,0
        CALL off0
        POP  H
        SHLD DBMP
        LXI  D,WBUF
        CALL odma
        LXI  H,FCBQ
        MVI  B,13
off2:   MVI  M,'?'
        INX  H
        DCR  B
        JNZ  off2
        MVI  B,23
        CALL off0
        MVI  C,17
off3:   LXI  D,FCBQ
        CALL BDOS
        CPI  0FFh
        JZ   off8
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  L,A
        MVI  H,WBUF >> 8
        MOV  A,M
        CPI  0E5h               ; E5 E5 - каталог кончился
        JNZ  off4
        INX  H
        CMP  M
        DCX  H
        JZ   off8
off4:   LDA  odusr              ; запись прежнего файла - не в счёт
        CMP  M
        JNZ  off6
        PUSH H
        LXI  D,ofcbd+1
        MVI  B,11
off5:   INX  H
        MOV  A,M
        ANI  7Fh
        MOV  C,A
        LDAX D
        CMP  C
        JNZ  off5a
        INX  D
        DCR  B
        JNZ  off5
off5a:  POP  H
        JZ   off7
off6:   CALL DBLKS
off7:   MVI  C,18
        JMP  off3
off8:   POP  PSW
        MOV  E,A
        MVI  C,14
        CALL BDOS
        CALL DFREE              ; HL - свободно КБ
        PUSH H
        LDA  DBSH               ; нужно: записей вверх до блока, в КБ
        MOV  B,A
        LHLD offn
        MVI  C,1                ; записей в блоке
off9:   MOV  A,C
        ADD  A
        MOV  C,A
        DCR  B
        JNZ  off9
        DCR  C
        MOV  E,C
        MVI  D,0
        DAD  D
        MOV  A,C                ; младшие разряды - долой
        CMA
        ANA  L
        MOV  L,A
        MVI  B,3                ; / 8
off10:  MOV  A,H
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        DCR  B
        JNZ  off10
        POP  D                  ; CY: DE (свободно) < HL (нужно)
        MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        RET
; B нулей с HL (0 - 256).
off0:   MVI  M,0
        INX  H
        DCR  B
        JNZ  off0
        RET
offn:   .dw  0
