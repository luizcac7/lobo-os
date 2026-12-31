#!/usr/bin/env bash
# LOBO OS 2 Neon (base Xubuntu): mantém tudo do projeto Arch.
# Rodar só dentro do chroot do build ou num Xubuntu 26.04 instalado.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Rode com sudo."; exit 1; }
. /etc/os-release
[ "${VERSION_CODENAME:-}" = "resolute" ] || { echo "Só para Ubuntu/Xubuntu 26.04."; exit 1; }
export DEBIAN_FRONTEND=noninteractive
aqui="$(cd "$(dirname "$0")" && pwd)"

# Pacotes do projeto (equivalentes Ubuntu dos pacotes Arch)
apt-get install -y kitty starship nautilus power-profiles-daemon imv mpv \
  blueman bluez brightnessctl policykit-1-gnome fastfetch alacritty \
  fonts-jetbrains-mono fonts-noto-color-emoji curl unzip || \
apt-get install -y kitty nautilus power-profiles-daemon mpv blueman bluez \
  brightnessctl policykit-1-gnome alacritty curl unzip

# Vicinae (lançador Mod+Espaço): AppImage oficial extraído, sem FUSE
if [ ! -x /usr/local/bin/vicinae ]; then
  tmp="$(mktemp -d)"
  if wget -O "$tmp/Vicinae.AppImage" https://github.com/vicinaehq/vicinae/releases/latest/download/Vicinae.AppImage; then
    chmod +x "$tmp/Vicinae.AppImage"
    (cd "$tmp" && ./Vicinae.AppImage --appimage-extract >/dev/null 2>&1) || true
    if [ -x "$tmp/squashfs-root/AppRun" ]; then
      mkdir -p /usr/local/lib
      rm -rf /usr/local/lib/vicinae
      cp -a "$tmp/squashfs-root" /usr/local/lib/vicinae
      ln -sf /usr/local/lib/vicinae/AppRun /usr/local/bin/vicinae
      echo "Vicinae instalado de AppImage oficial."
    else
      echo "AVISO: Vicinae nao extraiu; seguindo sem ele (fuzzel continua no Mod+D)."
    fi
  else
    echo "AVISO: download do Vicinae falhou; seguindo sem ele."
  fi
  rm -rf "$tmp"
fi

# Ícone do lobo neon (arte do Luiz, sem alteração; só redimensionado)
for tam in 512 256 128 64 48 32; do
  mkdir -p "/usr/share/icons/hicolor/${tam}x${tam}/apps"
  python3 - "$aqui/lobo-icone.png" "/usr/share/icons/hicolor/${tam}x${tam}/apps/lobo-os.png" "$tam" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA")
t = int(sys.argv[3])
im.resize((t, t), Image.LANCZOS).save(sys.argv[2])
PY
done
install -Dm644 "$aqui/lobo-icone.png" /usr/share/pixmaps/lobo-os.png
install -Dm644 "$aqui/lobo-icone.png" /usr/share/backgrounds/lobo-icone.png
gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true

# Tela de login (LightDM GTK): fundo do lobo + imagem padrão do usuário
mkdir -p /etc/lightdm
cat > /etc/lightdm/lightdm-gtk-greeter.conf <<'GREETER'
[greeter]
background=/usr/share/backgrounds/lobo-os.png
default-user-image=/usr/share/pixmaps/lobo-os.png
theme-name=Greybird-dark
icon-theme-name=elementary-xfce-dark
GREETER

# Boot (Plymouth): troca o logo do tema Xubuntu pelo ícone do lobo, se existir
for logo in /usr/share/plymouth/themes/xubuntu-logo/logo.png \
            /usr/share/plymouth/themes/xubuntu-text/logo.png; do
  [ -f "$logo" ] && cp /usr/share/icons/hicolor/256x256/apps/lobo-os.png "$logo" || true
done

# Atalho do instalador com ícone do lobo (live e menu)
mkdir -p /usr/share/applications /etc/skel/Desktop
cat > /usr/share/applications/instalar-lobo-os.desktop <<'DE'
[Desktop Entry]
Type=Application
Name=Instalar o LOBO OS
Comment=Instala o LOBO OS no disco
Exec=ubuntu-desktop-bootstrap
Icon=lobo-os
Terminal=false
Categories=System;
DE
cp /usr/share/applications/instalar-lobo-os.desktop /etc/skel/Desktop/
chmod 755 /etc/skel/Desktop/instalar-lobo-os.desktop

# Kitty translúcido + Starship + Fastfetch (usuários novos)
mkdir -p /etc/skel/.config/kitty
cat > /etc/skel/.config/kitty/kitty.conf <<'KITTY'
font_family JetBrains Mono
font_size 11
background_opacity 0.88
background #050b14
foreground #e6f6ff
cursor #22d3ee
color4 #2563eb
color6 #22d3ee
KITTY
grep -q starship /etc/skel/.bashrc 2>/dev/null || \
  printf '\n# LOBO OS\ncommand -v starship >/dev/null && eval "$(starship init bash)"\n' >> /etc/skel/.bashrc

# Firefox pt-BR: página inicial Google (política do projeto)
mkdir -p /etc/firefox/policies
cat > /etc/firefox/policies/policies.json <<'JSON'
{"policies":{"Homepage":{"URL":"https://www.google.com","Locked":false},"SearchEngines":{"Default":"Google"}}}
JSON

# Bluetooth ligado no boot
systemctl enable bluetooth.service 2>/dev/null || \
  ln -sf /lib/systemd/system/bluetooth.service /etc/systemd/system/multi-user.target.wants/bluetooth.service 2>/dev/null || true

echo "Projeto LOBO aplicado na base Xubuntu."
