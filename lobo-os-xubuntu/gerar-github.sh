#!/usr/bin/env bash
# LOBO OS 2 Neon (base Xubuntu): gera a ISO no GitHub Actions.
# Roda dentro do container Arch privilegiado do workflow existente
# (.github/workflows/gerar-iso.yml), chamado por lobo-os-2/gerar-no-meu-pc.sh.
# Baixa a base Xubuntu 26.04.1 oficial, confere o SHA-256, decodifica
# as imagens (base64 em texto) e gera a ISO inteira, sem partes.
set -euo pipefail

AQUI="$(cd "$(dirname "$0")" && pwd)"
cd "$AQUI"
die() { echo "ERRO: $*" >&2; exit 1; }

BASE_ISO="xubuntu-26.04.1-desktop-amd64.iso"
BASE_URL="https://cdimage.ubuntu.com/xubuntu/releases/26.04/release"
BASE_SHA="0cd5160f72ae6b7a26be7a29248b60cbd579b9e6aa8fbd274e95264da0ade43d"

echo "== Ferramentas do build =="
if command -v pacman >/dev/null 2>&1; then
  pacman -Syu --needed --noconfirm xorriso squashfs-tools python curl ca-certificates
elif command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y xorriso squashfs-tools python3 curl ca-certificates
fi
for c in xorriso unsquashfs mksquashfs curl base64 sha256sum; do
  command -v "$c" >/dev/null || die "falta $c"
done
command -v python3 >/dev/null || ln -sf "$(command -v python)" /usr/local/bin/python3

echo "== Imagens do lobo (base64 -> PNG, conferindo SHA) =="
base64 -d lobo-os.png.b64 > lobo-os.png
base64 -d lobo-icone.png.b64 > lobo-icone.png
echo "16b2387cc40d8040a1d07fa8756338c263e986056d36b5b94a324b51c4d1b52d  lobo-os.png" | sha256sum -c -
echo "88cd61c0b287581c8f1790e9f0c50d814d095e6a3b3ae72f5393d02a2893f603  lobo-icone.png" | sha256sum -c -

echo "== Baixando base oficial $BASE_ISO =="
curl -fL --retry 3 -o "$BASE_ISO" "$BASE_URL/$BASE_ISO"
echo "$BASE_SHA  $BASE_ISO" | sha256sum -c -
df -h .

echo "== Gerando a ISO LOBO OS (Xubuntu instalável) =="
bash finalizar-iso.sh "$AQUI/$BASE_ISO"

ls -lh lobo-os-xubuntu-26.04-amd64.iso lobo-os-xubuntu-26.04-amd64.iso.sha256
cat lobo-os-xubuntu-26.04-amd64.iso.sha256
