; Общее для накладок с файлами панели: маска (CO 231E), обход отмеченных
; (CO 0B7A), можно ли браться (CO 0714). Подключается после ovui.inc.

        INCLUDE ovmask.inc

; ==== обход файлов (CO 0B7A) ======================================================
; Обработчик HL - на каждой отмеченной записи (HL - запись, ocnum - номер с
; 1), иначе один раз на записи под курсором. После файла - опрос клавиш: АР2
; - стоп; oabort <> 0 - стоп.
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
        CALL CURREC             ; ни одной - под курсором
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
        LXI  D,ow9              ; возврат - на ow9
        PUSH D
        PUSH H
        LHLD owfn
        XTHL                    ; HL - запись, на стеке - обработчик
        RET
ow9:    LDA  ACTIVE             ; DPAN/DLIST - снова активной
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

; Можно ли браться (CO 0714): есть отмеченные - да; нет, а курсор на строке
; пользователя - нет (NZ - нет).
ocango: LDA  ACTIVE
        STA  DPAN
        MVI  E,P_NSEL
        CALL PGET
        ORA  A
        JZ   ocg1
        XRA  A                  ; есть отмеченные - можно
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
