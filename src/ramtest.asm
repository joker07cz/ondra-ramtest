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

; Port10 klidovy stav: bit2=1 (mark/TX), bit3=1 (/STB neaktivni), LED off=1
PORT10_IDLE EQU 0FH     ; 0000_1111  (bit0=green off, bit1=yellow off)

; Blikaci diagnostika (blink_diag): bity 7-5 = ton, ostatni z PORT10_IDLE
BLINK_GOOD  EQU 0EEH    ; ton 7 (111) + zelena LED (bit0=0): spravny bit
BLINK_BAD   EQU 06DH    ; ton 3 (011) + zluta LED (bit1=0): spatny bit

; ============================================================
; Parametry
; ============================================================

STACK_BLOCK_START EQU 0FFC0H
STACK_BLOCK_SIZE  EQU 64
STACK_BLOCK_END   EQU STACK_BLOCK_START + STACK_BLOCK_SIZE - 1

RELOC_DST  EQU 0C000H
HIGH_START EQU 04000H
HIGH_END   EQU 0FFBFH   ; horni hranice faze 1 (FFC0-FFFF = zasobnikovy blok, mimo testovany rozsah)
LOW_START  EQU 00000H
LOW_END    EQU 0BFFFH

; ============================================================
; Casovaci konstanty (2 MHz, VEN=0, 9600 Bd 8N2)
; Perioda bitu = 1/9600 s = 104 us = 208 T pri 2 MHz.
; DELAYA n: smycka "ld a,n / dec a / jr nz" = 16n+2 T.
; Nb=9 → 16*9+2 = 146 T; rezije smycky TX ~62 T → celkem ~208 T.
; Nstop >= 2 bity stop = 416 T; 16*26+2 = 418 T (2 stop bity + klid).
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

; TX_BYTE: posle bajt v A seriove (LSB prvni, 8N2, mark=bit2 PORT10=1).
; Nici: A, C, L. Zachovava: B, D, E, H, IX, IY. Nesaha do RAM.
;
; Postup: ulozi bajt do L, pak 2x RLC posune bit0 (LSB) na bit2 (TX pin).
; Smycka 8x: DELAYA Nb (casovani), vymaskuje bit2 z L, odeslani, RRC L (dalsi bit).
; Po smycce 2x RRC kompenzuje casovani posledniho bitu (nahrazuje chybejici DELAYA).
    MACRO TX_BYTE
        ld   l,a
        ld   c,08H                  ; pocitadlo 8 datovych bitu
        ld   a,PORT10_IDLE & ~04H   ; start bit: bit2=0 (space)
        out  (PORT10),a
        rlc  l
        rlc  l                      ; bit0 (LSB) → bit2 (poloha TX pinu)
        nop
        nop                         ; vyrovnani casovani start bitu se smyckou
.txb:
        DELAYA Nb
        ld   a,l
        and  04H                    ; izoluj bit2 = aktualni datovy bit
        or   PORT10_IDLE & ~04H     ; ostatni bity z klidoveho stavu
        out  (PORT10),a
        rrc  l                      ; posun na dalsi bit
        dec  c
        jr   nz,.txb
        DELAYA Nb                   ; dobehnuti posledniho datoveho bitu
        rrc  l
        rrc  l                      ; 2x RRC = jemna kompenzace casovani stop bitu
        ld   a,PORT10_IDLE          ; stop + klid: bit2=1 (mark)
        out  (PORT10),a
        DELAYA Nstop
    ENDM

; TX_BYTE_BLINK: jako TX_BYTE, ale bit1 kopiruje vysílany bit (zluté LED blikají).
; Pouzívat ve fazich 1+2 (kde je zasobnik). Viz TX_BYTE pro popis casovani.
    MACRO TX_BYTE_BLINK
        ld   l,a
        ld   c,08H
        ld   a,PORT10_IDLE & ~06H   ; start bit: TX=space(bit2=0), yellow=on(bit1=0)
        out  (PORT10),a
        rlc  l
        rlc  l
        nop
        nop
.txb:
        DELAYA Nb
        ld   a,l
        and  04H                    ; izoluj TX bit (bit2)
        ld   b,a                    ; uloz
        rrca                        ; TX bit na bit1
        or   b                      ; bit1 a bit2 oba = TX bit
        or   PORT10_IDLE & ~06H     ; ostatni bity z klidoveho stavu
        out  (PORT10),a
        rrc  l
        dec  c
        jr   nz,.txb
        DELAYA Nb
        rrc  l
        rrc  l
        ld   a,PORT10_IDLE          ; stop: yellow=off, TX=mark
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
        jp   phase0

        DEFS 0066H-$,0  ; vyplneni do NMI vektoru

; NMI vektor — restart celeho testu.
; XOR A (=CTRL_ROM=0) + OUT PORT3 je bezpecne i v ROM rezimu (idempotentni).
; V RAM rezimu (faze 2) obnovi ROM a pak skoci na reset.
        ORG  0066H
nmi:    xor  a
        out  (PORT3),a
        jp   0000H

; ============================================================
; Faze 0 — test STACK_BLOCK (FFC0H-FFFFH), ciste v registrech
;
; Cely kod bezi pouze v registrech — zadny PUSH, POP, CALL ani RET.
; Pouziva se redukova sada (checkerboard + March C-); plny retest
; pameti, na ktere "stojime", neni mozny.
;
; Chyba: "E0 STACKBLOCK AAAA EE GG\r\n" + HALT
; OK:    nastavi SP=0000H (prvni push → FFFF/FFFE, uvnitr bloku)
; ============================================================

phase0:
        ld   de,MSG_BANNER
        ld   ix,phase0_p0hdr
        jp   SENDSTR_SF
phase0_p0hdr:
        ld   de,MSG_P0
        ld   ix,phase0_tests
        jp   SENDSTR_SF

phase0_tests:
        ; --- P1a: checkerboard 55H/AAH dle parity adresy ---
        ld   hl,STACK_BLOCK_START
        ld   b,STACK_BLOCK_SIZE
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
        ld   b,STACK_BLOCK_SIZE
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
        ld   b,STACK_BLOCK_SIZE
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
        ld   b,STACK_BLOCK_SIZE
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

        ; --- Kratky March C- (6 prvku, vzorce: 0=00H, 1=FFH) ---

        ; E1: (w0) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,STACK_BLOCK_SIZE
p0_m1:  ld   (hl),000H
        inc  hl
        djnz p0_m1

        ; E2: (r0,w1) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,STACK_BLOCK_SIZE
p0_m2:  ld   a,(hl)
        or   a              ; or a ≡ cp 00H (1 bajt misto 2, vysledek stejny)
        ld   c,000H         ; C = ocekavana hodnota pro p0_fail
        jp   nz,p0_fail
        ld   (hl),0FFH
        inc  hl
        djnz p0_m2

        ; E3: (r1,w0) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,STACK_BLOCK_SIZE
p0_m3:  ld   a,(hl)
        cp   0FFH
        ld   c,0FFH
        jp   nz,p0_fail
        ld   (hl),000H
        inc  hl
        djnz p0_m3

        ; E4: (r0,w1) sestupne
        ld   hl,STACK_BLOCK_END
        ld   b,STACK_BLOCK_SIZE
p0_m4:  ld   a,(hl)
        or   a
        ld   c,000H
        jp   nz,p0_fail
        ld   (hl),0FFH
        dec  hl
        djnz p0_m4

        ; E5: (r1,w0) sestupne
        ld   hl,STACK_BLOCK_END
        ld   b,STACK_BLOCK_SIZE
p0_m5:  ld   a,(hl)
        cp   0FFH
        ld   c,0FFH
        jp   nz,p0_fail
        ld   (hl),000H
        dec  hl
        djnz p0_m5

        ; E6: (r0) vzestupne
        ld   hl,STACK_BLOCK_START
        ld   b,STACK_BLOCK_SIZE
p0_m6:  ld   a,(hl)
        or   a
        ld   c,000H
        jp   nz,p0_fail
        inc  hl
        djnz p0_m6

        ; === Faze 0 OK: nastav zasobnik ===
        ld   de,MSG_P0_OK
        ld   ix,phase0_ok
        jp   SENDSTR_SF
