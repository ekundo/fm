; ---- ошибки диска под RDS ----------------------------------------------------
; RDS на ошибку диска печатает вопрос на свой экран и ждёт клавишу. С
; блиттером этого экрана не видно, а ответ «2-Прервать» - JMP 0, и FM пропадал.
; Все вопросы RDS 3.10 выходят из трёх мест (b7h.inc, bdos.inc), туда на время
; FM ставится JMP:
;   FSWR20 (B5AF) - «ОШИБКА ДИСКА,ПРОДОЛЖИМ ?»: КД - код ошибки сразу,
;                   НГМД и НЖМД - как ASK;
;   ASK    (B6DC) - «1-Повторить,2-Прервать ?»: выход из драйвера с ошибкой;
;   AA0E5  (A0E5) - «Bdos Err On» БДОС: функция кончается кодом FFh.
; Ставится каждый старт (hboot) в E000h: у RDS там свободно (FM занимает до
; 9FFF), и это место видно при включённой странице резидента. Снимает R_DONE.
RDTR    EQU  0E000h             ; +0 поставить, +3 снять, +6 OS_ETRP
rdtins: LDA  OSKIND
        CPI  2
        RNZ
        LXI  H,rdimg
        LXI  D,RDTR
        MVI  B,rdimge-rdimg
        CALL hb0
        JMP  RDTR
RDO     EQU  RDTR-rdimg
rdimg:  JMP  rdinst+RDO
        JMP  rddone+RDO
        SHLD rdrtv+RDO          ; HL - куда вернуться вместо места вызова БДОС,
        RET                     ; 0 - на место, с кодом FFh
rdinst: LXI  H,0
        SHLD rdrtv+RDO
        LXI  H,rdnew+RDO
        JMP  rdpoke+RDO
rddone: LXI  H,rdold+RDO
rdpoke: DI
        MVI  A,20h
        OUT  10h
        XCHG
        LHLD 0B5B2h             ; та ли это RDS: CPI 2 за нашей заплатой
        MVI  A,0FEh
        CMP  L
        JNZ  rdoff+RDO
        MVI  A,2
        CMP  H
        JNZ  rdoff+RDO
        XCHG
rdp1:   MOV  E,M
        INX  H
        MOV  D,M
        INX  H
        MOV  A,D
        ORA  A
        JZ   rdoff+RDO
        MVI  B,3
rdp2:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  rdp2+RDO
        JMP  rdp1+RDO
rdoff:  MVI  A,WIN
        OUT  10h
        EI
        RET
rdnew:  .dw  0A0E5h
        JMP  rdbdos+RDO
        .dw  0B5AFh
        JMP  rdfsw+RDO
        .dw  0B6DCh
        JMP  rdask+RDO
        .dw  0
rdold:  .dw  0A0E5h
        .db  0E5h,0CDh,48h
        .dw  0B5AFh
        .db  3Ah,3Fh,0
        .dw  0B6DCh
        .db  0CDh,18h,0CAh
        .dw  0
rdrtv:  .dw  0

rdfsw:  LDA  0BBE9h             ; DISK0
        ANI  0FEh
        CPI  2
        JNZ  rdask+RDO
        LDA  003Dh              ; КД: ERROR
        ORA  A
        RET
rdask:  EI
        XRA  A
        STA  003Dh
        STA  0BBFDh             ; PISAT: несписанного нет
        LXI  H,01FFh            ; ODISK = FFh - в буфере ничего, OOPER = 1 -
        SHLD 0BBF7h             ; последним было чтение
        DCR  A
        ORA  A
        JMP  0B0A0h             ; SVSP: стек вызвавшего, A - ошибка
rdbdos: LXI  SP,0A344h          ; стек БДОС
        LXI  H,00FFh
        SHLD 0A348h             ; ответ функции
        LDA  0ADDEh             ; байт диска в ФУБ - на место
        ORA  A
        JZ   rdb1+RDO
        LHLD 0A346h
        MOV  M,A
rdb1:   MVI  A,0FFh             ; текущий диск - C:. A: и B: - войти заново:
        STA  0A345h             ; карта блоков могла не дочитаться
        MVI  A,2
        STA  0ADD6h
        LDA  0ADAFh
        ANI  0Ch
        STA  0ADAFh
        ANI  4
        CNZ  0AC45h
        LHLD rdrtv+RDO
        MOV  A,H
        ORA  L
        JZ   0AD91h
        XCHG
        LHLD 0FBB3h             ; SP вызвавшего (virt.asm BDOS10)
        MOV  M,E
        INX  H
        MOV  M,D
        JMP  0AD91h
rdimge:
