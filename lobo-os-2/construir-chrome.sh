#!/usr/bin/env bash
# Monta o pacote do Google Chrome (receita do AUR) num repositório local.
# Uso (root): bash construir-chrome.sh /pasta/de/saida
set -euo pipefail
destino="$1"
usuario=lobobuild
criado=0
tmp="$(mktemp -d /var/tmp/lobo-chrome.XXXXXX)"
limpar() { rm -rf "$tmp"; [ "$criado" -eq 1 ] && userdel "$usuario" 2>/dev/null || true; }
trap limpar EXIT
# makepkg não roda como root: usa um usuário temporário
if ! id "$usuario" >/dev/null 2>&1; then useradd -M -d "$tmp" "$usuario"; criado=1; fi
chown "$usuario" "$tmp"
runuser -u "$usuario" -- env HOME="$tmp" git clone --depth 1 https://aur.archlinux.org/google-chrome.git "$tmp/google-chrome"
(cd "$tmp/google-chrome" && runuser -u "$usuario" -- env HOME="$tmp" PKGDEST="$tmp" makepkg --nodeps --noconfirm)
mkdir -p "$destino"
cp "$tmp"/google-chrome-*.pkg.tar.* "$destino/"
repo-add "$destino/lobo.db.tar.gz" "$destino"/google-chrome-*.pkg.tar.*
chmod -R a+rX "$destino"
