#!/usr/bin/env bash
# LOBO OS (Arch Linux): prepara ferramentas e gera a ISO bootável neste PC.
# Sem Ubuntu: usa archiso (mkarchiso) diretamente no Arch Linux.
# Uso: bash gerar-no-meu-pc.sh
set -euo pipefail
cd "$(dirname "$0")"

die() { echo "ERRO: $*" >&2; exit 1; }

[ "$(uname -m)" = x86_64 ] || die "precisa de um computador x86_64."

echo "== 1. Verificando ambiente Arch Linux e ferramentas =="
if ! command -v mkarchiso >/dev/null 2>&1 || ! command -v mksquashfs >/dev/null 2>&1 || ! command -v makepkg >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1 || ! command -v fakeroot >/dev/null 2>&1; then
  if command -v pacman >/dev/null 2>&1; then
    if [ "$(id -u)" -eq 0 ]; then
      pacman -Syu --needed --noconfirm archiso squashfs-tools base-devel git
    else
      sudo pacman -Syu --needed --noconfirm archiso squashfs-tools base-devel git
    fi
  else
    cat >&2 <<'MSG'
ERRO: Este kit agora é 100% Arch Linux (sem Ubuntu) e precisa do archiso (mkarchiso).

Você pode gerar a ISO de duas formas:
1) Em um PC com Arch Linux (ou derivada: CachyOS, EndeavourOS, Manjaro, etc.):
   bash gerar-no-meu-pc.sh

2) Em outro Linux que tenha Docker instalado:
   docker run --rm -it --privileged -v "$PWD:/kit" -w /kit archlinux:latest bash gerar-no-meu-pc.sh
MSG
    exit 1
  fi
fi

# No Docker, instala o niri para conferir a configuração antes de gerar
if [ -f /.dockerenv ]; then pacman -S --needed --noconfirm niri; fi

echo "== 2. Gerando a ISO da LOBO OS (Arch Linux) =="
if [ "$(id -u)" -eq 0 ]; then
  bash finalizar-iso.sh
else
  sudo SEM_CHROME="${SEM_CHROME:-0}" SEM_VICINAE="${SEM_VICINAE:-0}" bash finalizar-iso.sh
fi

echo
echo "Pronto: lobo-os-arch-x86_64.iso nesta pasta."
echo "Instalador no HD: escolha 'Instalar LOBO OS 2.0 no HD' no menu de boot"
echo "ou rode 'sudo lobo-instalar' na sessão live."
echo "Usuário live (se cancelar o instalador): lobo | Senha: lobo (com sudo)."
echo "Teste primeiro numa máquina virtual (ative aceleração 3D para o Niri)."
echo "Não grave em HD externo sem confirmar o dispositivo."
