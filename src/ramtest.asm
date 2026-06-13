; RAM test pro Tesla Ondra SPO 186
; Z80 @ 2 MHz, 64 kB DRAM, beh z ROM
; Asembler: SjASMPlus

; ============================================================
; Hardwarove konstanty
; ============================================================

PORT3   EQU 03H         ; ridici port (write-only)
PORT10  EQU 0AH         ; vystup LED/sit/kazetka (write-only)

CTRL_ROM EQU 00H        ; Port3: VEN=0, MP0=0, MP1=0 (ROM dole)
CTRL_RAM EQU 02H        ; Port3: VEN=0, MP0=0, MP1=1 (RAM dole)

; Port10 klidovy stav: bit2=1 (mark/TX), bit3=1 (/STB neaktivni)
PORT10_IDLE EQU 0CH

; ============================================================
; Parametry (upravit zde nebo prepsat --define na prikazove radce)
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
; Casovaci konstanty seriove linky (2 MHz, VEN=0, 9600 Bd 8N2)
; Perioda = 208 T. DELAYA n: 16*n+2 T.
; Nb=9 => 146 T + 8T vycpavka ~ 207 T (-0.6 %, v toleranci).
; Nstop: >= 2 bity = 416 T; 16*26+2=418 T.
; Kalibrovat v emulátoru (JOndra).
; ============================================================

Nb    EQU 9
Nstop EQU 26

; ============================================================
; Makra
; ============================================================

; DELAYA n: ceka 16*n+2 T, pouziva pouze A
    MACRO DELAYA n
        ld   a,n
.dloop: dec  a
        jr   nz,.dloop
    ENDM

; TX_BYTE: odeslat bajt v A po seriove lince (9600 Bd, 8N2)
; Nici: A, C, L. Zachovava: B, D, E, H, IX, IY.
; Nesaha do pameti. Nepouziva zasobnik.
    MACRO TX_BYTE
        ld   l,a
        ld   c,08H
        ld   a,PORT10_IDLE & ~04H   ; start bit: bit2=0 (space)
        out  (PORT10),a
        rlc  l
        rlc  l                      ; posun LSB dat do pozice bitu 2
        nop
        nop                         ; vyrovnani startu se smyckou datoveho bitu
.txbit:
        DELAYA Nb
        ld   a,l
        and  04H                    ; datovy bit na pozici 2
        or   PORT10_IDLE & ~04H     ; klidove hodnoty ostatnich bitu (TX=0)
        out  (PORT10),a
        rrc  l
        dec  c
        jr   nz,.txbit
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

        ; TODO: Faze 0 — test bloku STACK_BLOCK_START..END, jen registry
        ; TODO: Faze 1 — test HIGH_START..HIGH_END
        ; TODO: Faze 2 — relokace, prepnuti RAM dole, test LOW_START..LOW_END
        ; TODO: Faze 3 — souhrnna zprava

        halt

; ============================================================
; Seriove rutiny
; ============================================================

; Bezzasobnikova obalka (faze 0): bajt v A, navrat jp (iy)
; Zachovava: B, D, E, H, IX, IY
SENDBYTE_SF:
        TX_BYTE
        jp   (iy)

; Zasobnikova obalka (faze 1+)
SENDBYTE:
        push hl
        push bc
        TX_BYTE
        pop  bc
        pop  hl
        ret
