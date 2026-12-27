# Presets One-Click — Comparatif visuel réel (480p → 1080p)

Toutes les images et animations ci-dessous ont été produites en faisant passer de **vraies captures GameCube natives `1×` (`720×480`)** extraites de *Mario Kart: Double Dash!!* (gameplay pur) et *The Legend of Zelda: The Wind Waker* (écran d'accueil temps réel sur l'île de l'Aurore) à travers la **simulation Verilator complète d'OpenCubeHDMI** (`cube_port.v → line_buf.v → enlarge.v → color_lut.v → menu_view.v → hdmi_tx.v`), puis en décodant le **flux TMDS 10 bits réel** sur la sortie 1080p.

> **Coût matériel des 6 presets :** **`0` BSRAM supplémentaire · `0` DSP supplémentaire** (100 % combinatoire dans `src/menu.v` + `src/menu_text.v` + `src/uart_bridge.v`).

## Démonstration animée (GitHub)

| Défilement des presets avec loupe 4× en direct | Parcours complet du menu OSD réel |
|---|---|
| ![Démo des presets](presets-demo.gif) | ![Tour de l'OSD](osd-tour.gif) |

## Les 6 presets en un clic

Accessibles depuis **OSD Page 2 `[2/2]` → `PRESET`** (touches **`L` / `R` / `Z`** pour changer de page), ou instantanément via **USB-C WebSerial** (`tools/opencube-ui.html`, commandes UART `q1..q6`). Toute retouche manuelle d'un réglage image repasse automatiquement le preset sur **`CUSTOM`**.

| ID / UART | Nom OSD | `EDGES` | `SCAN` | `MASK` | `COLOR` | `ZOOM` | Usage recommandé |
|---|---|---|---|---|---|---|---|
| `0` | `< CUSTOM >` | libre | libre | libre | libre | libre | Réglage manuel personnalisé |
| `1` / `q1` | `< HD PURE>` | `SHARP` | `OFF` | `OFF` | `OFF` | `FIT` | Image numérique pure `1440×1080`, zéro traitement ajouté |
| `2` / `q2` | `<HD CRISP>` | `CRISP` | `OFF` | `OFF` | `VIVID` | `FIT` | Rendu HD moderne net et vibrant (Catmull-Rom + CAS sans halo) |
| `3` / `q3` | `< CRT PVM>` | `CRISP` | `MED` | `GRILLE` | `CRT 2.4` | `FIT` | Moniteur pro Trinitron/PVM (scanlines bloom + grille verticale RGB) |
| `4` / `q4` | `< CRT TV >` | `SMOOTH` | `LOW` | `SLOT` | `WARM D55` | `FIT` | Téléviseur cathodique de salon chaleureux (masque slot décalé) |
| `5` / `q5` | `< CRT BVM>` | `SHARP` | `HIGH` | `RGB 3PX` | `CRT 2.4` | `FIT` | Moniteur broadcast BVM très défini (triades RVB nettes) |
| `6` / `q6` | `< GBP LCD>` | `SHARP` | `OFF` | `LCD GRD` | `GBA/GBP` | `GBP` | Game Boy Player (grille LCD + profil couleur portable) |

## Comparaison côte à côte — *Mario Kart: Double Dash!!* (gameplay pur)

Vue `4:3` complète (`1440×1080` dans le signal `1920×1080`) avec **loupe `4×` nearest-neighbor** pointant sur la même zone haute en contraste (Bowser et flammes d'échappement) :

![Comparaison HD vs CRT sur Mario Kart: Double Dash!!](preset-hd-vs-crt.png)

## Pixel-peeping 4× — Détail des filtres matériels

Même découpe exacte de `90×120` pixels réels 1080p agrandis **`4×` au pixel près (nearest-neighbor)** :

![Pixel-peeping 4x sur 5 presets](preset-zoom-4x.png)

Ce que l'on distingue clairement sur le silicium simulé :
- **`HD PURE`** : pixels carrés neutres, bordures propres, fidélité brute de la sortie `BT.601`.
- **`HD CRISP`** : **chroma Catmull-Rom 4-tap + accentuation luma CAS** sans halo blanc + courbe `VIVID` sur les flammes et les karts.
- **`CRT PVM`** : **scanlines cosinus surélevé avec préservation du bloom** (`SCAN: MED`) + masque vertical **`GRILLE`** (ouverture Trinitron) + gamma **`CRT 2.4`**.
- **`CRT TV`** : interpolateur doux **`SMOOTH`** + **`SCAN: LOW`** + masque **`SLOT`** en quinconce + balance chaude **`WARM D55`**.
- **`CRT BVM`** : netteté **`SHARP`** + **`SCAN: HIGH`** profondes + triades phosphore discrètes **`RGB 3PX`** + gamma **`CRT 2.4`**.

## Comparaison côte à côte — *The Legend of Zelda: The Wind Waker*

Écran d'accueil temps réel sur l'île de l'Aurore (Link, feuillage, ciel cel-shaded et emblème *Zelda*) avec loupe `4×` sur Link :

![Comparaison HD vs CRT sur The Wind Waker](preset-wind-waker.png)

## Bug matériel réel détecté grâce aux jeux !

Lors des premières captures de *Wind Waker* et *Mario Kart*, le test en jeu réel a immédiatement révélé un défaut subtil invisible sur des mires simples : en **`480p → 1080p`** avec **`ZOOM = INT 2X`** (`v_win_top = 60`, `1440×960` centré), le lecteur d'image lit 480 lignes sur 960 lignes de sortie alors que la console les envoie sur `480 × 1125 / 525 ≈ 1028,6` lignes. Le tampon circulaire `line_buf.v` ne contenant que **32 lignes console**, les toutes dernières lignes du bas (`y ≈ 960..1020`) bouclaient sur exactement **`32` lignes (`64 px`)** plus haut (doublant la mention `© 2002, 2003 Nintendo`).

- **Correction immédiate appliquée** : le preset `1` **`HD PURE`** utilise désormais **`ZOOM = FIT`** (`1440×1080` plein cadre, zéro rebouclage, cadrage identique entre tous les presets pour une comparaison fluide).
- **Correction matérielle prévue pour `INT 2X`** : étendre `line_buf.v` de 32 à 48 lignes console (seulement `+12` BSRAM sur les `27` encore libres du GW5A-25) afin d'offrir une marge confortable au mode entier `INT 2X` en `480p → 1080p`.

## Empreinte Gowin mesurée (avec `PRESET` intégré)

`GW5A-LV25MG121NC1/I0` — Gowin EDA V1.9.11.03 Education (`cube.sdc` à `178,017 MHz`) :

| Mesure | Rev A | Rev B |
|---|---|---|
| **Fréquence max `clk`** | **`178,751 MHz`** (`TNS = 0.000`) | **`179,121 MHz`** (`TNS = 0.000`) |
| **Fréquence max `clk54`** | `109,182 MHz` | `108,236 MHz` |
| **BSRAM** *(18 Kb)* | **`29 / 56` (`52 %`, `gowin_add_SDPB = 0`)** | **`29 / 56` (`52 %`, `gowin_add_SDPB = 0`)** |
| **DSP** | **`8,5 / 28` (`31 %`)** | **`8,5 / 28` (`31 %`)** |
| **Consommation totale** | **`303,504 mW`** | **`303,528 mW`** |

*Note : le changement `HD PURE` `zoom=1 → zoom=0` (1 bit dans `src/menu.v`) est en attente de re-mesure Gowin complète.*
