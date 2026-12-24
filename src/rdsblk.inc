; Блоки 180-195 диска C: - под RDS: при запуске она кладёт туда свой резидент
; (RDS.SYS), свободны они или нет, и работает прямо оттуда. T-72 этого не знает.
; Нужные файлы FM туда класть нельзя, но и свободными блоки лучше не оставлять:
; если ниже всё занято, RDS кладёт туда свои RDS.COM и COMMAND.SYS, сама их
; затирает и не запускается («Bad Sector»). Поэтому под T-72 их занимает начало
; FM.SWP (снимок экрана, его не жалко). Место выбираем картой распределения
; БДОС (ф. 27): лишнее на время создания файла отмечено занятым.
RDSB1   EQU  180
RDSBN   EQU  16
ALVN    EQU  30                 ; байт карты: 236 блоков

; HL - карта распределения C:. Текущий диск - прежний.
ralv:   MVI  C,25
        CALL BDOS
        PUSH PSW
ralvd   EQU  $+1                ; ovset ставит сюда дом FM
        MVI  E,2
        MVI  C,14
        CALL BDOS
        MVI  C,27
        CALL BDOS
        POP  PSW
        PUSH H
        MOV  E,A
        MVI  C,14
        CALL BDOS
        POP  H
        RET

; HL - ФУБ (C:, пользователь уже 0): файл из всех свободных блоков 180-195.
stub:   SHLD stf
        CALL ralv
        SHLD stal
        LXI  D,rsold            ; карту - запомнить, всё - занято
        MVI  B,ALVN
st1:    MOV  A,M
        STAX D
        MVI  M,0FFh
        INX  H
        INX  D
        DCR  B
        JNZ  st1
        LHLD stal               ; кроме свободных из 180-195
        LXI  D,RDSB1/8
        DAD  D
        LDA  rsold+22
        ORI  0F0h
        MOV  M,A
        INX  H
        LDA  rsold+23
        MOV  M,A
        INX  H
        LDA  rsold+24
        ORI  0Fh
        MOV  M,A
        MVI  C,0                ; сколько их
        MVI  D,3
st2:    MOV  A,M
        DCX  H
        MVI  B,8
st3:    RLC
        JC   st4
        INR  C
st4:    DCR  B
        JNZ  st3
        DCR  D
        JNZ  st2
        MOV  A,C
        ORA  A
        JZ   st7
        ADD  A                  ; записей
        ADD  A
        ADD  A
        STA  stn
        LHLD stf
        XCHG
        CALL FCBCLR
        LHLD stf
        XCHG
        MVI  C,22
        CALL BDOS
        INR  A
        JZ   st7
st5:    LHLD stf
        XCHG
        MVI  C,21               ; что в записях - всё равно
        CALL BDOS
        LXI  H,stn
        DCR  M
        JNZ  st5
        LHLD stf
        XCHG
        MVI  C,16
        CALL BDOS
        LXI  H,rsold+22         ; теперь они заняты
        MOV  A,M
        ORI  0Fh
        MOV  M,A
        INX  H
        MVI  M,0FFh
        INX  H
        MOV  A,M
        ORI  0F0h
        MOV  M,A
st7:    LHLD stal
        XCHG
        LXI  H,rsold
        MVI  B,ALVN
        JMP  CPYB
stf:    .dw  0
stal:   .dw  0
stn:    .db  0
rsold:  .ds  ALVN
