#!/usr/bin/env bash
# Publie la Querelle : scelle la version, exporte Windows et Linux, prépare les
# archives que l'on donne aux amis. Ensuite, quiconque ouvre le Salon avec cette
# publication la transmettra aux versions plus anciennes sur le LAN.
set -euo pipefail
cd "$(dirname "$0")"

GODOT="${GODOT:-godot}"
VERSION="$(grep -E '^config/version=' project.godot | head -1 | cut -d'"' -f2)"
if [[ -z "$VERSION" ]]; then
	echo "publier : config/version manquant dans project.godot" >&2
	exit 1
fi

echo "==> Sceau de la V${VERSION}"
"$GODOT" --headless --path . -s res://scripts/stamp_build.gd

echo "==> Export Linux"
mkdir -p build
"$GODOT" --headless --path . --export-release "Linux" "build/LaQuerelleDesTrois.x86_64"

echo "==> Export Windows"
"$GODOT" --headless --path . --export-release "Windows Desktop" "build/LaQuerelleDesTrois.exe"

if [[ ! -f build/LaQuerelleDesTrois.pck ]]; then
	echo "publier : le .pck n'a pas été produit (embed_pck doit rester à false)" >&2
	exit 1
fi

# Le second export écrase le .pck : on s'assure qu'il est bien celui de Windows
# (identique en contenu pour les deux plateformes tant que l'on exporte les mêmes ressources).
PCK_SIZE="$(wc -c < build/LaQuerelleDesTrois.pck | tr -d ' ')"
echo "==> .pck : ${PCK_SIZE} octets"

DIST="dist/LaQuerelleDesTrois-V${VERSION}"
rm -rf "$DIST"
mkdir -p "$DIST/Windows" "$DIST/Linux"

cp build/LaQuerelleDesTrois.exe build/LaQuerelleDesTrois.pck "$DIST/Windows/"
cat > "$DIST/Windows/Lancer.bat" <<'EOF'
@echo off
cd /d "%~dp0"
start "" "LaQuerelleDesTrois.exe"
EOF

cp build/LaQuerelleDesTrois.x86_64 build/LaQuerelleDesTrois.pck "$DIST/Linux/"
# Godot Linux produit aussi un .sh console wrapper parfois ; on ignore.
chmod +x "$DIST/Linux/LaQuerelleDesTrois.x86_64"
cat > "$DIST/Linux/Lancer.sh" <<'EOF'
#!/usr/bin/env bash
# Sur un portable hybride (Intel + NVIDIA), on dessine sur la NVIDIA.
# Sans cela Godot prend l'Intel — normal pour le bureau, trop juste pour le jeu.
set -euo pipefail
cd "$(dirname "$0")"
if [[ -e /dev/nvidia0 ]]; then
  export __NV_PRIME_RENDER_OFFLOAD=1
  export __GLX_VENDOR_LIBRARY_NAME=nvidia
  export __VK_LAYER_NV_optimus=NVIDIA_only
fi
exec ./LaQuerelleDesTrois.x86_64 "$@"
EOF
chmod +x "$DIST/Linux/Lancer.sh"

cat > "$DIST/LISEZ-MOI.txt" <<EOF
La Querelle des Trois — V${VERSION}

Windows : ouvrez le dossier Windows, double-cliquez sur Lancer.bat.
Linux   : ouvrez le dossier Linux, lancez ./Lancer.sh
          (sur un portable hybride, le lanceur prend la NVIDIA tout seul).

Mise à jour entre amis (LAN) :
  Celui qui a la version la plus récente ouvre le Salon. Les autres, en le
  rejoignant, acceptent la mise à jour : le jeu la reçoit, redémarre et
  regagne le Salon tout seul. Ne rejoignez le Salon que d'un ami.
  Les versions V1.0 à V1.4 ne savent pas se mettre à jour ainsi : remplacez-les
  une fois pour toutes par cette archive.

Pare-feu de l'hôte : laisser entrer UDP 7777 (partie) et UDP 7778 (découverte).
EOF

ZIP="dist/LaQuerelleDesTrois-Windows-V${VERSION}.zip"
TGZ="dist/LaQuerelleDesTrois-Linux-V${VERSION}.tar.gz"
rm -f "$ZIP" "$TGZ"
( cd "$DIST" && zip -qr "../LaQuerelleDesTrois-Windows-V${VERSION}.zip" Windows LISEZ-MOI.txt )
( cd "$DIST" && tar -czf "../LaQuerelleDesTrois-Linux-V${VERSION}.tar.gz" Linux LISEZ-MOI.txt )

echo "==> Prêt"
echo "    $ZIP"
echo "    $TGZ"
echo "Donnez l'archive à vos amis. Ensuite, ouvrez le Salon avec CETTE version :"
echo "les leurs (V1.5 et suivantes) se mettront à jour en vous rejoignant."
