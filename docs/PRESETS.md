# Presets One-Click & Pipeline Vague I — Comparatif visuel réel (480p → 1080p)

Toutes les images et animations ci-dessous ont été produites en faisant passer de **vraies captures GameCube natives `1×` (`720×480`)** extraites de *Mario Kart: Double Dash!!* (gameplay pur) et *The Legend of Zelda: The Wind Waker* (écran d'accueil temps réel sur l'île de l'Aurore) à travers la **simulation Verilator complète Vague I d'OpenCubeHDMI** (`cube_port.v → pre_filter.v → line_buf.v → enlarge.v → fxaa_lite.v → color_lut3d.v → menu_view.v → hdmi_tx.v`), puis en décodant le **flux TMDS 10 bits réel** sur la sortie 1080p.

> Voir aussi la **[validation multi-jeux sur 12 titres réels (`720p` / `1080p` / `1440p`)](COMPATIBILITY.md)**.

## Démonstration animée (GitHub)

| Défilement des presets avec loupe 4× en direct | Parcours complet du menu OSD réel |
|---|---|
| ![Démo des presets](presets-demo.gif) | ![Tour de l'OSD](osd-tour.gif) |

## Nouveautés image de la Vague I (*Ultra-Smooth & Pro Color*)

- **Pré-filtre 2D à 54 MHz (`src/pre_filter.v`)** : dé-dithering **Bayer 2D** des motifs RGB565 GameCube et accentuation **CAS 2D** isotrope sans halo avant le stockage en ligne (avec alignement `Cb/Cr` exact en latence `SDPB` 3 cycles).
- **Tampon circulaire 40 lignes (`src/line_buf.v`)** : étendu de 32 à **40 lignes console** (`15×` banques `SDPB` `1024×16` par moitié), corrigeant définitivement le rebouclage de bas d'écran en **`INT 2X` (`480p → 1080p`)**.
- **Chroma guidé par la luminance (`src/enlarge.v`)** : Catmull-Rom 4-tap borné + **cross-bilateral chroma snap** sans DSP ni dépassement de gamme.
- **Anti-aliasing morphologique post-upscale (`src/fxaa_lite.v`)** : mode **`ULTRA`** (`edge_mode == 3`) à fenêtre **±3 px** sur 2 lignes `SDPB` (`2048×8 × 6`, `0 DSP`) pour lisser les diagonales fines tout en préservant les textes HUD 1 px.
- **LUT couleur 3D tétraédrique 12 bits (`src/color_lut3d.v`)** : **`9×9×9 × 8` presets** en `12× pROMX9` (0 conflit d'accès) + **dithering TPDF `12 → 8` bits** éliminant tout banding sur les ciels et dégradés.

## Avant / Après Vague I (zoom 4×) & preuve du correctif `INT 2X`

![Avant / Après Vague I et preuve INT 2X](wave-i-before-after.png)

## Les 6 presets en un clic

Accessibles depuis **OSD Page 2 `[2/2]` → `PRESET`** (touches **`L` / `R` / `Z`** pour changer de page), ou instantanément via **USB-C WebSerial** (`tools/opencube-ui.html`, commandes UART `q1..q6`). Toute retouche manuelle d'un réglage image repasse automatiquement le preset sur **`CUSTOM`**.

| ID / UART | Nom OSD | `EDGES` | `SCAN` | `MASK` | `COLOR` (LUT 3D) | `ZOOM` | Usage recommandé |
|---|---|---|---|---|---|---|---|
| `0` | `< CUSTOM >` | libre | libre | libre | libre | libre | Réglage manuel personnalisé |
| `1` / `q1` | `< HD PURE>` | `SHARP` | `OFF` | `OFF` | `OFF` | `FIT` | Image numérique pure `1440×1080`, zéro traitement ajouté |
| `2` / `q2` | `<HD ULTRA>` | `ULTRA` | `OFF` | `OFF` | `VIVID` | `FIT` | Lissage FXAA-lite + Dé-dither/CAS 2D + LUT 3D `VIVID` + TPDF |
| `3` / `q3` | `< CRT PVM>` | `CRISP` | `MED` | `GRILLE` | `CRT 2.4` | `FIT` | Moniteur pro Trinitron/PVM (scanlines bloom + grille verticale RGB) |
| `4` / `q4` | `< CRT TV >` | `SMOOTH` | `LOW` | `SLOT` | `WARM D55` | `FIT` | Téléviseur cathodique de salon chaleureux (masque slot décalé) |
| `5` / `q5` | `< CRT BVM>` | `SHARP` | `HIGH` | `RGB 3PX` | `CRT 2.4` | `FIT` | Moniteur broadcast BVM très défini (triades RVB nettes) |
| `6` / `q6` | `< GBP LCD>` | `SHARP` | `OFF` | `LCD GRD` | `GBA/GBP` | `GBP` | Game Boy Player (grille LCD + profil couleur portable) |

## Comparaison côte à côte — *Mario Kart: Double Dash!!* (gameplay pur)

Vue `4:3` complète (`1440×1080` dans le signal `1920×1080`) avec **loupe `4×` nearest-neighbor** pointant sur Bowser et les flammes d'échappement :

![Comparaison HD vs CRT sur Mario Kart: Double Dash!!](preset-hd-vs-crt.png)

## Pixel-peeping 4× — Détail des filtres matériels

Même découpe exacte de `90×120` pixels réels 1080p agrandis **`4×` au pixel près (nearest-neighbor)** :

![Pixel-peeping 4x sur 5 presets](preset-zoom-4x.png)

Ce que l'on distingue clairement sur le silicium simulé :
- **`HD PURE`** : pixels carrés neutres, bordures propres, fidélité brute de la sortie `BT.601`.
- **`HD ULTRA`** : **pré-filtre Bayer/CAS 2D + chroma snap + FXAA-lite ±3 px + LUT 3D 12 bits `VIVID` + TPDF**. Diagonales lissées et couleurs nettes sans bavure chroma.
- **`CRT PVM`** : **scanlines cosinus surélevé avec préservation du bloom** (`SCAN: MED`) + masque vertical **`GRILLE`** (ouverture Trinitron) + gamma **`CRT 2.4`**.
- **`CRT TV`** : interpolateur doux **`SMOOTH`** + **`SCAN: LOW`** + masque **`SLOT`** en quinconce + balance chaude **`WARM D55`**.
- **`CRT BVM`** : netteté **`SHARP`** + **`SCAN: HIGH`** profondes + triades phosphore **`RGB 3PX`** + gamma **`CRT 2.4`**.

## Comparaison côte à côte — *The Legend of Zelda: The Wind Waker*

Écran d'accueil temps réel sur l'île de l'Aurore (Link, feuillage, ciel cel-shaded sans banding TPDF et emblème *Zelda*) avec loupe `4×` sur Link :

![Comparaison HD vs CRT sur The Wind Waker](preset-wind-waker.png)

## Correctif matériel `INT 2X` validé en jeu réel

Sur les premières captures de *Wind Waker*, le mode **`480p → 1080p` `INT 2X`** bouclait sur le bas d'écran (`© 2002, 2003 Nintendo` dupliqué) car `line_buf.v` ne stockait que **32 lignes console**. Avec la Vague I, `line_buf.v` est passé à **40 lignes console** (`+6` BSRAM) : la bande `y = 850..1030` est désormais parfaitement propre (`white[950:1030] = 0 px`, voir le bandeau inférieur de `wave-i-before-after.png`).

## Empreinte Gowin finale mesurée (Vague I complète)

`GW5A-LV25MG121NC1/I0` — Gowin EDA V1.9.11.03 Education (`cube.sdc` contraint à `178,017 MHz`, `PIC_DELAY = 67`) :

| Mesure | Rev A | Rev B |
|---|---|---|
| **Fréquence max `clk`** *(cible `178,017 MHz`)* | **`178,055 MHz`** (`TNS = 0.000`) | **`178,124 MHz`** (`TNS = 0.000`) |
| **Fréquence max `clk54`** *(cible `53,999 MHz`)* | **`80,074 MHz`** | **`81,541 MHz`** |
| **Violations timing (Setup / Hold)** | **`0`** (`TNS = 0.000`) | **`0`** (`TNS = 0.000`) |
| **Logic / Registres** | `13 089 / 23 040` (`57 %`) · `12 898` (`56 %`) · `RAM16 = 0` | `13 347 / 23 040` (`58 %`) · `11 929` (`52 %`) · `RAM16 = 35` |
| **BSRAM** *(18 Kb)* | **`53 / 56` (`95 %`)** (`39 SDPB + 2 pROM + 12 pROMX9`) | **`53 / 56` (`95 %`)** (`39 SDPB + 2 pROM + 12 pROMX9`) |
| **DSP** | **`20,5 / 28` (`74 %`)** | **`20,5 / 28` (`74 %`)** |
| **Consommation totale** | **`483,642 mW`** | **`483,500 mW`** |