phase0_ok:
        ld   sp,0000H       ; push → FFFF/FFFE, uvnitr overeneho bloku
        jp   phase1

; ============================================================
; Faze 0: chybovy handler — BEZZASOBNIKOVY
;
; Vstup: HL=adresa chyby, C=ocekavana hodnota, A=ziskana hodnota
;
; Problem: TX_BYTE nici A, C, L — ale prave tyto registry drzime
; data (adresu, expected, got). Reseni: EXX pred kazdym TX volanim
; presune HL/BC do alternativni sady (HL', BC'), kde TX_BYTE nesaha.
; Po TX znovu EXX → zpatky do hlavni sady pro dalsi cteni.
;
; "Volaci konvence" bezzasobnikovych rutin:
;   SENDSTR_SF, SENDHEX8_SF: navrat pres JP(IX)  → IX = adresa pokracovani
;   SENDBYTE_SF:              navrat pres JP(IY)  → IY = adresa pokracovani
; ============================================================

p0_fail:
        ld   b,a            ; uloz got do B, pak EXX: HL'=addr, B'=got, C'=exp
        exx                 ; alternativni sada drzi data; hlavni sada volna pro TX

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
        ld   ix,p0f_halting
        jp   SENDSTR_SF

p0f_halting:
        ld   de,MSG_HALT
        ld   ix,p0f_halt
        jp   SENDSTR_SF

p0f_halt:
        exx
        ld   a,b                    ; B' = prijata hodnota
        xor  c                      ; XOR C' (ocekavana) = chybne bity (1=chybny bit)
        jp   blink_diag

; ============================================================
; Blikaci/pipaci diagnostika chybnych bitu.
;
; Vstup: A = bad_bits (bit n = 1 znamena chybny DRAM cip n).
; Nikdy nevrati. Smycka: 8 bitu od LSB po MSB, pak 2 s pauza, dokola.
;   Spravny bit (0): ton 7 + zelena LED, 0,3 s
;   Spatny  bit (1): ton 1 + zluta LED,  0,3 s
;   Mezera mezi bity: 0,5 s ticho
;   Pauza mezi cykly: 2 s ticho
; Pouziva D (rotujici bad_bits), E (pocitadlo), H (pauza), BC+A (delay).
; ============================================================

blink_diag:
        ld   d,a                    ; D = bad_bits (po 8x RRCA = original)
blink_diag_outer:
        ld   e,8                    ; E = pocitadlo bitu
blink_diag_bit:
        ld   a,d
        rrca                        ; bit0 → carry, A = rotovana kopie
        ld   d,a                    ; uloz rotovany D pro dalsi iteraci
        jr   c,blink_diag_bad
        ld   a,BLINK_GOOD           ; spravny bit: ton 7 + zelena
        jr   blink_diag_beep
blink_diag_bad:
        ld   a,BLINK_BAD            ; spatny bit: ton 1 + zluta
blink_diag_beep:
        out  (PORT10),a
        ld   bc,23077               ; ~0,3 s @ 2 MHz (26 T/iter)
blink_diag_d3:
        dec  bc
        ld   a,b
        or   c
        jr   nz,blink_diag_d3
        ld   a,PORT10_IDLE
        out  (PORT10),a
        ld   bc,38462               ; ~0,5 s mezera
blink_diag_d5:
        dec  bc
        ld   a,b
        or   c
        jr   nz,blink_diag_d5
        dec  e
        jr   nz,blink_diag_bit
        ; 2 s pauza (4 x ~0,5 s)
        ld   h,4
blink_diag_d2:
        ld   bc,38462
blink_diag_d2i:
        dec  bc
        ld   a,b
        or   c
        jr   nz,blink_diag_d2i
        dec  h
        jr   nz,blink_diag_d2
        jr   blink_diag_outer

; ============================================================
; Seriove rutiny — BEZZASOBNIKOVE (faze 0)
;
; Pouzivaji "continuation-passing" styl: volajici ulozi adresu
; pokracovani do IX/IY a skoci (JP), rutina po dokonceni skoci
; zpet (JP(IX) nebo JP(IY)). Zadny PUSH/POP/RET.
; ============================================================

