; RAM test pro Tesla Ondra SPO 186
; Z80 @ 2 MHz, 64 kB DRAM, beh z ROM
; Asembler: SjASMPlus

; ============================================================
; Hardwarove konstanty
; ============================================================

PORT3   EQU 03H
PORT10  EQU 0AH

CTRL_ROM EQU 00H        ; VEN=0, MP0=0, MP1=0 (ROM dole)
CTRL_RAM EQU 02H        ; VEN=0, MP0=0, MP1=1 (RAM dole)

; Port10 klidovy stav: bit2=1 (mark/TX), bit3=1 (/STB neaktivni)
PORT10_IDLE EQU 0CH     ; 0000_1100

; ============================================================
; Parametry
; ============================================================

STACK_BLOCK_START EQU 0FF00H
STACK_BLOCK_SIZE  EQU 256
STACK_BLOCK_END   EQU STACK_BLOCK_START + STACK_BLOCK_SIZE - 1

RELOC_DST  EQU 08000H
HIGH_START EQU 04000H
HIGH_END   EQU 0FEFFH
LOW_START  EQU 00000H
LOW_END    EQU 03FFFH

; ============================================================
; Casovaci konstanty (2 MHz, VEN=0, 9600 Bd 8N2)
; Perioda = 208 T. DELAYA n: 16*n+2 T.
; Nb=9 → 146 T + rezije ~62 T = ~207 T (-0.5 %). Kalibrovat v JOndre.
; Nstop: >= 416 T (2 bity). 16*26+2 = 418 T.
; ============================================================

Nb    EQU 9
Nstop EQU 26

; ============================================================
; Makra
; ============================================================

    MACRO DELAYA n
        ld   a,n
.dla:   dec  a
        jr   nz,.dla
    ENDM

; TX_BYTE: posle bajt v A (LSB prvni, 8N2, mark=bit2=1).
; Nici: A, C, L. Zachovava: B, D, E, H, IX, IY. Nesaha do RAM.
    MACRO TX_BYTE
        ld   l,a
        ld   c,08H
        ld   a,PORT10_IDLE & ~04H   ; start bit: bit2=0 (space)
        out  (PORT10),a
        rlc  l
        rlc  l                      ; LSB dat na pozici bit2
        nop
        nop                         ; vyrovnani startu se smyckou
.txb:
        DELAYA Nb
        ld   a,l
        and  04H
        or   PORT10_IDLE & ~04H
        out  (PORT10),a
        rrc  l
        dec  c
        jr   nz,.txb
        DELAYA Nb                   ; dobehnuti posledniho datoveho bitu
        rrc  l
        rrc  l
        ld   a,PORT10_IDLE          ; stop + klid: bit2=1 (mark)
        out  (PORT10),a
        DELAYA Nstop
    ENDM

; ============================================================
; Reset vektor
; ============================================================

        ORG  0000H

reset:
        di
        ld   a,CTRL_ROM
        out  (PORT3),a
        ld   a,PORT10_IDLE
        out  (PORT10),a

; ============================================================
; Faze 0 — test STACK_BLOCK (FF00-FFFF), ciste v registrech
;
; Pozn.: blok zasobniku projde pouze touto redukovanouu sadou
; (P1 checkerboard + kratky March C-). Plny retest pameti,
; na ktere "stojime", neni mozny.
;
; Chyba: "E0 STACKBLOCK AAAA EE GG\r\n" + HALT
; OK:    nastavi SP=0000H (prvni push → FF/FFFE uvnitr bloku)
; ============================================================

phase0:
        ; --- P1a: checkerboard 55H/AAH dle parity adresy ---
        ld   hl,STACK_BLOCK_START
        ld   b,0            ; 0 → 256 iteraci s DJNZ
p0_cb1_w:
        ld   a,l
        and  01H
        ld   a,055H
        jr   z,p0_cb1_we
        ld   a,0AAH
p0_cb1_we:
        ld   (hl),a
        inc  hl
        djnz p0_cb1_w

        ld   hl,STACK_BLOCK_START
        ld   b,0
p0_cb1_v:
        ld   a,l
        and  01H
        ld   c,055H
        jr   z,p0_cb1_ve
        ld   c,0AAH
p0_cb1_ve:
        ld   a,(hl)
        cp   c
        jp   nz,p0_fail
        inc  hl
        djnz p0_cb1_v

        ; --- P1b: checkerboard AAH/55H (invers) ---
        ld   hl,STACK_BLOCK_START
        ld   b,0
p0_cb2_w:
        ld   a,l
        and  01H
        ld   a,0AAH
        jr   z,p0_cb2_we
        ld   a,055H
p0_cb2_we:
        ld   (hl),a
        inc  hl
        djnz p0_cb2_w

        ld   hl,STACK_BLOCK_START
        ld   b,0
p0_cb2_v:
        ld   a,l
        and  01H
        ld   c,0AAH
        jr   z,p0_cb2_ve
        ld   c,055H
p0_cb2_ve:
        ld   a,(hl)
        cp   c
        jp   nz,p0_fail
        inc  hl
        djnz p0_cb2_v

        ; --- Kратky March C- (6 prvku, vzorce: 0=00H, 1=FFH) ---

        ; E1: (w0) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,0
p0_m1:  ld   (hl),000H
        inc  hl
        djnz p0_m1

        ; E2: (r0,w1) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,0
p0_m2:  ld   a,(hl)
        or   a              ; cp 00H, nechova A
        ld   c,000H
        jp   nz,p0_fail
        ld   (hl),0FFH
        inc  hl
        djnz p0_m2

        ; E3: (r1,w0) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,0
p0_m3:  ld   a,(hl)
        cp   0FFH
        ld   c,0FFH
        jp   nz,p0_fail
        ld   (hl),000H
        inc  hl
        djnz p0_m3

        ; E4: (r0,w1) sestupne
        ld   hl,STACK_BLOCK_END
        ld   b,0
p0_m4:  ld   a,(hl)
        or   a
        ld   c,000H
        jp   nz,p0_fail
        ld   (hl),0FFH
        dec  hl
        djnz p0_m4

        ; E5: (r1,w0) sestupne
        ld   hl,STACK_BLOCK_END
        ld   b,0
p0_m5:  ld   a,(hl)
        cp   0FFH
        ld   c,0FFH
        jp   nz,p0_fail
        ld   (hl),000H
        dec  hl
        djnz p0_m5

        ; E6: (r0) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,0
p0_m6:  ld   a,(hl)
        or   a
        ld   c,000H
        jp   nz,p0_fail
        inc  hl
        djnz p0_m6

        ; === Faze 0 OK: nastav zasobnik ===
        ld   sp,0000H       ; push → FFFF/FFFE, uvnitr overeneho bloku
        jp   phase1

; ============================================================
; Faze 0: chybovy handler — BEZZASOBNIKOVY
;
; Vstup: HL=adresa chyby, C=ocekavana hodnota, A=ziskana hodnota
;
; Alternativni registrova sada chrání data pres vsechna TX volani
; (TX_BYTE nici pouze hlavni A, C, L — alternativni sada je nedotcena).
;
; Rutiny SENDSTR_SF a SENDHEX8_SF navracejí pres IX.
; SENDBYTE_SF navraci pres IY.
; ============================================================

p0_fail:
        ld   b,a            ; B = got
        exx                 ; HL'=addr, B'=got, C'=exp; hlavni sada volna

        ld   de,MSG_P0ERR
        ld   ix,p0f_ahi
        jp   SENDSTR_SF

p0f_ahi:
        exx
        ld   a,h            ; H' = addr high (TX neznici alternativni H')
        exx
        ld   ix,p0f_alo
        jp   SENDHEX8_SF

p0f_alo:
        exx
        ld   a,l            ; L' = addr low (TX neznici alternativni L')
        exx
        ld   ix,p0f_sp1
        jp   SENDHEX8_SF

p0f_sp1:
        ld   a,' '
        ld   iy,p0f_exp
        jp   SENDBYTE_SF

p0f_exp:
        exx
        ld   a,c            ; C' = expected
        exx
        ld   ix,p0f_sp2
        jp   SENDHEX8_SF

p0f_sp2:
        ld   a,' '
        ld   iy,p0f_got
        jp   SENDBYTE_SF

p0f_got:
        exx
        ld   a,b            ; B' = got
        exx
        ld   ix,p0f_crlf
        jp   SENDHEX8_SF

p0f_crlf:
        ld   de,MSG_CRLF
        ld   ix,p0f_halt
        jp   SENDSTR_SF

p0f_halt:
        halt

; ============================================================
; Seriove rutiny — BEZZASOBNIKOVE (faze 0 + faze 1+)
; ============================================================

; SENDBYTE_SF: posle bajt v A. Navrat pres IY.
SENDBYTE_SF:
        TX_BYTE
        jp   (iy)

; SENDSTR_SF: posle retezec ukonceny 00H na (DE). Navrat pres IX.
; DE = za nulovym terminatorem po dokonceni.
SENDSTR_SF:
        ld   iy,.back
.next:  ld   a,(de)
        or   a
        jr   z,.done
        inc  de
        jp   SENDBYTE_SF
.back:  jr   .next
.done:  jp   (ix)

; SENDHEX8_SF: posle bajt v A jako 2 ASCII hex znaky. Navrat pres IX.
; Nici: A, C, L, B. Zachovava: D, E, H, IX.
SENDHEX8_SF:
        ld   b,a            ; uloz bajt; TX zachovava B
        rrca
        rrca
        rrca
        rrca
        and  0FH
        add  a,'0'
        cp   '9'+1
        jr   c,.h1
        add  a,7            ; A-F
.h1:    ld   iy,.lo
        jp   SENDBYTE_SF
.lo:    ld   a,b
        and  0FH
        add  a,'0'
        cp   '9'+1
        jr   c,.l1
        add  a,7
.l1:    TX_BYTE             ; posledni znak: inline TX, pak navrat pres IX
        jp   (ix)

; ============================================================
; Seriove rutiny — ZASOBNIKOVE (faze 1+)
; ============================================================

SENDBYTE:
        push hl
        push bc
        TX_BYTE
        pop  bc
        pop  hl
        ret

SENDSTR:
        push de
        push af
.next:  ld   a,(de)
        or   a
        jr   z,.done
        inc  de
        call SENDBYTE
        jr   .next
.done:  pop  af
        pop  de
        ret

SENDHEX8:
        push bc
        push af
        ld   b,a
        rrca
        rrca
        rrca
        rrca
        and  0FH
        add  a,'0'
        cp   '9'+1
        jr   c,.h1
        add  a,7
.h1:    call SENDBYTE
        ld   a,b
        and  0FH
        add  a,'0'
        cp   '9'+1
        jr   c,.l1
        add  a,7
.l1:    call SENDBYTE
        pop  af
        pop  bc
        ret

SENDHEX16:
        push af
        ld   a,h
        call SENDHEX8
        ld   a,l
        call SENDHEX8
        pop  af
        ret

SENDCRLF:
        push de
        push ix
        ld   de,MSG_CRLF
        call SENDSTR
        pop  ix
        pop  de
        ret

; ============================================================
; Faze 1 — test HIGH_START..HIGH_END (4000H-FEFFH), se zasobnikem
;
; Promenne v bloku zasobniku (FF00H+, bezpecne — zasobnik roste
; od FFFF dolu a neprotece pres tyto adresy):
;   ERR_TOTAL  FF00H  2 B: celkovy pocet chyb vsech pruchodu
;   ERR_PASS   FF02H  2 B: chyby aktualniho pruchodu
;   ERR_SHOWN  FF04H  1 B: pocet vypsanych radku (limit 16)
; ============================================================

ERR_TOTAL EQU 0FF00H
ERR_PASS  EQU 0FF02H
ERR_SHOWN EQU 0FF04H

phase1:
        xor  a
        ld   (ERR_TOTAL),a
        ld   (ERR_TOTAL+1),a

        ld   de,MSG_P1
        call SENDSTR
        call P1_TEST

        ld   de,MSG_P2
        call SENDSTR
        call P2_TEST

        ld   de,MSG_P3
        call SENDSTR
        call P3_TEST

    IFDEF MARCH_B
        ld   de,MSG_P4
        call SENDSTR
        call P4_TEST
    ENDIF

    IFDEF MOVINV
        ld   de,MSG_P5
        call SENDSTR
        call P5_TEST
    ENDIF

        jp   phase2

; ============================================================
; Pomocne rutiny pruchodu
; ============================================================

PASS_INIT:
        xor  a
        ld   (ERR_PASS),a
        ld   (ERR_PASS+1),a
        ld   (ERR_SHOWN),a
        ret

PASS_DONE:
        push de
        push hl
        ld   de,MSG_ERRORS
        call SENDSTR
        ld   hl,(ERR_PASS)
        call SENDHEX16
        call SENDCRLF
        pop  hl
        pop  de
        ret

