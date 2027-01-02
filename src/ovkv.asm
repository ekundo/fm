; Накладка M_KV: параметры FM на плате ComboLite (запрос KV, 1Bh, канала; карта
; платы, /sd/kv/file.manager). C: может быть «замороженным»: по ВВОД+БЛК плата
; заливает его из образа вместе с FM.SWP, и панели, настройки и история откатывались.
; Платы, карты или запроса нет - всё, как раньше, только в FM.SWP.
;
; state   - запись STREC (128 байт, признак «вернёмся» нулём) и сумма истории (2);
; history - 8 записей HREC (1 КБ);
; menu    - запись MMREC (128 байт): место в меню «2». Есть, только пока его не
;           открыли: место - на один раз.
; Плата главнее FM.SWP: они расходятся, только если C: откатился. После запуска
; программы (признак «вернёмся») FM читает FM.SWP: его он записал только что.

        INCLUDE ../out/core.sym
        ORG  OVLWIN
        JMP  kvload             ; 0 - старт: state с платы - в FM.SWP, потом STLOAD и HLOAD
        JMP  kvsave             ; 1 - после STSAVE: из FM.SWP - на плату
        JMP  kvhist             ; 2 - после первого кадра: место в меню и история с платы
        JMP  kvforg             ; 3 - меню открыли: место на плате забыть

HSIZE   EQU  1024
KSIZE   EQU  130

kvload: CALL kswst              ; ksw = STREC из FM.SWP
        LHLD ksw                ; вернулись после запуска - FM.SWP свежее всех
        LXI  D,'4'*256+'F'
        CALL keq
        JNZ  kl1
        LDA  ksw+2
        ORA  A
        JNZ  kl9
kl1:    CALL kvopn
        JC   kl9
        CALL kgets              ; параметры с платы
        JC   kl8
        CALL kcmp
        JZ   kl3
        LXI  H,kbuf
        LXI  D,STREC
        MVI  B,1
        CALL SWWR
kl3:
kl8:    CALL vcclos
kl9:    CALL STLOAD
        JMP  HLOAD              ; из FM.SWP: дальше M_HDD может писать её в новый (swrds)

; История - после первого кадра: у C: только что из образа она с платы вся, 34
; запроса, на старте это до 1,3 с. Вернулись после программы - FM.SWP свежее.
kvhist: LDA  STRET
        ORA  A
        RNZ
        CALL kvopn
        RC
        CALL kmenu
        CALL kgets
        JC   kh8
        CALL khsum              ; суммы сошлись - та же
        LHLD kbuf+128
        CALL keq
        JZ   kh8
        LXI  H,tkhis
        CALL kopen
        JC   kh8
        LXI  D,HSIZE
        CALL keq
        JNZ  kh8
        LXI  H,WBUF
        LXI  D,HSIZE
        CALL kread
        JC   kh8
        CALL ksum
        LHLD kbuf+128
        CALL keq
        JNZ  kh8                ; другая: записалась не до конца
        LXI  H,WBUF
        LXI  D,HREC
        MVI  B,8
        CALL SWWR
        CALL HLOAD
kh8:    JMP  vcclos

; Место в меню с платы - в FM.SWP. Ключа нет - забыть и то, что в FM.SWP: оно из
; образа C:. Карта не ответила - не трогать.
kmenu:  LXI  H,tkmnu
        CALL kopen
        JC   km1
        LXI  D,128
        CALL keq
        RNZ
        LXI  H,kbuf
        CALL kread
        RC
        JMP  km2
km1:    LDA  hvr
        CPI  13
        RNZ
        XRA  A
        STA  kbuf
km2:    LXI  H,kbuf
        LXI  D,MMREC
        MVI  B,1
        JMP  SWWR

kvforg: CALL kvopn
        RC
        LXI  H,tkmnu
        MVI  A,5                ; DEL
        CALL kname
        JMP  vcclos