; SENDBYTE_SF: posle bajt v A. Navrat pres IY (JP (IY)).
SENDBYTE_SF:
        TX_BYTE
        jp   (iy)

; SENDSTR_SF: posle retezec ukonceny 00H na adrese v DE. Navrat pres IX.
; Vnitrne pouziva IY jako "navrat ze SENDBYTE_SF zpet do smycky".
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
; Posledni znak odesila inline TX_BYTE (misto volani), cimz setri IY.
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
; Standardni CALL/RET konvence. SP uz je nastaven a blok overen.
; ============================================================

SENDBYTE:
        push hl
        push bc
        TX_BYTE_BLINK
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
; Faze 1 — test 4000H-FFBFH (HIGH_START..HIGH_END), se zasobnikem
;
; Vzestupne smycky testují az do FFBFH (ne jen FEFFH): po obvyklem
; "cp H,FFH; jr c" nasleduje "cp L,C0H; jr c" — to propusti adresy
; FF00H-FFBFH (H=FFH, L<C0H) a zastavi az na FFC0H (zasobnikovy blok).
;
; Promenne na dne zasobnikoveho bloku (FFC0H-FFC5H, mimo testovany rozsah):
;   ERR_TOTAL  FFC0H  2 B: celkovy pocet chyb vsech pruchodu (faze 1+2)
;   ERR_PASS   FFC2H  2 B: chyby aktualniho pruchodu
;   ERR_SHOWN  FFC4H  1 B: pocet vypsanych chybovych radku (max 16/pruchod)
;   ERR_BITS   FFC5H  1 B: bitmapa chybnych bitu (OR vsech D XOR E pri chybe)
;
; Zasobnik roste od FFFFH dolu; max hloubka 26 B → nejnizsi SP = FFE6H,
; coz je stale nad FFC6H (zasobnik nikdy neprepise ERR promenne).
; ============================================================

ERR_TOTAL EQU STACK_BLOCK_START       ; FFC0H — 2 B, celkovy pocet chyb
ERR_PASS  EQU STACK_BLOCK_START + 2   ; FFC2H — 2 B, chyby aktualniho pruchodu
ERR_SHOWN EQU STACK_BLOCK_START + 4   ; FFC4H — 1 B, pocet vypsanych radku (max 16)
ERR_BITS  EQU STACK_BLOCK_START + 5   ; FFC5H — 1 B, bitmapa chybnych bitu (OR vsech XOR)

phase1:
        xor  a
        ld   (ERR_TOTAL),a
        ld   (ERR_TOTAL+1),a
        ld   (ERR_BITS),a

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

; SEND_ERR_LINE: HL=adresa chyby, D=ocekavana, E=ziskana.
; Inkrementuje ERR_TOTAL a ERR_PASS. Tiskne radek pokud ERR_SHOWN < 16.
; Akumuluje D XOR E do ERR_BITS (bitmapa chybnych bitu).
; Po navratu: HL a DE zachovany.
;
; Proc double push/pop: na vstupu push hl/push de ulozime originaly.
; Pak pouzivame HL pro cteni ERR promennych (HL se ztrati). Kdyz ma
; tisknout, pop de/pop hl obnovi originaly, pak push de/push hl je
; ulozi znovu (pro zachovani pri navratu) a HL/DE jsou zase platne
; pro SENDHEX16 a tisk.
SEND_ERR_LINE:
        push hl
        push de
        ld   a,d
        xor  e
        ld   c,a
        ld   a,(ERR_BITS)
        or   c
        ld   (ERR_BITS),a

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

        pop  de                     ; obnov originalni DE a HL (ztracene pri cteni ERR)
        pop  hl
        push de                     ; znovu uloz pro zachovani pri navratu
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.v2

        call PASS_DONE
        ret

