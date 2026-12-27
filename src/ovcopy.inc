; Общее для копии и удаления файлов (ovfile.asm, ovhit.asm): ФУБ, есть ли файл,
; вопрос о замене, имя в строку 23. После ovui.inc.

; ==== ФУБ ==========================================================================
; ФУБ DE: диск A (0 - A), имя - 11 байт с HL (без старших разрядов, если
; B = 0, иначе как есть), остальное - нули.
ofcb:   INR  A
        STAX D
        PUSH D
        INX  D
        MVI  C,11
of1:    MOV  A,M
        INR  B
        DCR  B
        JNZ  of2
        ANI  7Fh
of2:    STAX D
        INX  H
        INX  D
        DCR  C
        JNZ  of1
        MVI  C,24
        XRA  A
of3:    STAX D
        INX  D
        DCR  C
        JNZ  of3
        POP  D
        RET
; 11 байт имени записи HL (8 имени, мимо метки, 3 типа) -> orname.
orecnm: LXI  D,orname
        MVI  B,8
        CALL ocpy
        INX  H
        MVI  B,3
ocpy:   MOV  A,M
        STAX D
        INX  H
        INX  D
        DCR  B
        JNZ  ocpy
        RET
orname: .ds  11

; Чтение подряд (ф.20) ФУБ DE в HL. Экстент дочитан - сперва ф.17, есть ли
; следующий: ф.20 открывает его сама, а T-72, не найдя, ищет на A: (файл
; длиной ровно в 16 КБ на C: без дисковода - ошибка диска A:).
ord20:  PUSH H
        PUSH D
        LXI  H,32
        DAD  D
        MOV  A,M
        CPI  128
        JNZ  ord2
        POP  H                  ; HL - ФУБ
        PUSH H
        LXI  D,onxf
        MVI  B,13
        CALL ocpy
        XRA  A
        STAX D                  ; s1
        INX  D
        STAX D                  ; s2
        LXI  H,onxf+12
        INR  M
        LXI  D,odbuf
        CALL odma
        LXI  D,onxf
        MVI  C,17
        CALL BDOS
        INR  A
        JNZ  ord2
        POP  D                  ; нет - конец файла
        POP  H
        MVI  A,1
        RET
ord2:   POP  D
        POP  H
        PUSH D
        XCHG
        CALL odma
        POP  D
        MVI  C,20
        JMP  BDOS
onxf:   .ds  16

ouser:  MOV  E,A                ; пользователь A
        MVI  C,32
        JMP  BDOS
odma:   MVI  C,26               ; ДМА = DE
        JMP  BDOS

; Есть ли файл ФУБ DE (диск и имя) у пользователя A? NZ - есть, тогда
; oattr - его признаки: разряд 0 - R/O, 1 - SYS.
oexist: PUSH D
        CALL ouser
        LXI  D,odbuf
        CALL odma
        POP  D
        PUSH D
        MVI  C,17
        CALL BDOS
        POP  D
        CPI  0FFh
        RZ
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        ADD  A
        MOV  L,A
        MVI  H,0
        LXI  B,odbuf+9
        DAD  B
        MOV  A,M
        RLC
        ANI  1
        MOV  B,A
        INX  H
        MOV  A,M
        RLC
        RLC
        ANI  2
        ORA  B
        STA  oattr
        ORI  80h                ; NZ
        RET
oattr:  .db  0
odbuf:  .ds  128

; Файл уже есть: спросить, заменять ли (CO 1638). DE - ФУБ, A - его
; пользователь, oattr - признаки. Z - заменять (признаки сняты, файл
; удалён), NZ - пропустить.
oreplace:
        CALL orask
        RNZ
        JMP  ordel
; Только вопрос: Z - заменять (файл ещё цел).
orask:  STA  orusr
        CALL oself              ; FM.SWP, FM.OVL дома - не заменять
        JZ   oselfm
        PUSH D
        CALL oqname
        POP  D
        RET
; Удалить файл ФУБ DE у пользователя orusr. Z.
ordel:  LDA  orusr
        PUSH D
        CALL ouser
        POP  D
        PUSH D                  ; признаки - долой (ФУБ без старших разрядов)
        MVI  C,30
        CALL BDOS
        POP  D
        MVI  C,19
        CALL BDOS
        XRA  A
        RET
