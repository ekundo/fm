; Общее для накладок: строка 23 (вывод, клавиша, Y/N, ввод строки, меню).
; Метки - со строчной «o», как у накладок.

; ==== вывод в строку 23 ===========================================================
; oCX - колонка; строки - ролью R_CMD, негатив - R_CURS.
opos:   STA  ocx
        RET
oputs:  MVI  A,R_CMD
oputr:  PUSH H
        MOV  B,A                ; B - роль
        MVI  A,1                ; первую клавишу на панели - стереть его
        STA  MSG23
        LDA  ocx                ; с колонки 75 - пробел и метка кодировки
        MOV  E,A                ; (76): хвост за 74 не печатать (нулём на время)
        MVI  A,75
        SUB  E
        JNC  opc1
        XRA  A
opc1:   MOV  C,A                ; C - сколько знаков влезает
        PUSH H
opc2:   MOV  A,M
        ORA  A
        JZ   opc3
        DCR  C
        JM   opc3
        INX  H
        JMP  opc2
opc3:   MOV  A,M
        MVI  M,0
        XTHL                    ; HL - строка, в стеке - место отреза
        PUSH PSW
        MVI  D,ROWD
        MOV  A,B
        CALL SC_PUTS
        POP  PSW
        POP  H
        MOV  M,A
        POP  H
op1:    MOV  A,M
        ORA  A
        RZ
        INX  H
        LDA  ocx
        INR  A
        STA  ocx
        JMP  op1
oputc:  MVI  B,R_CMD            ; знак A
oputcr: STA  ochr               ; знак A ролью B
        MOV  A,B
        LXI  H,ochr
        JMP  oputr
ochr:   .db  0,0
ocx:    .db  3

; Поле строки 23 - чисто, командная строка - пуста (CO 0FE0).
oclr:   CALL CLCLR
        MVI  A,3
        STA  ocx
        RET
; Чисто с колонки A до 74 (колонка остаётся A).
oclrf:  STA  ocx
        MOV  E,A
        MVI  A,75
        SUB  E
        MOV  C,A
        MVI  D,ROWD
        MVI  B,1
        MVI  A,R_CMD
        JMP  SC_FILL

; Ждать клавишу, показав курсор-негатив в колонке ocx (okeyc: под ним -
; знак A, okey - пробел).
okey:   MVI  A,' '
okeyc:  STA  okch
        MVI  B,R_CURS
        CALL oputcr
        LXI  H,ocx
        DCR  M
        CALL SC_SHOW
        CALL GETKEY
        PUSH PSW
        LDA  okch
        CALL oputc
        LXI  H,ocx
        DCR  M
        POP  PSW
        RET
okch:   .db  ' '

; Вопрос Y/N (CO 1958): только 'Y' - да, печатается «Yes», иначе «No ».
; Z - да.
oyn:    CALL okey
        CPI  'Y'
        PUSH PSW
        LXI  H,tyes
        JZ   oy1
        LXI  H,tno
oy1:    CALL oputs
        CALL SC_SHOW
        POP  PSW
        RET
tyes:   .db  'Yes',0
tno:    .db  'No ',0
