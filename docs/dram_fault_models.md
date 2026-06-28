# Poruchy DRAM a jejich relevance k Ondrovi

Rešerše reálných poruch pamětí v osmibitových počítačích a jejich vztahu k RAM
Ondry (8× **К565РУ5Г** = sovětský 4164, 64 kbit × 1 bit, jeden čip na datový bit).
Podklad pro úvahu, jak rozšířit emulátor JOndra o injekci poruch a otestovat tak
samotný RAM test. Hardwarové detaily (čipy, dekodér, mux, refresh) shrnuje §8.

## 1. Klíčový architektonický fakt: „bit-slicing"

Ondra má 8× **К565РУ5Г** (sovětský 4164, 64 kbit × 1 bit), **jeden čip na jeden
datový bit**. To je nejdůležitější vstup pro celou úvahu, protože určuje, **jak se
každá porucha projeví** při čtení Z80:

- Bit *N* každého bajtu v celém adresovém prostoru pochází **fyzicky z téhož
  čipu** *N*.
- Porucha v čipu *N* se proto projeví na **bitu *N* napříč mnoha/všemi adresami**
  — nikdy ne jako „pokažený jeden bajt".
- Uvnitř jednoho čipu je matice **128 × 512** buněk (128 řádků × 512 sloupců —
  К565РУ5Г je typ se 128cyklovým/2ms refreshem, viz §5), každá buňka =
  1 tranzistor + 1 kondenzátor.

Z toho plyne zásadní důsledek, který je v rozporu s jedním tvrzením v README:

> **Coupling „uvnitř bajtu" fyzicky neexistuje.** Osm bitů jednoho bajtu leží
> v osmi *samostatných pouzdrech*. Mezi nimi není žádná vazební cesta v křemíku.
> Coupling fault, kde „nastavení jednoho bitu ovlivní jiný bit ve stejné buňce"
> (P1 v README), nemůže vzniknout z defektu DRAM. Mohl by vzniknout jen na
> datové sběrnici / budičích — to je ale jiná třída závady, ne porucha paměti.
>
> Reálný coupling u Ondry je **vždy uvnitř jednoho čipu, mezi dvěma různými
> adresami** (dvě buňky stejné bitové roviny).

## 2. Kanonická taxonomie poruch (Van de Goor model)

Standardní funkční model poruch RAM, na němž stojí všechny March testy:

| Zkratka | Porucha | Definice | Detekuje |
|---------|---------|----------|----------|
| **SAF** | Stuck-at | Buňka trvale 0 (SA0) nebo 1 (SA1), nejde přepsat | MATS+, libovolný March |
| **TF** | Transition | Buňka neprovede přechod 0→1 nebo 1→0 (uvázne po zápisu) | March C−, March B |
| **CFin** | Inversion coupling | Přechod v buňce A invertuje buňku B | March B |
| **CFid** | Idempotent coupling | Přechod v A nastaví B na pevnou hodnotu (0 nebo 1) | March C−, March B |
| **CFst** | State coupling | B je vynucena stavem A (ne přechodem, ale úrovní) | speciální vzory |
| **AF** | Address decoder | Adresa neaktivuje žádnou / více buněk; dvě adresy → jedna buňka (aliasing); buňka nedostupná | walking address + March |
| **DRF** | Data retention | Buňka ztratí náboj dřív než za hold time (typ. ms–desítky ms) | pauzní/retenční test |
| **NPSF** | Neighborhood pattern sensitive | Hodnota buňky závisí na vzoru v okolních buňkách | pattern-sensitive testy |
| **RDF/DRDF** | Read-destructive | Čtení poškodí obsah (případně až napodruhé) | vícenásobné čtení |

## 3. Relevance jednotlivých poruch k Ondrovi

Seřazeno podle reálného výskytu u stárnoucích 4164 (data z retro-komunity, hlavně
C64 — stejná architektura 8× 4164 na bit):

### Vysoce relevantní

