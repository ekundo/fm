; p8 -- проба 2026-12-20: файл с дырой произвольной записью (ф. 34), чтение (ф. 33),
; размер (ф. 35), блоки по каталогу. Итоги -- в RES (1000h), раздел 11 схемы.
BDOS    EQU  0005h
RES     EQU  1000h
        ORG  0100h
        LXI  SP,0F00h
        LXI  H,RES
        MVI  B,64
cl:     MVI  M,0
        INX  H
        DCR  B
        JNZ  cl
        LXI  D,FCB
        MVI  C,19
        CALL BDOS
        CALL fclr
        LXI  D,FCB
        MVI  C,22
        CALL BDOS
        STA  RES+0
        ; запись
        LXI  H,RECS
        LXI  D,RES+1
        MVI  B,NREC
w1:     PUSH B
        PUSH D
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        PUSH H
        XCHG
        SHLD FCB+33
        XRA  A
        STA  FCB+35
        MOV  A,L                ; содержимое записи: младший байт номера, ^ 5Ah
        XRI  5Ah
        LXI  H,BUF
        MVI  C,128
w2:     MOV  M,A
        INX  H
        DCR  C
        JNZ  w2
        LXI  D,BUF
        MVI  C,26
        CALL BDOS
        LXI  D,FCB
        MVI  C,34
        CALL BDOS
        POP  H
        POP  D
        STAX D
        INX  D
        POP  B
        DCR  B
        JNZ  w1
        LXI  D,FCB
        MVI  C,16
        CALL BDOS
        STA  RES+8
        ; открыть заново
        CALL fclr
        LXI  D,FCB
        MVI  C,15
        CALL BDOS
        STA  RES+9
        LXI  D,FCB
        MVI  C,35
        CALL BDOS
        LHLD FCB+33
        SHLD RES+10
        LDA  FCB+35
        STA  RES+12
        ; чтение: записанные и дыры
        LXI  H,RRECS
        LXI  D,RES+16
        MVI  B,NRREC
r1:     PUSH B
        PUSH D
        MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        PUSH H
        XCHG
        SHLD FCB+33
        XRA  A
        STA  FCB+35
        MVI  A,0CCh
        STA  BUF
        LXI  D,BUF
        MVI  C,26
        CALL BDOS
        LXI  D,FCB
        MVI  C,33
        CALL BDOS
        POP  H
        POP  D
        STAX D                  ; код
        INX  D
        LDA  BUF
        STAX D                  ; первый байт
        INX  D
        POP  B
        DCR  B
        JNZ  r1
        ; дописать запись 2 (рост нижней области после открытия), прочитать 1025
        LXI  H,2
        SHLD FCB+33
        MVI  A,58h
        STA  BUF
        LXI  D,FCB
        MVI  C,34
        CALL BDOS
        STA  RES+40
        LXI  H,1025
        SHLD FCB+33
        LXI  D,FCB
        MVI  C,33
        CALL BDOS
        STA  RES+41
        LDA  BUF
        STA  RES+42
        LXI  D,FCB
        MVI  C,16
        CALL BDOS
        STA  RES+43
        ; каталог: сколько записей каталога у файла и ненулевых блоков
        LXI  D,BUF
        MVI  C,26
        CALL BDOS
        LXI  H,FCB+12
        MVI  M,'?'
        LXI  D,FCB
        MVI  C,17
dl:     CALL BDOS
        CPI  0FFh
        JZ   dd
        ADD  A                  ; запись A*32 в BUF
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  E,A
        MVI  D,0
        LXI  H,BUF+16
        DAD  D
        LXI  D,RES+48
        LDAX D
        INR  A
        STAX D                  ; записей каталога
        MVI  B,16
db:     MOV  A,M
        ORA  A
        JZ   dn
        LDA  RES+49
        INR  A
        STA  RES+49             ; блоков
dn:     INX  H
        DCR  B
        JNZ  db
        LXI  D,FCB
        MVI  C,18
        JMP  dl
dd:     LXI  H,4F4Bh
        SHLD RES+62
        JMP  0
fclr:   LXI  H,FCB+12
        MVI  B,24
fc1:    MVI  M,0
        INX  H
        DCR  B
        JNZ  fc1
        RET
FCB:    .db  3,'SPARSE  TMP'
        .ds  24
RECS:   .dw  0,1,1024,1025,1100
NREC    EQU  5
RRECS:  .dw  0,1,1024,1025,1100,500,1050,127
NRREC   EQU  8
BUF:    .ds  128
        END
