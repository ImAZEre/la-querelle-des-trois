# La Querelle des Trois

Jeu de combat en réseau local (LAN), de 2 à 8 joueurs, écrit en français dans un style XVIIIe. Godot 4.7, rendu GL Compatibility, tout le contenu est généré par le code.

## Télécharger

Les versions jouables de la V1.6.1 sont dans les [releases](https://github.com/ImAZEre/la-querelle-des-trois/releases) :

- `LaQuerelleDesTrois-Linux-V1.6.1.tar.gz`
- `LaQuerelleDesTrois-Windows-V1.6.1.zip`

Il faut Godot seulement pour ouvrir le projet, pas pour jouer.

## Jouer

**Windows** : décompressez l'archive, ouvrez le dossier `Windows`, double-cliquez sur `Lancer.bat`.

**Linux** : décompressez l'archive, puis dans le dossier `Linux` :

```bash
./Lancer.sh
```

Sur un portable hybride (Intel + NVIDIA), le lanceur dessine sur la NVIDIA tout seul.

Tous les joueurs doivent être sur le même réseau local. L'hôte ouvre le Salon, choisit le mode et la carte, puis les autres le rejoignent. Pare-feu de l'hôte : laisser entrer **UDP 7777** (partie) et **UDP 7778** (découverte).

## Modes

Dès l'ouverture du Salon, l'hôte choisit le mode :

- **Querelle classique** : chacun pour soi, le vainqueur est celui qui a le meilleur ratio.
- **La Couronne du Roi** : une couronne paraît au centre. Celui qui la porte marque un point par seconde, court un peu moins vite, n'a que 50 de vitalité, voit sa Fusée se recharger deux fois plus lentement, et se distingue à travers les murs.
- **Co-op : l'Expédition** : plateformes à franchir ensemble, puis le Roi Dragon. Entre les étapes, chacun choisit une Faveur du Roi.

Deux cartes : Le Pré Carré (blocs) et La Cargaison.

## Mise à jour entre amis

Celui qui a la version la plus récente ouvre le Salon. Les autres, en le rejoignant depuis la V1.5 ou la V1.6, acceptent la mise à jour : le jeu la reçoit, redémarre et regagne le Salon tout seul.

Les versions V1.0 à V1.4 ne savent pas se mettre à jour ainsi : remplacez-les une fois par l'archive complète.

## Ouvrir le projet

1. Installer [Godot 4.7](https://godotengine.org/download).
2. Importer ce dossier (`project.godot`).
3. Lancer la scène principale, ou `./lancer.sh`.

Pour publier Linux et Windows :

```bash
./publier.sh
```

Les archives arrivent dans `dist/`.

## Commandes

Le jeu se joue au clavier (AZERTY compris) ou à la manette. Les touches se changent dans le menu, y compris celles des armes.

Touches utiles par défaut : Échap pour le menu, Tab pour le tableau des scores. En co-op, pendant le choix d'une Faveur, les touches 1, 2 et 3 prennent une carte.
