#!/usr/bin/env bash
# LOBO OS: entrada do workflow do GitHub (.github/workflows/gerar-iso.yml).
# Base atual: Xubuntu 26.04.1 instalável (pasta lobo-os-xubuntu/).
# O projeto Arch continua inteiro nesta pasta; para gerar a ISO Arch
# de novo, rode: bash gerar-arch.sh
set -euo pipefail
cd "$(dirname "$0")"

# O workflow monta só esta pasta (lobo-os-2) no container, em disco
# de verdade. A pasta lobo-os-xubuntu vem do próprio repositório
# (tarball da branch main) e o build roda aqui dentro, em
# ./xubuntu-build, para as montagens e o espaço funcionarem.
if [ ! -f xubuntu-build/gerar-github.sh ]; then
  if [ -f ../lobo-os-xubuntu/gerar-github.sh ]; then
    cp -a ../lobo-os-xubuntu xubuntu-build
  else
    echo "== Baixando a pasta lobo-os-xubuntu do repositório =="
    command -v curl >/dev/null 2>&1 || pacman -S --needed --noconfirm curl ca-certificates tar gzip
    curl -fL --retry 3 -o /tmp/lobo-os-main.tar.gz \
      https://codeload.github.com/luizcac7/lobo-os/tar.gz/refs/heads/main
    mkdir -p /tmp/lobo-repo
    tar -xzf /tmp/lobo-os-main.tar.gz -C /tmp/lobo-repo --strip-components=1
    cp -a /tmp/lobo-repo/lobo-os-xubuntu xubuntu-build
  fi
fi

bash xubuntu-build/gerar-github.sh

# O artifact do workflow recolhe lobo-os-2/*.iso e *.sha256
mv xubuntu-build/lobo-os-xubuntu-26.04-amd64.iso .
mv xubuntu-build/lobo-os-xubuntu-26.04-amd64.iso.sha256 .
rm -f xubuntu-build/xubuntu-26.04.1-desktop-amd64.iso
ls -lh ./*.iso ./*.sha256
echo "Pronto: lobo-os-xubuntu-26.04-amd64.iso (inteira, sem partes)."
