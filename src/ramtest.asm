; RAM test pro Tesla Ondra SPO 186
; Z80 @ 2 MHz, 64 kB DRAM, beh z ROM
; Asembler: SjASMPlus
;
; Kompilacni prepinace:
;   --define SERIAL   zapne seriovy vystup (9600 Bd) a podrobny vypis chyb
;                     bez tohoto prepinace: pouze zvukove/LED diagnostika (blink_diag)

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

; Faze 0 testuje nejen zasobnikovy blok (FFC0-FFFF), ale i jeho fyzicke
; sousedy, aby fyzicky checkerboard mel spravny vzor i v okoli. Sousedi
; zasobniku v DRAM matici: col-1 = FBC0-FBFF (-0x400). Souvisly rozsah
; FBC0-FFFF (= 0x440 = 1088 B) pokryje zasobnik i vsechny jeho sousedy.
P0_START EQU 0FBC0H     ; FBC0H .. FFFFH (konec = 0FFFFH)

RELOC_DST  EQU 0C000H
HIGH_START EQU 04000H
HIGH_END   EQU 0FFBFH   ; horni hranice faze 1 (FFC0-FFFF = zasobnikovy blok)
LOW_START  EQU 00000H
LOW_END    EQU 0BFFFH

; ============================================================
; Spolecna makra (vzdy, i bez SERIAL)
; ============================================================

; CHECKER_PATTERN: HL=adresa -> A = 00H/FFH podle fyzicke sachovnice A5^A10.
; A5 = LSB radkove adresy DRAM (bit5 v L), A10 = LSB sloupcove (bit2 v H).
; Fyzicky sousedni bunka (radek+-1 nebo sloupec+-1) ma vzdy opacnou hodnotu.
; Nici jen A a priznaky; HL, BC, DE zachovany — funguje i bezzasobnikove.
    MACRO CHECKER_PATTERN
        ld   a,h
        add  a,a
        add  a,a
        add  a,a            ; bit2(H)=A10 -> bit5
        xor  l              ; bit5 = A10 ^ A5 (ostatni bity smeti)
        and  020H           ; izoluj bit5 -> 000H / 020H
        add  a,0E0H         ; 020H -> preteceni (carry), 000H -> bez carry
        sbc  a,a            ; carry? 0FFH : 000H
    ENDM

; ============================================================
; Casovaci konstanty (2 MHz, VEN=0, 9600 Bd 8N2) — jen pro SERIAL
; Perioda bitu = 1/9600 s = 104 us = 208 T pri 2 MHz.
; DELAYA n: smycka "ld a,n / dec a / jr nz" = 16n+2 T.
; ============================================================

    IFDEF SERIAL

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

; TX_BYTE: posle bajt v A seriove (LSB prvni, 8N2). Nici: A, C, L.
    MACRO TX_BYTE
        ld   l,a
        ld   c,08H                  ; pocitadlo 8 datovych bitu
        ld   a,PORT10_IDLE & ~04H   ; start bit: bit2=0 (space)
        out  (PORT10),a
        rlc  l
        rlc  l                      ; bit0 (LSB) → bit2 (TX pin)
        nop
        nop
.txb:
        DELAYA Nb
        ld   a,l
        and  04H
        nop                         ; +12 T kalibrace: TX_BYTE_BLINK ma tady
        nop                         ; ld b,a/rrca/or b (12 T) navic. Bez toho
        nop                         ; bezi TX_BYTE ~200 T/bit (-3,9%) misto ~211
        or   PORT10_IDLE & ~04H     ; a realny UART (vlastni +-2-3%) se rozsype.
        out  (PORT10),a
        rrc  l
        dec  c
        jr   nz,.txb
        DELAYA Nb
        rrc  l
        rrc  l
        ld   a,PORT10_IDLE
        out  (PORT10),a
        DELAYA Nstop
    ENDM

; TX_BYTE_BLINK: jako TX_BYTE, bit1 kopiruje vysilany bit (zluta LED bliká).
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
        ld   b,a
        rrca                        ; TX bit na bit1
        or   b                      ; bit1 a bit2 oba = TX bit
        or   PORT10_IDLE & ~06H
        out  (PORT10),a
        rrc  l
        dec  c
        jr   nz,.txb
        DELAYA Nb
        rrc  l
        rrc  l
        ld   a,PORT10_IDLE
        out  (PORT10),a
        DELAYA Nstop
    ENDM

    ENDIF   ; SERIAL

; ============================================================
; Reset vektor
; ============================================================

        ORG  0000H

reset:
        di
    IFDEF RETENTION
        ld   iy,0           ; NMI dispatch (0 = restart testu) — viz nmi nize
    ENDIF
        ld   a,PORT10_IDLE
        out  (PORT10),a

        ; Inicializace 8253 (D33=H-citac, D34=V-citac).
        ; D33 cte A8-A15 (= reg A = HOR hodnota), D34 cte A0-A7 rotovane
        ; doleva o 1 bit (proto port = ROR(VER,1)). Kazdy IN spusti zapis.
        ; PORT3 bity 4-5 (SA0/SA1) vybiraji registr 8253.

        ; Ricici slova (SA0=SA1=1 -> ridici registr 8253)
        ld   a,030H
        out  (PORT3),a
        ld   a,014H         ; H-CTR0: SC=00, RW=01(LSB), mod 2 (delka linky)
        in   a,(009H)       ; V-CTR0: 0x12 -> ROR=0x09, mod 1 LSB (linky 0..255)
        ld   a,07AH         ; H-CTR1: SC=01, RW=11(16b), mod 5 (H-sync start)
        in   a,(03DH)       ; V-CTR1: 0x7A -> ROR=0x3D, mod 5 16b (V-sync start)
        ld   a,0B2H         ; H-CTR2: SC=10, RW=11(16b), mod 1 (pocet znaku)
        in   a,(05AH)       ; V-CTR2: 0xB4 -> ROR=0x5A, mod 2 16b (pocet radku)

        ; Hodnoty CTR0 (SA0=SA1=0 -> CTR0)
        xor  a
        out  (PORT3),a
        ld   a,64           ; H-CTR0 = 64 (delka H-linky)
        in   a,(0FFH)       ; V-CTR0 = 255 -> ROR(0xFF,1)=0xFF

        ; CTR1 hodnoty LSB+MSB (SA0=1, SA1=0 -> CTR1)
        ld   a,010H
        out  (PORT3),a
        ld   a,47           ; H-CTR1 LSB = 47 (H-sync start)
        in   a,(008H)       ; V-CTR1 LSB = 16 (272 mod 256) -> ROR=0x08
        xor  a              ; H-CTR1 MSB = 0
        in   a,(080H)       ; V-CTR1 MSB = 1 -> ROR(1)=0x80

        ; CTR2 hodnoty LSB+MSB (SA0=0, SA1=1 -> CTR2)
        ld   a,020H
        out  (PORT3),a
        ld   a,41           ; H-CTR2 LSB = 41 (40 znaku)
        in   a,(01CH)       ; V-CTR2 LSB = 56 (312 mod 256) -> ROR=0x1C
        xor  a              ; H-CTR2 MSB = 0
        in   a,(080H)       ; V-CTR2 MSB = 1 -> ROR(1)=0x80

        ; Obnov PORT3 = CTRL_ROM = 0
        xor  a
        out  (PORT3),a

        ; "Zijeme": sweep vsech 7 tonu (1..7), kazdy ~100 ms, pak ~300 ms ticho.
        ; Cistokrevne registrove (zadny stack/RAM pristup) — bezi pred overenim
        ; zasobnikoveho bloku ve fazi 0. Ton je v bitech 7-5 (0-7), zbytek
        ; PORT10_IDLE (LED zhasnute): hodnota = (ton<<5) | 0FH.
        ld   h,1                    ; H = aktualni ton (1..7)
