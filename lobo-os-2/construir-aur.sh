#!/usr/bin/env bash
# Monta pacotes do AUR num repositório local.
# Uso (root): bash construir-aur.sh /pasta/de/saida pacote...
set -euo pipefail
destino="$1"
usuario=lobobuild
criado=0
tmp="$(mktemp -d /var/tmp/lobo-aur.XXXXXX)"
limpar() { rm -rf "$tmp"; [ "$criado" -eq 1 ] && userdel "$usuario" 2>/dev/null || true; }
trap limpar EXIT
# makepkg não roda como root: usa um usuário temporário
if ! id "$usuario" >/dev/null 2>&1; then useradd -M -d "$tmp" "$usuario"; criado=1; fi
chown "$usuario" "$tmp"
mkdir -p "$destino"
shift
for pkg in "$@"; do
  runuser -u "$usuario" -- env HOME="$tmp" git clone --depth 1 "https://aur.archlinux.org/$pkg.git" "$tmp/$pkg"
  (cd "$tmp/$pkg" && runuser -u "$usuario" -- env HOME="$tmp" PKGDEST="$tmp/saida-$pkg" makepkg --nodeps --noconfirm)
  cp "$tmp/saida-$pkg"/*.pkg.tar.* "$destino/"
done
repo-add "$destino/lobo.db.tar.gz" "$destino"/*.pkg.tar.*
chmod -R a+rX "$destino"
