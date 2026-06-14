# Ondra RAM Test

Standalone ROM program pro diagnostiku celých 64 kB RAM počítače **Tesla Ondra SPO 186**. Běží čistě z ROM, výsledky hlásí po sériové lince. Napsán v assembleru Z80 pro assembler **SjASMPlus**.

## Hardware

- **CPU:** Z80 @ 2 MHz
- **RAM:** 64 kB DRAM
- **Sériový výstup:** 9600 Bd, 8N2, pin 20 (síť OUT) + pin 5 (GND) konektoru X1, TTL úroveň
- **Během testu:** VEN=0 (obrazovka zhasnuta, žádné DMA), přerušení zakázána

## Jak funguje

Test probíhá ve třech fázích, aby nikdy nepoužíval neověřenou RAM:

### Fáze 0 — bootstrap bez zásobníku
Vstup na `0000H` po resetu. Celý kód běží **výhradně v registrech** — žádný `push`, `pop`, `call`, `ret` ani jiný přístup do RAM mimo testovaný blok.

Otestuje blok `FFC0–FFFF` (64 B) redukovanou sadou (checkerboard + March C−). Při chybě: sériový výpis + `HALT`. Při úspěchu: nastaví zásobník a přejde do fáze 1.

### Fáze 1 — horní RAM
Otestuje `4000–FFBF` průchody P1–P3 (volitelně P4/P5). Chyby hlásí průběžně po sériové lince. Zásobníkový blok `FFC0–FFFF` se v této fázi nepřepisuje.

### Fáze 2 — dolní RAM
Zkopíruje testovací kód do ověřené horní RAM (`C000H`), přeskočí tam a odpojí ROM (`MP1=1`). Otestuje `0000–BFFF` stejnými průchody. Kód i zásobník zůstávají v horní RAM, mimo testovaný rozsah.

Rozsah `0000–BFFF` je záměrně velký: P2 (adresová jednoznačnost) tak odhalí i aliasování **mezi** dolní a horní RAM — např. adresová linka A14 zaseklá na 1 by způsobila, že `0000–3FFF` i `4000–7FFF` míří na stejné fyzické buňky. S kratším rozsahem by se tato chyba přehlédla.

### Fáze 3 — závěr
Souhrnná zpráva `DONE errors_total=XXXX` + `Halting.` + `HALT`.

## NMI restart

Stisk NMI kdykoliv restartuje celý test od začátku.

- **Fáze 0 a 1** (ROM na `0000–3FFF`): NMI handler je v ROM na adrese `0066H` — funguje vždy, i při chybovém `HALT` ve fázi 0.
- **Fáze 2** (RAM na `0000–BFFF`): handler se instaluje do RAM na `0066H` před každým průchodem a obnovuje po jeho skončení. Funguje spolehlivě **mezi průchody** a **po finálním `HALT`**. Během aktivního průchodu ho test přepíše — NMI v tu chvíli nefunguje.
- Handler v RAM navíc obnoví ROM režim (`MP1=0`) před skokem na `0000H`, takže restart vždy proběhne čistě.

## Testovací algoritmy

| ID | Název | Složitost | Co chytá |
|----|-------|-----------|----------|
| P1 | Checkerboard | O(n) | Stuck-at bity, coupling uvnitř bajtu |
| P2 | Adresová jednoznačnost | O(n) | Vadné adresové linky, zrcadlení paměti |
| P3 | March C− | O(10n) | Stuck-at, transition faults, nelinkované coupling faults |
| P4 | March B *(volitelné)* | O(11n) | Navíc linkované coupling faults |
| P5 | Moving inversions *(volitelné)* | O(8n) | Coupling závislý na datovém pozadí |

### P1 — Checkerboard (šachovnice)

Zapíše střídavě `55H` (`01010101`) a `AAH` (`10101010`) podle parity adresy — sousední buňky mají vždy opačný vzor. Ověří, pak totéž s invertovaným vzorem (`AAH`/`55H`).

Jde o rychlý smoke test. Výsledek vidíš po pár sekundách a hned indikuje hrubý stav paměti. Chytá stuck-at bity (bit trvale v 0 nebo v 1) a coupling uvnitř bajtu (nastavení jednoho bitu ovlivní jiný bit ve stejné buňce).

### P2 — Adresová jednoznačnost

Do každé buňky zapíše hodnotu `H XOR L` (XOR horního a dolního bajtu adresy). Nejdřív zapíše **celý rozsah**, teprve pak celý rozsah ověří — oddělení zápisu a čtení je klíčové, jinak by se alias neprojevil.

Díky `H XOR L` mají libovolné dvě adresy lišící se v jediném adresovém bitu zaručeně různou hodnotu. Chytá vadné adresové linky, chybný dekodér a zrcadlení paměti (dvě různé adresy míří na stejnou fyzickou buňku). U reálného HW (studené spoje, oxidované patice) jde o nejčastější třídu závad.

### P3 — March C−

Standardní průmyslový paměťový test. Prochází celý rozsah šestkrát, střídá vzory `00H` a `FFH`:

```
⇑(w0)         zapiš 00H do všech buněk vzestupně
⇑(r0, w1)     čti 00H, zapiš FFH vzestupně
⇑(r1, w0)     čti FFH, zapiš 00H vzestupně
⇓(r0, w1)     čti 00H, zapiš FFH sestupně
⇓(r1, w0)     čti FFH, zapiš 00H sestupně
⇑(r0)         čti 00H — finální ověření
```

Střídání směrů průchodu (vzestupný / sestupný) je záměrné — coupling faults se mohou projevit jen v jednom směru. Chytá stuck-at, transition faults (buňka se špatně přepíná 0→1 nebo 1→0) a nelinkované coupling faults (zápis do buňky A přepíše buňku B bez ohledu na stav B).

### P4 — March B *(volitelné, `-DMARCH_B`)*

Silnější varianta March testu s 11 průchody. Přidává vícenásobné čtení a zápis v rámci jednoho prvku:

```
⇑(w0)
⇑(r0, w1, r1, w0, r0, w1)
⇑(r1, w0, w1)
⇓(r1, w0, w1, w0)
⇓(r0, w1, w0)
```

Oproti March C− navíc chytá **linkované coupling faults** — buňka B se pokazí jen tehdy, když buňka A obsahuje konkrétní hodnotu a zároveň B je v konkrétním stavu. Cena: přibližně o 10 % delší doba běhu.

### P5 — Moving inversions *(volitelné, `-DMOVINV`)*

Pro každé ze čtyř pozadí `P ∈ {00H, FFH, 55H, AAH}`:

1. Naplní celý rozsah hodnotou `P` vzestupně
2. Projde vzestupně — čte `P`, zapíše `¬P`
3. Projde sestupně — čte `¬P`, zapíše `P`

Čtyři různá pozadí odhalí coupling faults závislé na konkrétním datovém vzoru (data-background sensitive faults), které March testy s pouhými `00H`/`FFH` mohou minout. Nejdůkladnější test — trvá nejdéle.

> **Retenční test není zařazen** — Z80 obnovuje DRAM registrem `R` při každé instrukci (včetně `HALT`), refresh tedy nelze softwarově zastavit.

## Sériový výstup

Formát je strojově parsovatelný:

```
Memory test v 1.0
P0 Stack FFC0-FFFF
OK
P1 Checkerboard 4000-FFBF
E 8F2C AA 8A
E 8F2E AA 02
errors=0002
P2 Adresa 4000-FFBF
errors=0000
P3 March-C 4000-FFBF
errors=0000
P1 Checkerboard 0000-BFFF
errors=0000
...
DONE errors_total=0002
Halting.
```

- `E AAAA EE GG` — adresa chyby, očekávaná hodnota, přijatá hodnota (hex)
- Vadné bity: `EE XOR GG` (např. `AA XOR 8A = 20H = bit 5`) → každý bit odpovídá jednomu DRAM čipu
- Max. 16 detailních řádků na průchod, dál jen čítač

Při chybě ve fázi 0: `E0 STACKBLOCK AAAA EE GG` + `HALT`

## Indikace LED

Port `0AH` (bit 0 = zelená, bit 1 = žlutá LED; logika aktivní v 0):

| Stav | Zelená | Žlutá |
|------|--------|-------|
| Normální provoz / mezi bajty | zhasnuta | zhasnuta |
| Vysílání po sériové lince | zhasnuta | bliká (kopíruje TX bit) |
| Konec testu — bez chyb | svítí | zhasnuta |
| Konec testu — nalezeny chyby | svítí | svítí |

## Build

Potřebuješ [SjASMPlus](https://github.com/z00m128/sjasmplus) v `tools/sjasmplus-*/`.

```bat
build.bat              ; základní build (P1+P2+P3)
build.bat MARCH_B      ; přidá P4 March B
build.bat MOVINV       ; přidá P5 Moving inversions
build.bat MARCH_B MOVINV
```

Výstup: `build/ramtest.bin` — surový ROM image (nahrát jako ROM do patice).

## Parametry

Konstanty na začátku `src/ramtest.asm` lze upravit:

| Konstanta | Default | Popis |
|-----------|---------|-------|
| `STACK_BLOCK_START` | `FFC0H` | Začátek ověřovacího bloku; ERR proměnné jsou na FFC0H-FFC4H (dno bloku) |
| `STACK_BLOCK_SIZE` | 64 | Velikost bloku v bajtech (min. 33 B: 26 zásobník + 5 ERR vars + 2 rezerva) |
| `RELOC_DST` | `C000H` | Cíl relokace kódu fáze 2 |
| `HIGH_START` / `HIGH_END` | `4000H` / `FFBFH` | Rozsah fáze 1 (FFC0H-FFFFH je zásobníkový blok, mimo test) |
| `LOW_START` / `LOW_END` | `0000H` / `BFFFH` | Rozsah fáze 2 (záměrně překrývá spodek fáze 1 kvůli detekci cross-range aliasů) |

## Kalibrace sériové linky

Časování je kalibrováno na **2 MHz, VEN=0** (9615 Bd, odchylka −0,5 %). Pokud terminál ukazuje rozsypaná data, zkus prohodit `PORT10_IDLE` a `PORT10_IDLE & ~04H` v makrech — polarita TX závisí na zapojení level-shifteru.