.tone:  ld   a,h
        add  a,a
        add  a,a
        add  a,a
        add  a,a
        add  a,a                    ; A = ton<<5
        or   0FH                    ; | PORT10_IDLE (LED zhasnute)
        out  (PORT10),a
        ld   bc,7692                ; ~100 ms @ 2 MHz (26 T/iter)
.d1:    dec  bc
        ld   a,b
        or   c
        jr   nz,.d1
        inc  h
        ld   a,h
        cp   8
        jr   c,.tone                ; dokud ton<8, pokracuj (1..7)
        ld   a,PORT10_IDLE          ; ticho
        out  (PORT10),a
        ld   bc,23077               ; ~300 ms ticho
.d2:    dec  bc
        ld   a,b
        or   c
        jr   nz,.d2

        jp   phase0

        DEFS 0066H-$,0  ; vyplneni do NMI vektoru

        ORG  0066H
    IFDEF RETENTION
; NMI vektor — dispatch pres IY: 0 = restart testu, p6_retention = retencni test.
; Nejdriv zhasne LED+zvuk (PORT10), obnovi ROM (MP1=0), pak JP (IY).
nmi:    ld   a,PORT10_IDLE         ; LED off, zvuk off (zustaly by z blink_diag)
        out  (PORT10),a
        xor  a                      ; CTRL_ROM = 0
        out  (PORT3),a
        jp   (iy)
    ELSE
; NMI vektor — restart celeho testu.
nmi:    ld   a,PORT10_IDLE
        out  (PORT10),a
        xor  a
        out  (PORT3),a
        jp   0000H
    ENDIF

; ============================================================
; Faze 0 — test FBC0H-FFFFH (zasobnikovy blok + fyzicti sousede), v registrech
;
; Cely kod bezi pouze v registrech — zadny PUSH, POP, CALL ani RET.
; Pouziva redukovanou sadu: fyzicky checkerboard (A5^A10) + March C-.
; Rozsah FBC0-FFFF (1088 B) zajisti, ze i fyzicti sousede zasobniku maji
; spravny vzor (jinak by checkerboard u okraje bloku coupling neodhalil).
; Smycky pres >256 B: vzestupne pres preteceni HL na 0000H, sestupne pres
; 16bit citac v DE (C zustava pro p0_fail, makro CHECKER_PATTERN nici jen A).
; Chyba: [SERIAL: vypis] → blink_diag
; OK:    nastavi SP=0000H a prejde do faze 1
; ============================================================

phase0:
    IFDEF SERIAL
        ld   de,MSG_BANNER
        ld   ix,phase0_p0hdr
        jp   SENDSTR_SF
phase0_p0hdr:
        ld   de,MSG_P0
        ld   ix,phase0_tests
        jp   SENDSTR_SF
    ENDIF

phase0_tests:
        ; --- Fyzicky checkerboard A5^A10 (00H/FFH) ---
        ld   hl,P0_START
p0_cb1_w:
        CHECKER_PATTERN
        ld   (hl),a
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_cb1_w        ; az HL pretece na 0000H (za FFFFH)

        ld   hl,P0_START
p0_cb1_v:
        CHECKER_PATTERN
        ld   c,a                ; C = ocekavana hodnota
        ld   a,(hl)
        cp   c
        jp   nz,p0_fail
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_cb1_v

        ; --- Invertovany checkerboard ---
        ld   hl,P0_START
p0_cb2_w:
        CHECKER_PATTERN
        cpl
        ld   (hl),a
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_cb2_w

        ld   hl,P0_START
p0_cb2_v:
        CHECKER_PATTERN
        cpl
        ld   c,a
        ld   a,(hl)
        cp   c
        jp   nz,p0_fail
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_cb2_v

        ; --- Kratky March C- (6 prvku, 0=00H, 1=FFH) ---

        ; E1: (w0) vzestupne
        ld   hl,P0_START
p0_m1:  ld   (hl),000H
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_m1

        ; E2: (r0,w1) vzestupne
        ld   hl,P0_START
p0_m2:  ld   a,(hl)
        or   a
        ld   c,000H
        jp   nz,p0_fail
        ld   (hl),0FFH
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_m2

        ; E3: (r1,w0) vzestupne
        ld   hl,P0_START
p0_m3:  ld   a,(hl)
        cp   0FFH
        ld   c,0FFH
        jp   nz,p0_fail
        ld   (hl),000H
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_m3

        ; E4: (r0,w1) sestupne — citac v DE (HL klesa od FFFFH)
        ld   hl,0FFFFH
        ld   de,0FFFFH - P0_START + 1
p0_m4:  ld   a,(hl)
        or   a
        ld   c,000H
        jp   nz,p0_fail
        ld   (hl),0FFH
        dec  hl
        dec  de
        ld   a,d
        or   e
        jr   nz,p0_m4

        ; E5: (r1,w0) sestupne
        ld   hl,0FFFFH
        ld   de,0FFFFH - P0_START + 1
