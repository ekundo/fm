; Общее для накладок с файлами панели: маска (CO 231E), обход отмеченных
; (CO 0B7A), можно ли браться (CO 0714). Подключается после ovui.inc.

; ==== имя или маска (CO 231E) -> omask (8 + 3) ====================================
; «.» в начале -- имя «????????»; иначе до «.», «*» или 8 знаков: «.» добивает
; пробелами, «*» -- «?». Точки нет -- тип «???»; есть -- до 3 знаков после неё,
; «*» добивает «?», недостающее -- пробелы.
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
pa1x:   MOV  A,M                ; лишнее до точки -- долой
        ORA  A
        JZ   pa5
        CPI  '.'
        JZ   pa5
        INX  H
        JMP  pa1x
pa2:    MVI  A,'?'              ; «*» -- «?» до конца имени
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

; ==== обход файлов (CO 0B7A) ======================================================
; Обработчик HL -- на каждой отмеченной записи (HL -- запись, ocnum -- номер с
; 1), иначе один раз на записи под курсором. После файла -- опрос клавиш: АР2
; -- стоп; oabort <> 0 -- стоп.
owalk:  SHLD owfn
        XRA  A
        STA  ocnum
        STA  oabort
        STA  ow1n
        LDA  ACTIVE
        STA  DPAN
        CALL PANSET
        MVI  E,P_N
        CALL PGET
        STA  own
        ORA  A
        RZ
ow1:    LDA  ow1n
        LHLD DLIST
        CALL DLADR
        PUSH H
        LXI  D,E_MARK
        DAD  D
        MOV  A,M
        POP  H
        CPI  B_MARK
        JNZ  ow2
        CALL owone
        LDA  oabort
        ORA  A
        RNZ
ow2:    LDA  own
        MOV  B,A
        LDA  ow1n
        INR  A
        STA  ow1n
        CMP  B
        JC   ow1
        LDA  ocnum
        ORA  A
        RNZ
        CALL CURREC             ; ни одной -- под курсором
        RZ
        PUSH H
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        POP  H
        ORA  A
        RM                      ; строка пользователя
owone:  LDA  ocnum
        INR  A
        STA  ocnum
        LXI  D,ow9              ; возврат -- на ow9
        PUSH D
        PUSH H
        LHLD owfn
        XTHL                    ; HL -- запись, на стеке -- обработчик
        RET
ow9:    LDA  ACTIVE             ; DPAN/DLIST -- снова активной
        STA  DPAN
        CALL PANSET
        CALL OS_KEY
        CPI  1Bh
        RNZ
        STA  oabort
        RET
owfn:   .dw  0
ocnum:  .db  0
oabort: .db  0
ow1n:   .db  0
own:    .db  0

; Можно ли браться (CO 0714): есть отмеченные -- да; нет, а курсор на строке
; пользователя -- нет (NZ -- нет).
ocango: LDA  ACTIVE
        STA  DPAN
        MVI  E,P_NSEL
        CALL PGET
        ORA  A
        JZ   ocg1
        XRA  A                  ; есть отмеченные -- можно
        RET
ocg1:   CALL CURREC
        JZ   ocg9
        LXI  D,E_USR
        DAD  D
        MOV  A,M
        ORA  A
        JM   ocg9
        XRA  A
        RET
ocg9:   ORI  1
        RET
