# OpenCubeHDMI

Sortie HDMI **720p, 1080p et 1920×1440 (4:3)** **avec le son** et **super-résolution Vague III RAISR 16-tap D4** (0 SDRAM) pour la GameCube, sur une puce Gowin **GW5A-25**. [English version](README.md)

> **Projet qui démarre. Rien n'a encore tourné sur une vraie carte, ni avec une vraie console.**
> Tout ce qui suit est vérifié seulement en simulation (Verilator + `prim_sim.v`) et par l'analyse temporelle statique Gowin EDA. N'achetez rien et ne soudez rien sur cette seule base.

![La mire](docs/test-picture.png)

## Aperçus visuels (simulation Verilator TMDS 10 bits réelle)

### Vague III — Super-résolution RAISR 16-tap D4 temps réel (1440p, 0 SDRAM)

Décodé directement depuis le **flux TMDS 10 bits réel** de `bench_cube` (`PIC_DELAY = 67`) sur des captures natives `1×` (`720×480`) de *Mario Kart: Double Dash!!* (`26,56 / 29,05 dB`, `SSIM-Y 0,9275`, spikes `>60` : `35 → 27`) et *The Legend of Zelda: The Wind Waker* (`30,20 / 33,72 dB`, `SSIM-Y 0,9696`, spikes crop `>40` : `5 → 3` vs `GT = 93`) — côte à côte face à `SHARP` et à la référence HD Dolphin 3× :

![Comparaison Vague III RAISR 1440p RTL](docs/wave-iii-raisr.png)

*(Le comparatif Vague II précédent est conservé dans [`docs/wave-ii-raisr.png`](docs/wave-ii-raisr.png).)*

### Presets en un clic, validation 12 jeux & OSD animé