kvsave: LDA  SWOK               ; подкачки нет - сохранять нечего
        ORA  A
        RZ
        CALL kvopn
        RC
        XRA  A
        STA  kbuf
        LXI  H,kbuf
        LXI  D,MMREC
        MVI  B,1
        CALL SWRD
        LDA  kbuf
        CPI  'M'
        LXI  H,tkmnu
        LXI  D,128
        LXI  B,kbuf
        CZ   kwrite
        CALL khsum              ; DE - сумма истории
        XCHG
        SHLD ksw+128
        CALL kgets
        JNC  ks1
        LDA  hvr                ; нет ключа - завести; другое (старая прошивка,
        CPI  13                 ; карты нет) - уйти
        JNZ  vcclos
        LXI  H,0
        SHLD kbuf               ; прежнего нет - писать всё
        LHLD ksw+128
        MOV  A,L
        CMA
        MOV  L,A
        SHLD kbuf+128
ks1:    LHLD kbuf+128
        XCHG
        LHLD ksw+128
        CALL keq
        JZ   ks2
        LXI  H,tkhis            ; история - раньше: сумма в state говорит, что она
        LXI  D,HSIZE            ; уже там
        LXI  B,WBUF
        CALL kwrite
        JC   vcclos
        JMP  ks3
ks2:    CALL kswst
        CALL kcmp
        JZ   vcclos             ; ничего не менялось
ks3:    CALL kswst
        XRA  A
        STA  ksw+2
        LXI  H,tksta
        LXI  D,KSIZE
        LXI  B,ksw
        CALL kwrite
        JMP  vcclos

; STREC из FM.SWP - в ksw. Подкачки нет - нули.
kswst:  LXI  H,ksw
        MVI  M,0
        LXI  D,STREC
        MVI  B,1
        JMP  SWRD
; Z - ksw и kbuf совпадают (128 байт, кроме признака «вернёмся»).
kcmp:   XRA  A
        STA  kbuf+2
        LXI  H,ksw
        LXI  D,kbuf
        MVI  B,128
kc1:    MOV  A,B
        CPI  126
        JZ   kc2
        LDAX D
        CMP  M
        RNZ
kc2:    INX  H
        INX  D
        DCR  B
        JNZ  kc1
        RET
; Z - HL = DE.
keq:    MOV  A,H
        CMP  D
        RNZ
        MOV  A,L
        CMP  E
        RET

; История из FM.SWP - в WBUF, её сумма - в DE.
khsum:  LXI  H,WBUF             ; подкачки нет - история пуста
        LXI  B,HSIZE
kh1:    MVI  M,0
        INX  H
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  kh1
        LXI  H,WBUF
        LXI  D,HREC
        MVI  B,8
        CALL SWRD
; Сумма HSIZE байт WBUF - в DE: со сдвигом по кругу, чтобы видеть и перестановку
; команд.
ksum:   LXI  H,0
        LXI  D,WBUF
        LXI  B,HSIZE
ku1:    DAD  H
        JNC  ku2
        INX  H
ku2:    LDAX D
        ADD  L
        MOV  L,A
        MVI  A,0
        ADC  H
        MOV  H,A
        INX  D
        DCX  B
        MOV  A,B
        ORA  C
        JNZ  ku1
        XCHG
        RET

; Канал - в кадры. CY - платы нет или она молчит (LSR 00h: ESP не отвечает).
kvopn:  CALL vcprb
        STC
        RNZ
        IN   VPLSR
        ANI  20h
        STC
        RZ
        CALL vcopen
        ORA  A
        RET

; state с платы - в kbuf. CY - нет (hvr - статус) или не наш.
kgets:  LXI  H,tksta
        CALL kopen
        RC
        LXI  D,KSIZE
        CALL keq
        JNZ  kg1
        LXI  H,kbuf
        CALL kread
        RC
        LHLD kbuf
        LXI  D,'4'*256+'F'
        CALL keq
        RZ
kg1:    MVI  A,13               ; другой версии - как нет: перезаписать
        STA  hvr
        STC
        RET