; SEND_ERR_LINE: HL=adresa chyby, D=ocekavana, E=ziskana
; Inkrementuje ERR_TOTAL a ERR_PASS. Tiskne pokud ERR_SHOWN < 16.
; Po navratu: HL=adresa chyby zachovana, DE zachovano.
SEND_ERR_LINE:
        push hl
        push de

        ld   hl,(ERR_TOTAL)
        inc  hl
        ld   (ERR_TOTAL),hl

        ld   hl,(ERR_PASS)
        inc  hl
        ld   (ERR_PASS),hl

        ld   a,(ERR_SHOWN)
        cp   16
        jr   nc,.skip

        inc  a
        ld   (ERR_SHOWN),a

        pop  de
        pop  hl
        push de
        push hl
        ld   de,MSG_ERR
        call SENDSTR
        pop  hl
        call SENDHEX16
        ld   a,' '
        call SENDBYTE
        pop  de
        ld   a,d
        call SENDHEX8
        ld   a,' '
        call SENDBYTE
        ld   a,e
        call SENDHEX8
        call SENDCRLF
        ret

.skip:  pop  de
        pop  hl
        ret

; ============================================================
; P1: Checkerboard — 55/AA dle parity adresy + invers
; ============================================================

P1_TEST:
        call PASS_INIT

        ld   hl,HIGH_START
.w1:    ld   a,l
        and  01H
        ld   a,055H
        jr   z,.e1
        ld   a,0AAH
.e1:    ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.w1

        ld   hl,HIGH_START
.v1:    ld   a,l
        and  01H
        ld   c,055H
        jr   z,.e2
        ld   c,0AAH
.e2:    ld   a,(hl)
        cp   c
        jr   z,.ok1
        ld   d,c
        ld   e,a
        call SEND_ERR_LINE
.ok1:   inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.v1

        ld   hl,HIGH_START
.w2:    ld   a,l
        and  01H
        ld   a,0AAH
        jr   z,.e3
        ld   a,055H
.e3:    ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.w2

        ld   hl,HIGH_START
.v2:    ld   a,l
        and  01H
        ld   c,0AAH
        jr   z,.e4
        ld   c,055H
.e4:    ld   a,(hl)
        cp   c
        jr   z,.ok2
        ld   d,c
        ld   e,a
        call SEND_ERR_LINE
.ok2:   inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.v2

        call PASS_DONE
        ret

; ============================================================
; P2: Adresova jednoznacnost — val = H XOR L
; Nejdrive cely zapis, pak cely verify (aby byl alias odhalitelny).
; ============================================================

P2_TEST:
        call PASS_INIT

        ld   hl,HIGH_START
.write: ld   a,h
        xor  l
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.write

        ld   hl,HIGH_START
.verify:
        ld   a,h
        xor  l
        ld   d,a
        ld   a,(hl)
        cp   d
        jr   z,.ok
        ld   e,a
        call SEND_ERR_LINE
.ok:    inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.verify

        call PASS_DONE
        ret

; ============================================================
; P3: March C- (6 prvku, 0=00H, 1=FFH)
; Vzestupne: pokracuj dokud H < FFH (HL < FF00H = za koncem)
; Sestupne:  pokracuj dokud H >= HIGH_START>>8 (40H)
; ============================================================

P3_TEST:
        call PASS_INIT

        ; E1: asc(w0)
        ld   hl,HIGH_START
.m1:    ld   (hl),000H
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.m1

        ; E2: asc(r0,w1)
        ld   hl,HIGH_START
.m2:    ld   a,(hl)
        or   a
        jr   z,.m2ok
        ld   d,000H
        ld   e,a
        call SEND_ERR_LINE
.m2ok:  ld   (hl),0FFH
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.m2

        ; E3: asc(r1,w0)
        ld   hl,HIGH_START
.m3:    ld   a,(hl)
        cp   0FFH
        jr   z,.m3ok
        ld   d,0FFH
        ld   e,a
        call SEND_ERR_LINE
.m3ok:  ld   (hl),000H
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.m3

        ; E4: desc(r0,w1)
        ld   hl,HIGH_END
.m4:    ld   a,(hl)
        or   a
        jr   z,.m4ok
        ld   d,000H
        ld   e,a
        call SEND_ERR_LINE
.m4ok:  ld   (hl),0FFH
        dec  hl
        ld   a,h
        cp   HIGH_START>>8
        jr   nc,.m4

        ; E5: desc(r1,w0)
        ld   hl,HIGH_END
.m5:    ld   a,(hl)
        cp   0FFH
        jr   z,.m5ok
        ld   d,0FFH
        ld   e,a
        call SEND_ERR_LINE
