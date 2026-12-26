# OpenCubeHDMI

Sortie HDMI **720p, 1080p et 1920×1440** **avec le son** pour la GameCube, sur une puce Gowin GW5A-25. [English version](README.md)

> **Projet qui démarre. Rien n'a encore tourné sur une vraie carte, ni avec une vraie console.**
> Tout ce qui suit est vérifié seulement en simulation et par l'outil de Gowin. N'achetez rien et ne soudez rien sur cette seule base.

![La mire](docs/test-picture.png)

## Pourquoi

Les mods HDMI libres habituels sortent l'image de la console telle quelle, jusqu'au 480p, et c'est la télé qui l'agrandit. OpenCubeHDMI l'agrandit directement dans le FPGA avec moins de **1 ms de latence** (sans besoin de SDRAM pour la mise à l'échelle par tampons de lignes), en **720p, 1080p et 1920×1440 (4:3)**, avec bascule dynamique d'horloge (`3× PLLA + DCS`), traitement d'image complet, audio durci et menu à l'écran.

## Où on en est

| Étape | État |
|---|---|
| Émetteur HDMI 720p / 1080p / 1440p, 50 et 60 Hz, Auto Game Mode, son 48 kHz | bon en simulation |
| Lecture du port numérique GameCube : 480p, 480i, 240p, et en 50 Hz 576p, 576i, 288p | bon en simulation |
| Agrandissement calé sur la console : **4:3 et 16:9**, `SHARP` / `SMOOTH` / `CRISP`, **ELA 5 directions**, **scanlines CRT bloom**, **BT.601 9 bits Full / TV Limited**, mires `BARS` / `GRID` | bon en simulation |
| Menu translucide 12 lignes style GameCube (8 réglages + télémétrie + retour auto 15 s), Joybus auto-calibrant (`L+R+Z` 1 s) et boutons de la carte | bon en simulation |
| Bascule dynamique `148,352 MHz` ↔ `178,022 MHz` (`3× PLLA + DCS`) | bon avec les modèles Gowin |
| Essai sur une Sipeed Tang Primer 25K Dock | en attente de la carte |
| Choisir les broches finales (port vidéo, audio, manette) et brancher une vraie console | à faire |
| Sauvegarde des réglages en Flash SPI NOR, 480i 3D sans scintillement (SDRAM optionnelle) | à faire |

### Fonctionnalités & architecture

- **Tampons de lignes sans SDRAM (`< 1 ms` de latence) :** `12×` banques `SDPB` `1024×16` (`READ_MODE=1`) par moitié (**24 BSRAM** au total, tampon circulaire 32 rangées × 720 px).
- **Bascule dynamique d'horloge :** `pll_cube.v` génère `148,352 MHz` (`54 × 250 / 91`) pour le 720p (`half=1`) / 1080p et `178,022 MHz` (`54 × 300 / 91`) pour le 1920×1440 via `3× PLLA + DCS`.
- **Traitement d'image (`src/enlarge.v`) :**
  - **Format :** `4:3` et `16:9` plein écran (bord à bord en 720p / 1080p, AVI `0x28` en 1440p).
  - **Bords / netteté :** `SHARP`, `SMOOTH`, et **`CRISP`** (chroma Catmull-Rom 4-tap + accentuation Y sans halo type CAS).
  - **Désentrelacement (`480i` / `576i`) :** Bob ou **ELA 5 directions fenêtré** (`0` DSP/BSRAM supplémentaire).
  - **Couleurs :** matrice **BT.601 9 bits** (précision doublée : `mean 0,196 / 255` en 1440p 480p), mode **Full `0–255`** ou **TV Limited `16–235`** (bordures pillarbox à `16`).
  - **Scanlines CRT :** profil cosinus surélevé calé sur les rangées console (`OFF` / `LOW` / `MED` / `HIGH`) avec **préservation du bloom** sur les blancs.
  - **Mires intégrées :** `BARS` (8 barres SMPTE + rampe 16 niveaux monotone) et `GRID` (cadre blanc, croix centrale, grille 64 px), utilisables même sans signal console.
- **HDMI 1.4b & audio durci (`src/hdmi_tx.v`, `src/cube_sound.v`) :**
  - **FIFO audio 4 paires**, paquets **ACR exacts à ~1000 Hz** (`N = 6144`, `CTS ≈ 74176 / 148352 / 178022`), watchdog de pause audio, rampe *soft-mute*, `restart` différé hors Data Island.
  - **AVI InfoFrame Auto Game Mode & Underscan** (`PB1=0x12`, `PB3=0x88/0x84`, `PB5=0x30`).
- **Menu OSD & manette (`src/menu.v`, `src/menu_view.v`, `src/pad.v`) :**
  - Superposition translucide 12 lignes avec 8 réglages (`SCREEN`, `ASPECT`, `EDGES`, `SCAN`, `DEINT`, `RANGE`, `TEST`, `OK`), télémétrie en direct, CDC atomique par bascule (`cfg_tog` / `mode_tog`), anti-rebond indépendant 5 ms pour `S1`/`S2`, et retour auto de sécurité après 15 s.
  - Lecteur Joybus auto-calibrant tolérant **`±25 %`** de dérive d'horloge, filtre anti-parasites EMI 4 échantillons et watchdog de déconnexion.

### Chiffres vérifiés

**Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, contrainte `cube.sdc` à `178,027 MHz`) :**

