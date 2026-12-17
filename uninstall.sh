#!/bin/zsh
# Quitte Halo, supprime l'app et ses réglages.
pkill -x Halo 2>/dev/null || true
rm -rf "$HOME/Applications/Halo.app"
defaults delete perso.halo 2>/dev/null || true
echo "Halo est désinstallée."
