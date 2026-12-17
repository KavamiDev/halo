#!/bin/zsh
# Compile Halo et l'installe dans ~/Applications, puis la lance.
set -e
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Il faut les outils de développement d'Apple pour compiler Halo."
  echo "Lance :  xcode-select --install   puis relance ./install.sh"
  exit 1
fi

./build.sh

DEST="$HOME/Applications"
mkdir -p "$DEST"
pkill -x Halo 2>/dev/null || true
rm -rf "$DEST/Halo.app"
ditto Halo.app "$DEST/Halo.app"
open "$DEST/Halo.app"

echo ""
echo "Halo est installée dans $DEST/Halo.app et tourne dans la barre de menu."
echo "Activer / désactiver : ⌃⌥H (Ctrl + Option + H)"