1. **SAF (stuck-at)** — nejčastější hrubá závada. Celý čip nebo buňka trvale 0/1.
   U Ondry se projeví jako **bit *N* trvale chybný napříč adresami** → přesně to,
   co `blink_diag` identifikuje (odblikne vadný čip). Test to chytá spolehlivě
   (P1, P3).

2. **DRF (retenční)** — **velmi častá** u stárnoucí DRAM (oslabený kondenzátor,
   svodový proud). Současný test ji nepokrývá, ale **jde doplnit** trikem se
   starvací smyčkou registru `R` (viz §5).

3. **AF (adresové)** — u reálného HW typicky **na desce, ne v čipu**: studené
   spoje, oxidované patice, zaseklá adresová/RAS/CAS linka. README to správně
   zdůrazňuje (P2 + záměrně velký rozsah fáze 2 kvůli cross-range aliasům).
   Nejčastější třída závad při opravách.

4. **TF (transition)** — středně časté, slabší buňka se přepne jen jedním směrem.
   Chytá P3/P4.

### Méně relevantní

5. **CF (coupling, intra-chip)** — u 4164 (velký technologický uzel, ~2–3 µm) jsou
   vazby mezi buňkami **mnohem slabší** než u moderní husté DRAM. Existují, ale
   jsou vzácnější. Chytá P3/P4/P5 — **ale s výhradou fyzické adjacence** (viz §4).

6. **NPSF** — spíš doména husté moderní paměti; u 4164 okrajové.

7. **RDF** — vzácné.

## 4. Fyzická vs. lineární adjacence (RAS/CAS) — past pro coupling testy

Toto je netriviální bod, který ovlivní jak hodnocení testu, tak budoucí emulaci:

Z80 vydá 16bitovou adresu, ale 4164 má jen **8 adresových pinů** — řadič ji
**multiplexuje**: 8 bitů jako řádek (při RAS), 8 bitů jako sloupec (při CAS).
Takže **fyzická poloha buňky v matici 128×512 závisí na tom, jak jsou adresní
bity rozděleny na řádek/sloupec.**

Důsledek: **lineárně sousední adresy (A a A+1) NEjsou nutně fyzicky sousední
buňky.** Mapování adresních bitů na řádek/sloupec dělají dva multiplexery 74LS257
(D19, D20) a je „zamíchané" — kompletní tabulka je v §8. Řádek (RAS) = nízkých
7 bitů A0–A6 přeházených, sloupec (CAS) = A7–A13 přeházené; horní bity (AM7) jsou
stránkované přes PROM D27 a v rámci jedné 16KB stránky konstantní.

### Konkrétní podmínky fyzické adjacence

Každý adresní bit padne buď do řádku, nebo do sloupce — nikdy do obou. Řádkový LSB
(AM0 při RAS) je **A5**, sloupcový LSB (AM0 při CAS) je **A10**. Z toho pro buňky
v **témž čipu**:

- **Svislý soused** (stejný sloupec, řádek ±1): překlop A5 → adresy **X a X ⊕ 0x20**
- **Vodorovný soused** (stejný řádek, sloupec ±1): překlop A10 → **X a X ⊕ 0x400**

Obě dvojice leží uvnitř téže 16KB stránky (A5 i A10 jsou pod A14), takže bez
komplikací s pagingem. Fyzická „šachovnicová" parita buňky = **A5 ⊕ A10**.

### Proč P1 nedělá fyzickou šachovnici

P1 volí `55H`/`AAH` podle parity adresy = **A0**. Jenže A0 je **řádkový bit 2**
(váha 4), ne LSB. Takže:

- Uložená hodnota závisí jen na A0 → fyzicky vznikají **vodorovné pruhy vysoké
  4 řádky**, konstantní přes sloupce — **ne šachovnice**.
- **Fyzicky sousední buňky mají v P1 stejnou hodnotu** (soused přes A5 nebo A10 má
  totéž A0) → P1 reálnou sousedskou coupling vazbu prakticky nevystaví.
