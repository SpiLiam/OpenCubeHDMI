# OpenCubeHDMI

Sortie HDMI **720p, 1080p et 1920×1440 (4:3)** **avec le son** et **super-résolution Vague II RAISR 12-tap** (0 SDRAM) pour la GameCube, sur une puce Gowin **GW5A-25**. [English version](README.md)

> **Projet qui démarre. Rien n'a encore tourné sur une vraie carte, ni avec une vraie console.**
> Tout ce qui suit est vérifié seulement en simulation (Verilator + `prim_sim.v`) et par l'analyse temporelle statique Gowin EDA. N'achetez rien et ne soudez rien sur cette seule base.

![La mire](docs/test-picture.png)

## Aperçus visuels (simulation Verilator TMDS 10 bits réelle)

### Vague II — Super-résolution RAISR 12-tap temps réel (1440p, 0 SDRAM)

Décodé directement depuis le **flux TMDS 10 bits réel** de `bench_cube` (`PIC_DELAY = 70`) sur des captures natives `1×` (`720×480`) de *Mario Kart: Double Dash!!* (`+1,06 dB Y`) et *The Legend of Zelda: The Wind Waker* (`+2,37 dB Y`) — côte à côte face à `SHARP` et à la référence HD Dolphin 3× :

![Comparaison Vague II RAISR 1440p RTL](docs/wave-ii-raisr.png)

### Presets en un clic, validation 12 jeux & OSD animé

Rendus produits à partir de **12 vraies captures GameCube** (*Mario Kart: Double Dash!!*, *Wind Waker*, *Super Mario Sunshine*, *Luigi's Mansion*, *Metroid Prime*, *Star Fox Adventures*, *Pikmin 2*, *Sonic Heroes*, *Mario Party 5*, *Pokémon Colosseum*, *Tales of Symphonia*, *FF: Crystal Chronicles*) en `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p` — **[rapport visuel presets (`docs/PRESETS.md`)](docs/PRESETS.md)** · **[matrice de compatibilité 12/12 (`docs/COMPATIBILITY.md`)](docs/COMPATIBILITY.md)** :

| Défilement des presets (`HD PURE` → `HD RAISR` → `CRT BVM`) + loupe 4× | Galerie animée 12 jeux Vague II décodée TMDS (`12/12 PASS`) |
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

Les mods HDMI libres habituels sortent l'image native de la console (jusqu'au 480p) et laissent la télé l'agrandir. OpenCubeHDMI l'agrandit directement dans le FPGA avec **moins de 1 ms de latence** et **zéro SDRAM externe**, en **720p, 1080p et 1920×1440 (4:3)**, avec bascule dynamique d'horloge (`3× PLLA + DCS`), **super-résolution Vague II RAISR 12-tap**, **LUT 3D tétraédrique `9³×8` 12 bits** + dithering TPDF, scanlines CRT bloom & masques phosphore, DSP Audio Pro, menu à l'écran 2 pages, persistance Flash SPI NOR, interface USB-C WebSerial et auto-test TV sans soudure.

## Où on en est

| Étape | État |
|---|---|
| Émetteur HDMI 720p / 1080p / 1440p CVT-RB `+H/-V`, 50 et 60 Hz, Auto Game Mode, SPD `0x83`, HDMI 2.1 ALLM `0x81`, GCP `AVMUTE`, mode DVI, Audio Pro 32/48 kHz atomique | vérifié en simulation |
| Lecture du port numérique GameCube : 480p, 480i, 240p (263 et 262 lignes, GBI/Swiss), et en 50 Hz 576p, 576i, 288p (312/313 lignes) | vérifié en simulation |
| Agrandisseur sur tampons de lignes (40 rangées × 720 px, 0 SDRAM, `< 1 ms`) : **4:3 et 16:9**, **`SHARP` / `SMOOTH` / `CRISP` / `ULTRA` (RAISR 12-tap Vague II)**, dé-dithering Bayer 2D + CAS 2D sélectif à 54 MHz, ELA 5 directions latence 0, scanlines CRT bloom & 6 masques, **LUT 3D tétraédrique `9³×8` 12 bits + dithering TPDF**, 5 modes zoom/crop (`INT 2X` sans rebouclage), `BT.601`/`BT.709` 9 bits Full/TV Limited, `BARS`/`GRID`/`PLUGE`/`CHECK` | vérifié en simulation + Gowin STA (Rev A et Rev B) |
| Menu translucide **2 pages / 14 lignes** (7 presets en un clic, toast 2 s, télémétrie `AUD:48/32/NO` + VU-mètres stéréo, 3 profils auto, retour auto 15 s, masquage auto 30 s) + Joybus sans conflit (`L+R+X+Y`, calibration stick `0x41` Origin, reset usine `S2` / `L+R+X+Y+Start` 3 s) | vérifié en simulation |
| Flash SPI NOR 8 Mo (`src/flash_cfg.v`, ping-pong 4 Ko `0x7FE000`/`0x7FF000`, CRC-16-CCITT, sentinel `0x5A`), pont USB-C UART + UI WebSerial (`src/uart_bridge.v`, `tools/opencube-ui.html`), auto-test TV sans soudure (`src/gc_synth.v`, `src/pll_self.v`, `src/top_selftest.v`) | vérifié en simulation |
| Bascule dynamique `148,352 MHz` ↔ `178,022 MHz` (`3× PLLA + DCS`) | vérifié avec les modèles Gowin |
| Essai sur une Sipeed Tang Primer 25K Dock | en attente de la carte |
| Assigner les broches finales (vidéo, audio, Joybus, UART, Flash) et tester sur une vraie console | à faire |
| 480i 3D sans scintillement (SDRAM optionnelle) | à faire |