| Mesure | Rev A | Rev B |
|---|---|---|
| **Fréquence max `clk`** *(cible `178,027 MHz`)* | **`194,210 MHz`** (`+0,468 ns`) | **`180,566 MHz`** (`+0,079 ns`) |
| **Violations timing (Setup / Hold / Recovery / Removal / MPW)** | **`0`** (`TNS = 0.000`, MPW `+0,568 ns`) | **`0`** (`TNS = 0.000`, MPW `+0,568 ns`) |
| **Consommation totale** | **`293,164 mW`** | **`293,130 mW`** |
| **BSRAM** *(blocs 18 Kb)* | **`26 / 56` (`47 %`)** (`24 SDPB + 2 pROM`) | **`26 / 56` (`47 %`)** |
| **DSP** | **`7 / 28` (`25 %`)** | **`7 / 28` (`25 %`)** |
| **Logique / Registres** | `5 600 / 23 040` (`25 %`) · `6 253 / 23 280` (`27 %`) · `RAM16 = 0` | `5 782 / 23 040` (`26 %`) · `5 917 / 23 280` (`26 %`) |

**Suite de simulation Docker (`tools/test.sh`, code de sortie `0`, `0` erreur) :**

- **Mire HDMI & Auto Game Mode** (`bench`) : OK (`PB1=0x12`, `PB3=0x88`, `PB5=0x30`).
- **Menu, Joybus & OSD** (`bench_menu`) : **29/29 vérifications OK** (`L+R+Z`, 8 réglages, retour auto 15 s, watchdog déconnexion, skew `±25 %`, rejet glitch EMI 2 cycles, alignement `DELAY=37`).
- **Console → écran** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + changements de mode) : **374/374 vérifications OK**.
- **Stress-tests Wave D** (`16:9` 720p/1080p + ACR `~1000 Hz`, `CRISP`, `ELA` 5 dir., scanlines CRT avec bloom, `TV Limited [16, 235]` y compris bordures pillarbox, `BARS`/`GRID`, pause audio `15 ms`, bascule à chaud `1080p → 720p` sans reset PLL) : **169/169 vérifications OK**.
- **Modèles Gowin** (`prim_sim.v`) : `bench_pll`, `bench_pll_cube` (`148,37 / 178,00 / 148,37 MHz`), `bench_top` (`3000/3000`), `bench_top_cube` (`3000/3000` en 1080p et en 1440p).

L'horloge de l'écran est tirée des 54 MHz de la console (`× 250 / 91` en 720p/1080p, `× 300 / 91` en 1440p) : en 480p et 480i les deux images durent exactement pareil, sans image sautée et avec moins de 1 ms de retard. Pour les autres modes, la bordure invisible s'ajuste légèrement :

| Console | Images / s | Total 720p | Total 1080p | Total 1440p |
|---|---|---|---|---|
| 480p, 480i | 59,94 | 1650 × 750 | 2200 × 1125 | 2000 × 1485 |
| 240p | 59,83 | 1662 × 746 | 2216 × 1119 | 2016 × 1476 |
| 576p, 576i | 50,00 | 1978 × 750 | 2635 × 1126 | 2372 × 1501 |
| 288p | 50,08 | 1954 × 758 | 2652 × 1117 | 2351 × 1512 |

Doutes connus : en 576i, l'ordre des deux demi-images vient des tables de libogc2 et doit être confirmé sur une vraie console. Le `1920×1440` n'est pas un format TV standard : certains écrans peuvent le refuser (le retour auto 15 s protège contre l'écran noir).

## Au-delà du 1080p

La fiche de la puce permet jusqu'à 2,0 Gbit/s par paire de sortie.

| Image, 60 Hz | Par paire | État |
|---|---|---|
| 1280×720 | ~0,74 Gbit/s | implémenté & validé en simulation + Gowin |
| 1920×1080 | 1,49 Gbit/s | implémenté & validé en simulation + Gowin |
| 1920×1440 (4:3) | ~1,78 Gbit/s | implémenté & validé en simulation + Gowin (`194,2 / 180,6 MHz` vs `178,0 MHz`) |
| 2560×1440 | ~2,42 Gbit/s | impossible sans puce HDMI externe (ex. MS7210) |

## Matériel pour l'essai

- Sipeed Tang Primer 25K avec sa base (Dock)
- module Sipeed PMOD DVI, sur le connecteur dont les broches sont dans [src/primer25k.cst](src/primer25k.cst)

> **Avertissement important sur les broches :** `src/cube_room.cst` assigne actuellement `clk54` à la broche **`E2`** (l'oscillateur **50 MHz** intégré à la Tang Primer 25K Dock) uniquement pour mesurer la vitesse et la place. Avant de brancher une vraie GameCube, il faudra impérativement déplacer `clk54` vers une broche **`GCLKT` / `PLL_T_IN`** libre (ex. `C11` sur PMOD 1 ou `E11` sur PMOD 2) avec les broches vidéo, audio et Joybus.

## Fabriquer le fichier de la carte, refaire les contrôles

Les commandes sont dans la [version anglaise](README.md#build-the-file-for-the-board).

## Licence

[CERN-OHL-S-2.0](LICENSE) : on peut utiliser, modifier et vendre, à condition de publier ses modifications sous la même licence.

Projet indépendant, sans lien avec Nintendo ni accord de sa part. GameCube est une marque de Nintendo.