- Lineárně po sobě jdoucí adresy jsou od sebe fyzicky 4 řádky — sweep jede maticí
  „přeskakovaně".

Pro skutečnou fyzickou šachovnici by se vzor musel volit podle **A5 ⊕ A10**.

### Důsledek pro test a emulátor

„CF dle fyzické adjacence" (§6) se tím upřesňuje na konkrétní recept: generovat
sousední páry přes `⊕0x20` (svisle) a `⊕0x400` (vodorovně), nebo přidat
checkerboard s paritou `A5 ⊕ A10`. Totéž je přesný předpis pro **injekci coupling
poruchy podle fyzické topologie** v emulátoru: když emulátor umí injektovat CF mezi
fyzicky sousedními buňkami, ověříme, jestli ji test (v lineárním prostoru) chytí.

## 5. Refresh na Ondrovi a retenční test

Tahle sekce prošla zásadní revizí poté, co se podařilo dohledat typ čipu, jeho
datasheet a ověřit chování reálného HW. (Původně tu byla chybná úvaha, že Ondra
potřebuje 256cyklový refresh a generuje „8. bit" hardwarem — viz oprava níže.)

### Čip a jeho regenerace

Ondra osazuje **К565РУ5Г** (sovětský ekvivalent 4164), 64 kbit × 1. Z datasheetu:

- regenerace přes **RAS-only** cyklus (RAS=0, CAS=1, podle pravdivostní tabulky),
- **perioda regenerace ≥ 2 ms**.

Těch **2 ms je signatura 128cyklové/2ms třídy** DRAM → k regeneraci celého pole
stačí **128 RAS cyklů se 7bitovou řádkovou adresou A0–A6**. 8. bit (A7) je při
regeneraci *don't-care*.

> **Obecný princip (rodina 4164).** Tvrdá konstanta je *tempo* regenerace, ne doba:
> 128 cyklů / 2 ms = 256 cyklů / 4 ms = **jeden RAS-refresh cyklus ~každých
> 15,6 µs**. Perioda i šířka adresy plynou z **počtu regeneračních řádků**:
> 128 řádků = 2⁷ → 7 bitů → 2 ms; 256 řádků = 2⁸ → 8 bitů → 4 ms. „2 ms" a
> „7 bitů" tedy jdou spolu proto, že obojí je důsledek 128 řádků — ne že by jedno
> způsobovalo druhé. Rozhodující je počet cyklů / organizace matice, ne čas sám.

### Jak refresh běží na Ondrovi

Klíč: regeneraci dělá **cokoli, co protočí řádkovou adresu A0–A6 přes RAS** (řádek
= nízkých 7 bitů, §8). Stačí projet ≥128 po sobě jdoucích adres do 2 ms. Ondra má
na to **dva komplementární zdroje a jeden je vždy aktivní:**

| Režim | CPU | `R` | Kdo regeneruje |
|-------|-----|-----|----------------|
| **VEN=0** (běží test) | běží (i `HALT`) | protáčí se | **registr `R`** (DMA vypnuté) |
| **VEN=1** (kreslí obraz) | zastaven při DMA | zmrazen | **DMA scan** |

**VEN=0 → registr `R`.** Při každém M1 cyklu procesor U880/Z80 vystaví A0–A6 a
udělá RAS — plný cyklus 128 hodnot ~256 µs, hluboko pod 2ms oknem. Sám stačí na
kompletní regeneraci 128cyklového čipu, bez přídavné HW logiky. Funguje i během
`HALT` (procesor pořád natahuje HALT opcode → M1/RFSH běží). Empiricky:
`DI` + `HALT` + `VEN=0` paměť drží donekonečna (ven přes NMI).

**VEN=1 → DMA scan.** Video DMA zastaví procesor přes BUSRQ/BUSAK na **celý snímek**
(včetně zatemnění a zpětných běhů — sběrnici drží pořád), takže `R` je zmrazený
**>16 ms**. Regeneraci dělá samotný sken, ale **jen ~jednou na řádek za snímek**:
během jedné obrazové řádky je řádková adresa (A0–A6) **konstantní** (vodorovně se
protáčí sloupcová adresa = horní bajt), a mění se až mezi řádkami. Za snímek tak
sken projede všech 128 řádků právě **jednou** (~16 ms) — to je **8× nad 2ms spec**
a funguje jen proto, že **reálná retence К565РУ5 při pokojové teplotě je mnohem
delší** než garantované minimum 2 ms. (Při vyšší teplotě by to mohlo být na hraně.)

Dva důsledky:

- **VEN refresh nezastaví.** Gejtuje jen video DMA. Při VEN=0 regeneruje `R` (v
  rámci spec), při VEN=1 (kdy je `R` zmrazený) regeneruje sken ~jednou za snímek
  (mimo spec, ale reálně to stačí) — jeden ze zdrojů jede vždy. README má tedy
  pravdu, že refresh „nelze softwarově zastavit". (Důsledek pro retenční test:
  R-starvation musí běžet s **VEN=0**, jinak by ho sken obešel — což test dělá.)
