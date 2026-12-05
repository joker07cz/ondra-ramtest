# Ondra RAM Test

Standalone ROM program pro diagnostiku celých 64 kB RAM počítače **Tesla Ondra SPO 186**. Běží čistě z ROM, výsledek indikuje zvukově a LED (bez nutnosti sériového připojení). Sériový výstup je volitelný. Napsán v assembleru Z80 pro assembler **SjASMPlus**.

> ## ⚠ Větev `nomap` — test jen 4000–DFFF
>
> Tahle větev je speciální varianta pro stroj s **podezřením na nefunkční mapování paměti**. Port `03H` přepíná dvě oblasti: `0000–3FFF` (MP1, ROM/RAM) a `E000–FFFF` (MP0, I/O okno). Pokud mapování nefunguje, nedá se jejich obsahu věřit — spolehlivá je jen RAM **`4000–DFFF`**. Proti `main` se liší takto:
>
> - **Fáze 0** testuje `DBC0–DFFF` místo `FBC0–FFFF`; zásobníkový blok a čítače chyb leží na `DFC0–DFFF`, `SP` startuje na `E000H`.
> - **Fáze 1** testuje `4000–DFBF` místo `4000–FFBF`.
> - **Fáze 2 (dolní RAM `0000–BFFF`) neexistuje.** Program nikdy nenastaví MP1 ani MP0 — port `03H` zůstává `00H` (ROM dole, I/O okno vypnuté).
> - **Bez retenčního testu P6.** Build s `--define RETENTION` na této větvi úmyslně skončí chybou.
> - Varianty: `build/ramtest_nomap.bin` (blink-only, ~1120 B, vejde se do **2716**) a `build/ramtest_nomap_serial.bin` (se sériovým výstupem, ~1931 B, rovněž do **2716**).
> - Identifikační řetězec na konci ROM: `"Memory test v 1.0 NOMAP 4000-DFFF"`.
>
> Zbytek tohoto README popisuje plnou verzi z `main`; popis fází 0/1, algoritmů P1–P5, `blink_diag` a sériového výstupu platí i tady, jen s rozsahy výše.

## Základní informace

- **CPU:** Z80 (U880D) @ 2 MHz
- **RAM:** 64 kB DRAM — 8× К565РУ5Г (4164-ekvivalent), jeden čip na datový bit; regeneraci zajišťuje registr `R` procesoru (128 cyklů/2 ms)
- **Indikace výsledku:** zvukový tón + LED (zelená = OK, žlutá = chyba); každý ze 8 bitů odblinkuje zvlášť — přímo identifikuje vadný DRAM čip
- **Sériový výstup** *(volitelné, `--define SERIAL`)*: 9600 Bd, 8N2, pin 20 (síť OUT) + pin 5 (GND) konektoru X1, TTL úroveň — zobrazuje podrobný průběh testu, adresy a hodnoty chybných buněk a souhrnný počet chyb
- **Během testu:** VEN=0 (obrazovka zhasnuta, žádné DMA), přerušení zakázána

## Jak funguje

Test probíhá ve třech fázích, aby nikdy nepoužíval neověřenou RAM:

### Fáze 0 — bootstrap bez zásobníku
Vstup na `0000H` po resetu. Před vlastním testem inicializuje reset vektor obrazové čítače **8253** (D33/D34) řídicími slovy a hodnotami odvozenými z Ondra ROM — synchronizační signály jsou tak přítomny i při VEN=0. Hned po tom zapípá **sweep všech 7 tónů (1–7, ~100 ms každý)** a ~300 ms ticho — akustické potvrzení, že ROM žije, ještě než začne samotný test. Celý kód běží **výhradně v registrech** — žádný `push`, `pop`, `call`, `ret` ani jiný přístup do RAM mimo testovaný blok.

Otestuje rozsah `FBC0–FFFF` (1088 B) redukovanou sadou (fyzický checkerboard `A5⊕A10` + March C−). Testuje se nejen budoucí zásobníkový blok `FFC0–FFFF`, ale i jeho **fyzičtí sousedé** v DRAM matici (`FBC0–FFBF`, hlavně col−1 = −`0x400`) — aby měl checkerboard správný vzor i v okolí bloku a odhalil coupling u jeho okraje. Při chybě: vstup do `blink_diag` (se SERIAL navíc výpis na sériovou linku). Při úspěchu: nastaví zásobník a přejde do fáze 1.

