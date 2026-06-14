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
; Faze 1 — TODO (test HIGH_START..HIGH_END)
; ============================================================

phase1:
        halt

; ============================================================
; Zpravy
; ============================================================

MSG_P0ERR:  DB "E0 STACKBLOCK ",0
MSG_CRLF:   DB 13,10,0