p0_m5:  ld   a,(hl)
        cp   0FFH
        ld   c,0FFH
        jp   nz,p0_fail
        ld   (hl),000H
        dec  hl
        dec  de
        ld   a,d
        or   e
        jr   nz,p0_m5

        ; E6: (r0) vzestupne
        ld   hl,P0_START
p0_m6:  ld   a,(hl)
        or   a
        ld   c,000H
        jp   nz,p0_fail
        inc  hl
        ld   a,h
        or   l
        jr   nz,p0_m6

        ; === Faze 0 OK: nastav zasobnik ===
    IFDEF SERIAL
        ld   de,MSG_P0_OK
        ld   ix,phase0_ok
        jp   SENDSTR_SF
    ENDIF
phase0_ok:
        ld   sp,0000H       ; push → FFFF/FFFE, uvnitr overeneho bloku
        jp   phase1

; ============================================================
; Faze 0: chybovy handler — BEZZASOBNIKOVY
;
; Vstup: HL=adresa chyby, C=ocekavana hodnota, A=ziskana hodnota
;
; Se SERIAL: vypise chybu seriove (EXX schovava data pred TX_BYTE),
;            pak vycita bad_bits z B'^C' a skoci do blink_diag.
; Bez SERIAL: rovnou spocita bad_bits (A XOR C) a skoci do blink_diag.
; ============================================================

p0_fail:
    IFDEF SERIAL
        ld   b,a            ; uloz got do B, pak EXX: HL'=addr, B'=got, C'=exp
        exx

        ld   de,MSG_P0ERR
        ld   ix,p0f_ahi
        jp   SENDSTR_SF

p0f_ahi:
        exx
        ld   a,h
        exx
        ld   ix,p0f_alo
        jp   SENDHEX8_SF

p0f_alo:
        exx
        ld   a,l
        exx
        ld   ix,p0f_sp1
        jp   SENDHEX8_SF

p0f_sp1:
        ld   a,' '
        ld   iy,p0f_exp
        jp   SENDBYTE_SF

p0f_exp:
        exx
        ld   a,c
        exx
        ld   ix,p0f_sp2
        jp   SENDHEX8_SF

p0f_sp2:
        ld   a,' '
        ld   iy,p0f_got
        jp   SENDBYTE_SF

p0f_got:
        exx
        ld   a,b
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
        xor  c                      ; XOR C' (ocekavana) = chybne bity
        jp   blink_diag
    ELSE
        xor  c                      ; A (=got) XOR C (=expected) = chybne bity
        jp   blink_diag
    ENDIF

; ============================================================
; Blikaci/pipaci diagnostika chybnych bitu.
;
; Vstup: A = bad_bits (bit n=1 → vadny DRAM cip n). Nikdy nevrati.
; Smycka: 8 bitu od LSB po MSB, pak 2 s pauza, dokola.
;   Spravny bit (0): ton 7 + zelena LED, 0,3 s
;   Spatny  bit (1): ton 3 + zluta LED,  0,3 s
;   Mezera mezi bity: 0,5 s ticho
;   Pauza mezi cykly: 2 s ticho
; Pouziva D (rotujici bad_bits), E (citac bitu), H (citac pauzy), BC+A (delay).
; ============================================================

blink_diag:
        ld   d,a                    ; D = bad_bits (po 8x RRCA = original)
    IFDEF RETENTION
        xor  a
        ld   ixl,a                  ; P0-P5: IXL=0 -> zadna hlavicka (P6 skace na _outer s k+1)
    ENDIF
blink_diag_outer:
    IFDEF RETENTION
        ; --- hlavicka retencniho sweepu: (IXL)x obe LED naraz = poradove cislo kroku (k+1) ---
        ; Obe LED soucasne = stav, ktery se v datove fazi (green XOR yellow) nikdy neobjevi.
        ld   a,ixl
        or   a
        jr   z,blink_diag_nohdr     ; IXL=0 -> preskoc hlavicku (P0-P5)
        ld   e,a                    ; E = pocet bliknuti (= k+1)
blink_diag_hdr:
        ld   a,P6_BOTH              ; obe LED on + ton 5
        out  (PORT10),a
        ld   bc,19231               ; ~0,25 s (26 T/iter)
blink_diag_h1:
        dec  bc
        ld   a,b
        or   c
        jr   nz,blink_diag_h1
        ld   a,PORT10_IDLE
        out  (PORT10),a
        ld   bc,19231               ; ~0,25 s mezera
blink_diag_h2:
        dec  bc
        ld   a,b
        or   c
        jr   nz,blink_diag_h2
        dec  e
        jr   nz,blink_diag_hdr
        ld   bc,38462               ; ~0,5 s oddelovac pred datovymi bity
blink_diag_h3:
        dec  bc
        ld   a,b
        or   c
        jr   nz,blink_diag_h3
blink_diag_nohdr:
    ENDIF
        ld   e,8                    ; E = pocitadlo bitu
blink_diag_bit:
        ld   a,d
        rrca                        ; bit0 → carry, A = rotovana kopie
        ld   d,a
        jr   c,blink_diag_bad
        ld   a,BLINK_GOOD           ; spravny bit: ton 7 + zelena
        jr   blink_diag_beep
