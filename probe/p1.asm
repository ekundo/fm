; Проба 1 для FM: узнать ОС, нарисовать знаки своим шрифтом прямо в
; видеопамять, опросить клавиатуру мимо БДОС и показать коды клавиш.
; Выход -- по «Q» или через 30 с.
;
; Экран: строка r, колонка c. Строка знака y (0 -- верх) лежит на линии
; развёртки 0FFh - 10*r - y (сдвиг экрана после очистки консолью -- FFh у
; обеих ОС), пара точек колонки -- позиция 3*c + 8 (у обеих ОС слева 8 пустых
; позиций). Левые точки -- план C000h, правые -- A000h.

BDOS    EQU  0005h
WIN     EQU  23h                ; окно квазидиска у обеих ОС

        ORG  100h
        LXI  SP,STACK
        CALL OSDET
        STA  OSID
        MVI  C,2                ; очистка экрана консолью: сдвиг экрана FFh
        MVI  E,1Fh
        CALL BDOS
; Строки пробы
        LXI  H,TXT1
        LXI  D,0000h            ; строка 0, колонка 0
        MVI  A,0
        CALL PUTS
        LDA  OSID
        LXI  H,TXTUNK
        ORA  A
        JZ   p1os
        LXI  H,TXTT72
        DCR  A
        JZ   p1os
        LXI  H,TXTRDS
p1os:   LXI  D,0010h            ; строка 0, колонка 16
        MVI  A,0
        CALL PUTS
        LXI  H,TXT2
        LXI  D,0200h
        MVI  A,0
        CALL PUTS
        LXI  H,TXT3
        LXI  D,0300h
        MVI  A,0
        CALL PUTS
        LXI  H,TXT4
        LXI  D,0400h
        MVI  A,0FFh             ; негатив
        CALL PUTS
        LXI  H,TXT5
        LXI  D,1800h            ; нижняя строка
        MVI  A,0
        CALL PUTS
; Клавиши: коды -- в строке 7 по три знака
        LXI  H,0700h
        SHLD KPOS
        LXI  H,1500             ; 30 с по 50 кадров
        SHLD KTIME
kloop:  EI
        HLT
        LHLD KTIME
        DCX  H
        SHLD KTIME
        MOV  A,H
        ORA  L
        JZ   done
        CALL KEY
        CPI  0FFh
        JZ   kloop
        CPI  'Q'
        JZ   done
        CALL HEXKEY
        JMP  kloop
done:   MVI  C,2
        MVI  E,1Fh
        CALL BDOS
        JMP  0

HEXKEY: PUSH PSW
        RRC
        RRC
        RRC
        RRC
        CALL HEXD
        STA  HBUF
        POP  PSW
        CALL HEXD
        STA  HBUF+1
        LHLD KPOS
        XCHG
        LXI  H,HBUF
        MVI  A,0
        CALL PUTS
        LHLD KPOS
        MOV  A,L
        ADI  3
        CPI  78
        JC   hk1
        XRA  A
hk1:    MOV  L,A
        SHLD KPOS
        RET
TXT1:   .db  'FM проба 1: ОС ',0
TXTT72: .db  'MicroDOS T-72',0
TXTRDS: .db  'RDS',0
TXTUNK: .db  'не знаю',0
TXT2:   .db  '╔══════════════════════╗ Ёё Йй ЩщЪъ gjpqy',0
TXT3:   .db  '║ Съешь же ещё этих мягких французских булок ║',0
TXT4:   .db  ' Негатив: 0123456789 ABCDEF abcdef ',0
TXT5:   .db  'Клавиши -- коды в строке 7. Q -- выход.',0

KPOS:   .dw  0
KTIME:  .dw  0

        INCLUDE common.inc

        .ds  128
STACK:
        END