Rendus produits à partir de **12 vraies captures GameCube** (*Mario Kart: Double Dash!!*, *Wind Waker*, *Super Mario Sunshine*, *Luigi's Mansion*, *Metroid Prime*, *Star Fox Adventures*, *Pikmin 2*, *Sonic Heroes*, *Mario Party 5*, *Pokémon Colosseum*, *Tales of Symphonia*, *FF: Crystal Chronicles*) en `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p` — **[rapport visuel presets (`docs/PRESETS.md`)](docs/PRESETS.md)** · **[matrice de compatibilité 12/12 (`docs/COMPATIBILITY.md`)](docs/COMPATIBILITY.md)** :

| Défilement des presets (`HD PURE` → `HD RAISR` → `CRT BVM`) + loupe 4× | Galerie animée 12 jeux Vague III décodée TMDS (`12/12 PASS`) |
|---|---|
| ![Démo des presets](docs/presets-demo.gif) | ![Galerie 12 jeux](docs/games-showcase.gif) |

| Parcours du menu OSD réel (`PRESET <HD RAISR>`) |
|---|
| ![Tour de l'OSD](docs/osd-tour.gif) |

### Menu à l'écran (simulation)

Généré directement depuis `src/menu_view.v`, `src/menu_text.v` et le mélange translucide de `src/cube.v` sur l'image simulée `480p → 1080p` :

| Page 1 — Image & sortie | Page 2 — Preset, Couleur, Zoom, Audio Pro & Flash |
|---|---|
| ![OSD Page 1](docs/osd-page1.png) | ![OSD Page 2](docs/osd-page2.png) |
| **Confirmation 15 s** | **Toast changement de mode 2 s** |
| ![OSD Confirmation](docs/osd-confirm.png) | ![OSD Toast](docs/osd-toast.png) |

## Pourquoi

Les mods HDMI libres habituels sortent l'image native de la console (jusqu'au 480p) et laissent la télé l'agrandir. OpenCubeHDMI l'agrandit directement dans le FPGA avec **moins de 1 ms de latence** et **zéro SDRAM externe**, en **720p, 1080p et 1920×1440 (4:3)**, avec bascule dynamique d'horloge (`3× PLLA + DCS`), **super-résolution Vague III RAISR 16-tap D4**, **LUT 3D tétraédrique `9³×8` 12 bits** + dithering TPDF, scanlines CRT bloom & masques phosphore, DSP Audio Pro, menu à l'écran 2 pages, persistance Flash SPI NOR, interface USB-C WebSerial et auto-test TV sans soudure.

## Où on en est

| Étape | État |
|---|---|
| Émetteur HDMI 720p / 1080p / 1440p CVT-RB `+H/-V`, 50 et 60 Hz, Auto Game Mode, SPD `0x83`, HDMI 2.1 ALLM `0x81`, GCP `AVMUTE`, mode DVI, Audio Pro 32/48 kHz atomique | vérifié en simulation |
| Lecture du port numérique GameCube : 480p, 480i, 240p (263 et 262 lignes, GBI/Swiss), et en 50 Hz 576p, 576i, 288p (312/313 lignes) | vérifié en simulation |
| Agrandisseur sur tampons de lignes (40 rangées × 720 px, 0 SDRAM, `< 1 ms`) : **4:3 et 16:9**, **`SHARP` / `SMOOTH` / `CRISP` / `ULTRA` (RAISR 16-tap D4 Vague III)**, pré-filtre `C3_pre` à 54 MHz (dé-dithering damier Y + dé-striping chroma cosité + CAS 2D sélectif), ELA 3 directions latence 0, scanlines CRT bloom & 6 masques, **LUT 3D tétraédrique `9³×8` 12 bits + dithering TPDF**, 5 modes zoom/crop (`INT 2X` sans rebouclage), `BT.601`/`BT.709` 9 bits Full/TV Limited, `BARS`/`GRID`/`PLUGE`/`CHECK` | vérifié en simulation + Gowin STA (Rev A et Rev B) |
| Menu translucide **2 pages / 14 lignes** (7 presets en un clic, toast 2 s, télémétrie `AUD:48/32/NO` + VU-mètres stéréo, 3 profils auto, retour auto 15 s, masquage auto 30 s) + Joybus sans conflit (`L+R+X+Y`, calibration stick `0x41` Origin, reset usine `S2` / `L+R+X+Y+Start` 3 s) | vérifié en simulation |
| Flash SPI NOR 8 Mo (`src/flash_cfg.v`, ping-pong 4 Ko `0x7FE000`/`0x7FF000`, CRC-16-CCITT, sentinel `0x5A`), pont USB-C UART + UI WebSerial (`src/uart_bridge.v`, `tools/opencube-ui.html`), auto-test TV sans soudure (`src/gc_synth.v`, `src/pll_self.v`, `src/top_selftest.v`) | vérifié en simulation |
| Bascule dynamique `148,352 MHz` ↔ `178,022 MHz` (`3× PLLA + DCS`) | vérifié avec les modèles Gowin |
| Essai sur une Sipeed Tang Primer 25K Dock | en attente de la carte |
| Assigner les broches finales (vidéo, audio, Joybus, UART, Flash) et tester sur une vraie console | à faire |
| 480i 3D sans scintillement (SDRAM optionnelle) | à faire |

## Vague III — RAISR 16-tap 4×4 D4-folded 8 phases & `C3_pre` (0 SDRAM)

La Vague III améliore la Vague II dans le **même budget exact `56/56` BSRAM et `26,5/28` DSP** de la GW5A-25 — avec 3 cycles de latence en moins (`PIC_DELAY = 67`), une consommation réduite (`502,62 / 502,56 mW`), **Rev B à `187,485 MHz`** et **Rev A à `178,075 MHz` (`TNS = 0,000`, `RAM16 = 0`)** avec le même RTL exact, et environ 8 % des CLS libres. Le routeur s'arrête dès que la cible est atteinte, et le même circuit bouge de plusieurs MHz d'une petite modification à l'autre : toujours refaire la synthèse et lire le rapport.

### Architecture matérielle

- **`src/pre_filter.v` (`C3_pre` / `c3ab_best` à 54 MHz) :** remplace les 16× `soft_res` par un dé-dithering damier Bayer Y sélectif + dé-striping vertical chroma `[1,2,1]/4` guidé par `Y` cosité + arrondi zéro-biais `towards_c` (CAS 2D conservé pour `CRISP`).
- **`src/raisr_3x.v` (latence 19 cycles après `c_d1`, `+15` cycles vs `mixed`) :**
  - **8 phases D4-folded `qtr_plus_third` (Set B)** : replie `{0, 1/4, 1/3, 1/2, 2/3, 3/4, 1}` en 8 phases canoniques dans les **mêmes 3× pROM `512×36`** via un permuteur 4×4 D4 à 2 étages et des contrôles `fcx_pre` enregistrés.
  - **16-tap 4×4 complet (`C4a`, 0 DSP supplémentaire)** : **4 poids CSD 3 bits** (`{0, ±2, ±4, ±8}`) packés dans les 12 bits `[35:32]` auparavant inutilisés (`1 056 / 2 048` coins non nuls, `somme == 128`), retardés sur 8 registres scalaires et additionnés en `R11a` avec l'arrondi `+64`.
  - **Blend gradient 2 cycles shift-only + `R2_d4` + `6× sdpb16_delay #(.DELAY(8))`** : `0` SSRAM sur Rev A, `syn_preserve` sur `w6`, capture `cc6_r0/r1/r2` par pROM et réplication `rom_addr_0/1/2`.
- **`src/raisr_rom.v` (`tools/raisr_rom.py`) :** 512 × (`12 int8 + 4 × 3 bits CSD`), `somme == 128` vérifiée sur 512/512 entrées (`5 pROM + 12 pROMX9`).
- **`src/enlarge.v` :** quantification sous-pixel 3 bits `fcy_raw`/`fcx_s0` (`0..6`), `mix_s0..6` et `fcx_pre = fcx_pipe[15]` ; ce qui dépend de la ligne ne change qu'au début d'une ligne (`wr_fill`).

### Benchmark hors-échantillon (6 jeux jamais vus, entraîné sur 18 jeux 3D Dolphin disjoints)

| Mode HDMI réel | Clean `B1 → W3` (PSNR-Y) | Spikes clean (`>60`) | Bayer `B1 → W3` (PSNR-Y) | Spikes Bayer (`>60`) | Victoires |
|---|---|---|---|---|---|
| **1440p (`8/3 × 3`)** | `32,3576 → 32,5246` (**`+0,1670 dB`**) | `15 → 0` | `31,4313 → 31,5875` (**`+0,1562 dB`**) | `22 → 0` | **6 / 6** |
| **1080p 4:3 (`2 × 2,25`)** | `32,5326 → 32,8143` (**`+0,2818 dB`**) | `34 → 0` | `31,5629 → 31,8159` (**`+0,2529 dB`**) | `56 → 0` | **6 / 6** |
| **1080p 16:9 (`8/3 × 2,25`)** | `32,2181 → 32,5695` (**`+0,3514 dB`**) | `35 → 26` | `31,2833 → 31,6245` (**`+0,3412 dB`**) | `49 → 27` | **6 / 6** |

> Mesures faites avec les premiers poids de la Vague III. Depuis, le troisième champ d'adresse est la hauteur du bord (`max(|dx|,|dy|)` à 4 / 8 / 32) et les poids ont été réentraînés : +0,003 à +0,013 dB en moyenne dans ces trois modes sur les mêmes jeux, donc les chiffres restent valables. Les couleurs sont maintenant mélangées de façon bilinéaire en `ULTRA` : +0,02 à +0,30 dB (RVB) sur quatre images de jeu.

### Validation RTL TMDS 10 bits sur vrais jeux (`acd9746`, `PIC_DELAY = 67`)

1440p (`1920×1440`) et 1080p (`1080p 4:3` & `1080p 16:9`, GT Lanczos) décodés directement depuis le **fil TMDS 10 bits** — comparatif `SHARP`, Vague III initiale (`6af8964`) et version actuelle **`acd9746`** (ROM par force d'arête `str-w1080` + chroma lisse en `ULTRA`) :

| Jeu & mode | `SHARP` (RGB / Y) | Vague III `6af8964` (RGB / Y) | **Actuelle `acd9746` (RGB / Y)** | `SSIM` (RGB / Y) | Spikes (`>40` crop / `>60` full) |
|---|---|---|---|---|---|
| *mkdd* **1440p** *(Lanczos)* | `25,363 / 27,627 dB` | `26,295 / 28,783 dB` | **`26,497 / 28,793 dB`** (`+1,133 dB RGB`) | `0,8947 / 0,9246` | `0 → 0` / **`173 → 0`** |
| *mkdd* **1080p 4:3** *(Lanczos)* | `25,594 / 27,860 dB` | `26,484 / 28,951 dB` | **`26,655 / 28,950 dB`** (`+1,061 dB RGB`) | `0,9033 / 0,9303` | `1 → 0` / **`199 → 0`** |
| *mkdd* **1080p 16:9** *(Lanczos)* | `25,655 / 27,949 dB` | `26,378 / 28,800 dB` | **`26,503 / 28,802 dB`** (`+0,848 dB RGB`) | `0,8960 / 0,9245` | `0 → 0` / **`86 → 0`** |
| *ww* **1440p** *(Lanczos)* | `27,826 / 30,494 dB` | `29,774 / 33,166 dB` | **`30,290 / 33,219 dB`** (**`+2,465 dB RGB`**) | `0,9541 / 0,9687` | **`292 → 1`** / **`728 → 2`** |
| *ww* **1080p 4:3** *(Lanczos)* | `28,232 / 30,907 dB` | `30,132 / 33,496 dB` | **`30,600 / 33,523 dB`** (**`+2,367 dB RGB`**) | `0,9596 / 0,9728` | **`261 → 2`** / **`664 → 2`** |
| *ww* **1080p 16:9** *(Lanczos)* | `28,399 / 31,136 dB` | `30,022 / 33,221 dB` | **`30,353 / 33,251 dB`** (**`+1,954 dB RGB`**) | `0,9556 / 0,9697` | **`144 → 0`** / **`280 → 8`** |

## Les 7 presets en un clic

Accessibles depuis **OSD Page 2 `[2/2]` → `PRESET`** (**`L` / `R` / `Z`** pour changer de page), ou instantanément en **USB-C WebSerial** (`tools/opencube-ui.html`, commandes UART `q1..q7`). Toute retouche manuelle d'un réglage image repasse automatiquement sur `CUSTOM` (`0`). Valeurs conformes à `src/menu.v` :

| ID / UART | Nom OSD | `EDGES` | `SCAN` | `MASK` | `COLOR` (LUT 3D) | `ZOOM` | Usage recommandé |
|---|---|---|---|---|---|---|---|
| `0` | `< CUSTOM >` | libre | libre | libre | libre | libre | Réglage manuel personnalisé |
| `1` / `q1` | `< HD PURE>` | `SHARP` | `OFF` | `OFF` | `OFF` | `FIT` | Image numérique pure à pixels carrés, zéro filtre ajouté |
| `2` / `q2` | `<HD ULTRA>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `VIVID` | `FIT` | RAISR 16-tap D4 Vague III + `C3_pre` + LUT 3D `VIVID` + TPDF |
| `3` / `q3` | `< CRT PVM>` | `CRISP` | `MED` | `GRILLE` | `CRT 2.4` | `FIT` | Moniteur Trinitron/PVM (scanlines bloom + grille verticale RGB) |
| `4` / `q4` | `< CRT TV >` | `SMOOTH` | `LOW` | `SLOT` | `WARM D55` | `FIT` | Téléviseur cathodique chaleureux (masque slot décalé) |
| `5` / `q5` | `< CRT BVM>` | `SHARP` | `HIGH` | `RGB 3PX` | `CRT 2.4` | `FIT` | Moniteur broadcast défini avec triades phosphore RVB |
| `6` / `q6` | `< GBP LCD>` | `SHARP` | `OFF` | `LCD GRD` | `GBA/GBP` | `INT` | Game Boy Player, deux lignes par rangée en 1080p (grille LCD + palette portable) |
| `7` / `q7` | `<HD RAISR>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `OFF` | `FIT` | RAISR 16-tap D4 Vague III avec **couleurs neutres** (`color_prof = 0`) |

Tous les presets utilisent `RANGE = FULL (0–255)` et `MATRIX = BT.601`. (`HD ULTRA` et `HD RAISR` laissent `DEINT = OFF` pour `+0,8–1,1 dB` en `480i/576i` ; les autres presets activent `DEINT = ELA`.)

## Architecture complète du système

- **Tampons de lignes sans SDRAM (`< 1 ms` de latence) :** `15×` banques `SDPB` `1024×16` (`READ_MODE=1`) par moitié (**30 BSRAM**, **40 rangées × 720 px** — `INT 2X` sans rebouclage en `480p → 1080p`), gating `OCE` par banque et lecture 4 rangées sur cycle libre.
- **Bascule dynamique d'horloge (`src/pll_cube.v`) :** `148,352 MHz` (`54 × 250 / 91`) en 720p (`half=1`) / 1080p et `178,022 MHz` (`54 × 300 / 91`) en 1920×1440 via `3× PLLA + DCS`, filtre de stabilité `wake_cnt` 64 cycles et registres `second_rst` / `locked_r`.
- **Pipeline image (`src/pre_filter.v`, `src/enlarge.v`, `src/raisr_3x.v`, `src/raisr_rom.v`, `src/color_lut3d.v`, `PIC_DELAY = 67`) :** `4:3`/`16:9`, zoom/crop `FIT`/`INT`/`CROP640`/`CROP704`, pré-filtre `C3_pre` (dé-dithering damier Y + dé-striping chroma cosité + CAS 2D conditionnel `cas_en`), `SHARP`/`SMOOTH`/`CRISP`/`ULTRA` (RAISR 16-tap D4 8 phases), ELA 3 directions latence 0, matrice 9 bits `BT.601`/`BT.709`, Full/TV Limited, **LUT 3D tétraédrique `9×9×9 × 8` en 12 bits** (`12× pROMX9`) + dithering **TPDF `12 → 8` bits**, scanlines bloom, 6 masques phosphore et mires `BARS`/`GRID`/`PLUGE`/`CHECK`.
- **HDMI 1.4b / 2.1 & Audio Pro (`src/hdmi_tx.v`, `src/cube_sound.v`) :** FIFO audio 4 banques, bascule atomique 32/48 kHz (`N = 4096 / 6144`, bits IEC-60958 dynamiques, `aud_flush`), ACR `~1000 Hz`, watchdog de pause, `0-BCLK` GC / `1-BCLK` Philips I2S, routage `STEREO`/`SWAP`/`MONO`/`MUTE`, gain `-12..+12 dB` (bypass bit-exact à `0 dB`), soft-clipper 3 étages (`±24576`), VU-mètre crête/clip, AVI Auto Game Mode & Underscan, SPD `0x83`, ALLM `0x81`, GCP `AVMUTE`, polarité CVT-RB `+H/-V` en 1440p et mode DVI.
- **OSD 2 pages, Flash, UART & Auto-test (`src/menu.v`, `src/menu_view.v`, `src/pad.v`, `src/flash_cfg.v`, `src/uart_bridge.v`, `src/gc_synth.v`) :**
  - **Page 1 :** `SCREEN`, `ASPECT`, `EDGES`, `SCAN`, `MASK`, `DEINT`, `RANGE`, `HDMI`, `TEST`, `OK`.
  - **Page 2 :** `PRESET` (1..7), `COLOR`, `ZOOM`, `MATRIX`, `AUDIO`, `GAIN`, `I2S`, `AUTO PROF`, `SAVE`, `DEFAULTS`.
  - Joybus sans conflit (`L+R+X+Y` 1 s, raccourcis `L+R+X+Y+D-pad`, `L`/`R`/`Z` changement de page, calibration stick `0x41` Origin, tolérance `±25 %`, anti-glitch EMI, reset usine `S2` / `L+R+X+Y+Start` 3 s).
  - Flash SPI NOR 8 Mo ping-pong (`0x7FE000`/`0x7FF000`, magic `0xC5`, CRC-16-CCITT, sentinel `0x5A`, abort `< 20 µs` si vide).
  - Pont USB-C UART (`115200 8N1`, `?` 69 octets, `q1..q7`, `s`, `X`) + UI WebSerial autonome (`tools/opencube-ui.html`) + auto-test TV sans soudure (`50 MHz → 54,000 MHz`).

## Chiffres vérifiés

### Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, Vague III `PIC_DELAY = 67`, même RTL exact pour Rev A et Rev B)

Contrainte `src/cube.sdc` (`clk = 178,017 MHz`, `clk54 = 53,999 MHz`) :

| Mesure | Rev A | Rev B |
|---|---|---|
| **Fréquence max `clk`** *(cible `178,017 MHz`)* | **`178,075 MHz`** (`TNS = 0,000`) | **`187,485 MHz`** (`TNS = 0,000`) |
| **Fréquence max `clk54`** *(cible `53,999 MHz`)* | **`81,381 MHz`** (`TNS = 0,000`) | **`70,154 MHz`** (`TNS = 0,000`) |
| **Violations timing (Setup / Hold)** | **`0 / 0`** | **`0 / 0`** |
| **Consommation totale** | **`502,616 mW`** | **`502,564 mW`** |
| **BSRAM** *(blocs 18 Kb)* | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) |
| **DSP** | **`26,5 / 28` (`95 %`)** (`25 MULT12X12`) | **`26,5 / 28` (`95 %`)** (`25 MULT12X12`) |
| **Logique** | `13 966 / 23 040` (`61 %`) · **`RAM16 = 0`** | `14 221 / 23 040` (`62 %`) · `RAM16 = 33` |
| **Registres** | `14 505 / 23 280` (`63 %`) (`14 484 Logic + 21 I/O`) | `13 744 / 23 280` (`60 %`) (`13 723 Logic + 21 I/O`) |
| **CLS** | `10 572 / 11 520` (`92 %`, 948 libres) | `10 608 / 11 520` (`93 %`, 912 libres) |

### Suite de simulation Docker (`tools/test.sh` + `prim_sim.v` : `1 267 ok / 0 BAD`)

- **Mire HDMI, Auto Game Mode & SPD** (`bench`) : **18/18 ok**.
- **OSD 2 pages, Joybus, preset `HD RAISR`, toast HUD & `menu_view`** (`bench_menu`) : **49/49 ok**.
- **Flash SPI NOR ping-pong & reprise CRC/coupure** (`bench_flash`) : **6/6 ok**.
- **Pont USB-C UART & commandes live** (`bench_uart`) : **17/17 ok**.
- **Auto-test sans soudure `gc_synth → cube` & 48/32 kHz** (`bench_synth`) : **4/4 ok**.
- **Console → écran** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + 8 changements de mode) : **394/394 ok**.
- **Wave D** (`16:9`, ACR `~1000 Hz`, `CRISP`, `ELA`, scanlines, `TV Limited`, `BARS`/`GRID`, pause audio, `1080p → 720p`) : **180/180 ok**.
- **Wave E** (`240p` 262 lignes, `32 kHz`, `ALLM 0x81`, `MASK`, `PLUGE`, `CHECK`) : **105/105 ok**.
- **Wave F** (`240p262` 720p/1440p, `SLOT`/`SHADOW`, `PLUGE` 720p/TV, `DVI`, I2S `1-BCLK`, `48↔32 kHz`) : **147/147 ok**.
- **Wave G** (`BT.709`, `RGB 3PX`, `LCD GRID`, `color_lut` 1/5/7, `INT`/`CROP640`) : **144/144 ok**.
- **Wave H Audio Pro** (`SWAP`, `MONO`, `MUTE`, `+6 dB`, `-6 dB`) : **80/80 ok**.
- **Wave I / II / III** (`INT 2X` 40 lignes, `1080p_ultra` `aligned_mean 10,58`, `1440p_ultra` `aligned_mean 17,27`, `bars 0,67/0,88`, `ramp 0,39/0,48`, `1080p_ultra_vivid` avec RAISR 16-tap D4 Vague III + chroma lisse + LUT 3D 12 bits) : **74/74 ok**.
- **Réglages enregistrés** (`bench_save`) : **15/15 ok**.
- **Changements en direct, chaque ligne lue est la bonne** (`bench_live` : netteté, modes console, zooms) : **18/18 ok**.
- **Chaque ligne garde sa couleur jusqu'à la dernière colonne** (`test/level.py` : 16:9 et 1440p, scanlines, `ULTRA`, `SMOOTH`, `CRISP`) : **8/8 ok**.
- **Modèles Gowin (`prim_sim.v`)** : **8/8 ok** (`bench_pll`, `bench_pll_cube` `148,37 / 178,00 / 148,37 MHz`, `bench_top` `3000/3000`, `bench_top_cube` `3000/3000` en 1080p & 1440p, élaboration GW5A `top_selftest`).
- **Validation RTL 1440p & 1080p sur vrais jeux** (*mkdd*, *ww*, `sharp` & `ultra/RAISR` × `1440p`/`1080p 4:3`/`1080p 16:9`) : **12/12 ok**.
- **Matrice multi-jeux Vague III** (`test/check.py --real`, `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p`) : **[12/12 PASS (`207/207` vérifications)](docs/COMPATIBILITY.md)**.