blink_diag_bad:
        ld   a,BLINK_BAD            ; spatny bit: ton 3 + zluta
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
; P6 — Retencni test DRAM (R-starvation). Jen s prepinacem RETENTION.
;
; Spousti se RUCNE pres NMI az PO zobrazeni vysledku P0-P5 (blink_diag).
; Bezi z ROM, VEN=0, BEZZASOBNIKOVE. Zamerne nici RAM, proto nesmi byt
; soucasti retezce P0-P5.
;
; Princip (viz docs/dram_fault_models.md sekce 5): zapis vzor -> "vyhladov"
; refresh registr R po dobu T (drzime R pevne -> regeneruje jen ~6 radku,
; zbytek matice ztraci naboj) -> precti zpet. Bunky, ktere do T ztratily
; obsah, jsou retencne slabe.
;
; Matice 8 cyklu = vzor {00,FF} x starve_val {0,64} x region {4000-FFFF, 0000-3FFF}
; pri JEDNE periode dane krokem k (IXH). Perioda = 2 ms << k; kazdy dalsi NMI po
; vysledcich k++ (clamp na P6_KMAX) -> exponencialni sweep doby hladoveni. Dva
; starve_val pokryji vsech 128 radku (kazdy prubeh hladovi vse krome SV..SV+6).
; Chyby ze vsech cyklu -> IXL -> blink_diag; k+1 hlavickovych bliknuti indikuje krok.
;
; Vnitrni starve smycka (ld r,a) resetuje R kazdych 39 T -> refresh okno zustava 7
; radku i pro dlouhe periody; delka se rizne vnejsim citacem HL=2^k (nested), ne
; prodlouzenim tela (to by okno rozsirilo).
;
; Region 0000-3FFF je pri MP1=0 prekryt ROM, proto pres stub zkopirovany do
; 8000H, ktery prepne MP1=1, provede fill/compare a vrati se do ROM.
; Pozn.: hladoveni bezi z ROM (MP1=0), do 0000-3FFF nikdo nesaha a stub nebezi
; -> starvace 0000-3FFF je cista a uplna (stejne jako 4000-FFFF). compare-stub
; bezi az PO hladoveni, takze probehle hladoveni nijak nezkresluje. NMI behem
; kratkych oken MP1=1 muze spadnout (akceptovany kompromis).
; ============================================================

    IFDEF RETENTION

P6_SV0      EQU 0           ; starve pass 1: R drzi radky 0..6
P6_SV1      EQU 64          ; starve pass 2: R drzi radky 64..70 (kryje slepe misto)
P6_INNER    EQU 103         ; vnitrni citac = ~2 ms baze (39 T/iter @ 2 MHz)
P6_KMAX     EQU 14          ; strop sweepu: perioda 2 ms<<14 = 32,8 s (HL=2^14=16384)
P6_STUB     EQU 08000H      ; kam se kopiruji fill/compare stuby (RAM)
P6_BOTH     EQU 0ACH        ; hlavicka blink_diag: obe LED on + ton 5 (odlisny od 7/3)

; P6_HIGH: jeden cyklus pro region 4000-FFFF (cely z ROM).
; SERIAL: announce radku, po teste re-arm SP a tisk chybnych bitu cyklu (B).
    MACRO P6_HIGH patt, sv
    IFDEF SERIAL
        ld   de,MSG_P6R_HI          ; "P6 4000-FFFF p" (SP plati z predch. re-armu / vstupu)
        call SENDSTR
        ld   a,patt
        call SENDHEX8
        ld   de,MSG_P6_SV           ; " SV"
        call SENDSTR
        ld   a,sv
        call SENDHEX8
        ld   de,MSG_P6_K            ; " k="
        call SENDSTR
        ld   a,ixh                  ; krok sweepu (perioda = 2 ms << k)
        call SENDHEX8
    ENDIF
        ld   hl,HIGH_START          ; fill 4000-FFFF vzorem (vcetne FFC0-FFFF)
        ld   c,patt
.f:     ld   (hl),c
        inc  hl
        ld   a,h
        or   l
        jr   nz,.f                  ; az HL pretece 0000 (za FFFF)
        ld   c,sv                   ; --- starve (nested: HL=2^k vnejsi, DE=103 vnitrni) ---
        ld   a,ixh                  ; A = k
        ld   hl,1                   ; HL = 2^k (vnejsi citac)
        or   a
        jr   z,.o                   ; k=0 -> HL=1
.sh:    add  hl,hl
        dec  a
        jr   nz,.sh
.o:     ld   de,P6_INNER            ; vnitrni = 103 (~2 ms)
.s:     ld   a,c
        ld   r,a
        dec  de
        ld   a,d
        or   e
        jr   nz,.s
        dec  hl                     ; vnejsi--
        ld   a,h
        or   l
        jr   nz,.o
        ld   hl,HIGH_START          ; compare 4000-FFFF
        ld   c,patt
        ld   b,0                    ; B = chybne bity tohoto cyklu
.c:     ld   a,(hl)
        xor  c                      ; chybne bity bajtu (0 = OK)
        or   b
        ld   b,a                    ; B |= chybne bity
        inc  hl
        ld   a,h
        or   l
        jr   nz,.c
        ld   a,ixl                  ; akumuluj cyklus do IXL
        or   b
        ld   ixl,a
    IFDEF SERIAL
        ld   sp,0000H               ; re-arm zasobniku (FFC0-FFFF prepsano fillem)
        ld   de,MSG_P6_BITS         ; " bits="
        call SENDSTR
        ld   a,b
        call SENDHEX8
        call SENDCRLF
    ENDIF
    ENDM

; P6_LOW: jeden cyklus pro region 0000-3FFF (pres stub na 8000H, MP1=1).
; cmpstub vraci chybne bity cyklu v B; SERIAL announce + tisk jako P6_HIGH.
    MACRO P6_LOW patt, sv
    IFDEF SERIAL
        ld   de,MSG_P6R_LO          ; "P6 0000-3FFF p"
        call SENDSTR
        ld   a,patt
        call SENDHEX8
        ld   de,MSG_P6_SV           ; " SV"
        call SENDSTR
        ld   a,sv
        call SENDHEX8
        ld   de,MSG_P6_K            ; " k="
        call SENDSTR
        ld   a,ixh                  ; krok sweepu (perioda = 2 ms << k)
        call SENDHEX8
    ENDIF
        ld   hl,p6_fillstub         ; fill-stub -> 8000H
        ld   de,P6_STUB
        ld   bc,p6_fillstub_end-p6_fillstub
        ldir
        ld   c,patt                 ; C=vzor, DE=navrat do ROM
        ld   de,.r1
        jp   P6_STUB
.r1:    ld   c,sv                   ; --- starve z ROM, MP1=0 (nested: HL=2^k, DE=103) ---
        ld   a,ixh                  ; A = k
        ld   hl,1                   ; HL = 2^k (vnejsi citac)
        or   a
        jr   z,.o                   ; k=0 -> HL=1
.sh:    add  hl,hl
        dec  a
        jr   nz,.sh
.o:     ld   de,P6_INNER            ; vnitrni = 103 (~2 ms)
.s:     ld   a,c
        ld   r,a
        dec  de
        ld   a,d
        or   e
        jr   nz,.s
        dec  hl                     ; vnejsi--
        ld   a,h
        or   l
        jr   nz,.o
        ld   hl,p6_cmpstub          ; compare-stub -> 8000H (cerstve, stary vyhladovel)
        ld   de,P6_STUB
        ld   bc,p6_cmpstub_end-p6_cmpstub
        ldir
        ld   c,patt
        ld   de,.r2
        jp   P6_STUB