### Fáze 1 — horní RAM
Otestuje `4000–FFBF` průchody P1–P5. Zásobníkový blok `FFC0–FFFF` se v této fázi nepřepisuje. Se SERIAL: chyby hlásí průběžně na sériovou linku.

### Fáze 2 — dolní RAM
Zkopíruje testovací kód do horní RAM (`C000H`), přeskočí tam a odpojí ROM (`MP1=1`). Otestuje `0000–BFFF` stejnými průchody. Kód i zásobník zůstávají v horní RAM, mimo testovaný rozsah.

**Podmínka spuštění:** fáze 2 běží z horní RAM, kterou právě testovala fáze 1 (`4000–FFBF` zahrnuje jak kódovou oblast `C000+`, tak zásobník). Protože každý z 8 čipů nese jeden datový bit přes celých 64 kB, **jakákoli** chyba horní RAM ohrožuje běh fáze 2 — buď staticky (vadná buňka v kódu → zkorumpovaný opcode), nebo dynamicky přes **adresní alias** (např. zaseklá `A14` způsobí, že zápisy fáze 2 do `8000–BFFF` přistanou *za běhu* na `C000+`/`FFC0+` a přepíšou právě vykonávaný kód a zásobník — což statická kontrola kopie odhalit nemůže). Proto: **pokud fáze 1 našla cokoliv (`ERR_BITS ≠ 0`), fáze 2 se vůbec nespustí** a rovnou se zobrazí bitmapa vadných čipů z fáze 1. Cena je ztráta pokrytí `0000–3FFF` (jediný rozsah testovaný pouze fází 2) výměnou za jistotu, že se nikdy neběží z porouchané RAM.

Rozsah `0000–BFFF` je záměrně velký: P2 (adresová jednoznačnost) tak odhalí i aliasování **mezi** dolní a horní RAM — např. adresová linka A14 zaseklá na 1 by způsobila, že `0000–3FFF` i `4000–7FFF` míří na stejné fyzické buňky. S kratším rozsahem by se tato chyba přehlédla.

### Fáze 3 — závěr
Vstup do `blink_diag`: bez chyb bliká zelenou LED s vysokým tónem, s chybami vadné bity blikají žlutě s nižším tónem — vše 8× za cyklus, opakuje se donekonečna. Se SERIAL: před vstupem do `blink_diag` vypíše souhrn `DONE errors_total=XXXX` + `Waiting for NMI.`

## Zvukově-LED diagnostika (blink_diag) — primární výstup

Funguje vždy, bez sériového připojení — indikuje, **který DRAM čip (bit) selhal**.

Po dokončení všech testů (nebo při chybě ve fázi 0) vstoupí program do nekonečné smyčky `blink_diag`. Zobrazí všech 8 bitů postupně od nejnižšího:

| Bit | Zelená LED | Žlutá LED | Tón | Význam |
|-----|-----------|-----------|-----|--------|
| správný | svítí 0,3 s | zhasnuta | 7 (~1,5 kHz) | chip OK |
| chybný | zhasnuta | svítí 0,3 s | 3 (~600 Hz) | chip vadný |

Mezi bity je 0,5 s pauza, po odblinkování všech 8 bitů následuje 2 s přestávka, pak cyklus znovu. Každý bit odpovídá jednomu fyzickému DRAM čipu.

Rutina `blink_diag` je uložena v ROM (od adresy `0125H`) a nevyužívá zásobník — funguje tedy i při chybě zásobníkového bloku (fáze 0).

## NMI restart

Stisk NMI kdykoliv restartuje celý test od začátku.

