# OpenCubeHDMI

Sortie HDMI **720p, 1080p et 1920×1440** **avec le son** pour la GameCube, sur une puce Gowin GW5A-25. [English version](README.md)

> **Projet qui démarre. Rien n'a encore tourné sur une vraie carte, ni avec une vraie console.**
> Tout ce qui suit est vérifié seulement en simulation et par l'outil de Gowin. N'achetez rien et ne soudez rien sur cette seule base.

![La mire](docs/test-picture.png)

### Presets Vague I, validation multi-jeux & OSD (simulation Verilator TMDS réelle)

Rendus produits à partir de **12 vraies captures GameCube** (*Mario Kart: Double Dash!!*, *Wind Waker*, *Super Mario Sunshine*, *Luigi's Mansion*, *Metroid Prime*, *Star Fox Adventures*, *Pikmin 2*, *Sonic Heroes*, *Mario Party 5*, *Pokémon Colosseum*, *Tales of Symphonia*, *FF: Crystal Chronicles*) en `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p` — **[rapport visuel Vague I (`docs/PRESETS.md`)](docs/PRESETS.md)** · **[matrice de compatibilité 12/12 (`docs/COMPATIBILITY.md`)](docs/COMPATIBILITY.md)** :

| Défilement des presets (`HD PURE` → `CRT BVM`) + loupe 4× | Galerie animée 12 jeux décodée TMDS (`12/12 PASS`) |
|---|---|
| ![Démo des presets](docs/presets-demo.gif) | ![Galerie 12 jeux](docs/games-showcase.gif) |

| Parcours du menu OSD réel (`PRESET < CRT PVM >`) |
|---|
| ![Tour de l'OSD](docs/osd-tour.gif) |

### Menu à l'écran (simulation)

Rendus générés directement depuis `src/menu_view.v`, `src/menu_text.v` et le mélange translucide exact de `src/cube.v` sur l'image simulée `480p → 1080p` :

| Page 1 — Image & sortie | Page 2 — Couleur, Zoom, Audio Pro & Flash |
|---|---|
| ![OSD Page 1](docs/osd-page1.png) | ![OSD Page 2](docs/osd-page2.png) |
| **Confirmation 15 s** | **Toast changement de mode 2 s** |
| ![OSD Confirmation](docs/osd-confirm.png) | ![OSD Toast](docs/osd-toast.png) |

## Pourquoi

Les mods HDMI libres habituels sortent l'image de la console telle quelle, jusqu'au 480p, et c'est la télé qui l'agrandit. OpenCubeHDMI l'agrandit directement dans le FPGA avec moins de **1 ms de latence** (sans besoin de SDRAM pour la mise à l'échelle par tampons de lignes), en **720p, 1080p et 1920×1440 (4:3)**, avec bascule dynamique d'horloge (`3× PLLA + DCS`), LUT couleur 1D, DSP Audio Pro, menu à l'écran 2 pages, persistance Flash SPI NOR, interface USB-C WebSerial et auto-test TV sans soudure.

## Où on en est

| Étape | État |
|---|---|
| Émetteur HDMI 720p / 1080p / 1440p CVT-RB `+H/-V`, 50 et 60 Hz, Auto Game Mode, SPD `0x83`, HDMI 2.1 ALLM `0x81`, GCP `AVMUTE`, mode DVI, Audio Pro 32/48 kHz atomique | bon en simulation |
| Lecture du port numérique GameCube : 480p, 480i, 240p (263 et 262 lignes, GBI/Swiss), et en 50 Hz 576p, 576i, 288p (312/313 lignes) | bon en simulation |
| Agrandissement calé sur la console : **4:3 et 16:9**, **`SHARP` / `SMOOTH` / `CRISP` / `ULTRA`**, **dé-dithering Bayer 2D + CAS 2D à 54 MHz**, **FXAA-lite ±3 px**, **ELA 5 directions latence 0**, **scanlines CRT bloom & 6 masques**, **LUT 3D tétraédrique `9³×8` 12 bits + dithering TPDF**, **5 modes zoom/crop** (`INT 2X` sans rebouclage sur 40 lignes), **`BT.601` / `BT.709` 9 bits Full / TV Limited**, mires `BARS` / `GRID` / `PLUGE` / `CHECK` | bon en simulation |
| Menu translucide **2 pages / 14 lignes** style GameCube (20 réglages + toast mode 2 s + télémétrie `AUD:48/32/NO` & VU-mètres stéréo + profils auto par mode + retour auto 15 s + masquage auto 30 s), Joybus auto-calibrant (`L+R+X+Y`, raccourcis `L+R+X+Y+D-pad`, calibration stick `0x41` Origin, reset usine `S2` au boot / `L+R+X+Y+Start` 3 s) | bon en simulation |
| Sauvegarde en Flash SPI NOR 8 Mo (`src/flash_cfg.v`, ping-pong 4 Ko `0x7FE000`/`0x7FF000`, CRC-16-CCITT, sentinel `0x5A`), pont USB-C UART (`src/uart_bridge.v` + `tools/opencube-ui.html`), et auto-test TV sans soudure (`src/gc_synth.v` + `src/pll_self.v` + `src/top_selftest.v`) | bon en simulation |
| Bascule dynamique `148,352 MHz` ↔ `178,022 MHz` (`3× PLLA + DCS`) | bon avec les modèles Gowin |
| Essai sur une Sipeed Tang Primer 25K Dock | en attente de la carte |
| Choisir les broches finales (port vidéo, audio, manette) et brancher une vraie console | à faire |
| 480i 3D sans scintillement (SDRAM optionnelle) | à faire |

### Fonctionnalités & architecture

- **Tampons de lignes sans SDRAM (`< 1 ms` de latence) :** `15×` banques `SDPB` `1024×16` (`READ_MODE=1`) par moitié (**30 BSRAM** au total, tampon circulaire **40 rangées × 720 px** — corrige définitivement le rebouclage `INT 2X` en `480p → 1080p` !) avec gating `OCE` par banque.
- **Bascule dynamique d'horloge :** `pll_cube.v` génère `148,352 MHz` (`54 × 250 / 91`) pour le 720p (`half=1`) / 1080p et `178,022 MHz` (`54 × 300 / 91`) pour le 1920×1440 via `3× PLLA + DCS`, avec filtre de stabilité `wake_cnt` 64 cycles et registres `second_rst` / `locked_r`.
- **Traitement d'image Vague I (`src/pre_filter.v`, `src/enlarge.v`, `src/fxaa_lite.v`, `src/color_lut3d.v`, `PIC_DELAY = 67`) :**
  - **Format & Zoom/Crop :** `4:3` et `16:9` plein écran (bord à bord en 720p / 1080p), plus **`FIT` / `INT` / `CROP640` / `CROP704` / `GBP`** (mise à l'échelle entière `240×160`).
  - **Pré-filtre 54 MHz (`pre_filter.v`) :** dé-dithering Bayer 2D RGB565 + accentuation luma CAS 2D isotrope sans halo avant stockage en ligne.
  - **Bords & anti-aliasing :** `SHARP`, `SMOOTH`, **`CRISP`** (Catmull-Rom 4-tap borné + chroma snap guidé par Y), et **`ULTRA`** (ajoute **`fxaa_lite.v`** ±3 px sur 6× `SDPB` `2048×8`, 0 DSP).
  - **Désentrelacement (`480i` / `576i`) :** Bob ou **ELA 5 directions latence 0**.
  - **Couleurs, LUT 3D & TPDF :** matrice **`BT.601` / `BT.709` 9 bits**, mode **Full `0–255`** ou **TV Limited `16–235`**, **LUT 3D tétraédrique `9×9×9 × 8` en 12 bits** sans conflit (`12× pROMX9` : `OFF` / `CRT 2.4` / `JP 9300K` / `WARM D55` / `GBA/GBP` / `BOOST` / `VIVID` / `DMG`) et **dithering TPDF `12 → 8` bits** supprimant le banding sur les ciels et dégradés.
  - **Scanlines CRT & masques phosphore :** profil cosinus surélevé calé sur les rangées console (`OFF` / `LOW` / `MED` / `HIGH`) avec **préservation du bloom**, plus masques **`OFF` / `GRILLE` / `SLOT` / `SHADOW` / `RGB 3PX` / `LCD GRID`** (0 DSP/BSRAM supplémentaire).
  - **Mires intégrées :** `BARS`, `GRID`, `PLUGE` (niveaux corrigés 720p/1080p/1440p & Full/TV) et `CHECK`, utilisables même sans signal console.
- **HDMI 1.4b / 2.1 & Audio Pro (`src/hdmi_tx.v`, `src/cube_sound.v`) :**
  - **FIFO audio 4 banques**, **bascule atomique 32 kHz / 48 kHz avec hystérésis** (`N = 4096 / 6144`, bits IEC-60958 dynamiques, `aud_flush`), paquets **ACR exacts à ~1000 Hz** (`CTS ≈ 74176 / 148352 / 178022`), watchdog de pause audio, et mode **`0-BCLK` GC / `1-BCLK` Philips I2S** sélectionnable.
  - **DSP Audio Pro :** routage (**`STEREO` / `SWAP` / `MONO` / `MUTE`** avec rampe douce), gain numérique **`-12..+12 dB`** sur 1 multiplicateur DSP multiplexé (**bypass bit-exact à `0 dB`**), soft-clipper (seuil `±24576`), et **VU-mètre crête/clip** pipeliné.
  - **InfoFrames & synchro :** **AVI Auto Game Mode & Underscan** (`PB1=0x12`, `PB3=0x88/0x84`, `PB5=0x30`, `PB2` explicite `BT.601`/`BT.709`), **SPD `0x83`** (`OpenCube` / `OpenCubeHDMI` / `Game`), **HDMI 2.1 ALLM `0x81`** (avec sortie explicite), **GCP `0x03` `AVMUTE`**, polarité CVT-RB `+H/-V` en 1440p et mode DVI (0 Data Island).
- **OSD 2 pages, Flash, UART & Auto-test sans soudure (`src/menu.v`, `src/menu_view.v`, `src/pad.v`, `src/flash_cfg.v`, `src/uart_bridge.v`, `src/gc_synth.v`) :**
  - Superposition translucide **2 pages / 14 lignes** tenant dans le même unique couple BSRAM `menu_text` + `menu_font` (`DELAY = 67`) :
    - **Page 1 :** `SCREEN`, `ASPECT`, `EDGES`, `SCAN`, `MASK`, `DEINT`, `RANGE`, `HDMI`, `TEST`, `OK`.
    - **Page 2 :** `PRESET` (`CUSTOM` / `HD PURE` / `HD ULTRA` / `CRT PVM` / `CRT TV` / `CRT BVM` / `GBP LCD`), `COLOR`, `ZOOM`, `MATRIX`, `AUDIO`, `GAIN`, `I2S`, `AUTO PROF`, `SAVE`, `DEFAULTS`.
    - Télémétrie `LOCK`/`PAD`/`AUD:48/32/NO` + bargraphes VU stéréo, **toast de changement de mode 2 s** (armé après le premier verrouillage), 3 **profils auto** (`480p/576p`, `480i/576i`, `240p/288p`), CDC atomique figé via `prev_cfg`, retour auto 15 s et masquage auto 30 s.
  - **Joybus sans conflit :** ouverture/fermeture **`L+R+X+Y` 1 s** et raccourcis **`L+R+X+Y+D-pad`** (sans conflit Melee / F-Zero GX / Swiss IGR `L+R+Z`), changement de page **`L`/`R`/`Z`**, auto-calibration stick **`0x41` Origin**, tolérance `±25 %`, rejet glitch EMI 4 échantillons, watchdog déconnexion, et reset usine **`S2` au boot / `L+R+X+Y+Start` 3 s**.
  - **Flash SPI NOR 8 Mo (`flash_cfg.v`) :** double secteur ping-pong 4 Ko (`0x7FE000` / `0x7FF000`), journal append-only 16 o (magic `0xC5`, `{ver, gen}`, payload 80 bits, CRC-16-CCITT, sentinel `0x5A`), arrêt immédiat sur `0xFF` au boot (`< 20 µs` si vide/débranchée).
  - **Pont USB-C UART & UI WebSerial (`uart_bridge.v`, `tools/opencube-ui.html`) :** 115200 8N1 `?` (statut 69 o dont `Q<preset>`), commandes live (`q1..q6` presets en 1 clic), sauvegarde Flash `s`, reset usine `X`, page HTML autonome Chrome/Edge.
  - **Auto-test TV sans soudure (`gc_synth.v`, `pll_self.v`, `top_selftest.v`) :** `50 MHz × 27 / 25 = 54,000 MHz` (0 ppm) alimentant les mires synthétiques `480p`/`240p`/`480i`/`240p262` + NCO audio exact 48/32 kHz (mod 3375).

### Chiffres vérifiés

**Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, contrainte `cube.sdc` à `178,017 MHz`, Vague I `PIC_DELAY = 67`) :**

| Mesure | Rev A | Rev B |
|---|---|---|
| **Fréquence max `clk`** *(cible `178,017 MHz`)* | **`178,055 MHz`** (`TNS = 0.000`) | **`178,124 MHz`** (`TNS = 0.000`) |
| **Fréquence max `clk54`** *(cible `53,999 MHz`)* | **`80,074 MHz`** | **`81,541 MHz`** |
| **Violations timing (Setup / Hold)** | **`0`** (`TNS = 0.000`) | **`0`** (`TNS = 0.000`) |
| **Consommation totale** | **`483,642 mW`** | **`483,500 mW`** |
| **BSRAM** *(blocs 18 Kb)* | **`53 / 56` (`95 %`)** (`39 SDPB + 2 pROM + 12 pROMX9`) | **`53 / 56` (`95 %`)** (`39 SDPB + 2 pROM + 12 pROMX9`) |
| **DSP** | **`20,5 / 28` (`74 %`)** | **`20,5 / 28` (`74 %`)** |
| **Logique / Registres** | `13 089 / 23 040` (`57 %`) · `12 898 / 23 280` (`56 %`) · `RAM16 = 0` | `13 347 / 23 040` (`58 %`) · `11 929 / 23 280` (`52 %`) · `RAM16 = 35` |

**Suite de simulation Docker (`tools/test.sh` + `prim_sim.v`, `1 222` `ok`, `0` `BAD`) :**

- **Mire HDMI, Auto Game Mode & SPD** (`bench`) : OK (`PB1=0x12`, `PB3=0x88`, `PB5=0x30`, SPD `0x83`).
- **OSD 2 pages, Joybus & toast HUD** (`bench_menu`) : **46/46 vérifications OK**.
- **Flash SPI NOR ping-pong & reprise CRC/coupure** (`bench_flash`) : **6/6 vérifications OK**.
- **Pont USB-C UART & commandes live** (`bench_uart`) : **14/14 vérifications OK**.
- **Auto-test sans soudure `gc_synth → cube` & 48/32 kHz** (`bench_synth`) : **4/4 vérifications OK**.
- **Console → écran** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + changements de mode) : **394/394 vérifications OK**.
- **Stress-tests Wave D** (`16:9`, ACR `~1000 Hz`, `CRISP`, `ELA`, scanlines, `TV Limited`, `BARS`/`GRID`, pause audio, bascule `1080p → 720p`) : **179/179 vérifications OK**.
- **Tests Wave E** (`240p` 262 lignes, `32 kHz`, `ALLM 0x81`, `MASK`, `PLUGE`, `CHECK`) : **105/105 vérifications OK**.
- **Tests Wave F** (`240p262` 720p/1440p, `SLOT`/`SHADOW`, `PLUGE` 720p/TV, `DVI`, I2S `1-BCLK`, bascule `48↔32 kHz`) : **147/147 vérifications OK**.
- **Tests Wave G** (`BT.709`, `RGB 3PX`, `LCD GRID`, `color_lut` 1/5/7, zoom `INT`/`CROP640`/`GBP`) : **162/162 vérifications OK**.
- **Tests Wave H Audio Pro** (`SWAP`, `MONO`, `MUTE`, `+6 dB`, `-6 dB`) : **80/80 vérifications OK**.
- **Tests Wave I Ultra-Smooth & LUT 3D** (`ULTRA`, `fxaa_lite`, LUT 3D 12 bits `VIVID`, `INT 2X` 40 lignes sans rebouclage) : **55/55 vérifications OK**.
- **Validation multi-jeux réelle** (`test/check.py --real` sur 12 jeux en `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p`) : **[12/12 PASS (`207/207` vérifications OK)](docs/COMPATIBILITY.md)**.
- **Modèles Gowin** (`prim_sim.v`) : `bench_pll`, `bench_pll_cube` (`148,37 / 178,00 / 148,37 MHz`), `bench_top` (`3000/3000`), `bench_top_cube` (`3000/3000` en 1080p et en 1440p), et élaboration GW5A de `top_selftest` (`ok` avec `-s GSR -s top_selftest`).