.r2:    ld   a,ixl                  ; cmpstub vratil chybne bity cyklu v B -> IXL
        or   b
        ld   ixl,a
    IFDEF SERIAL
        ld   sp,0000H               ; re-arm zasobniku
        ld   de,MSG_P6_BITS         ; " bits="
        call SENDSTR
        ld   a,b
        call SENDHEX8
        call SENDCRLF
    ENDIF
    ENDM

p6_retention:
        ld   iy,p6_retention        ; dalsi NMI (po vysledcich) = dalsi krok sweepu
        xor  a
        ld   ixl,a                  ; IXL = 0 (akumulator chyb); IXH (=krok k) zustava!
        ld   sp,0000H               ; re-arm SP (vrchol RAM): zahodi navratovou adresu,
                                    ;  kterou NMI pushnul — handler konci jp (iy), nikdy
                                    ;  RETN, takze bez tohoto by SP kazdym NMI klesal o 2
    IFDEF SERIAL
        ld   de,MSG_P6_BANNER1      ; "P6 DRAM Retention test with 2^"
        call SENDSTR
        ld   a,ixh                  ; k
        inc  a                      ; n = k+1 (perioda = 2 ms<<k = 2^n ms)
        call SENDDEC                ; desitkove, bez vedouci nuly (n az do 15)
        ld   de,MSG_P6_BANNER2      ; " ms"
        call SENDSTR
    ENDIF

        P6_HIGH 000H, P6_SV0
        P6_HIGH 000H, P6_SV1
        P6_LOW  000H, P6_SV0
        P6_LOW  000H, P6_SV1
        P6_HIGH 0FFH, P6_SV0
        P6_HIGH 0FFH, P6_SV1
        P6_LOW  0FFH, P6_SV0
        P6_LOW  0FFH, P6_SV1

        ; --- vysledek + priprava dalsiho kroku sweepu ---
    IFDEF SERIAL
        ld   sp,0000H               ; re-arm zasobniku pred tiskem
        ld   de,MSG_HALT            ; "Waiting for NMI." — tisknout DRIV, nez se chyby
        call SENDSTR                ; presunou do D (ld de,... by bad_bits v D prepsalo!)
    ENDIF
        ld   a,ixl                  ; A = nasbirane chyby (bitmapa slabych cipu)
        ld   d,a                    ; D = bad_bits pro blink_diag
        ld   a,ixh                  ; A = krok k
        inc  a                      ; A = k+1 = pocet hlavickovych bliknuti
        ld   ixl,a                  ; IXL = header count pro blink_diag
        ld   a,ixh                  ; posun kroku pro dalsi NMI (clamp na KMAX)
        cp   P6_KMAX
        jr   nc,.pclamp             ; k >= KMAX -> nezvysovat (drz na maximu)
        inc  a
        ld   ixh,a
.pclamp:
        jp   blink_diag_outer       ; ROM rutina; D=bad_bits, IXL=k+1; nikdy nevrati

; --- Stuby pro region 0000-3FFF (kopiruji se do 8000H) ---
; Position-independent (jen jr / registrove skoky). Vstup: C=vzor, DE=navrat v ROM.
; fillstub nici A,HL; cmpstub nici A,HL a vraci chybne bity cyklu v B (IXL nechava).
; Oba zachovavaji C,DE,IXH,IY.

p6_fillstub:
        ld   a,CTRL_RAM             ; MP1=1: cele 0000-FFFF = RAM
        out  (PORT3),a
        ld   hl,00000H
.fs:    ld   (hl),c                 ; fill 0000-3FFF vzorem
        inc  hl
        ld   a,h
        cp   040H
        jr   c,.fs
        ld   a,CTRL_ROM             ; MP1=0: ROM zpet na 0000-3FFF
        out  (PORT3),a
        ex   de,hl
        jp   (hl)                   ; navrat do ROM
p6_fillstub_end:

p6_cmpstub:
        ld   a,CTRL_RAM
        out  (PORT3),a
        ld   b,0                    ; B = chybne bity tohoto cyklu (LDIR ho prepsal)
        ld   hl,00000H
.cs:    ld   a,(hl)                 ; compare 0000-3FFF
        xor  c                      ; chybne bity bajtu
        or   b
        ld   b,a                    ; B |= chybne bity
        inc  hl
        ld   a,h
        cp   040H
        jr   c,.cs
        ld   a,CTRL_ROM
        out  (PORT3),a
        ex   de,hl
        jp   (hl)
p6_cmpstub_end:

    ENDIF   ; RETENTION

; ============================================================
; Seriove rutiny — BEZZASOBNIKOVE (faze 0)
;
; Pouzivaji "continuation-passing" styl: volajici ulozi adresu
; pokracovani do IX/IY a skoci (JP), rutina po dokonceni skoci
; zpet (JP(IX) nebo JP(IY)). Zadny PUSH/POP/RET.
; ============================================================

    IFDEF SERIAL

; SENDBYTE_SF: posle bajt v A. Navrat pres IY (JP (IY)).
SENDBYTE_SF:
        TX_BYTE
        jp   (iy)

; SENDSTR_SF: posle retezec ukonceny 00H na adrese v DE. Navrat pres IX.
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
        add  a,7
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

; SENDDEC: posle cislo v A (0-99) desitkove, bez vedouci nuly. Zachovava A.
SENDDEC:
        push bc
        push af
        ld   b,0            ; B = desitky
.tens:  cp   10
        jr   c,.print
        sub  10
        inc  b
        jr   .tens
.print: ld   c,a             ; C = jednotky
        ld   a,b
        or   a
        jr   z,.units        ; desitky=0 -> preskoc vedouci nulu
        add  a,'0'
        call SENDBYTE
.units: ld   a,c
        add  a,'0'
        call SENDBYTE
        pop  af
        pop  bc
        ret

SENDCRLF:
        push de
        ld   de,MSG_CRLF
        call SENDSTR
        pop  de
        ret

    ENDIF   ; SERIAL