- **8. bit (AM7) se na refreshi nepodílí.** Na Ondrovi ho generuje dekódovací PROM
  D27 (přestránkované A14/A15), muxovaný 74LS257 — slouží jen k *normální adresaci
  a stránkování*, při regeneraci je don't-care (viz §8).

### Retenční test PŘESTO lze udělat (R-starvation)

Refresh sice softwarově *zastavit* nejde (M1 cykly běží pořád), ale jde ho
**přesměrovat** pořád na stejných pár řádků — zbytek vyhladovět:

```asm
    xor a            ; A = 0
hlad:
    ld r,a           ; R = 0 → refresh pořád dokola jen řádky {0,1,2}
    jr hlad          ; řádky 3–127 nikdy → po >2 ms ztrácejí obsah
```

Postup: naplň RAM vzorem → spusť hladovku z ROM po kalibrovanou dobu T → přečti
zpět a porovnej. Buňky, které do T ztratily obsah, jsou retenčně slabé.

Háčky:

- **Slepé místo:** řádky, přes které `R` během resetů přejede ({0,1,2} u tohoto
  loopu), se nehladoví → druhý průchod s jiným A je pokryje.
- **Hladoví všechno stejně** → není to „najdi buňky slabší než spec", ale „zapiš,
  počkej T, přečti". Zdravý čip drží ≥2 ms (spec), reálně desítky–stovky ms; slabá
  buňka spadne dřív. Nutná **kalibrace T**, je **teplotně závislá** → měkký verdikt.
- Kód musí běžet **z ROM** a během čekání se **nesmí sáhnout do testované RAM**
  (přístup řádek obnoví a chybu zamaskuje). Zásobník je v RAM → dělat bez
  zásobníku, nebo brát jeho blok jako další slepé místo.
- Na měření T je čistší **8253 (D33)**, který běží nezávisle, než počítat instrukce.