## Vague II — Super-résolution RAISR 12-tap temps réel (0 SDRAM)

La Vague II remplace le post-filtre `fxaa_lite.v` par un **agrandisseur de luminance appris RAISR / Learned-EASU 12-tap en virgule fixe pure** (1 px/cycle) tenant exactement dans les **56/56 BSRAM** et **26,5/28 DSP** de la GW5A-25 — et fermant **≥ 178,017 MHz (`TNS = 0,000`)** sur **Rev A comme sur Rev B** avec **le même RTL** (`PIC_DELAY = 70`).

### Architecture matérielle

- **`src/raisr_3x.v` (latence 22 cycles après `c_d1`, `+18` cycles vs `mixed`) :**
  - **Classificateur 0-DSP gradient / cohérence / 16 angles** : diviseur restaurateur 4 étages `ratio_q4` + LUT `sq4` 17 entrées (`agx_2`/`agy_2` sur `gx_1`/`gy_1` enregistrés) et encodeur `R3a/R3b` + seuils 11 bits pipelinés.
  - **Mélanges H/V `85/256` pipelinés** : `(5 × 17) / 256` sur 1 additionneur par cycle (registres scalaires, 0 multiplieur).
  - **6× `sdpb16_delay #(.DELAY(12))` 16 bits** : exactement **1 BSRAM physique par banque** (6 BSRAM au total, **0 SSRAM** sur Rev A) en évitant le doublement des `SDPB` 32 bits.
  - **12× `MULT12X12` signés (`6,0 DSP`)** : `PREG` + `OREG` + tampon fabric `p8_f` préservé, arbre d'addition à 2 entrées préservé (`s9 → s10 → s11 → R11b >>> 7`) et **clamp anti-halo strict `[min4, max4]` (`m = 0`) + studio-Y `[16, 235]` en 1 seul niveau**.
- **`src/raisr_rom.v` (généré par `tools/raisr_rom.py`) :** 512 × 12 poids `int8` (`somme == 128` vérifiée sur 512/512 entrées, index `{phase_idx[2:0], angle_bin[3:0], len2_bin[1:0]}`) stockés dans **3× pROM `512×36` synchrones** (3 BSRAM).
- **`src/enlarge.v` & `src/line_buf.v` :** lecture **4 rangées sur cycle libre sans BSRAM additionnelle** dans le tampon circulaire 40 lignes existant (`30 SDPB`), alignement `fcx_pipe` exact 20 cycles et `col_span_r` constant par mode de zoom.
- **`src/pre_filter.v` (`cas_en`) :** conserve le dé-dithering Bayer 2D RGB565 partout, mais n'active le CAS 2D 1× qu'en `CRISP` (`edge54 == 2'd2`) pour éviter tout pré-halo en `ULTRA` / `HD RAISR`.

### Benchmark hors-échantillon (6 jeux jamais vus, entraîné sur 18 jeux 3D Dolphin disjoints)

Évalué en virgule fixe exacte face à la référence Dolphin 3× HD sur 6 jeux mis de côté (*Mario Kart: Double Dash!!*, *Wind Waker*, *Metroid Prime*, *Pikmin 2*, *Sonic Heroes*, *Super Mario Sunshine*) :