; ============================================================
; Faze 1 — test 4000H-FFBFH (HIGH_START..HIGH_END), se zasobnikem
;
; Promenne na dne zasobnikoveho bloku (FFC0H+, mimo testovany rozsah):
;   ERR_BITS  FFC0H  1 B: bitmapa chybnych bitu (OR vsech D XOR E pri chybe)
; IFDEF SERIAL:
;   ERR_TOTAL FFC1H  2 B: celkovy pocet chyb vsech pruchodu (faze 1+2)
;   ERR_PASS  FFC3H  2 B: chyby aktualniho pruchodu
;   ERR_SHOWN FFC5H  1 B: pocet vypsanych chybovych radku (max 16/pruchod)
;
; Zasobnik roste od FFFFH dolu; max hloubka ~26 B → nejnizsi SP cca FFE5H,
; coz je stale nad FFC6H (zasobnik nikdy neprepise ERR promenne).
; ============================================================

ERR_BITS  EQU STACK_BLOCK_START       ; FFC0H — 1 B, bitmapa chybnych bitu

    IFDEF SERIAL
ERR_TOTAL EQU STACK_BLOCK_START + 1   ; FFC1H — 2 B, celkovy pocet chyb
ERR_PASS  EQU STACK_BLOCK_START + 3   ; FFC3H — 2 B, chyby aktualniho pruchodu
ERR_SHOWN EQU STACK_BLOCK_START + 5   ; FFC5H — 1 B, pocet vypsanych radku (max 16)
    ENDIF

phase1:
    IFDEF RETENTION
        ld   iy,0           ; po fazi 0 (kde SERIAL prechodne pouziva IY) zpet na restart
    ENDIF
        xor  a
        ld   (ERR_BITS),a
    IFDEF SERIAL
        ld   (ERR_TOTAL),a
        ld   (ERR_TOTAL+1),a
        ld   de,MSG_P1
        call SENDSTR
    ENDIF
        call P1_TEST

    IFDEF SERIAL
        ld   de,MSG_P2
        call SENDSTR
    ENDIF
        call P2_TEST

    IFDEF SERIAL
        ld   de,MSG_P3
        call SENDSTR
    ENDIF
        call P3_TEST

    IFDEF SERIAL
        ld   de,MSG_P4
        call SENDSTR
    ENDIF
        call P4_TEST

    IFDEF SERIAL
        ld   de,MSG_P5
        call SENDSTR
    ENDIF
        call P5_TEST

        jp   phase2

; ============================================================
; Pomocne rutiny pruchodu
; ============================================================

    IFDEF SERIAL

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

    ELSE

PASS_INIT:
        ret

PASS_DONE:
        ret

    ENDIF   ; SERIAL

; SEND_ERR_LINE: HL=adresa chyby, D=ocekavana, E=ziskana.
; Vzdy akumuluje D XOR E do ERR_BITS.
; Se SERIAL: take inkrementuje ERR_TOTAL/ERR_PASS a tiskne radek (max 16/pruchod).
; Po navratu: HL, DE i BC zachovany (BC nutne: P5 drzi v C vzor pozadi).
SEND_ERR_LINE:
    IFDEF SERIAL
        push bc                     ; C se nici pres ld c,a nize — volajici na nem stavi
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
        pop  bc
        ret

.skip:  pop  de
        pop  hl
        pop  bc
        ret
    ELSE
        push bc
        ld   a,d
        xor  e
        ld   c,a
        ld   a,(ERR_BITS)
        or   c
        ld   (ERR_BITS),a
        pop  bc
        ret
    ENDIF

; ============================================================
; P1: Fyzicky checkerboard (A5^A10) — 00H/FFH dle fyzicke parity + invers
;
; Kazda bunka cela 0 nebo cela 1; fyzicky sousedni bunka (DRAM radek/sloupec
; +-1) ma vzdy opacnou hodnotu. Kazdy z 8 cipu vidi vlastni sachovnici.
; ============================================================

P1_TEST:
        call PASS_INIT

        ; --- prubeh 1: zapis vzoru, overeni ---
        ld   hl,HIGH_START
.w1:    CHECKER_PATTERN
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.w1
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.w1

        ld   hl,HIGH_START
.v1:    CHECKER_PATTERN
        ld   c,a            ; ocekavana hodnota
        ld   a,(hl)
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

        ; --- prubeh 2: invertovany vzor, overeni ---
        ld   hl,HIGH_START
.w2:    CHECKER_PATTERN
        cpl
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.w2
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.w2

        ld   hl,HIGH_START
.v2:    CHECKER_PATTERN
        cpl
        ld   c,a            ; ocekavana hodnota (invertovana)
        ld   a,(hl)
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

; ============================================================
; P4: March B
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

; ============================================================
; P5: Moving inversions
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

        ; --- 5. pruchod: fyzicky checkerboard A5^A10 (moving inversions) ---
        ; Pozadi P = CHECKER_PATTERN(adresa) misto konstanty. V *ok vetvich
        ; se P prepocita z HL (SEND_ERR_LINE zachova HL), aby to bylo korektni
        ; i po chybe. Makro nici jen A; C drzi ocekavanou hodnotu pro chybu.
        ld   hl,HIGH_START          ; fill P
.cfill: CHECKER_PATTERN
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.cfill
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.cfill

        ld   hl,HIGH_START          ; asc(rP, w!P)
.cfwd:  CHECKER_PATTERN
        ld   c,a                    ; C = P = ocekavana
        ld   a,(hl)
        cp   c
        jr   z,.cfwdok
        ld   d,c
        ld   e,a
        call SEND_ERR_LINE
.cfwdok: CHECKER_PATTERN            ; prepocti P (HL zachovano)
        cpl                         ; !P
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0FFH
        jr   c,.cfwd
        ld   a,l
        cp   STACK_BLOCK_START & 0FFH
        jr   c,.cfwd

        ld   hl,HIGH_END            ; desc(r!P, wP)
.cbwd:  CHECKER_PATTERN
        cpl
        ld   c,a                    ; C = !P = ocekavana
        ld   a,(hl)
        cp   c
        jr   z,.cbwdok
        ld   d,c
        ld   e,a
        call SEND_ERR_LINE
.cbwdok: CHECKER_PATTERN            ; prepocti P
        ld   (hl),a                 ; zapis P
        dec  hl
        ld   a,h
        cp   HIGH_START>>8
        jr   nc,.cbwd

        call PASS_DONE
        ret

P5_BKGND: DB 000H, 0FFH, 055H, 0AAH