### Modes console & totaux HDMI

L'horloge de l'écran est tirée des 54 MHz de la console (`× 250 / 91` en 720p/1080p, `× 300 / 91` en 1440p) : même durée d'image exacte, aucune image sautée et moins de 1 ms de retard :

| Console | Images / s | Total 720p | Total 1080p | Total 1440p |
|---|---|---|---|---|
| 480p, 480i | 59,94 | 1650 × 750 | 2200 × 1125 | 2000 × 1485 |
| 240p | 59,83 | 1662 × 746 | 2216 × 1119 | 2016 × 1476 |
| 240p (262 lignes) | 60,05 | 1649 × 749 | 2188 × 1129 | 2007 × 1477 |
| 576p, 576i | 50,00 | 1978 × 750 | 2635 × 1126 | 2372 × 1501 |
| 288p | 50,08 | 1954 × 758 | 2652 × 1117 | 2351 × 1512 |

Doutes connus : en 576i, l'ordre des deux demi-images vient des tables de libogc2 et doit être confirmé sur une vraie console. Le `1920×1440` n'est pas un format TV standard (le retour auto 15 s protège contre l'écran noir).

## Au-delà du 1080p

La fiche technique de la puce autorise jusqu'à 2,0 Gbit/s par paire de sortie.

| Image, 60 Hz | Par paire | État |
|---|---|---|
| 1280×720 | ~0,74 Gbit/s | implémenté & validé en simulation + Gowin STA |
| 1920×1080 | 1,49 Gbit/s | implémenté & validé en simulation + Gowin STA |
| 1920×1440 (4:3) | ~1,78 Gbit/s | implémenté & validé en simulation + Gowin STA (**`178,075 / 187,485 MHz`** vs `178,017 MHz`, `TNS = 0,000`) |
| 2560×1440 | ~2,42 Gbit/s | impossible sans puce HDMI externe (ex. MS7210) |

## Matériel pour l'essai

- Sipeed Tang Primer 25K avec sa base (Dock), **Rev A ou Rev B** (le même RTL ferme le timing sur les deux)
- module Sipeed PMOD DVI, sur le connecteur dont les broches sont dans [src/primer25k.cst](src/primer25k.cst)

> **Avertissement important sur les broches :** `src/cube_room.cst` assigne actuellement `clk54` à la broche **`E2`** (l'oscillateur **50 MHz** intégré à la Tang Primer 25K Dock) uniquement pour mesurer la vitesse et la place. Avant de brancher une vraie GameCube, déplacez impérativement `clk54` vers une broche **`GCLKT` / `PLL_T_IN`** libre (ex. `C11` sur PMOD 1 ou `E11` sur PMOD 2) avec les broches vidéo, audio, Joybus, UART et Flash.

## Compiler & lancer les tests

Les commandes et la carte complète du dépôt sont dans la [version anglaise](README.md#build--test).

## Licence

[CERN-OHL-S-2.0](LICENSE) : on peut utiliser, modifier et vendre, à condition de publier ses modifications sous la même licence.

Projet indépendant, sans lien avec Nintendo ni accord de sa part. GameCube est une marque de Nintendo.