orusr:  .db  0
; Z - ФУБ DE (пользователь A) - FM.SWP или FM.OVL у пользователя 0 дома:
; FM пишет в них прямо по блокам (подкачка, накладки), стёртые или
; заменённые - чужие блоки. DE цел.
oself:  ORA  A
        RNZ
        LDAX D
        LXI  H,HOME
        CMP  M
        RNZ
        PUSH D
        LXI  H,tswp
        CALL ocm11
        POP  D
        RZ
        PUSH D
        LXI  H,tovl
        CALL ocm11
        POP  D
        RET
ocm11:  MVI  B,11
ocm1:   INX  D
        LDAX D
        ANI  7Fh
        CMP  M
        RNZ
        INX  H
        DCR  B
        JNZ  ocm1
        RET
tswp:   .db  'FM      SWP'
tovl:   .db  'FM      OVL'
; Отказ: сообщение до клавиши, NZ - «нет» (файл пропущен).
oselfm: CALL oclr
        LXI  H,tself
        CALL oputs
        CALL SC_SHOW
        CALL ogetk
        CALL oclr
        CALL ohred
        ORI  1
        RET
tself:  .db  'FM.SWP и FM.OVL заняты FM - не тронуты',0
; Во всю строку: «Файл ИМЯ.ТИП уже есть (защищен, системный). Заменить?
; (Y/N)», признаки - из oattr. DE - ФУБ. Z - Y. Потом строка - чистая, а при
; копии - снова шапка (ohon).
oqname: XCHG                    ; имя ФУБ - вывод DE портит
        INX  H
        PUSH H
        CALL oclr
        LXI  H,treal1
        CALL oputs
        POP  H
        CALL onmput
        LXI  H,treal
        CALL oputs
        LDA  oattr
        CALL oatput
        LXI  H,trepl
        CALL oputs
        CALL SC_SHOW
        CALL oynp
        PUSH PSW
        CALL oclr
        CALL ohred
        POP  PSW
        RET
; Имя из 11 знаков (HL) - «ИМЯ.ТИП» без пробелов и признаков.
onmput: LXI  D,oqbuf
        MVI  B,8
        CALL onm1
        MOV  A,M
        ANI  7Fh
        CPI  ' '
        JZ   onm0
        MVI  A,'.'
        STAX D
        INX  D
onm0:   MVI  B,3
        CALL onm1
        XRA  A
        STAX D
        LXI  H,oqbuf
        JMP  oputs
onm1:   MOV  A,M
        ANI  7Fh
        INX  H
        CPI  ' '
        JZ   onm2
        STAX D
        INX  D
onm2:   DCR  B
        JNZ  onm1
        RET
; Признаки A (разряд 0 - защищен, 1 - системный): « (защищен, системный)».
oatput: ANI  3
        RZ
        DCR  A
        LXI  H,tatr1
        JZ   oputs
        DCR  A
        LXI  H,tatr2
        JZ   oputs
        LXI  H,tatr3
        JMP  oputs
ohon:   .db  0
; Шапка хода - снова после вопроса или сообщения (ohon - она есть).
ohred:  LDA  ohon
        ORA  A
        RZ
        LHLD ohfn
        PCHL
ohfn:   .dw  0
oqbuf:  .ds  14
treal1: .db  ' Файл ',0
treal:  .db  ' уже есть',0
trepl:  .db  '. Заменить? (Y/N) ',0
tatr1:  .db  ' (защищен)',0
tatr2:  .db  ' (системный)',0
tatr3:  .db  ' (защищен, системный)',0


; Указатель мыши - за мышью после каждого вызова БДОС (MPSW в ядре), пока
; идёт операция; на время ожидания клавиши - нет (заставка снимает экран).
ompoff: MVI  A,3Ah
        JMP  omp1
ompon:  MVI  A,0CDh
omp1:   STA  MPSW
        RET
oynp:   CALL ompoff             ; вопросы - только посреди операции
        CALL oyn
        PUSH PSW
        CALL ompon
        POP  PSW
        RET
ogetk:  LDA  MPSW
        PUSH PSW
        CALL ompoff
        CALL GETKEY
        MOV  B,A
        POP  PSW
        STA  MPSW
        MOV  A,B
        RET