; ============================================================
; Faze 2 — relokace do horni RAM, test dolni RAM (0000H-BFFFH)
; ============================================================

phase2:
        ; Faze 1 testuje 4000-FFBF — vcetne oblasti C000+, odkud pobezi faze 2,
        ; i zasobnikoveho bloku FFC0+. Kazdy z 8 cipu nese 1 bit pres celych
        ; 64 kB, takze JAKAKOLIV chyba horni RAM ohrozuje beh faze 2:
        ;   - datova vada v kodove oblasti -> zkorumpovany opcode,
        ;   - adresni alias (napr. A14 zaseknuta) -> zapisy faze 2 do 8000-BFFF
        ;     se AZ ZA BEHU trefi do C000+/FFC0+ a prepisou kod/zasobnik.
        ; Staticka kontrola kopie by adresni alias neodhalila (kopie je v okamziku
        ; overeni spravna). Proto: kdyz faze 1 nasla cokoliv (ERR_BITS != 0),
        ; fazi 2 z horni RAM vubec nespoustet a rovnou zobrazit vysledek faze 1.
        ; (Cena: ztrata pokryti 0000-3FFF, ktere testuje jen faze 2 — akceptovano
        ; vymenou za jistotu, ze se nebezi z porouchane RAM.)
        ld   a,(ERR_BITS)
        or   a
        jp   nz,blink_diag          ; A = ERR_BITS = bitmapa vadnych cipu z faze 1

        ld   hl,RELOC_SRC
        ld   de,RELOC_DST
        ld   bc,RELOC_END - RELOC_SRC
        ldir
        jp   RELOC_DST

RELOC_SRC:
        DISP RELOC_DST

p2_start:
    IFDEF RETENTION
        ld   iy,0                   ; NMI behem faze 2 = restart
    ENDIF
        ld   a,CTRL_RAM
        out  (PORT3),a              ; MP1=1: ROM odpojena, dolni RAM aktivni

        call p2_install_nmi

    IFDEF SERIAL
        ld   de,p2_MSG_P1
        call p2_SENDSTR
    ENDIF
        call p2_P1_TEST

    IFDEF SERIAL
        ld   de,p2_MSG_P2
        call p2_SENDSTR
    ENDIF
        call p2_P2_TEST

    IFDEF SERIAL
        ld   de,p2_MSG_P3
        call p2_SENDSTR
    ENDIF
        call p2_P3_TEST

    IFDEF SERIAL
        ld   de,p2_MSG_P4
        call p2_SENDSTR
    ENDIF
        call p2_P4_TEST

    IFDEF SERIAL
        ld   de,p2_MSG_P5
        call p2_SENDSTR
    ENDIF
        call p2_P5_TEST

    IFDEF SERIAL
        ld   de,p2_MSG_DONE
        call p2_SENDSTR
        ld   hl,(ERR_TOTAL)
        call p2_SENDHEX16
        call p2_SENDCRLF
        ld   de,p2_MSG_HALT
        call p2_SENDSTR
        ; LED: zelena vzdy, zluta jen pri chybe
        ld   a,h
        or   l
        ld   a,0CH              ; zelena=on, zluta=on (chyba)
        jr   nz,p2_halt
        or   02H                ; bez chyby: bit1=1 → zluta=off (0x0E)
p2_halt:
        out  (PORT10),a
    ELSE
p2_halt:
    ENDIF
        ld   a,CTRL_ROM
        out  (PORT3),a              ; MP1=0: ROM zpet na 0000H-3FFFH
    IFDEF RETENTION
        ld   iy,p6_retention        ; od ted NMI z blink_diag spusti retencni test
        ld   ix,0                   ; krok sweepu k=0; IXL=0 (P0-P5 bez hlavicky)
    ENDIF
        ld   a,(ERR_BITS)
        jp   blink_diag             ; ROM rutina; nikdy nevrati

; --- P1 (low 0000-BFFF) ---

p2_P1_TEST:
        call p2_PASS_INIT

        ; --- prubeh 1: zapis vzoru, overeni ---
        ld   hl,LOW_START
        ld   bc,0C000H
.w1:    CHECKER_PATTERN
        ld   (hl),a
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.w1

        ld   hl,LOW_START
        ld   bc,0C000H
.v1:    CHECKER_PATTERN
        ld   d,a            ; ocekavana hodnota
        ld   a,(hl)
        cp   d
        jr   z,.ok1
        ld   e,a
        call p2_SEND_ERR_LINE
.ok1:   inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.v1

        ; --- prubeh 2: invertovany vzor, overeni ---
        ld   hl,LOW_START
        ld   bc,0C000H
.w2:    CHECKER_PATTERN
        cpl
        ld   (hl),a
        inc  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.w2

        ld   hl,LOW_START
        ld   bc,0C000H
.v2:    CHECKER_PATTERN
        cpl
        ld   d,a            ; ocekavana hodnota (invertovana)
        ld   a,(hl)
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

; --- P4 March B (low) ---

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

; --- P5 Moving inversions (low) ---

p2_P5_TEST:
        call p2_PASS_INIT

        ld   b,4
        ld   hl,p2_P5_BKGND

.bg:    push bc
        push hl
        ld   a,(hl)
        ld   d,a                    ; D = vzor pozadi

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
        cp   d
        jr   z,.fwdok
        ld   e,a
        call p2_SEND_ERR_LINE       ; zachovava DE → D zustava = vzor
.fwdok: ld   a,d
        cpl
        ld   (hl),a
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
        ld   a,(hl)
        cp   e
        jr   z,.bwdok
        push de                     ; zachovej D=vzor
        ld   d,e                    ; D = ocekavana = CPL(vzor)
        ld   e,a                    ; E = nactena
        call p2_SEND_ERR_LINE
        pop  de                     ; obnov D=vzor
.bwdok: ld   (hl),d
        dec  hl
        dec  bc
        ld   a,b
        or   c
        jr   nz,.bwd

        pop  hl
        inc  hl
        pop  bc
        djnz .bg

        ; --- 5. pruchod: fyzicky checkerboard A5^A10 (moving inversions) ---
        ; Meze pres HL+A (uvolni BC), pozadi P = CHECKER_PATTERN(adresa),
        ; v *ok vetvich prepocteno z HL (p2_SEND_ERR_LINE zachova HL). Makro nici A.
        ld   hl,LOW_START           ; fill P