L'horloge de l'écran est tirée des 54 MHz de la console (`× 250 / 91` en 720p/1080p, `× 300 / 91` en 1440p) : en 480p et 480i les deux images durent exactement pareil, sans image sautée et avec moins de 1 ms de retard. Pour les autres modes, la bordure invisible s'ajuste légèrement :

| Console | Images / s | Total 720p | Total 1080p | Total 1440p |
|---|---|---|---|---|
| 480p, 480i | 59,94 | 1650 × 750 | 2200 × 1125 | 2000 × 1485 |
| 240p | 59,83 | 1662 × 746 | 2216 × 1119 | 2016 × 1476 |
| 240p (262 lignes) | 60,05 | 1649 × 749 | 2188 × 1129 | 2007 × 1477 |
| 576p, 576i | 50,00 | 1978 × 750 | 2635 × 1126 | 2372 × 1501 |
| 288p | 50,08 | 1954 × 758 | 2652 × 1117 | 2351 × 1512 |

Doutes connus : en 576i, l'ordre des deux demi-images vient des tables de libogc2 et doit être confirmé sur une vraie console. Le `1920×1440` n'est pas un format TV standard : certains écrans peuvent le refuser (le retour auto 15 s protège contre l'écran noir).

## Au-delà du 1080p

La fiche de la puce permet jusqu'à 2,0 Gbit/s par paire de sortie.

| Image, 60 Hz | Par paire | État |
|---|---|---|
| 1280×720 | ~0,74 Gbit/s | implémenté & validé en simulation + Gowin |
| 1920×1080 | 1,49 Gbit/s | implémenté & validé en simulation + Gowin |
| 1920×1440 (4:3) | ~1,78 Gbit/s | implémenté & validé en simulation + Gowin (`178,055 / 178,124 MHz` vs `178,017 MHz`, `TNS = 0.000`) |
| 2560×1440 | ~2,42 Gbit/s | impossible sans puce HDMI externe (ex. MS7210) |

## Matériel pour l'essai

- Sipeed Tang Primer 25K avec sa base (Dock)
- module Sipeed PMOD DVI, sur le connecteur dont les broches sont dans [src/primer25k.cst](src/primer25k.cst)

> **Avertissement important sur les broches :** `src/cube_room.cst` assigne actuellement `clk54` à la broche **`E2`** (l'oscillateur **50 MHz** intégré à la Tang Primer 25K Dock) uniquement pour mesurer la vitesse et la place. Avant de brancher une vraie GameCube, il faudra impérativement déplacer `clk54` vers une broche **`GCLKT` / `PLL_T_IN`** libre (ex. `C11` sur PMOD 1 ou `E11` sur PMOD 2) avec les broches vidéo, audio, Joybus, UART et Flash.

## Fabriquer le fichier de la carte, refaire les contrôles

Les commandes sont dans la [version anglaise](README.md#build-the-file-for-the-board).

## Licence

[CERN-OHL-S-2.0](LICENSE) : on peut utiliser, modifier et vendre, à condition de publier ses modifications sous la même licence.

Projet indépendant, sans lien avec Nintendo ni accord de sa part. GameCube est une marque de Nintendo.