.m5ok:  ld   (hl),000H
        dec  hl
        ld   a,h
        cp   HIGH_START>>8
        jr   nc,.m5

        ; E6: asc(r0)
        ld   hl,HIGH_START
.m6:    ld   a,(hl)
        or   a
        jr   z,.m6ok
        ld   d,000H
        ld   e,a
        call SEND_ERR_LINE
.m6ok:  inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.m6

        call PASS_DONE
        ret

    IFDEF MARCH_B
; ============================================================
; P4: March B (volitelne -DMARCH_B)
; ============================================================

P4_TEST:
        call PASS_INIT

        ld   hl,HIGH_START          ; E1: asc(w0)
.m1:    ld   (hl),000H
        inc  hl \ ld a,h \ cp 0FFH \ jr c,.m1

        ld   hl,HIGH_START          ; E2: asc(r0,w1,r1,w0,r0,w1)
.m2:    ld   a,(hl)
        or   a
        jr   z,.r0a
        ld   d,000H
        ld   e,a
        call SEND_ERR_LINE
.r0a:   ld   (hl),0FFH
        ld   a,(hl)
        cp   0FFH
        jr   z,.r1a
        ld   d,0FFH
        ld   e,a
        call SEND_ERR_LINE
.r1a:   ld   (hl),000H
        ld   a,(hl)
        or   a
        jr   z,.r0b
        ld   d,000H
        ld   e,a
        call SEND_ERR_LINE
.r0b:   ld   (hl),0FFH
        inc  hl \ ld a,h \ cp 0FFH \ jr c,.m2

        ld   hl,HIGH_START          ; E3: asc(r1,w0,w1)
.m3:    ld   a,(hl)
        cp   0FFH
        jr   z,.r1b
        ld   d,0FFH
        ld   e,a
        call SEND_ERR_LINE
.r1b:   ld   (hl),000H \ ld (hl),0FFH
        inc  hl \ ld a,h \ cp 0FFH \ jr c,.m3

        ld   hl,HIGH_END            ; E4: desc(r1,w0,w1,w0)
.m4:    ld   a,(hl)
        cp   0FFH
        jr   z,.r1c
        ld   d,0FFH
        ld   e,a
        call SEND_ERR_LINE
.r1c:   ld   (hl),000H \ ld (hl),0FFH \ ld (hl),000H
        dec  hl \ ld a,h \ cp HIGH_START>>8 \ jr nc,.m4

        ld   hl,HIGH_END            ; E5: desc(r0,w1,w0)
.m5:    ld   a,(hl)
        or   a
        jr   z,.r0c
        ld   d,000H
        ld   e,a
        call SEND_ERR_LINE
.r0c:   ld   (hl),0FFH \ ld (hl),000H
        dec  hl \ ld a,h \ cp HIGH_START>>8 \ jr nc,.m5

        call PASS_DONE
        ret
    ENDIF

    IFDEF MOVINV
; ============================================================
; P5: Moving inversions (volitelne -DMOVINV)
; Pro kazde P in {00H,FFH,55H,AAH}: fill(P); asc(rP,w!P); desc(r!P,wP)
; C = aktualni pozadi P (SEND_ERR_LINE zachovava BC)
; ============================================================

P5_TEST:
        call PASS_INIT

        ld   b,4
        ld   hl,P5_BKGND

.bg:    push bc
        push hl
        ld   c,(hl)

        ld   hl,HIGH_START          ; fill P
.fill:  ld   (hl),c
        inc  hl \ ld a,h \ cp 0FFH \ jr c,.fill

        ld   hl,HIGH_START          ; asc(rP, w!P)
.fwd:   ld   a,(hl)
        cp   c
        jr   z,.fwdok
        ld   d,c
        ld   e,a
        call SEND_ERR_LINE
.fwdok: ld   a,c \ cpl \ ld (hl),a
        inc  hl \ ld a,h \ cp 0FFH \ jr c,.fwd

        ld   hl,HIGH_END            ; desc(r!P, wP)
.bwd:   ld   a,c \ cpl \ ld d,a    ; D = !P = expected
        ld   a,(hl)
        cp   d
        jr   z,.bwdok
        ld   e,a
        call SEND_ERR_LINE
.bwdok: ld   (hl),c
        dec  hl \ ld a,h \ cp HIGH_START>>8 \ jr nc,.bwd

        pop  hl \ inc hl
        pop  bc
        djnz .bg

        call PASS_DONE
        ret