.cfill: CHECKER_PATTERN
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0C0H                   ; LOW_END+1 = C000H
        jr   c,.cfill

        ld   hl,LOW_START           ; asc(rP, w!P)
.cfwd:  CHECKER_PATTERN
        ld   c,a
        ld   a,(hl)
        cp   c
        jr   z,.cfwdok
        ld   d,c
        ld   e,a
        call p2_SEND_ERR_LINE
.cfwdok: CHECKER_PATTERN            ; prepocti P (HL zachovano)
        cpl
        ld   (hl),a
        inc  hl
        ld   a,h
        cp   0C0H
        jr   c,.cfwd

        ld   hl,LOW_END             ; desc(r!P, wP)
.cbwd:  CHECKER_PATTERN
        cpl
        ld   c,a
        ld   a,(hl)
        cp   c
        jr   z,.cbwdok
        ld   d,c
        ld   e,a
        call p2_SEND_ERR_LINE
.cbwdok: CHECKER_PATTERN            ; prepocti P
        ld   (hl),a
        ld   a,h
        or   l
        jr   z,.cp5done             ; zpracovano 0000H, konec
        dec  hl
        jr   .cbwd
.cp5done:

        call p2_PASS_DONE
        ret

p2_P5_BKGND: DB 000H, 0FFH, 055H, 0AAH

; --- Pomocne rutiny (self-contained v reloc bloku) ---

    IFDEF SERIAL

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
        call p2_install_nmi
        ret

    ELSE

p2_PASS_INIT:
        ret

p2_PASS_DONE:
        call p2_install_nmi
        ret

    ENDIF   ; SERIAL

; Nainstaluje NMI handler do RAM na adresu 0066H.
; Handler: LD A,0FH / OUT (0AH),A / XOR A / OUT (03H),A / JP 0000H  (bez RETENTION, 10 bajtu)
;          LD A,0FH / OUT (0AH),A / XOR A / OUT (03H),A / JP (IY)   (s RETENTION, 9 bajtu)
; Po OUT (MP1=0) uz CPU cte bajty z ROM — ROM ma na 0066H identicky kod, takze
; zaverecny skok (JP 0000H, resp. JP (IY)) se provede spravne i z ROM.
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
        DB   03EH, PORT10_IDLE  ; LD A,PORT10_IDLE  (LED off, zvuk off)
        DB   0D3H, PORT10       ; OUT (PORT10),A
        DB   0AFH               ; XOR A  (= CTRL_ROM = 0)
        DB   0D3H, PORT3        ; OUT (PORT3),A
    IFDEF RETENTION
        DB   0FDH, 0E9H         ; JP (IY) — bajt-identicke s ROM @0066H (RETENTION)
    ELSE
        DB   0C3H, 00H, 00H     ; JP 0000H
    ENDIF
p2_NMI_CODE_END:

; p2_SEND_ERR_LINE: HL=adresa chyby, D=ocekavana, E=ziskana.
; Vzdy akumuluje D XOR E do ERR_BITS. Se SERIAL: tiskne radek.
; Zachovava HL, DE i BC (BC nutne: p2 testy v nem drzi 16bit citac smycky!).
p2_SEND_ERR_LINE:
    IFDEF SERIAL
        push bc                     ; C se nici pres ld c,a nize — volajici na nem stavi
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
        pop  bc
        ret

.skip:  pop  de
        pop  hl
        pop  bc
        ret
    ELSE
        push bc
        ld   a,d
        xor  e
        ld   c,a
        ld   a,(ERR_BITS)
        or   c
        ld   (ERR_BITS),a
        pop  bc
        ret
    ENDIF

    IFDEF SERIAL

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

; --- Retezce (v reloc bloku) ---

p2_MSG_CRLF:    DB 13,10,0
p2_MSG_ERR:     DB "E ",0
p2_MSG_ERRORS:  DB "errors=",0
p2_MSG_DONE:    DB "DONE errors_total=",0
p2_MSG_HALT:    DB "Waiting for NMI.",13,10,0
p2_MSG_P1:      DB "P1 Checkerboard 0000-BFFF",13,10,0
p2_MSG_P2:      DB "P2 Adresa 0000-BFFF",13,10,0
p2_MSG_P3:      DB "P3 March-C 0000-BFFF",13,10,0
p2_MSG_P4:      DB "P4 March-B 0000-BFFF",13,10,0
p2_MSG_P5:      DB "P5 MovInv 0000-BFFF",13,10,0

    ENDIF   ; SERIAL

        ENT
RELOC_END:

; ============================================================
; Zpravy (faze 0 a 1) — jen pro SERIAL
; ============================================================

    IFDEF SERIAL
MSG_P0:     DB "P0 Stack FBC0-FFFF",13,10,0
MSG_P0_OK:  DB "OK",13,10,0
MSG_P0ERR:  DB "E0 STACKBLOCK ",0
MSG_HALT:   DB "Waiting for NMI.",13,10,0
MSG_CRLF:   DB 13,10,0
MSG_ERR:    DB "E ",0
MSG_ERRORS: DB "errors=",0
MSG_P1:     DB "P1 Checkerboard 4000-FFBF",13,10,0
MSG_P2:     DB "P2 Adresa 4000-FFBF",13,10,0
MSG_P3:     DB "P3 March-C 4000-FFBF",13,10,0
MSG_P4:     DB "P4 March-B 4000-FFBF",13,10,0
MSG_P5:     DB "P5 MovInv 4000-FFBF",13,10,0
    IFDEF RETENTION
MSG_P6_BANNER1: DB "P6 DRAM Retention test with 2^",0
MSG_P6_BANNER2: DB " ms",13,10,0
MSG_P6R_HI:    DB "P6 4000-FFFF p",0
MSG_P6R_LO:    DB "P6 0000-3FFF p",0
MSG_P6_SV:     DB " SV",0
MSG_P6_K:      DB " k=",0
MSG_P6_BITS:   DB " bits=",0
    ENDIF
    ENDIF

; ============================================================
; Identifikace ROM — vzdy pritomna (vsechny varianty buildu),
; nezavisla na SERIAL. Viditelna primo v hex dumpu obrazu, i bez
; spusteni. Se SERIAL ji navic tiskne faze 0 jako uvodni banner.
; ============================================================
MSG_BANNER: DB "Memory test v 1.0",13,10,0
