; Проба 4 для FM: запустить программу (X.COM) и вернуться в себя после неё.
;
; Состояние между запусками -- байт в файле C:P4.CNT (пользователь текущий):
;   0 -- первый старт: «запускаю X», запуск;
;   1 -- вернулись: «вернулся», состояние 2, выход в ОС.
; PHASE (0103h): 1 -- первый старт, 2 -- вернулись.
;
; RDS: альтернативный CCP -- ф. 0B80h (ФУБ C:P4.COM), команда основному CCP --
; ф. 0A80h (строка в 0080h), JMP 0. После команды RDS сама грузит P4 снова; на
; выходе -- ф. 0C80h с E=0 (снять).
; T-72: как CO -- команда в строку ПКК (DF14), ввод строки ПКК (операнд по
; C05D) -- на ловушку HOOK1, она ставит на горячий старт (DA31) переход на
; код возврата по DF65; тот после программы кладёт в строку ПКК «C:P4».

BDOS    EQU  0005h
WIN     EQU  23h

        ORG  100h
        JMP  START
PHASE:  .db  0

START:  LXI  SP,STACK
        CALL OSDET
        STA  OSID
        MVI  C,2
        MVI  E,1Fh
        CALL BDOS
        LXI  D,CBUF             ; состояние
        MVI  C,26
        CALL BDOS
        XRA  A
        STA  CBUF
        LXI  D,FCBC
        CALL FCBCLR
        MVI  C,15
        CALL BDOS
        INR  A
        JZ   st0                ; файла нет -- 0
        LXI  D,FCBC
        MVI  C,20
        CALL BDOS
st0:    LDA  CBUF
        ORA  A
        JNZ  back
; ---- первый старт -------------------------------------------------------
        MVI  A,1
        STA  PHASE
        CALL SAVE1
        LXI  H,TXT0
        LXI  D,0000h
        CALL PUTSN
        CALL WAIT1
        LDA  OSID
        CPI  2
        JZ   runrds
        JMP  runt72
; ---- вернулись ----------------------------------------------------------
back:   MVI  A,2
        STA  PHASE
        LXI  H,TXT1
        LXI  D,0000h
        CALL PUTSN
        LXI  D,FCBC             ; файл состояния -- долой
        CALL FCBCLR
        MVI  C,19
        CALL BDOS
        LDA  OSID
        CPI  2
        JNZ  bk1
        MVI  C,80h              ; RDS: снять альтернативный CCP
        MVI  B,12
        MVI  E,0
        CALL BDOS
bk1:    CALL WAIT1
        JMP  $

; ---- запуск под RDS -------------------------------------------------------
runrds: MVI  C,80h              ; альтернативный CCP -- мы
        MVI  B,11
        LXI  D,FCBME
        CALL BDOS
        LXI  H,CMDR             ; команда -- в 0080h
        LXI  D,0080h
rr1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        CPI  1Ah
        JNZ  rr1
        MVI  C,80h
        MVI  B,10
        CALL BDOS
        JMP  0
CMDR:   .db  'X',0Dh,0Ah,1Ah

; ---- запуск под T-72 ----------------------------------------------------
runt72: LXI  H,RETCODE          ; код возврата -- на DF65
        LXI  D,0DF65h
        MVI  B,RETEND-RETBEG
rt1:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  rt1
        LXI  H,CMDT             ; команда -- в строку ПКК
        LXI  D,0DF14h
        MVI  B,CMDTE-CMDT
rt2:    MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  rt2
        LXI  H,HOOK1            ; ввод строки ПКК -- на ловушку
        SHLD 0C05Dh
        JMP  0
CMDT:   .db  1,'X',0Dh
CMDTE:

; ПКК вместо ввода строки зовёт это: строка уже лежит в DF14. Взвести возврат
; на горячий старт и вернуть ввод строки на место. (CO: 203A.)
HOOK1:  PUSH H
        LXI  H,0C713h
        SHLD 0C05Dh
        LXI  H,0DF65h           ; DA31: JMP DF65
        SHLD 0DA32h
        MVI  A,0C3h
        STA  0DA31h
        POP  H
        RET

; Код возврата: работает на DF65 (хвост строки ПКК), туда его кладёт runt72.
RETCODE:
        PHASE 0DF65h
RETBEG: LXI  H,RHOOK            ; ввод строки ПКК -- на RHOOK
        SHLD 0C05Dh
        LXI  H,0E176h           ; горячий старт -- снова как был
        SHLD 0DA32h
        MVI  A,31h              ; LXI SP
        STA  0DA31h
        JMP  0DA34h
; Ввод строки ПКК -- на место, в строку ПКК -- «C:P4» (длина 4 и знаки,
; ВК). Как у CO по DF79: код возврата должен уложиться в DF65-DF93, дальше, с
; DF94, -- ячейки самой ПКК.
RHOOK:  PUSH H
        LXI  H,0C713h
        SHLD 0C05Dh
        LXI  H,4304h            ; 04, 'C'
        SHLD 0DF14h
        LXI  H,503Ah            ; ':', 'P'
        SHLD 0DF16h
        LXI  H,0D34h            ; '4', ВК
        SHLD 0DF18h
        POP  H
        RET
RETEND:
        DEPHASE

; ---- мелочи ---------------------------------------------------------------
SAVE1:  MVI  A,1                ; состояние 1 -- в файл
        STA  CBUF
        LXI  D,FCBC
        MVI  C,19
        CALL BDOS
        LXI  D,FCBC
        CALL FCBCLR
        MVI  C,22
        CALL BDOS
        LXI  D,FCBC
        MVI  C,21
        CALL BDOS
        LXI  D,FCBC
        MVI  C,16
        JMP  BDOS
WAIT1:  MVI  B,100              ; 2 с
w1:     EI
        HLT
        DCR  B
        JNZ  w1
        RET
FCBCLR: LXI  H,12
        DAD  D
        MVI  B,24
fc1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  fc1
        RET
PUTSN:  MVI  A,0
        JMP  PUTS

TXT0:   .db  'FM проба 4: запускаю X',0
TXT1:   .db  'FM проба 4: вернулся после X',0
FCBC:   .db  3,'P4      CNT'
        .ds  24
FCBME:  .db  3,'P4      COM'
        .ds  24
CBUF:   .ds  128

        INCLUDE common.inc

        .ds  128
STACK:
        END