| Entrée | Algorithme | PSNR-RGB | PSNR-Y | SSIM-RGB | SSIM-Y | Ratio JAG | Edge-PSNR-Y | Halo |
|---|---|---|---|---|---|---|---|---|
| `gc_ycbcr422` | Vague I (`ultra` / FXAA-lite) | 27,73 dB | 28,62 dB | 0,9045 | 0,9181 | 0,8420 | 19,10 dB | 0,0475 |
| `gc_ycbcr422` | W2 T1 (`MuLUT`) | 29,81 dB | 30,92 dB | 0,9299 | 0,9444 | 0,6611 | 21,52 dB | 0,0102 |
| `gc_ycbcr422` | W2 T2 (`FSR-EASU`) | 29,82 dB | 30,94 dB | 0,9300 | 0,9434 | 0,6514 | 21,60 dB | 0,0059 |
| `gc_ycbcr422` | **B1 (`RAISR m=0`, implémenté)** | **29,93 dB (`+2,20`)** | **31,08 dB (`+2,45`)** | **0,9314** | **0,9451** | **0,6565 (`-22,0 %`)** | **21,71 dB (`+2,61`)** | **0,0071 (`-85 %`)** |
| `gc_rgb565_bayer` | Vague I (`ultra` / FXAA-lite) | 26,91 dB | 28,00 dB | 0,8972 | 0,9135 | 0,9094 | 18,98 dB | 0,0417 |
| `gc_rgb565_bayer` | W2 T2 (`FSR-EASU`) | 28,65 dB | 30,00 dB | 0,9037 | 0,9303 | 0,6965 | 21,50 dB | 0,0052 |
| `gc_rgb565_bayer` | **B1 (`RAISR m=0`, implémenté)** | **28,76 dB (`+1,85`)** | **30,16 dB (`+2,16`)** | **0,9076** | **0,9346** | **0,7178 (`-21,1 %`)** | **21,61 dB (`+2,63`)** | **0,0062 (`-85 %`)** |

### Validation RTL 1440p TMDS 10 bits sur vrais jeux (`PIC_DELAY = 70`)

| Jeu (480p → 1920×1440) | `SHARP` (RGB / Y) | **Vague II `RAISR` (RGB / Y)** | Gain (`ΔY` / `ΔRGB`) | Alignement |
|---|---|---|---|---|
| *Mario Kart: Double Dash!!* | 25,58 dB / 27,83 dB | **26,41 dB / 28,89 dB** | **`+1,06 dB Y`** / `+0,83 dB RGB` | `(1, 0)` (identique `SHARP` et `RAISR`) |
| *The Wind Waker* | 28,13 dB / 30,81 dB | **29,83 dB / 33,18 dB** | **`+2,37 dB Y`** / `+1,71 dB RGB` | **`(0, 0)` exact** |

## Les 7 presets en un clic

Accessibles depuis **OSD Page 2 `[2/2]` → `PRESET`** (**`L` / `R` / `Z`** pour changer de page), ou instantanément en **USB-C WebSerial** (`tools/opencube-ui.html`, commandes UART `q1..q7`). Toute retouche manuelle d'un réglage image repasse automatiquement sur `CUSTOM` (`0`). Valeurs conformes à `src/menu.v` :

| ID / UART | Nom OSD | `EDGES` | `SCAN` | `MASK` | `COLOR` (LUT 3D) | `ZOOM` | Usage recommandé |
|---|---|---|---|---|---|---|---|
| `0` | `< CUSTOM >` | libre | libre | libre | libre | libre | Réglage manuel personnalisé |
| `1` / `q1` | `< HD PURE>` | `SHARP` | `OFF` | `OFF` | `OFF` | `FIT` | Image numérique pure à pixels carrés, zéro filtre ajouté |
| `2` / `q2` | `<HD ULTRA>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `VIVID` | `FIT` | RAISR 12-tap Vague II + dé-dither Bayer 2D + LUT 3D `VIVID` + TPDF |
| `3` / `q3` | `< CRT PVM>` | `CRISP` | `MED` | `GRILLE` | `CRT 2.4` | `FIT` | Moniteur Trinitron/PVM (scanlines bloom + grille verticale RGB) |
| `4` / `q4` | `< CRT TV >` | `SMOOTH` | `LOW` | `SLOT` | `WARM D55` | `FIT` | Téléviseur cathodique chaleureux (masque slot décalé) |
| `5` / `q5` | `< CRT BVM>` | `SHARP` | `HIGH` | `RGB 3PX` | `CRT 2.4` | `FIT` | Moniteur broadcast défini avec triades phosphore RVB |
| `6` / `q6` | `< GBP LCD>` | `SHARP` | `OFF` | `LCD GRD` | `GBA/GBP` | `GBP` | Game Boy Player (grille LCD + palette portable) |
| `7` / `q7` | `<HD RAISR>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `OFF` | `FIT` | RAISR 12-tap Vague II avec **couleurs neutres** (`color_prof = 0`) |