To by bylo reálné rozšíření testu o pokrytí **DRF** (dnes ❌, viz §6) — možný
průchod **P6 (retence)**. Pro **emulaci** je refresh jinak jedno: retenci modelujeme
abstraktně (buňka „weak" ztratí hodnotu po simulovaném čase/počtu přístupů).

## 6. Co současný test (P1–P5) pokrývá a kde jsou mezery

| Porucha | Pokrytí | Poznámka |
|---------|---------|----------|
| SAF | ✅ plně | P1, P3 |
| TF | ✅ plně | P3, P4 |
| AF (vč. cross-range alias) | ✅ silně | P2 + velký rozsah fáze 2 |
| CF nelinkované | ✅ | P3 |
| CF linkované | ✅ | P4 |
| CF data-background | ✅ | P5 (4 pozadí) |
| CF dle *fyzické* adjacence | ⚠️ částečně | testuje lineární adjacenci, ne RAS/CAS topologii (§4) |
| **DRF (retenční)** | ❌ zatím | **lze doplnit** jako P6 (R-starvation, §5) |
| NPSF | ❌ | okrajová relevance |

## 7. Most k emulátoru

Pro účel „otestovat náš RAM test v emulátoru" z toho plyne, **kam fault injection
patří a co má umět modelovat**:

1. **Vrstva**: injekce musí sedět v paměťové vrstvě emulátoru (JOndra `Memory` —
   čtení/zápis bajtu), protože tam test pozoruje výsledek přes Z80.
2. **Bit-slice model**: porucha se definuje na úrovni **(čip = bit, buňka =
   adresa)**, ne na úrovni bajtu. Vadný čip = vadný bit *N* napříč adresami.
3. **Minimální užitečná sada poruch k injekci**, seřazená podle poměru
   přínos/náročnost:
   - **SAF** (bit *N* na adrese A trvale 0/1) — triviální, ověří `blink_diag`
     i sériový výpis.
   - **AF** (zaseklá adresní/RAS/CAS linka, alias) — ověří P2 a cross-range
     logiku fáze 2.
   - **TF** (přechod jen jedním směrem) — ověří P3/P4.
   - **CF** (zápis na adresu A ovlivní bit *N* na adrese B) — ověří P3/P4/P5;
     volitelně podle fyzické topologie.
   - **DRF** (buňka ztratí hodnotu po čase/počtu přístupů) — s aktuálními průchody
     P1–P5 projde i s vadnou buňkou (demonstruje mezeru); zároveň by ověřil
     případný retenční průchod P6 (R-starvation, §5).

To je úroveň, na které má smysl emulátor rozšířit.

## 8. Paměťový subsystém Ondry (ze schématu rev. 2.0)

Reference dohledaná ze schématu SPO 186 a z dumpu PROM — užitečná pro emulátor
i pro pochopení adresace a refreshe.

- **RAM:** 8× **К565РУ5Г** (4164-ekvivalent, 64 kbit × 1), jeden čip na datový bit.
  Mapování čip→bit (částečně odečteno z osazení D10–D17): D10→bit3, D11→bit1,
  D12→bit7, D14→bit0, D15→bit4, D16→bit2; zbylé dva čipy nesou bity 5 a 6.
  `blink_diag` blikne jeden čip = jeden bit.
- **CPU:** **U880D** (klon Z80), 2 MHz; `RFSH` = pin 28.
- **Adresový mux:** 2× **74LS257** (D19, D20) — multiplexují A0–A15 na AM0–AM7
  (řádek/sloupec). Mapování je „zamíchané" (ne A0–A7 = řádek), proto lineárně
  sousední adresy nejsou fyzicky sousední (§4). Kompletní mapování:

  | AM | Řádek (RAS) | váha | Sloupec (CAS) | váha |
  |----|-------------|------|---------------|------|
  | AM0 | **A5** | 1 | **A10** | 1 |
  | AM1 | A2 | 2 | A11 | 2 |
  | AM2 | A0 | 4 | A9 | 4 |
  | AM3 | A6 | 8 | A7 | 8 |
  | AM4 | A1 | 16 | A13 | 16 |
  | AM5 | A4 | 32 | A8 | 32 |
  | AM6 | A3 | 64 | A12 | 64 |
  | AM7 | A14 (paged) | 128 | A15 (paged) | 128 |

  Řádek = **7 bitů A0–A6** přeházených (→ **128 řádků**, přesně tolik, kolik
  protáčí 7bitový registr `R`, §5). Sloupec = **9 bitů**: A7–A13 přeházené
  (AM0–AM6 při CAS) + stránkované A15 (AM7 při CAS) + stránkované A14 (osmý
  RAS-pin AM7) — u 128řádkového čipu totiž osmý RAS-pin **nepatří do řádkové
  adresy**, slouží jako horní *sloupcový* bit (CA8) a pro regeneraci je
  don't-care. Celkem **128 × 512** buněk. Řádkový/sloupcový LSB = A5 / A10 →
  fyzická adjacence v §4.
- **AM7** (osmý RAS i CAS pin) **negeneruje CPU, ale PROM D27** (dva její výstupy
  muxované D20) — je to přestránkované A14/A15. U 128řádkového čipu AM7 nepatří do
  řádkové (refresh) adresy, takže pro regeneraci je nepodstatné.
- **Dekodér paměťové mapy:** **D27 = MH74188** (bipolární PROM 32×8). Vstupy:
  A13, A14, A15 + 2 paging bity z řídicího registru D31. Výstupy: /EN, /EN RAM,
  /CE xROM0, /CE xROM1 a dopočítané A14 RAM / A15 RAM (stránkování). Dekóduje po
  8 kB. Dump: `F8 F1 EB EB ED ED EF EF E9 E9 EB EB ED ED EF EF` (+ druhá půlka
  s drobnou odchylkou na pozicích 23 a 31: `EF DF`).
- **Řídicí registr:** **D31 = 74LS174** (zápis přes IOW). Bity: **D0 = povolení
  video DMA** (čítač D37) — to je „VEN"; D1, D2 = výběr stránky do PROM D27;
  D3 = výstup na MGF; D4, D5 = výběr v 8253.
- **Generování video adresy:** 8253 **D33** (horní bajt = X) a **D34** (dolní bajt
  = Y) — jejich čítače se během DMA čtou na datovou sběrnici, která je zapojená na
  adresní sběrnici. **D34 je zapojený posunutě o 1 bit** (D0→A7, D1→A0 … D7→A6),
  takže dolní bajt vyjde jako `ROR(255−Y)` — to je **původ „rotace" videopaměti**
  (§9). D33 je zapojený rovně (horní bajt = `255−X/8`).
- **Video sync + pixely:** čítače **D37, D39 (74LS193)** + monostabily **74123
  (D35A/B)** generují H/V synchronizaci; pixely sériově sype dvojice posuvných
  registrů **74LS194 (D8, D9)**. Gejtováno bitem D0 (VEN).
- **Refresh při DMA:** VEN=1 zastaví CPU na celý snímek (`R` zmrazen); sken
  regeneruje ~jednou za snímek (§5). 8253 lze využít i k odměření doby pro
  retenční test (§5).

## 9. Uspořádání videopaměti a původ „rotace"

Videopaměť Ondry je notoricky „divně" uspořádaná (viz *Základní programové
vybavení*, str. 14–16) a komplikuje vykreslovací algoritmy. Proč to tak je:

**Generátor (důležitý kontext):** Ondra nemá video čip. Místo něj jsou **dva 8253
(D33, D34) zapojené „hore nohami"** — generují *současně* synchronizaci i adresu
video RAM (chytrý, patentovaný trik). H0/H1/H2 = horizontála (sloupec/X + H-sync),
V0/V1/V2 = vertikála (řádek/Y + V-sync, dělení 312). **Adresu tvoří vyčtená
hodnota čítače na sběrnici**, bity D4/D5 řídicího registru D31 volí, který čítač
se na adresu pustí. CPU běží jen ~18 % času (`1 − 256/312`, během svislého
zatemnění).

Layout:

- **Oblast:** `0xD800–0xFFFF` = 10240 B = **40 stránek po 256 B** (column-major).
  RAM je v poslední čtvrtině díky pull-upům R42/R43, které při DMA drží A14/A15 = 1.
- **Horní bajt = sloupec** (skupina 8 vodorovných pixelů): `AH = 255 − X/8`,
  sestupně FF…D8. Generuje 8253 **D33** (rovné zapojení).
- **Dolní bajt = svislá pozice:** `AL = ROR(255 − Y)`. Generuje 8253 **D34**.
- **Jeden bajt = 8 vodorovných pixelů**, MSB vlevo (`maska = 2^(7 − X mod 8)`).

