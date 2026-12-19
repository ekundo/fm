; Общее для накладок: строка 23 (вывод, клавиша, Y/N, ввод строки, меню).
; Метки -- со строчной «o», как у накладок.

; ==== вывод в строку 23 ===========================================================
; oCX -- колонка; строки -- ролью R_CMD, негатив -- R_CURS.
opos:   STA  ocx
        RET
oputs:  MVI  A,R_CMD
oputr:  PUSH H                  ; HL -- строка, A -- роль; ocx -- за ней
        PUSH PSW
        LDA  ocx
        MOV  E,A
        MVI  D,ROWD
        POP  PSW
        CALL SC_PUTS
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

; Поле строки 23 -- чисто, командная строка -- пуста (CO 0FE0).
oclr:   CALL CLCLR
        MVI  A,3
        STA  ocx
        RET
; Чисто с колонки A до 73 (колонка остаётся A).
oclrf:  STA  ocx
        MOV  E,A
        MVI  A,74
        SUB  E
        MOV  C,A
        MVI  D,ROWD
        MVI  B,1
        MVI  A,R_CMD
        JMP  SC_FILL

; Ждать клавишу, показав курсор-негатив в колонке ocx (okeyc: под ним --
; знак A, okey -- пробел).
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

; Вопрос Y/N (CO 1958): только 'Y' -- да, печатается «Yes», иначе «No ».
; Z -- да.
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

; ==== ввод строки (CO 28D2): до oimax знаков, ЗБ, ВК, АР2 ========================
; Знаки от 20h (кроме 7Fh) -- в obuf с эхом; ВК -- конец, предел -- конец.
; Выход: A = длина (0 -- отмена).
oinput: XRA  A
        STA  olen
oi1:    CALL okey
        CPI  0Dh
        JZ   oi9
        CPI  1Bh
        JZ   oi8
        CPI  7Fh
        JZ   oi5
        CPI  ' '
        JC   oi1
        MOV  B,A
        LDA  olen
        MOV  E,A
        MVI  D,0
        LXI  H,obuf
        DAD  D
        MOV  M,B
        INR  A
        STA  olen
        MOV  A,B
        CALL oputc
        CALL SC_SHOW
        LDA  oimax
        MOV  B,A
        LDA  olen
        CMP  B
        JC   oi1
        JMP  oi9
oi5:    LDA  olen
        ORA  A
        JZ   oi1
        DCR  A
        STA  olen
        LXI  H,ocx
        DCR  M
        JMP  oi1
oi8:    XRA  A
        STA  olen
oi9:    LDA  olen
        RET
olen:   .db  0
oimax:  .db  14              ; предел ввода (CO 28D2 -- 14)
obuf:   .ds  40


; ==== горизонтальное меню (CO 0CF1) ================================================
; HL -- строки подряд (первая -- заголовок, « заголовок »; пустой -- два пробела), D --
; сколько строк, E -- выбранная (1..D-1). Пункт -- « строка », выбранный --
; негативом. ←/→ -- по кругу, ВК и ↓ -- выбрать (A = номер), АР2 -- A = 1Bh.
; На выходе строка 23 -- чисто.
omenu:  SHLD omtab
        MOV  A,D
        STA  omn
        MOV  A,E
        STA  omsel
om1:    MVI  A,3
        STA  ocx
        LXI  H,tsp1             ; « заголовок » (CO 0CF9: тоже через 0D13)
        CALL oputs
        LHLD omtab
        CALL oputs
        LXI  H,tsp1
        CALL oputs
        LHLD omtab
        CALL oskip
        MVI  C,1
om2:    PUSH B
        PUSH H
        LDA  omsel
        CMP  C
        MVI  A,R_CMD
        JNZ  om3
        MVI  A,R_CURS
om3:    STA  omrol
        LXI  H,tsp1
        CALL oputr
        POP  H
        PUSH H
        LDA  omrol
        CALL oputr
        LXI  H,tsp1
        LDA  omrol
        CALL oputr
        POP  H
        CALL oskip
        POP  B
        INR  C
        LDA  omn
        CMP  C
        JNZ  om2
        CALL SC_SHOW
        CALL GETKEY
        CPI  0Dh
        JZ   om9
        CPI  1Ah
        JZ   om9
        CPI  1Bh
        JZ   om8
        CPI  08h
        JZ   omlf
        CPI  18h
        JNZ  om1
        LDA  omn                ; вправо
        MOV  B,A
        LDA  omsel
        INR  A
        CMP  B
        JC   om4
        MVI  A,1
om4:    STA  omsel
        JMP  om1
omlf:   LDA  omsel
        DCR  A
        JNZ  om4
        LDA  omn
        DCR  A
        JMP  om4
om8:    CALL oclr
        MVI  A,1Bh
        RET
om9:    CALL oclr
        LDA  omsel
        RET
oskip:  MOV  A,M
        INX  H
        ORA  A
        JNZ  oskip
        RET
omtab:  .dw  0
omn:    .db  0
omsel:  .db  0
omrol:  .db  0
tsp1:   .db  ' ',0

