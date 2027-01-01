# Presets One-Click & Pipeline Vague III (RAISR 16-tap D4) — Comparatif visuel réel

Toutes les images et animations ci-dessous ont été produites en faisant passer de **vraies captures GameCube natives `1×` (`720×480`)** extraites de *Mario Kart: Double Dash!!* (gameplay pur) et *The Legend of Zelda: The Wind Waker* (écran d'accueil temps réel sur l'île de l'Aurore) à travers la **simulation Verilator complète Vague III d'OpenCubeHDMI** (`cube_port.v → pre_filter.v (C3_pre) → line_buf.v → enlarge.v → raisr_3x.v / raisr_rom.v (16-tap D4) → color_lut3d.v → menu_view.v → hdmi_tx.v`, `PIC_DELAY = 67`), puis en décodant le **flux TMDS 10 bits réel**.

> Voir aussi la **[validation multi-jeux Vague III sur 12 titres réels (`720p` / `1080p` / `1440p`)](COMPATIBILITY.md)** et le **[comparatif 1440p RAISR Vague III](wave-iii-raisr.png)** *(archive Vague II : [`wave-ii-raisr.png`](wave-ii-raisr.png))*.

## Démonstration animée (GitHub)

| Défilement des presets avec loupe 4× en direct | Parcours complet du menu OSD réel |
|---|---|
| ![Démo des presets](presets-demo.gif) | ![Tour de l'OSD](osd-tour.gif) |

## Nouveautés image Vague I & Vague II (*RAISR Super-Resolution & Pro Color*)

- **Pré-filtre `C3_pre` à 54 MHz (`src/pre_filter.v`)** : dé-dithering damier **Bayer Y** sélectif + dé-striping vertical chroma `[1,2,1]/4` guidé par `Y` cosité + arrondi zéro-biais `towards_c` et **CAS 2D** conditionnel (`cas_en` actif uniquement en `CRISP`).
- **Super-résolution RAISR 16-tap D4 Vague III (`src/raisr_3x.v`, `src/raisr_rom.v`)** : 8 phases D4-folded `qtr_plus_third` (Set B) + 4 coins CSD 3 bits dans les 12 bits libres `[35:32]` des 3 pROM `512×36` (0 DSP/BSRAM supplémentaire, `PIC_DELAY = 67`). Voir **[`wave-iii-raisr.png`](wave-iii-raisr.png)** (`mkdd` : `26,56 / 29,05 dB`, spikes `>60` `35 → 27` ; `ww` : `30,20 / 33,72 dB`, spikes crop `>40` `5 → 3`).
- **LUT couleur 3D tétraédrique 12 bits (`src/color_lut3d.v`)** : **`9×9×9 × 8` presets** en `12× pROMX9` (0 conflit d'accès) + **dithering TPDF `12 → 8` bits** éliminant tout banding sur les ciels et dégradés.

## Avant / Après Vague I (zoom 4×) & preuve du correctif `INT 2X`

![Avant / Après Vague I et preuve INT 2X](wave-i-before-after.png)

## Les 7 presets en un clic

Accessibles depuis **OSD Page 2 `[2/2]` → `PRESET`** (touches **`L` / `R` / `Z`** pour changer de page), ou instantanément via **USB-C WebSerial** (`tools/opencube-ui.html`, commandes UART `q1..q7`). Toute retouche manuelle d'un réglage image repasse automatiquement le preset sur **`CUSTOM`**.

| ID / UART | Nom OSD | `EDGES` | `SCAN` | `MASK` | `COLOR` (LUT 3D) | `ZOOM` | Usage recommandé |
|---|---|---|---|---|---|---|---|
| `0` | `< CUSTOM >` | libre | libre | libre | libre | libre | Réglage manuel personnalisé |
| `1` / `q1` | `< HD PURE>` | `SHARP` | `OFF` | `OFF` | `OFF` | `FIT` | Image numérique pure, zéro traitement ajouté |
| `2` / `q2` | `<HD ULTRA>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `VIVID` | `FIT` | RAISR 16-tap D4 Vague III + `C3_pre` + LUT 3D `VIVID` + TPDF |
| `3` / `q3` | `< CRT PVM>` | `CRISP` | `MED` | `GRILLE` | `CRT 2.4` | `FIT` | Moniteur pro Trinitron/PVM (scanlines bloom + grille verticale RGB) |
| `4` / `q4` | `< CRT TV >` | `SMOOTH` | `LOW` | `SLOT` | `WARM D55` | `FIT` | Téléviseur cathodique de salon chaleureux (masque slot décalé) |
| `5` / `q5` | `< CRT BVM>` | `SHARP` | `HIGH` | `RGB 3PX` | `CRT 2.4` | `FIT` | Moniteur broadcast BVM très défini (triades RVB nettes) |
| `6` / `q6` | `< GBP LCD>` | `SHARP` | `OFF` | `LCD GRD` | `GBA/GBP` | `GBP` | Game Boy Player (grille LCD + profil couleur portable) |
| `7` / `q7` | `<HD RAISR>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `OFF` | `FIT` | RAISR 16-tap D4 Vague III avec **couleurs neutres** (`color_prof = 0`) |

## Comparaison côte à côte — *Mario Kart: Double Dash!!* (gameplay pur)

Vue `4:3` complète (`1440×1080` dans le signal `1920×1080`) avec **loupe `4×` nearest-neighbor** pointant sur Bowser et les flammes d'échappement :

![Comparaison HD vs CRT sur Mario Kart: Double Dash!!](preset-hd-vs-crt.png)

## Pixel-peeping 4× — Détail des filtres matériels (6 presets dont `HD RAISR`)

Même découpe exacte de `84×112` pixels réels 1080p agrandis **`4×` au pixel près (nearest-neighbor)** :

![Pixel-peeping 4x sur 6 presets Vague III](preset-zoom-4x.png)

Ce que l'on distingue clairement sur le silicium simulé :
- **`HD PURE`** : pixels carrés neutres, bordures propres, fidélité brute de la sortie `BT.601`.
- **`HD RAISR`** : **pré-filtre `C3_pre` + RAISR 16-tap D4 Vague III (`m = 0`) + LUT 3D `OFF` (couleurs neutres) + TPDF**. Lissage directionnel des diagonales sans modification de colorimétrie.
- **`HD ULTRA`** : **pré-filtre `C3_pre` + RAISR 16-tap D4 Vague III (`m = 0`) + LUT 3D 12 bits `VIVID` + TPDF**. Diagonales lissées, zéro halo et couleurs vives.
- **`CRT PVM`** : **CAS 2D + `CRISP`** + **scanlines cosinus surélevé avec préservation du bloom** (`SCAN: MED`) + masque vertical **`GRILLE`** (ouverture Trinitron) + gamma **`CRT 2.4`**.
- **`CRT TV`** : interpolateur doux **`SMOOTH`** + **`SCAN: LOW`** + masque **`SLOT`** en quinconce + balance chaude **`WARM D55`**.
- **`CRT BVM`** : netteté **`SHARP`** + **`SCAN: HIGH`** profondes + triades phosphore **`RGB 3PX`** + gamma **`CRT 2.4`**.

## Comparaison côte à côte — *The Legend of Zelda: The Wind Waker*

Écran d'accueil temps réel sur l'île de l'Aurore (Link, feuillage, ciel cel-shaded sans banding TPDF et emblème *Zelda*) avec loupe `4×` sur Link :

![Comparaison HD vs CRT sur The Wind Waker](preset-wind-waker.png)

## Correctif matériel `INT 2X` validé en jeu réel

Sur les premières captures de *Wind Waker*, le mode **`480p → 1080p` `INT 2X`** bouclait sur le bas d'écran (`© 2002, 2003 Nintendo` dupliqué) car `line_buf.v` ne stockait que **32 lignes console**. Avec la Vague I, `line_buf.v` est passé à **40 lignes console** (`+6` BSRAM) : la bande `y = 850..1030` est désormais parfaitement propre (`white[950:1030] = 0 px`, voir le bandeau inférieur de `wave-i-before-after.png`).

## Empreinte Gowin finale mesurée (Vague III RAISR 16-tap D4)

`GW5A-LV25MG121NC1/I0` — Gowin EDA V1.9.11.03 Education (`cube.sdc` contraint à `178,017 MHz`, `PIC_DELAY = 67`) :

| Mesure | Rev A | Rev B |
|---|---|---|
| **Fréquence max `clk`** *(cible `178,017 MHz`)* | **`178,203 MHz`** (`TNS = 0,000`) | **`191,582 MHz`** (`TNS = 0,000`) |
| **Fréquence max `clk54`** *(cible `53,999 MHz`)* | **`69,884 MHz`** (`TNS = 0,000`) | **`76,175 MHz`** (`TNS = 0,000`) |
| **Violations timing (Setup / Hold)** | **`0 / 0`** | **`0 / 0`** |
| **Logic / Registres** | `15 272 / 23 040` (`67 %`) · `16 250` (`70 %`) · `RAM16 = 0` | `15 609 / 23 040` (`68 %`) · `15 493` (`67 %`) · `RAM16 = 35` |
| **CLS** | `11 091 / 11 520` (`97 %`, 429 libres) | `10 953 / 11 520` (`96 %`, 567 libres) |
| **BSRAM** *(18 Kb)* | **`56 / 56` (`100 %`)** (`39 SDPB + 3 pROM + 14 pROMX9`) | **`56 / 56` (`100 %`)** (`39 SDPB + 3 pROM + 14 pROMX9`) |
| **DSP** | **`26,5 / 28` (`95 %`)** (`25 MULT12X12`) | **`26,5 / 28` (`95 %`)** (`25 MULT12X12`) |
| **Consommation totale** | **`505,470 mW`** | **`505,441 mW`** |