P5_BKGND: DB 000H, 0FFH, 055H, 0AAH
    ENDIF

; ============================================================
; Faze 2 — relokace do horni RAM, test dolni RAM (0000H-3FFFH)
;
; Relokacni blok je self-contained (vlastni TX rutiny + retezce).
; Po JP RELOC_DST se spusti z 8000H; OUT (3),02H odpoji ROM.
; Zasobnik (FF00-FFFF) a kod (8000H+) jsou v overene horni RAM.
; LOW_COUNT = LOW_END - LOW_START + 1 = 4000H = 16384 iteraci.
; ============================================================

phase2:
        ld   hl,RELOC_SRC
        ld   de,RELOC_DST
        ld   bc,RELOC_END - RELOC_SRC
        ldir
        jp   RELOC_DST

RELOC_SRC:
        DISP RELOC_DST

p2_start:
        ld   a,CTRL_RAM
        out  (PORT3),a

        ld   de,p2_MSG_P1
        call p2_SENDSTR
        call p2_P1_TEST

        ld   de,p2_MSG_P2
        call p2_SENDSTR
        call p2_P2_TEST

        ld   de,p2_MSG_P3
        call p2_SENDSTR
        call p2_P3_TEST

    IFDEF MARCH_B
        ld   de,p2_MSG_P4
        call p2_SENDSTR
        call p2_P4_TEST
    ENDIF

    IFDEF MOVINV
        ld   de,p2_MSG_P5
        call p2_SENDSTR
        call p2_P5_TEST
    ENDIF

        ld   de,p2_MSG_DONE
        call p2_SENDSTR
        ld   hl,(ERR_TOTAL)
        call p2_SENDHEX16
        call p2_SENDCRLF
        halt

; --- P1 (low 0000-3FFF) ---

p2_P1_TEST:
        call p2_PASS_INIT

        ld   hl,LOW_START
        ld   bc,04000H
.w1:    ld   a,l
        and  01H
        ld   a,055H
        jr   z,.e1
        ld   a,0AAH
.e1:    ld   (hl),a
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.w1

        ld   hl,LOW_START
        ld   bc,04000H
.v1:    ld   a,l
        and  01H
        ld   c,055H
        jr   z,.e2
        ld   c,0AAH
.e2:    ld   a,(hl)
        cp   c
        jr   z,.ok1
        ld   d,c
        ld   e,a
        call p2_SEND_ERR_LINE
.ok1:   inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.v1

        ld   hl,LOW_START
        ld   bc,04000H
.w2:    ld   a,l
        and  01H
        ld   a,0AAH
        jr   z,.e3
        ld   a,055H
.e3:    ld   (hl),a
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.w2

        ld   hl,LOW_START
        ld   bc,04000H
.v2:    ld   a,l
        and  01H
        ld   c,0AAH
        jr   z,.e4
        ld   c,055H
.e4:    ld   a,(hl)
        cp   c
        jr   z,.ok2
        ld   d,c
        ld   e,a
        call p2_SEND_ERR_LINE
.ok2:   inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.v2

        call p2_PASS_DONE
        ret

; --- P2 (low) ---

p2_P2_TEST:
        call p2_PASS_INIT

        ld   hl,LOW_START
        ld   bc,04000H
.write: ld   a,h
        xor  l
        ld   (hl),a
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.write

        ld   hl,LOW_START
        ld   bc,04000H
.verify:
        ld   a,h
        xor  l
        ld   d,a
        ld   a,(hl)
        cp   d
        jr   z,.ok
        ld   e,a
        call p2_SEND_ERR_LINE
.ok:    inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.verify

        call p2_PASS_DONE
        ret

; --- P3 March C- (low) ---

p2_P3_TEST:
        call p2_PASS_INIT

        ld   hl,LOW_START           ; E1: asc(w0)
        ld   bc,04000H
.m1:    ld   (hl),000H
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m1

        ld   hl,LOW_START           ; E2: asc(r0,w1)
        ld   bc,04000H
.m2:    ld   a,(hl)
        or   a
        jr   z,.m2ok
        ld   d,000H
        ld   e,a
        call p2_SEND_ERR_LINE
.m2ok:  ld   (hl),0FFH
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m2

        ld   hl,LOW_START           ; E3: asc(r1,w0)
        ld   bc,04000H
.m3:    ld   a,(hl)
        cp   0FFH
        jr   z,.m3ok
        ld   d,0FFH
        ld   e,a
        call p2_SEND_ERR_LINE