Tous les presets activent `DEINT = ELA`, `RANGE = FULL (0–255)` et `MATRIX = BT.601`.

## Architecture complète du système

- **Tampons de lignes sans SDRAM (`< 1 ms` de latence) :** `15×` banques `SDPB` `1024×16` (`READ_MODE=1`) par moitié (**30 BSRAM**, **40 rangées × 720 px** — `INT 2X` sans rebouclage en `480p → 1080p`), gating `OCE` par banque et lecture 4 rangées sur cycle libre.
- **Bascule dynamique d'horloge (`src/pll_cube.v`) :** `148,352 MHz` (`54 × 250 / 91`) en 720p (`half=1`) / 1080p et `178,022 MHz` (`54 × 300 / 91`) en 1920×1440 via `3× PLLA + DCS`, filtre de stabilité `wake_cnt` 64 cycles et registres `second_rst` / `locked_r`.
- **Pipeline image (`src/pre_filter.v`, `src/enlarge.v`, `src/raisr_3x.v`, `src/raisr_rom.v`, `src/color_lut3d.v`, `PIC_DELAY = 70`) :** `4:3`/`16:9`, zoom/crop `FIT`/`INT`/`CROP640`/`CROP704`/`GBP`, dé-dithering Bayer 2D + CAS 2D conditionnel (`cas_en` en `CRISP`), `SHARP`/`SMOOTH`/`CRISP`/`ULTRA` (RAISR 12-tap), ELA 5 directions latence 0, matrice 9 bits `BT.601`/`BT.709`, Full/TV Limited, **LUT 3D tétraédrique `9×9×9 × 8` en 12 bits** (`12× pROMX9`) + dithering **TPDF `12 → 8` bits**, scanlines bloom, 6 masques phosphore et mires `BARS`/`GRID`/`PLUGE`/`CHECK`.
- **HDMI 1.4b / 2.1 & Audio Pro (`src/hdmi_tx.v`, `src/cube_sound.v`) :** FIFO audio 4 banques, bascule atomique 32/48 kHz (`N = 4096 / 6144`, bits IEC-60958 dynamiques, `aud_flush`), ACR `~1000 Hz`, watchdog de pause, `0-BCLK` GC / `1-BCLK` Philips I2S, routage `STEREO`/`SWAP`/`MONO`/`MUTE`, gain `-12..+12 dB` (bypass bit-exact à `0 dB`), soft-clipper 3 étages (`±24576`), VU-mètre crête/clip, AVI Auto Game Mode & Underscan, SPD `0x83`, ALLM `0x81`, GCP `AVMUTE`, polarité CVT-RB `+H/-V` en 1440p et mode DVI.
- **OSD 2 pages, Flash, UART & Auto-test (`src/menu.v`, `src/menu_view.v`, `src/pad.v`, `src/flash_cfg.v`, `src/uart_bridge.v`, `src/gc_synth.v`) :**
  - **Page 1 :** `SCREEN`, `ASPECT`, `EDGES`, `SCAN`, `MASK`, `DEINT`, `RANGE`, `HDMI`, `TEST`, `OK`.
  - **Page 2 :** `PRESET` (1..7), `COLOR`, `ZOOM`, `MATRIX`, `AUDIO`, `GAIN`, `I2S`, `AUTO PROF`, `SAVE`, `DEFAULTS`.
  - Joybus sans conflit (`L+R+X+Y` 1 s, raccourcis `L+R+X+Y+D-pad`, `L`/`R`/`Z` changement de page, calibration stick `0x41` Origin, tolérance `±25 %`, anti-glitch EMI, reset usine `S2` / `L+R+X+Y+Start` 3 s).
  - Flash SPI NOR 8 Mo ping-pong (`0x7FE000`/`0x7FF000`, magic `0xC5`, CRC-16-CCITT, sentinel `0x5A`, abort `< 20 µs` si vide).
  - Pont USB-C UART (`115200 8N1`, `?` 69 octets, `q1..q7`, `s`, `X`) + UI WebSerial autonome (`tools/opencube-ui.html`) + auto-test TV sans soudure (`50 MHz → 54,000 MHz`).

## Chiffres vérifiés

### Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, Vague II `PIC_DELAY = 70`, même RTL exact pour Rev A et Rev B)