; OPEN ключ HL: длина - в HL. CY - нет.
kopen:  XRA  A
        CALL kname
        RC
        LHLD hvr+1
        ORA  A
        RET
; Запрос KV: действие A, ключ HL (до 0).
kname:  LXI  D,hvq
        STAX D
        MVI  B,1
kn1:    INX  D
        MOV  A,M
        ORA  A
        JZ   kreq
        STAX D
        INX  H
        INR  B
        JMP  kn1
kreq:   MVI  A,0FFh
        STA  hvr                ; нет ответа - не прежний статус
        MVI  A,1Bh
        JMP  hvreq

; DE байт открытого - по HL. CY - не вышло.
kread:  SHLD kptr
        XCHG
        SHLD kcnt
        LXI  H,0
        SHLD koff
kr1:    LHLD koff
        SHLD hvq+1
        MVI  A,1
        STA  hvq
        MVI  B,3
        CALL kreq
        RC
        LDA  hvrl
        DCR  A
        STC
        RZ                      ; кончилось раньше
        MOV  C,A
        LXI  D,hvr+1
        LHLD kcnt
        XCHG                    ; DE - осталось, HL - ответ
        MOV  A,D
        ORA  A
        JNZ  kr2
        MOV  A,E
        CMP  C
        RC                      ; больше, чем просили
kr2:    XCHG
        PUSH D
        MOV  A,L
        SUB  C
        MOV  L,A
        MOV  A,H
        SBI  0
        MOV  H,A
        SHLD kcnt
        LHLD koff
        MVI  B,0
        DAD  B
        SHLD koff
        POP  D
        LHLD kptr
kr3:    LDAX D
        MOV  M,A
        INX  H
        INX  D
        DCR  C
        JNZ  kr3
        SHLD kptr
        LHLD kcnt
        MOV  A,H
        ORA  L
        JNZ  kr1
        RET

; DE байт с BC - значением ключа HL. CY - не вышло: на плате прежнее.
kwrite: XCHG
        SHLD kcnt
        SHLD klen
        MOV  H,B
        MOV  L,C
        SHLD kptr
        XCHG
        MVI  A,2                ; NEW
        CALL kname
        RC
        LXI  H,0
        SHLD ksm
kw1:    LHLD kcnt
        MOV  A,H
        ORA  L
        JZ   kw5
        MVI  C,31
        MOV  A,H
        ORA  A
        JNZ  kw2
        MOV  A,L
        CMP  C
        JNC  kw2
        MOV  C,A
kw2:    MOV  A,L
        SUB  C
        MOV  L,A
        MOV  A,H
        SBI  0
        MOV  H,A
        SHLD kcnt
        MOV  A,C
        STA  kn
        LXI  D,hvq
        MVI  A,3                ; DATA
        STAX D
        LHLD kptr
kw3:    INX  D
        MOV  A,M
        STAX D
        INX  H
        PUSH H
        LHLD ksm
        ADD  L
        MOV  L,A
        MVI  A,0
        ADC  H
        MOV  H,A
        SHLD ksm
        POP  H
        DCR  C
        JNZ  kw3
        SHLD kptr
        LDA  kn
        INR  A
        MOV  B,A
        CALL kreq
        RC
        JMP  kw1
kw5:    MVI  A,4                ; SAVE
        STA  hvq
        LHLD klen
        SHLD hvq+1
        LHLD ksm
        SHLD hvq+3
        MVI  B,5
        JMP  kreq

tksta:  .db  'file.manager/state',0
tkhis:  .db  'file.manager/history',0
tkmnu:  .db  'file.manager/menu',0
kptr:   .dw  0
kcnt:   .dw  0
klen:   .dw  0
koff:   .dw  0
ksm:    .dw  0
kn:     .db  0
        INCLUDE vchan.inc
; Буферы - в окне за концом накладки, в FM.OVL их нет.
kbuf    EQU  $
ksw     EQU  kbuf+KSIZE

        END