.m3ok:  ld   (hl),000H
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m3

        ld   hl,LOW_END             ; E4: desc(r0,w1)
        ld   bc,04000H
.m4:    ld   a,(hl)
        or   a
        jr   z,.m4ok
        ld   d,000H
        ld   e,a
        call p2_SEND_ERR_LINE
.m4ok:  ld   (hl),0FFH
        dec  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m4

        ld   hl,LOW_END             ; E5: desc(r1,w0)
        ld   bc,04000H
.m5:    ld   a,(hl)
        cp   0FFH
        jr   z,.m5ok
        ld   d,0FFH
        ld   e,a
        call p2_SEND_ERR_LINE
.m5ok:  ld   (hl),000H
        dec  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m5

        ld   hl,LOW_START           ; E6: asc(r0)
        ld   bc,04000H
.m6:    ld   a,(hl)
        or   a
        jr   z,.m6ok
        ld   d,000H
        ld   e,a
        call p2_SEND_ERR_LINE
.m6ok:  inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m6

        call p2_PASS_DONE
        ret

    IFDEF MARCH_B
; --- P4 March B (low, volitelne) ---

p2_P4_TEST:
        call p2_PASS_INIT

        ld   hl,LOW_START           ; E1: asc(w0)
        ld   bc,04000H
.m1:    ld   (hl),000H
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m1

        ld   hl,LOW_START           ; E2: asc(r0,w1,r1,w0,r0,w1)
        ld   bc,04000H
.m2:    ld   a,(hl)
        or   a
        jr   z,.r0a
        ld   d,000H
        ld   e,a
        call p2_SEND_ERR_LINE
.r0a:   ld   (hl),0FFH
        ld   a,(hl)
        cp   0FFH
        jr   z,.r1a
        ld   d,0FFH
        ld   e,a
        call p2_SEND_ERR_LINE
.r1a:   ld   (hl),000H
        ld   a,(hl)
        or   a
        jr   z,.r0b
        ld   d,000H
        ld   e,a
        call p2_SEND_ERR_LINE
.r0b:   ld   (hl),0FFH
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m2

        ld   hl,LOW_START           ; E3: asc(r1,w0,w1)
        ld   bc,04000H
.m3:    ld   a,(hl)
        cp   0FFH
        jr   z,.r1b
        ld   d,0FFH
        ld   e,a
        call p2_SEND_ERR_LINE
.r1b:   ld   (hl),000H
        ld   (hl),0FFH
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m3

        ld   hl,LOW_END             ; E4: desc(r1,w0,w1,w0)
        ld   bc,04000H
.m4:    ld   a,(hl)
        cp   0FFH
        jr   z,.r1c
        ld   d,0FFH
        ld   e,a
        call p2_SEND_ERR_LINE
.r1c:   ld   (hl),000H
        ld   (hl),0FFH
        ld   (hl),000H
        dec  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m4

        ld   hl,LOW_END             ; E5: desc(r0,w1,w0)
        ld   bc,04000H
.m5:    ld   a,(hl)
        or   a
        jr   z,.r0c
        ld   d,000H
        ld   e,a
        call p2_SEND_ERR_LINE
.r0c:   ld   (hl),0FFH
        ld   (hl),000H
        dec  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m5

        call p2_PASS_DONE
        ret
    ENDIF

    IFDEF MOVINV
; --- P5 Moving inversions (low, volitelne) ---

p2_P5_TEST:
        call p2_PASS_INIT

        ld   b,4
        ld   hl,p2_P5_BKGND

.bg:    push bc
        push hl
        ld   c,(hl)

        ld   hl,LOW_START           ; fill P
        ld   bc,04000H
.fill:  ld   (hl),c
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.fill

        ld   hl,LOW_START           ; asc(rP, w!P)
        ld   bc,04000H
.fwd:   ld   a,(hl)
        cp   c
        jr   z,.fwdok
        ld   d,c
        ld   e,a
        call p2_SEND_ERR_LINE
.fwdok: ld   a,c
        cpl
        ld   (hl),a
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.fwd

        ld   hl,LOW_END             ; desc(r!P, wP)
        ld   bc,04000H
.bwd:   ld   a,c
        cpl
        ld   d,a
        ld   a,(hl)
        cp   d
        jr   z,.bwdok
        ld   e,a
        call p2_SEND_ERR_LINE