Contrainte `src/cube.sdc` (`clk = 178,017 MHz`, `clk54 = 53,999 MHz`) :

| Mesure | Rev A | Rev B |
|---|---|---|
| **Fréquence max `clk`** *(cible `178,017 MHz`)* | **`178,114 MHz`** (`TNS = 0,000`) | **`178,174 MHz`** (`TNS = 0,000`) |
| **Fréquence max `clk54`** *(cible `53,999 MHz`)* | **`74,540 MHz`** (`TNS = 0,000`) | **`77,319 MHz`** (`TNS = 0,000`) |
| **Violations timing (Setup / Hold)** | **`0 / 0`** | **`0 / 0`** |
| **Consommation totale** | **`505,929 mW`** | **`505,954 mW`** |
| **BSRAM** *(blocs 18 Kb)* | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) |
| **DSP** | **`26,5 / 28` (`95 %`)** (`25 MULT12X12 + 1 MULTADDALU12X12 + 13 MULTALU27X18`) | **`26,5 / 28` (`95 %`)** (`25 MULT12X12 + 1 MULTADDALU12X12 + 13 MULTALU27X18`) |
| **Logique** | `15 067 / 23 040` (`66 %`) · **`RAM16 = 0`** | `15 551 / 23 040` (`68 %`) · `RAM16 = 45` |
| **Registres** | `16 223 / 23 280` (`70 %`) (`16 202 Logic + 21 I/O`) | `15 474 / 23 280` (`67 %`) (`15 453 Logic + 21 I/O`) |
| **CLS** | `11 064 / 11 520` (`97 %`) | `10 985 / 11 520` (`96 %`) |

### Suite de simulation Docker (`tools/test.sh` + `prim_sim.v` : `1 243 ok / 0 BAD`)

- **Mire HDMI, Auto Game Mode & SPD** (`bench`) : **18/18 ok**.
- **OSD 2 pages, Joybus, preset `HD RAISR`, toast HUD & `menu_view`** (`bench_menu`) : **49/49 ok**.
- **Flash SPI NOR ping-pong & reprise CRC/coupure** (`bench_flash`) : **6/6 ok**.
- **Pont USB-C UART & commandes live** (`bench_uart`) : **17/17 ok**.
- **Auto-test sans soudure `gc_synth → cube` & 48/32 kHz** (`bench_synth`) : **4/4 ok**.
- **Console → écran** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + 8 changements de mode) : **394/394 ok**.
- **Wave D** (`16:9`, ACR `~1000 Hz`, `CRISP`, `ELA`, scanlines, `TV Limited`, `BARS`/`GRID`, pause audio, `1080p → 720p`) : **179/179 ok**.
- **Wave E** (`240p` 262 lignes, `32 kHz`, `ALLM 0x81`, `MASK`, `PLUGE`, `CHECK`) : **105/105 ok**.
- **Wave F** (`240p262` 720p/1440p, `SLOT`/`SHADOW`, `PLUGE` 720p/TV, `DVI`, I2S `1-BCLK`, `48↔32 kHz`) : **147/147 ok**.
- **Wave G** (`BT.709`, `RGB 3PX`, `LCD GRID`, `color_lut` 1/5/7, `INT`/`CROP640`/`GBP`) : **162/162 ok**.
- **Wave H Audio Pro** (`SWAP`, `MONO`, `MUTE`, `+6 dB`, `-6 dB`) : **80/80 ok**.
- **Wave I / II** (`INT 2X` 40 lignes, `1080p_ultra`, `1440p_ultra`, `1080p_ultra_vivid` avec RAISR Vague II + LUT 3D 12 bits) : **74/74 ok**.
- **Modèles Gowin (`prim_sim.v`)** : **8/8 ok** (`bench_pll`, `bench_pll_cube` `148,37 / 178,00 / 148,37 MHz`, `bench_top` `3000/3000`, `bench_top_cube` `3000/3000` en 1080p & 1440p, élaboration GW5A `top_selftest`).
- **Validation RTL 1440p sur vrais jeux** (*mkdd*, *ww*, `sharp` & `ultra/RAISR`) : **4/4 ok** (`1 247 ok / 0 BAD` cumulés).
- **Matrice multi-jeux Vague II** (`test/check.py --real`, `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p`) : **[12/12 PASS (`207/207` vérifications)](docs/COMPATIBILITY.md)**.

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
| 1920×1440 (4:3) | ~1,78 Gbit/s | implémenté & validé en simulation + Gowin STA (**`178,114 / 178,174 MHz`** vs `178,017 MHz`, `TNS = 0,000`) |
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
