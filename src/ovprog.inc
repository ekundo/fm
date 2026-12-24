; Градусник прогресса в строке диалогов (ROWD) - один на все долгие дела
; (копия файлов, копия дискеты, копия и очистка дискеты НЖМД, поиск по НЖМД):
; у правого края, перед меткой кодировки (76), PBW клеток (сделанное - пробелы
; ролью курсора, остальное - ░), перед ним « NNN%». Текст дела - слева, до
; колонки PBTXT. Дорисовываются только новые клетки и число:
; перепечатанный текст мигает, когда луч застаёт его на полпути.
; pbinit: пустой градусник и «  0%».
; pbset: HL - сделано, DE - всего (16 разрядов); A - процент.
; Подключается в накладку с ovui.inc (oputs, oputr, ocx).
PBW     EQU  20
PBCOL   EQU  75-PBW
PBTXT   EQU  PBCOL-6            ; « NNN%» и пробел
pbinit: MVI  A,PBCOL
        STA  ocx
        XRA  A
        STA  pbn
        MVI  A,0FFh
        STA  pbpc
        LXI  H,pbdot
        CALL oputs
        XRA  A
        JMP  pbpct
pbset:  CALL pbdiv
        PUSH PSW
        MVI  B,0FFh             ; B - клеток: процент / 5
pbs1:   INR  B
        SUI  5
        JNC  pbs1
pbs2:   LDA  pbn                ; от прежних - до B
        CMP  B
        JNC  pbs3
        MOV  C,A
        INR  A
        STA  pbn
        MVI  A,PBCOL
        ADD  C
        STA  ocx
        PUSH B
        LXI  H,pbsp
        MVI  A,R_CURS
        CALL oputr
        POP  B
        JMP  pbs2
pbs3:   POP  PSW
pbpct:  LXI  H,pbpc             ; тот же процент - не трогать
        CMP  M
        RZ
        MOV  M,A
        MOV  E,A
        MVI  D,0
        MVI  A,PBTXT
        STA  ocx
        LXI  H,pbnb+1
        CALL NUM3
        MVI  M,'%'
        INX  H
        MVI  M,0
        LXI  H,pbnb
        CALL oputs
        JMP  SC_SHOW
; Процент HL от DE -> A (сделанное - не больше всего; всего 0 - 100).
pbdiv:  MOV  A,E
        SUB  L
        MOV  A,D
        SBB  H
        JNC  pbd1
        MOV  H,D
        MOV  L,E
pbd1:   MOV  A,D                ; всего - до 255 (оба пополам): сделанное *
        ORA  A                  ; 100 - в 16 разрядах
        JZ   pbd2
        RAR
        MOV  D,A
        MOV  A,E
        RAR
        MOV  E,A
        MOV  A,H
        ORA  A
        RAR
        MOV  H,A
        MOV  A,L
        RAR
        MOV  L,A
        JMP  pbd1
pbd2:   MOV  C,E
        MOV  A,C
        ORA  A
        MVI  A,100
        RZ
        DAD  H                  ; HL * 100 = * 64 + * 32 + * 4
        DAD  H
        PUSH H
        DAD  H
        DAD  H
        DAD  H
        PUSH H
        DAD  H
        POP  D
        DAD  D
        POP  D
        DAD  D
        MVI  B,0
        XRA  A
pbd3:   PUSH PSW
        MOV  A,L
        SUB  C
        MOV  E,A
        MOV  A,H
        SBB  B
        JC   pbd4
        MOV  H,A
        MOV  L,E
        POP  PSW
        INR  A
        JMP  pbd3
pbd4:   POP  PSW
        RET
pbn:    .db  0
pbpc:   .db  0
pbsp:   .db  ' ',0
pbdot:  .db  0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h  ; ░ (КОИ B0h = CP866 B0h)
        .db  0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0B0h,0
pbnb:   .db  ' '
        .ds  5