**Proč transpozice (Y → dolní bajt):** dolní bajt nese řádkovou adresu DRAM
(A0–A6). Svislý postup skenu tak protáčí řádkovou adresu → sken zároveň regeneruje
DRAM (§5). DMA dělá adresaci scanout *i* refresh z týchž čítačů; cenu platí CPU
složitým přepočtem souřadnic.

**Rotace dolního bajtu — původ vystopován, důvod NEznámý.** Fyzicky vzniká
zapojením datových pinů 8253 D34 na adresní sběrnici posunutým o 1 bit:

| D34 pin | datový bit | adresní linka |
|---------|-----------|---------------|
| 8 | D0 | **A7** |
| 7 | D1 | A0 |
| 6 | D2 | A1 |
| 5 | D3 | A2 |
| 4 | D4 | A3 |
| 3 | D5 | A4 |
| 2 | D6 | A5 |
| 1 | D7 | A6 |

Když se čítač D34 (V = 255−Y) přečte na sběrnici, vyjde `A0=V1, A1=V2 … A6=V7,
A7=V0` = `ROR(V)`, tj. `AL = ROR(255 − Y)` přesně podle dokumentu. **Proč to tak
autoři udělali, se ale nepodařilo zjistit — ani nejpodrobnější dokumentace Ondry
(ondraspo186) důvod nezná** a označuje rotaci za *„ďalšiu zvláštnosť (zámer alebo
zbytočná komplikácia?)"*. Refresh ji nevysvětluje (naopak ho mírně zhoršuje — řádek
se mění po 2 linkách místo po 1, §5), takže zůstává jako nevyřešená zvláštnost
návrhu. (Dřívější domněnka „úspora routingu" byla jen spekulace.)

## Zdroje

- [Fault Models for Memories — Vijay Sontakke (Medium)](https://medium.com/@vijay.n.sontakke/fault-models-for-memories-fe883b022380)
- [Space of DRAM Fault Models and Corresponding Testing — Van de Goor (ResearchGate)](https://www.researchgate.net/publication/221340025_Space_of_DRAM_Fault_Models_and_Corresponding_Testing)
- [Fault Models for Embedded-DRAM Macros (ACM DAC 2009)](https://dl.acm.org/doi/pdf/10.1145/1629911.1630097)
- [March algorithm (Wikipedia)](https://en.wikipedia.org/wiki/March_algorithm)
- [4164 Class RAM Chip — 128cycle/2ms Type (minuszerodegrees.net)](https://minuszerodegrees.net/memory/4164/4164_128row.htm)
- [Examples of 4164 class RAM chips (minuszerodegrees.net)](https://www.minuszerodegrees.net/memory/4164.htm)
- [Dynamic RAM Refresh (cpctech / CPCWiki)](https://cpctech.cpcwiki.de/docs/ramref.html)
- [Z80 refresh notes (z80.info)](http://www.z80.info/z80_rfrs.txt)
- [Memory refresh (Wikipedia)](https://en.wikipedia.org/wiki/Memory_refresh)
- [Commodore 64 Troubleshooting Guide — RAM bit↔chip mapping (RetroTechCollection)](https://wiki.retrotechcollection.com/Commodore_64_Troubleshooting_Guide)
- [Datasheet К565РУ5 (eandc.ru) — regenerace ≥ 2 ms, RAS-only](https://eandc.ru/pdf/mikroskhema/k565ru5.pdf)
- [Schéma a popis Tesla Ondra SPO 186 + dump PROM D27 (sapi.cz)](https://sapi.cz/ondra/ondra.php)
- Ondra — Základní programové vybavení (str. 14–16: adresace displeje, `ROR(255−Y)`)
- [Ondra SPO 186 — Grafika / Ako to funguje (8253 „hore nohami", generace adresy)](https://sites.google.com/site/ondraspo186/4-grafika/4-1-ako-to-funguje)