; ============================================================
; P2: Adresova jednoznacnost — val = H XOR L
; Kazde dve adresy lisici se v jedinem bitu maji zarucene ruznou
; hodnotu (XOR z nich je nenulovy). Alias (dve adresy → jedna bunka)
; se proto projeви jako chyba pri verify.
; Nejdrive cely zapis, pak cely verify — bez toho by alias nevysel.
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.verify

        call PASS_DONE
        ret

; ============================================================
; P3: March C- (6 prvku, 0=00H, 1=FFH)
; Rozsah: HIGH_START (4000H) az HIGH_END (FFBFH).
; Terminace vzestupnych smycek: cp H,FFH; jr c propusti 40xx-FExx;
; nasledne cp L,C0H; jr c propusti FF00H-FFBFh; FFC0H zastavi.
; Terminace sestupnych smycek: po DEC HL je H >= HIGH_START>>8 (40H)
; pokud jsme stale v rozsahu → jr nc pokracuje; H = 3FH = konec.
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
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
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.m1
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.m1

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
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.m2
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.m2

        ld   hl,HIGH_START          ; E3: asc(r1,w0,w1)
.m3:    ld   a,(hl)
        cp   0FFH
        jr   z,.r1b
        ld   d,0FFH
        ld   e,a
        call SEND_ERR_LINE
.r1b:   ld   (hl),000H
        ld   (hl),0FFH
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.m3
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.m3

        ld   hl,HIGH_END            ; E4: desc(r1,w0,w1,w0)
.m4:    ld   a,(hl)
        cp   0FFH
        jr   z,.r1c
        ld   d,0FFH
        ld   e,a
        call SEND_ERR_LINE
.r1c:   ld   (hl),000H
        ld   (hl),0FFH
        ld   (hl),000H
        dec  hl
        ld   a,h
        cp   HIGH_START>>8
        jr   nc,.m4

        ld   hl,HIGH_END            ; E5: desc(r0,w1,w0)
.m5:    ld   a,(hl)
        or   a
        jr   z,.r0c
        ld   d,000H
        ld   e,a
        call SEND_ERR_LINE
.r0c:   ld   (hl),0FFH
        ld   (hl),000H
        dec  hl
        ld   a,h
        cp   HIGH_START>>8
        jr   nc,.m5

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
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.fill
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.fill

        ld   hl,HIGH_START          ; asc(rP, w!P)
.fwd:   ld   a,(hl)
        cp   c
        jr   z,.fwdok
        ld   d,c
        ld   e,a
        call SEND_ERR_LINE
.fwdok: ld   a,c
        cpl
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.fwd
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.fwd

        ld   hl,HIGH_END            ; desc(r!P, wP)
.bwd:   ld   a,c
        cpl
        ld   d,a                    ; D = !P = expected
        ld   a,(hl)
        cp   d
        jr   z,.bwdok
        ld   e,a
        call SEND_ERR_LINE
.bwdok: ld   (hl),c
        dec  hl
        ld   a,h
        cp   HIGH_START>>8
        jr   nc,.bwd

        pop  hl
        inc  hl
        pop  bc
        djnz .bg

        call PASS_DONE
        ret

P5_BKGND: DB 000H, 0FFH, 055H, 0AAH
    ENDIF

; ============================================================
; Faze 2 — relokace do horni RAM, test dolni RAM (0000H-3FFFH)
;
; Problem: dolni RAM (0000H-3FFFH) nelze testovat, kdyz z ni bezime
; (ROM je na 0000H-3FFFH pri MP1=0). Postup:
;   1. LDIR zkopiruje relokacni blok (RELOC_SRC) do C000H (RELOC_DST)
;      v jiz overene horni RAM.
;   2. JP RELOC_DST — skocime do kopie kodu.
;   3. p2_start hned provede OUT (PORT3),CTRL_RAM: MP1=1, ROM zmizi,
;      dolni RAM se objevi. Od tohoto okamziku bezime jen z RAM.
;
; DISP/ENT je SjASMPlus direktiva: DISP RELOC_DST rici assembleru,
; ze vsechny adresy v bloku se maji pocitat jako by kod byl na C000H
; (tj. JP, LD HL,lbl atd. pouziji relokovanou adresu), ale fyzicky
; se kod zapise od RELOC_SRC. ENT ukonci DISP blok.
;
; Relokacni blok je self-contained: vlastni verze vsech TX rutin
; a retezcu (predpona p2_) — po odpojeni ROM nelze sahat do 0-3FFFH.
; Zasobnik (FFC0H-FFFFH) a kod (8000H+) jsou v overene horni RAM.
; Smycky faze 2 pouzivaji 16-bit citac BC=4000H misto H-porovnani
; (dolni RAM zacina na 0000H, kde H-trick nefunguje).
; ============================================================