- **Fáze 0 a 1** (ROM na `0000–3FFF`): NMI handler je v ROM na adrese `0066H` — funguje vždy, i při chybovém `HALT` ve fázi 0.
- **Fáze 2** (RAM na `0000–BFFF`): handler se instaluje do RAM na `0066H` před každým průchodem a obnovuje po jeho skončení. Funguje spolehlivě **mezi průchody** a **po finálním `HALT`**. Během aktivního průchodu ho test přepíše — NMI v tu chvíli nefunguje.
- Handler nejprve nastaví `PORT10 = 0x0F` (LED off, zvuk off) — pokud NMI přišlo uprostřed `blink_diag`, stav LEDky/tónu se okamžitě zruší. Pak obnoví ROM režim (`MP1=0`) a skočí na cíl.
- **Build s `RETENTION`:** NMI stisknutý **až po** zobrazení výsledků (`blink_diag`) nespustí restart, ale **retenční test [P6](#p6--retenční-test-dram-r-starvation-volitelné-buildbat-retention)**. Každý další NMI po výsledcích posune sweep o krok výš (perioda ×2, clamp na `k=14`) — NMI se tedy stává „další krok". NMI **během P0–P5** restartuje normálně. Dispatch řeší registr `IY` (handler dělá `JP (IY)`): `0` = restart, adresa `p6_retention` = P6; krok drží `IXH`.

## Testovací algoritmy

| ID | Název | Složitost | Co chytá |
|----|-------|-----------|----------|
| P1 | Fyzický checkerboard (A5⊕A10) | O(n) | Stuck-at bity, hrubé zkraty mezi fyzicky sousedními buňkami |
| P2 | Adresová jednoznačnost | O(n) | Vadné adresové linky, zrcadlení paměti |
| P3 | March C− | O(10n) | Stuck-at, transition faults, nelinkované coupling faults |
| P4 | March B | O(11n) | Navíc linkované coupling faults |
| P5 | Moving inversions (5 pozadí vč. A5⊕A10) | O(10n) | Coupling závislý na datovém pozadí, vč. fyzické šachovnice |

### P1 — Fyzický checkerboard (šachovnice)

Do každé buňky zapíše `00H` nebo `FFH` podle **fyzické parity `A5 ⊕ A10`** (A5 = LSB řádkové adresy DRAM, A10 = LSB sloupcové — viz [docs/dram_fault_models.md](docs/dram_fault_models.md) §4). Každá buňka je tak celá 0 nebo celá 1 a její **fyzicky sousední buňka** (DRAM řádek/sloupec ±1) má vždy opačnou hodnotu. Ověří, pak totéž s invertovaným vzorem. V lineárním adresovém prostoru to vypadá jako 32B bloky stejné hodnoty, které se každý 1 kB invertují.

Jde o rychlý smoke test. Výsledek je k dispozici po pár sekundách a hned indikuje hrubý stav paměti. Chytá stuck-at bity (bit trvale v 0 nebo v 1) a hrubé zkraty mezi fyzicky sousedními buňkami v rámci jednoho čipu — nejhorší případ pro coupling mezi sousedy. (Vzor `00H`/`FFH`, ne `55H`/`AAH`: každý z 8 čipů nese jeden bit a fyzické sousedství je dané adresou, stejné pro všechny čipy. Coupling *uvnitř bajtu* na Ondrovi fyzicky nehrozí — mezi samostatnými čipy není vazební cesta.)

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

### P4 — March B

Silnější varianta March testu s 11 průchody. Přidává vícenásobné čtení a zápis v rámci jednoho prvku:

```
⇑(w0)
⇑(r0, w1, r1, w0, r0, w1)
⇑(r1, w0, w1)
⇓(r1, w0, w1, w0)
⇓(r0, w1, w0)
```

Oproti March C− navíc chytá **linkované coupling faults** — buňka B se pokazí jen tehdy, když buňka A obsahuje konkrétní hodnotu a zároveň B je v konkrétním stavu. Cena: přibližně o 10 % delší doba běhu.

### P5 — Moving inversions

Pro každé z pěti pozadí `P ∈ {00H, FFH, 55H, AAH, A5⊕A10}`:

1. Naplní celý rozsah hodnotou `P` vzestupně
2. Projde vzestupně — čte `P`, zapíše `¬P`
3. Projde sestupně — čte `¬P`, zapíše `P`

Různá pozadí odhalí coupling faults závislé na konkrétním datovém vzoru (data-background sensitive faults), které March testy s pouhými `00H`/`FFH` mohou minout. Páté pozadí je **fyzická šachovnice `A5⊕A10`** (stejný vzor jako [P1](#p1--fyzický-checkerboard-šachovnice), makro `CHECKER_PATTERN`) — pro fyzicky sousední buňky nejhorší případ, protože každá má opačné datové pozadí. Nejdůkladnější test — trvá nejdéle.

> **Retenční test je k dispozici jako volitelný průchod P6** (soubor `build/ramtest_retention.bin`, viz sekce [P6](#p6--retenční-test-dram-r-starvation-volitelné-buildbat-retention) níže). Refresh nejde softwarově *zastavit* — registr `R` procesoru obnovuje DRAM při každém M1 cyklu (i během `HALT`). Jde ho ale *přesměrovat*: smyčka `ld r,a` drží `R` na pevné hodnotě, takže se obnovuje jen pár řádků a zbytek po >2 ms ztratí obsah. Čip К565РУ5Г je 128cyklový/2 ms, takže 7bitový refresh registrem `R` jinak plně stačí. Podrobně v [docs/dram_fault_models.md](docs/dram_fault_models.md).

## P6 — Retenční test DRAM (R-starvation) *(volitelné, `build.bat RETENTION`)*

Doplňkový průchod pokrývající **data-retention faults** (DRF) — slábnoucí buňka, která ztratí náboj dřív, než ji refresh obnoví. P1–P5 to nezachytí: čtou paměť krátce po zápisu, kdy ani vadná buňka ještě náboj neztratila.

### Princip

Refresh nejde zastavit, ale jde *přesměrovat*: smyčka `ld r,a` drží `R` na pevné hodnotě `SV`, takže se obnovuje jen ~6 řádků `SV..SV+5` a zbytek matice po dobu `T` hladoví (ztrácí náboj). Pak se paměť přečte zpět — buňky, které do `T` ztratily obsah, jsou retenčně slabé. Hladovění běží **z ROM** (`MP1=0`), aby instrukční fetch neobnovoval testované řádky.

### Referenční periody: 2 ms a 16 ms

К565РУ5Г má katalogovou retenci 2 ms. Na Ondrovi ale při zobrazení (VEN=1) drží video-DMA sběrnici přes celé viditelné pole a CPU — tedy i `R` — běží jen ve vertikálním zatemnění; každý řádek matice se tak reálně obnoví **jen jednou za snímek ≈ 16 ms**. Čip, který vydrží 2 ms, ale ne 16 ms, je v Ondrovi fakticky vadný, i když je „v katalogu". (Odvozeno ze schématu: BUSRQ ← D24F ← D37.QA, bez horizontálního členu — podrobně [docs/dram_fault_models.md](docs/dram_fault_models.md) §5.) Zdravý čip drží obsah řádově sekundy, proto P6 dobu hladovění **postupně zdvojnásobuje** (viz sweep níže) a hledá skutečnou mez.

### Matice 8 cyklů (jeden krok sweepu)

Jeden běh P6 = 2 vzory `{00H, FFH}` × 2 starve-hodnoty `{0, 64}` × 2 regiony `{4000–FFFF, 0000–3FFF}` = **8 cyklů** při **jedné** periodě dané krokem `k` (perioda = 2 ms << k). Dvě starve-hodnoty pokryjí všech 128 řádků (každý průchod ponechá naživu jen `SV..SV+6`). Region `0000–3FFF` je při `MP1=0` překrytý ROM, proto se fill i compare provedou přes malý position-independent stub zkopírovaný do `8000H`, který na okamžik přepne `MP1=1`. Chybné bity ze všech cyklů se kumulují (OR) do `IXL` a předají do `blink_diag` — žlutě blikne vadný čip.

### Exponenciální sweep (opakované NMI)

Doba hladovění se řídí krokem `k` v registru `IXH` (přežije `blink_diag` i NMI). **První NMI po výsledcích P0–P5 spustí k=0 (2 ms); každý další NMI posune `k` o 1 (perioda ×2)** až po strop `k=14` (2 ms<<14 = 32,8 s), pak clamp (další NMI opakuje maximum).

Delší časy zajišťuje **vnořený čítač**: vnější `HL = 2^k`, vnitřní `DE = 103` (~2 ms báze). Vnitřní `ld r,a` resetuje `R` každých 39 T, takže refresh okno zůstává 7 řádků nezávisle na délce běhu — proto se čas neprodlužuje delším tělem smyčky (to by okno rozšířilo a erodovalo hladovění).

| Krok `k` | Perioda | Bliknutí | Krok `k` | Perioda | Bliknutí |
|:---:|:---:|:---:|:---:|:---:|:---:|
| 0 | 2 ms | 1 | 5 | 64 ms | 6 |
| 1 | 4 ms | 2 | 6 | 128 ms | 7 |
| 2 | 8 ms | 3 | 9 | ~1 s | 10 |
| 3 | 16 ms | 4 | 12 | ~8 s | 13 |
| 4 | 32 ms | 5 | 14 | ~33 s | 15 |

### LED indikace kroku

Aby bylo poznat, kterou dobu hladovění `blink_diag` zrovna hlásí, předchází datovým bitům **hlavička: (k+1) záblesků obou LED naráz** (= log₂ periody v ms = pořadové číslo kroku). „Obě LED současně" je stav, který se v datové fázi (zelená *nebo* žlutá) nikdy neobjeví, takže je nezaměnitelný. Bez chyb i s chybami se hlavička ukazuje před každým cyklem 8 bitů. Pro P0–P5 (bez sweepu) se hlavička nezobrazuje.

### Spuštění

P6 **záměrně ničí RAM**, proto není součástí řetězce P0–P5. Spouští se **ručně přes NMI až po** zobrazení výsledků (když už `blink_diag` bliká); opakovaným NMI se šplhá sweepem výš. NMI **během** P0–P5 restartuje normálně. Bez přepínače `RETENTION` se P6 nepřeloží a NMI vždy jen restartuje.

### Sériový výstup *(se `SERIAL RETENTION`)*

Každý cyklus se oznámí a po proběhnutí vypíše nalezené chybné bity:

```
P6 DRAM Retention test with 2^1 ms
P6 4000-FFFF p00 SV00 k=00 bits=00
P6 4000-FFFF p00 SV40 k=00 bits=00
...
P6 0000-3FFF pFF SV40 k=00 bits=00
Waiting for NMI.
```

`p` = vzor, `SV` = starve-hodnota registru `R`, `k` = krok sweepu (perioda = 2 ms<<k), `bits=` = bitmapa retenčně slabých čipů v daném cyklu (`00` = OK). Banner na začátku hlásí periodu jako `2^n ms` (`n` = `k+1`, protože 2 ms = 2¹ ms) — tiskne se **desítkově bez vedoucí nuly** (`1`…`15`, ne hexadecimálně, aby `n=10` nevypadalo jako `0A`). Po doběhnutí cyklu vypíše `Waiting for NMI.` (stejná hláška jako po P0–P5) — signalizuje, že se čeká na další NMI (posun sweepu nebo restart). Tisk běží jen *mezi* hladověními (kdy je zásobník platný), ne během nich — proto P6 zachová plné pokrytí včetně `FFC0–FFFF` a zásobník si před každým výpisem obnoví (`ld sp,0`).

### Omezení

- **Slepé řádky `SV..SV+6`** drží `R` během hladovění naživu — kryje je druhý průchod (`SV=0` a `SV=64`).
- Retence je **teplotně závislá**, takže P6 je indikativní, ne absolutní (měkký verdikt).
- Doba běhu roste s krokem: dominuje 8× hladovění, tj. ~8×(2 ms<<k). U `k=0` jednotky sekund (fill+compare), u `k=14` ~4,5 min na jeden běh.

## Sériový výstup *(volitelné, `build.bat SERIAL`)*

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
Waiting for NMI.
[→ blink_diag]
```

- `E AAAA EE GG` — adresa chyby, očekávaná hodnota, přijatá hodnota (hex)
- Vadné bity: `EE XOR GG` (např. `AA XOR 8A = 20H = bit 5`) → každý bit odpovídá jednomu DRAM čipu
- Max. 16 detailních řádků na průchod, dál jen čítač

Při chybě ve fázi 0: `E0 STACKBLOCK AAAA EE GG` + vstup do `blink_diag`

## Indikace LED

Port `0AH` (bit 0 = zelená, bit 1 = žlutá LED; logika aktivní v 0):

| Stav | Zelená | Žlutá |
|------|--------|-------|
| blink_diag — správný bit | bliká | zhasnuta |
| blink_diag — chybný bit | zhasnuta | bliká |
| Normální provoz / mezi bajty | zhasnuta | zhasnuta |
| Vysílání po sériové lince *(jen SERIAL)* | zhasnuta | bliká (kopíruje TX bit) |

## Build

Vyžaduje [SjASMPlus](https://github.com/z00m128/sjasmplus) v `tools/sjasmplus-*/`.

**`build.bat`** (bez parametrů) sestaví na větvi `nomap` **obě varianty**:

```bat
build.bat
```
```
build/ramtest_nomap.bin          ; blink-only (P0–P5 jen 4000–DFFF)  → ~1120 B, vejde se do 2716
build/ramtest_nomap_serial.bin   ; + plný sériový výstup              → ~1931 B, vejde se do 2716
```

*(Na `main` se staví 4 varianty: `ramtest`, `ramtest_serial`, `ramtest_retention`, `ramtest_serial_retention`.)*

Testy P0–P5 jsou vždy zahrnuty. Přepínač `SERIAL` (kompilační `--define`, uvnitř `src/ramtest.asm`) přidá TX rutiny, textové zprávy a čítač chyb; bez něj zůstane jen zvukově-LED diagnostika `blink_diag`. Přepínač `RETENTION` přidá retenční test [P6](#p6--retenční-test-dram-r-starvation-volitelné-buildbat-retention) (spouštěný ručně přes NMI). P6 se do 2716 nevejde — vyžaduje 2764.

**Alternativa: `make`** (vyžaduje GNU Make, např. z MSYS2/Git for Windows) — stejný výstup, navíc s inkrementálním přebuildem jen dotčené varianty:

```bat
make              ; vse (ekvivalent build.bat)
make ramtest_nomap_serial    ; jen jedna varianta
make clean        ; smaze build/
```

*Poznámka:* `Makefile` má natvrdo cestu k `bash.exe`/`rm.exe`/`mkdir.exe` z `C:\msys64\` (nativní `make` na Windows neumí spustit `rm -rf`/`mkdir -p` bez shellu). Pokud MSYS2 není nainstalované v této cestě, uprav proměnné `RM`/`MKDIR` na začátku `Makefile`, nebo použij `build.bat`.

Na **úplném konci** binárky (poslední bajty ROM image, nezávisle na přepínačích) je vždy čitelný ASCII řetězec `MSG_BANNER` (`"Memory test v 1.0"`) — identifikace testu a verze viditelná přímo v hex dumpu, bez nutnosti spuštění. Se `SERIAL` ho program navíc vypíše jako úvodní banner (stejná konstanta, žádná duplicita).

## Parametry

Konstanty na začátku `src/ramtest.asm` lze upravit:

| Konstanta | Default | Popis |
|-----------|---------|-------|
| `STACK_BLOCK_START` | `FFC0H` | Začátek ověřovacího bloku; `ERR_BITS` na FFC0H (vždy), `ERR_TOTAL/PASS/SHOWN` na FFC1H–FFC5H (jen SERIAL) |
| `STACK_BLOCK_SIZE` | 64 | Velikost bloku v bajtech (min. 28 B bez SERIAL: 26 zásobník + 1 ERR_BITS + 1 rezerva; min. 34 B se SERIAL: +6 ERR vars) |
| `P0_START` | `FBC0H` | Začátek rozsahu fáze 0 (`FBC0H–FFFFH` = zásobníkový blok + jeho fyzičtí sousedé) |
| `RELOC_DST` | `C000H` | Cíl relokace kódu fáze 2 |
| `HIGH_START` / `HIGH_END` | `4000H` / `FFBFH` | Rozsah fáze 1 (FFC0H-FFFFH je zásobníkový blok, mimo test) |
| `LOW_START` / `LOW_END` | `0000H` / `BFFFH` | Rozsah fáze 2 (záměrně překrývá spodek fáze 1 kvůli detekci cross-range aliasů) |

## Kalibrace sériové linky

Časování je kalibrováno na **2 MHz, VEN=0** (9615 Bd, odchylka −0,5 %). Při rozsypaných datech na terminálu je třeba prohodit `PORT10_IDLE` a `PORT10_IDLE & ~04H` v makrech — polarita TX závisí na zapojení level-shifteru.

## Změny / vylepšení

Vylepšení odvozená z analýzy fyzické topologie DRAM ([docs/dram_fault_models.md](docs/dram_fault_models.md)). Všechna hotová včetně retenčního průchodu P6 (R-starvation).

### ~~TODO-1: P1 — fyzický checkerboard místo A0-parity~~ ✅ HOTOVO

Implementováno: P1 nyní zapisuje `00H`/`FFH` podle fyzické parity `A5 ⊕ A10` (makro `CHECKER_PATTERN` v `src/ramtest.asm`). Popis viz sekce [P1 výše](#p1--fyzický-checkerboard-šachovnice). Ověřeno v emulátoru — vzor v paměti odpovídá (32B bloky, 1 kB inverze), kompletní test projde bez falešných chyb.

### ~~TODO-2: P0 — rozšíření testované oblasti pro fyzický checkerboard~~ ✅ HOTOVO

Implementováno: P0 nyní testuje `FBC0H–FFFFH` (1088 B) fyzickým checkerboardem (`CHECKER_PATTERN`) + March C−, vše bezzásobníkově (vzestupné smyčky přes přetečení HL na `0000H`, sestupné přes 16bit čítač v `DE`). Konstanta `P0_START = FBC0H`.

Proč právě tento rozsah — fyzická geometrie stackového bloku (A14=A15=1 pro celý blok):
- Všechny buňky `FFC0H–FFFFH` leží na fyzickém okraji sloupcové dimenze (sloupec 511 = max z 512) → **žádný col+1 soused neexistuje**.
- **Col-1 sousedé** (−`0x400`): vždy v `FBC0H–FBFFH` (64 B, 1 kB níže).
- **Řádkoví sousedé** (±1 řádek DRAM): většinou uvnitř stackového bloku, část v `FF80H–FFBFH` (64 B těsně pod stackem).

`FBC0H–FFFFH` (= 0x440 = 1088 B souvislý blok) pokryje zásobník i všechny jeho fyzické sousedy. Část `FBC0H–FFBFH` P1 následně přepíše — nevadí. Ověřeno v emulátoru: vzor v paměti sedí (`FBC0–FBDF`=00/`FBE0–FBFF`=FF, `FFC0–FFDF`=FF/`FFE0–FFFF`=00), kompletní test bez falešných chyb.

### ~~TODO-3: P5 — přidat fyzický checkerboard jako páté pozadí~~ ✅ HOTOVO

Implementováno: P5 má páté pozadí `A5⊕A10` (fyzická šachovnice, makro `CHECKER_PATTERN`) jako samostatný 5. průchod v obou fázích. Předchozí pozadí `55H`/`AAH` alternují podle A0 (= řádkový bit AM2, váha 4), takže fyzickou šachovnici nevytvářejí; nové pozadí dá každé fyzicky sousední buňce opačné datové pozadí — nejhorší případ pro data-background sensitive coupling faults. Složitost O(8n) → O(10n).

Implementační detail: pozadí `P` je adresně závislé, proto má 5. průchod vlastní smyčky (vzor se počítá makrem z `HL`, v *ok větvích se přepočítá, protože `SEND_ERR_LINE` zachová `HL`) — konstantní smyčka pro 4 pozadí zůstala beze změny. Ověřeno v emulátoru (fill v paměti sedí, kompletní test bez falešných chyb).

### ~~TODO-4: P6 — retenční test (R-starvation)~~ ✅ HOTOVO

Implementováno pod přepínačem `RETENTION` (popis viz sekce [P6 výše](#p6--retenční-test-dram-r-starvation-volitelné-buildbat-retention)). Spouští se ručně přes NMI po zobrazení výsledků (dispatch přes `IY`/`JP (IY)`); **exponenciální sweep** — každý běh 8 cyklů (vzor × starve-hodnota × region) při jedné periodě `2 ms<<k`, opakovaným NMI se `k` (v `IXH`) posouvá o 1 až po strop `k=14` (~32,8 s), pak clamp. Delší časy zajišťuje vnořený čítač (`HL=2^k` vnější × `DE=103` vnitřní), který drží refresh okno na 7 řádcích. Region `0000–3FFF` přes position-independent stub v `8000H` s přepnutím `MP1=1`. Chybné bity se kumulují do `IXL` a předají do `blink_diag`; **LED hlavička** = `(k+1)` záblesků obou LED naráz indikuje krok. Se `SERIAL` každý cyklus vypíše řádek `P6 <region> p<vzor> SV<sv> k=<krok> bits=<bitmapa>`; tisk běží mezi hladověními (plné pokrytí, `ld sp,0` před výpisem). Ověřeno v emulátoru (registry + T-state čítač): k=0 starve = 4 092 T (2,05 ms), k=1 = 8 153 T (4,08 ms, přesně 2×) → shift `2^k` funguje; `IXH` inkrementuje per-NMI, `IXL`=k+1 hlavička, clamp `cp 14 / jr nc`; injekce 1bitové vady (poke po hladovění) → `bits=01`, propaguje do `IXL` i bad_bits; hlavička zapisuje `0xAC` (obě LED). NMI handler navíc resetuje `PORT10` (LED off, zvuk off) jako první instrukce — stav po `blink_diag` se okamžitě vymaže při stisku NMI.
