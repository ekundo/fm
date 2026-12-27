; Имя или маска из строки ввода. После ovin.inc; часть ovsel.inc, отдельно - ovhdd.asm.
; ==== имя или маска (CO 231E) -> omask (8 + 3) ====================================
; «.» в начале - имя «????????»; иначе до «.», «*» или 8 знаков: «.» добивает
; пробелами, «*» - «?». Точки нет - тип «???»; есть - до 3 знаков после неё,
; «*» добивает «?», недостающее - пробелы.
oparse: LXI  H,obuf
        LDA  olen
        MOV  E,A
        MVI  D,0
        DAD  D
        MVI  M,0                ; конец ввода
        LXI  H,obuf
        LXI  D,omask
        MVI  B,8
        MOV  A,M
        CPI  '.'
        JNZ  pa1
        MVI  A,'?'              ; «.» в начале
pa0:    STAX D
        INX  D
        DCR  B
        JNZ  pa0
        JMP  pa5
pa1:    MOV  A,M                ; имя
        ORA  A
        JZ   pa3
        CPI  '.'
        JZ   pa3
        CPI  '*'
        JZ   pa2
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  pa1
pa1x:   MOV  A,M                ; лишнее до точки - долой
        ORA  A
        JZ   pa5
        CPI  '.'
        JZ   pa5
        INX  H
        JMP  pa1x
pa2:    MVI  A,'?'              ; «*» - «?» до конца имени
        INX  H
pa2a:   STAX D
        INX  D
        DCR  B
        JNZ  pa2a
        JMP  pa1x
pa3:    MVI  A,' '
pa3a:   STAX D
        INX  D
        DCR  B
        JNZ  pa3a
pa5:    LXI  D,omask+8          ; тип
        MOV  A,M
        CPI  '.'
        JZ   pa6
        MVI  A,'?'
        STAX D
        INX  D
        STAX D
        INX  D
        STAX D
        RET
pa6:    INX  H
        MVI  B,3
pa7:    MOV  A,M
        ORA  A
        JZ   pa9
        CPI  '*'
        JZ   pa8
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  pa7
        RET
pa8:    MVI  A,'?'
pa8a:   STAX D
        INX  D
        DCR  B
        JNZ  pa8a
        RET
pa9:    MVI  A,' '
pa9a:   STAX D
        INX  D
        DCR  B
        JNZ  pa9a
        RET
omask:  .ds  11