.bwdok: ld   (hl),c
        dec  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.bwd

        pop  hl
        inc  hl
        pop  bc
        djnz .bg

        call p2_PASS_DONE
        ret

p2_P5_BKGND: DB 000H, 0FFH, 055H, 0AAH
    ENDIF

; --- Pomocne rutiny (self-contained) ---

p2_PASS_INIT:
        xor  a
        ld   (ERR_PASS),a
        ld   (ERR_PASS+1),a
        ld   (ERR_SHOWN),a
        ret

p2_PASS_DONE:
        push de
        push hl
        ld   de,p2_MSG_ERRORS
        call p2_SENDSTR
        ld   hl,(ERR_PASS)
        call p2_SENDHEX16
        call p2_SENDCRLF
        pop  hl
        pop  de
        ret

p2_SEND_ERR_LINE:
        push hl
        push de

        ld   hl,(ERR_TOTAL)
        inc  hl
        ld   (ERR_TOTAL),hl

        ld   hl,(ERR_PASS)
        inc  hl
        ld   (ERR_PASS),hl

        ld   a,(ERR_SHOWN)
        cp   16
        jr   nc,.skip

        inc  a
        ld   (ERR_SHOWN),a

        pop  de
        pop  hl
        push de
        push hl
        ld   de,p2_MSG_ERR
        call p2_SENDSTR
        pop  hl
        call p2_SENDHEX16
        ld   a,' '
        call p2_SENDBYTE
        pop  de
        ld   a,d
        call p2_SENDHEX8
        ld   a,' '
        call p2_SENDBYTE
        ld   a,e
        call p2_SENDHEX8
        call p2_SENDCRLF
        ret

.skip:  pop  de
        pop  hl
        ret

p2_SENDBYTE:
        push hl
        push bc
        TX_BYTE
        pop  bc
        pop  hl
        ret

p2_SENDSTR:
        push de
        push af
.next:  ld   a,(de)
        or   a
        jr   z,.done
        inc  de
        call p2_SENDBYTE
        jr   .next
.done:  pop  af
        pop  de
        ret

p2_SENDHEX8:
        push bc
        push af
        ld   b,a
        rrca
        rrca
        rrca
        rrca
        and  0FH
        add  a,'0'
        cp   '9'+1
        jr   c,.h1
        add  a,7
.h1:    call p2_SENDBYTE
        ld   a,b
        and  0FH
        add  a,'0'
        cp   '9'+1
        jr   c,.l1
        add  a,7
.l1:    call p2_SENDBYTE
        pop  af
        pop  bc
        ret

p2_SENDHEX16:
        push af
        ld   a,h
        call p2_SENDHEX8
        ld   a,l
        call p2_SENDHEX8
        pop  af
        ret

p2_SENDCRLF:
        push de
        ld   de,p2_MSG_CRLF
        call p2_SENDSTR
        pop  de
        ret

; --- Retezce (v reloc bloku na 8000H+) ---

p2_MSG_CRLF:    DB 13,10,0
p2_MSG_ERR:     DB "E ",0
p2_MSG_ERRORS:  DB "errors=",0
p2_MSG_DONE:    DB "DONE errors_total=",0
p2_MSG_P1:      DB "P1 Checkerboard 0000-3FFF",13,10,0
p2_MSG_P2:      DB "P2 Adresa 0000-3FFF",13,10,0
p2_MSG_P3:      DB "P3 March-C 0000-3FFF",13,10,0
    IFDEF MARCH_B
p2_MSG_P4:      DB "P4 March-B 0000-3FFF",13,10,0
    ENDIF
    IFDEF MOVINV
p2_MSG_P5:      DB "P5 MovInv 0000-3FFF",13,10,0
    ENDIF

        ENT
RELOC_END:

; ============================================================
; Zpravy
; ============================================================

MSG_P0ERR:  DB "E0 STACKBLOCK ",0
MSG_CRLF:   DB 13,10,0
MSG_ERR:    DB "E ",0
MSG_ERRORS: DB "errors=",0
MSG_P1:     DB "P1 Checkerboard 4000-FEFF",13,10,0
MSG_P2:     DB "P2 Adresa 4000-FEFF",13,10,0
MSG_P3:     DB "P3 March-C 4000-FEFF",13,10,0
    IFDEF MARCH_B
MSG_P4:     DB "P4 March-B 4000-FEFF",13,10,0
    ENDIF
    IFDEF MOVINV
MSG_P5:     DB "P5 MovInv 4000-FEFF",13,10,0
    ENDIF