phase2:
        ld   hl,RELOC_SRC           ; zdroj: relokacni blok v ROM
        ld   de,RELOC_DST           ; cil: C000H v overene horni RAM
        ld   bc,RELOC_END - RELOC_SRC
        ldir                        ; zkopiruj blok
        jp   RELOC_DST              ; skoc do kopie; od ted bezime z 8000H

RELOC_SRC:
        DISP RELOC_DST

p2_start:
        ld   a,CTRL_RAM
        out  (PORT3),a              ; MP1=1: ROM odpojena, dolni RAM aktivni

        call p2_install_nmi         ; NMI handler do 0066H (test ho prepise, obnovi se v PASS_DONE)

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
        ld   de,p2_MSG_HALT
        call p2_SENDSTR
        ; HL = ERR_TOTAL (zachovano od ld hl,(ERR_TOTAL) vyse)
        ; zelena = vzdy on (bit0=0), zluta = on jen pri chybe (bit1=0)
        ld   a,h
        or   l
        ld   a,0CH              ; zelena=on, zluta=on (chyba)
        jr   nz,p2_halt
        or   02H                ; bez chyby: bit1=1 → zluta=off (0x0E)
p2_halt:
        out  (PORT10),a             ; LED stav (kratkodobe — blink_diag hned prebere)
        ld   a,CTRL_ROM
        out  (PORT3),a              ; MP1=0: ROM zpet na 0000H-3FFFH
        ld   a,(ERR_BITS)
        jp   blink_diag             ; ROM rutina; nikdy nevrati

; --- P1 (low 0000-3FFF) ---

p2_P1_TEST:
        call p2_PASS_INIT

        ld   hl,LOW_START
        ld   bc,0C000H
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
        ld   bc,0C000H
.v1:    ld   a,l
        and  01H
        ld   d,055H
        jr   z,.e2
        ld   d,0AAH
.e2:    ld   a,(hl)
        cp   d
        jr   z,.ok1
        ld   e,a
        call p2_SEND_ERR_LINE
.ok1:   inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.v1

        ld   hl,LOW_START
        ld   bc,0C000H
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
        ld   bc,0C000H
.v2:    ld   a,l
        and  01H
        ld   d,0AAH
        jr   z,.e4
        ld   d,055H
.e4:    ld   a,(hl)
        cp   d
        jr   z,.ok2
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
        ld   bc,0C000H
.write: ld   a,h
        xor  l
        ld   (hl),a
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.write

        ld   hl,LOW_START
        ld   bc,0C000H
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
        ld   bc,0C000H
.m1:    ld   (hl),000H
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m1

        ld   hl,LOW_START           ; E2: asc(r0,w1)
        ld   bc,0C000H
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
        ld   bc,0C000H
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
        ld   bc,0C000H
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
        ld   bc,0C000H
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
        ld   bc,0C000H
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
        ld   bc,0C000H
.m1:    ld   (hl),000H
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.m1

        ld   hl,LOW_START           ; E2: asc(r0,w1,r1,w0,r0,w1)
        ld   bc,0C000H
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
        ld   bc,0C000H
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
        ld   bc,0C000H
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
        ld   bc,0C000H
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
        ld   a,(hl)
        ld   d,a                    ; D = vzor pozadi (TX_BYTE zachovava D)

        ld   hl,LOW_START           ; fill P
        ld   bc,0C000H
.fill:  ld   (hl),d
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.fill

        ld   hl,LOW_START           ; asc(rP, w!P)
        ld   bc,0C000H
