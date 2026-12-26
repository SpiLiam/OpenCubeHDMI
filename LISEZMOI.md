# OpenCubeHDMI

Sortie HDMI 1080p à 60 images par seconde **avec le son** pour la GameCube, avec une puce Gowin GW5A-25. [English version](README.md)

> **Projet qui démarre. Rien n'a encore tourné sur une vraie carte, ni avec une vraie console.**
> Tout ce qui suit est vérifié seulement en simulation et par l'outil de Gowin. N'achetez rien et ne soudez rien sur cette seule base.

![La mire](docs/test-picture.png)

## Pourquoi

Les mods HDMI libres habituels sortent l'image de la console telle quelle, jusqu'au 480p, et c'est la télé qui l'agrandit. Ici, le but est de l'agrandir dans la console, avec une puce assez rapide pour le 1080p.

## Où on en est

| Étape | État |
|---|---|
| Émetteur HDMI 1080p, 50 et 60 Hz, avec son 48 kHz | bon en simulation |
| Essai sur une Sipeed Tang Primer 25K | en attente de la carte |
| Lire l'image et le son du port numérique de la GameCube : 480p, 480i, 240p, et en 50 Hz 576p, 576i, 288p | bon en simulation |
| Agrandir tous ces modes en 1080p, calés sur la console | bon en simulation |
| Choisir les broches et brancher une vraie console | à faire |
| 480i sans scintillement (demande une puce mémoire), carte à loger dans la console | à faire |

Une fausse console ([test/console.py](test/console.py)) envoie des images et du son dans les six modes, comme le vrai port devrait le faire, et change de mode en cours de route. Ce que reçoit l'écran est comparé à une image calculée à part : chaque point est juste, à 1,3 % d'arrondi près, et aucun échantillon de son n'est perdu.

Vitesse selon l'outil de Gowin, puce complète : 180 MHz (révision A) et 175 MHz (révision B), 148,4 nécessaires. Environ 6 % de la logique et 58 % de la mémoire sont utilisés.

Fonctionnement : chaque point est doublé en largeur (720 vers 1440). En hauteur, pour 480 rangées, 4 rangées donnent 9 lignes, dont 3 seulement sont un mélange : l'image reste nette. L'horloge de l'écran est tirée des 54 MHz de la console (× 250 / 91), donc en 480p et 480i les deux images durent exactement pareil : 1080p standard à 59,94 Hz, sans image sautée, avec moins de 1 ms de retard.

Les autres modes ne durent pas un nombre entier de lignes standard. L'horloge de l'écran reste la même, mais la bordure invisible change un peu, et quelques lignes invisibles durent un point de plus, pour que les deux images ne se décalent jamais :

| Console | Images par seconde | Taille totale, bordure comprise | Standard |
|---|---|---|---|
| 576p, 576i | 50,00 | 2635 × 1126 | 2640 × 1125 |
| 240p | 59,83 | 2216 × 1119 | 2200 × 1125 |
| 288p | 50,08 | 2652 × 1117 | 2640 × 1125 |

La partie visible fait toujours 1920 × 1080. La plupart des écrans devraient accepter ces petits écarts ; seuls de vrais écrans le diront.

Le 480i et le 576i envoient une rangée sur deux, 60 ou 50 fois par seconde. Chaque demi-image est agrandie seule, à sa vraie hauteur, sans attendre la suivante. Les détails fins scintillent encore, comme avec tout convertisseur simple ; pour l'éviter, il faut une puce mémoire.

Doutes connus : en 576i, l'ordre des deux demi-images vient des tables de libogc2 et doit être confirmé sur une vraie console. De plus, ces horloges ont des réglages décimaux, que le rapport de vitesse de Gowin ignore. Pour la mire, le multiplicateur est 14,875. La version de secours (`whole`) multiplie par 15 : 150 MHz, 1 % trop rapide, hors de la tolérance HDMI de 0,5 %.

## Au-delà du 1080p

Calculé, pas essayé. La fiche de la puce permet jusqu'à 2,0 Gbit/s par paire de sortie.

| Image, 60 Hz | Par paire | Avec cette puce seule |
|---|---|---|
| 1920×1080 | 1,49 Gbit/s | oui, le but actuel |
| 1920×1440 (4:3) | environ 1,78 Gbit/s | possible sur le papier |
| 2560×1440 | environ 2,42 Gbit/s | non |

- **1920×1440** convient à une console dont l'image est surtout en 4:3 : 1440 fait exactement 3 × 480, donc chaque ligne est simplement triplée, alors que le 1080p demande un peu de lissage (× 2,25). Ce n'est pas un format de télé standard : beaucoup d'écrans risquent de le refuser. Le circuit devrait atteindre environ 178 MHz ; il atteint aujourd'hui 175 à 180 MHz.
- **2560×1440** demande une puce HDMI séparée, comme la MS7210, et une carte sur mesure. Nous n'avons pas trouvé sa documentation officielle, mais un [pilote Linux](https://github.com/avmwww/ms7210-linux-driver) public montre comment la régler.

Aucun des deux n'ajoute de détail : la console dessine toujours 480 lignes. Le 1080p passe d'abord ; l'agrandissement est prévu avec une taille réglable, pour pouvoir essayer le 1920×1440 plus tard sur la même carte.

## Matériel pour l'essai

- Sipeed Tang Primer 25K avec sa base (Dock)
- module Sipeed PMOD DVI, sur le connecteur dont les broches sont dans [src/primer25k.cst](src/primer25k.cst)

L'écran doit montrer des barres de couleur, un carré qui glisse, un dégradé de gris, des rayures d'un pixel et un cadre blanc sur les quatre bords. Un bip passe de gauche à droite. Bouton S1 enfoncé : image sans les données du son.

## Fabriquer le fichier de la carte, refaire les contrôles

Les commandes sont dans la [version anglaise](README.md#build-the-file-for-the-board).

## Licence

[CERN-OHL-S-2.0](LICENSE) : on peut utiliser, modifier et vendre, à condition de publier ses modifications sous la même licence.

Projet indépendant, sans lien avec Nintendo ni accord de sa part. GameCube est une marque de Nintendo.