.fwd:   ld   a,(hl)
        cp   d                      ; porovnej s vzorem D
        jr   z,.fwdok
        ld   e,a                    ; E = nactena; D = ocekavana (vzor)
        call p2_SEND_ERR_LINE       ; zachovava DE → D zustava = vzor
.fwdok: ld   a,d
        cpl
        ld   (hl),a                 ; zapis inverzi vzoru
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.fwd

        ld   hl,LOW_END             ; desc(r!P, wP)
        ld   bc,0C000H
.bwd:   ld   a,d
        cpl
        ld   e,a                    ; E = ocekavana = CPL(vzor)
        ld   a,(hl)                 ; A = nactena
        cp   e
        jr   z,.bwdok
        push de                     ; zachovej D=vzor
        ld   d,e                    ; D = ocekavana = CPL(vzor)
        ld   e,a                    ; E = nactena
        call p2_SEND_ERR_LINE
        pop  de                     ; obnov D=vzor
.bwdok: ld   (hl),d                 ; zapis vzor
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
        call p2_install_nmi         ; obnov NMI handler po pruchodu (test ho prepsala)
        ret

; Nainstaluje NMI handler do RAM na adresu 0066H.
; Handler: XOR A / OUT (PORT3),A / JP 0000H (6 bajtu).
; Po OUT (MP1=0) uz CPU cte bajty z ROM — ale ROM ma na 0066H identicky kod
; (stejny XOR A / OUT / JP 0000H), takze JP 0000H se provede spravne z ROM.
; Predpoklad: ROM handler na 0066H musi byt bajt-po-bajtu stejny jako p2_NMI_CODE.
p2_install_nmi:
        push hl
        push de
        push bc
        ld   hl,p2_NMI_CODE
        ld   de,0066H
        ld   bc,p2_NMI_CODE_END - p2_NMI_CODE
        ldir
        pop  bc
        pop  de
        pop  hl
        ret

p2_NMI_CODE:
        DB   0AFH               ; XOR A  (= CTRL_ROM = 0)
        DB   0D3H, PORT3        ; OUT (PORT3),A
        DB   0C3H, 00H, 00H     ; JP 0000H
p2_NMI_CODE_END:

p2_SEND_ERR_LINE:
        push hl
        push de
        ld   a,d
        xor  e
        ld   c,a
        ld   a,(ERR_BITS)
        or   c
        ld   (ERR_BITS),a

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
        TX_BYTE_BLINK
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
p2_MSG_HALT:    DB "Halting.",13,10,0
p2_MSG_P1:      DB "P1 Checkerboard 0000-BFFF",13,10,0
p2_MSG_P2:      DB "P2 Adresa 0000-BFFF",13,10,0
p2_MSG_P3:      DB "P3 March-C 0000-BFFF",13,10,0
    IFDEF MARCH_B
p2_MSG_P4:      DB "P4 March-B 0000-BFFF",13,10,0
    ENDIF
    IFDEF MOVINV
p2_MSG_P5:      DB "P5 MovInv 0000-BFFF",13,10,0
    ENDIF

        ENT
RELOC_END:

; ============================================================
; Zpravy
; ============================================================

MSG_BANNER: DB "Memory test v 1.0",13,10,0
MSG_P0:     DB "P0 Stack FFC0-FFFF",13,10,0
MSG_P0_OK:  DB "OK",13,10,0
MSG_P0ERR:  DB "E0 STACKBLOCK ",0
MSG_HALT:   DB "Halting.",13,10,0
MSG_CRLF:   DB 13,10,0
MSG_ERR:    DB "E ",0
MSG_ERRORS: DB "errors=",0
MSG_P1:     DB "P1 Checkerboard 4000-FFBF",13,10,0
MSG_P2:     DB "P2 Adresa 4000-FFBF",13,10,0
MSG_P3:     DB "P3 March-C 4000-FFBF",13,10,0
    IFDEF MARCH_B
MSG_P4:     DB "P4 March-B 4000-FFBF",13,10,0
    ENDIF
    IFDEF MOVINV
MSG_P5:     DB "P5 MovInv 4000-FFBF",13,10,0
    ENDIF
