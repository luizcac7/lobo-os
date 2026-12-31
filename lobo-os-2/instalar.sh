#!/usr/bin/env bash
# Aplica o visual da Lobo OS 2.0 num Arch Linux já instalado. Uso: sudo bash instalar.sh
# Para instalar a LOBO OS completa a partir da ISO, use o menu de boot ("Instalar LOBO OS 2.0 no HD")
# ou, na sessão live, "sudo lobo-instalar". Quem instala pela ISO não precisa deste script.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Rode: sudo bash instalar.sh"; exit 1; }
cd "$(dirname "$0")"

pacman -Syu --needed --noconfirm $(cat pacotes.txt) base-devel

pacotes_aur=()
[ "${SEM_VICINAE:-0}" = 1 ] || pacotes_aur+=(vicinae-bin)
[ "${SEM_CHROME:-0}" = 1 ] || pacotes_aur+=(google-chrome)
if [ "${#pacotes_aur[@]}" -gt 0 ]; then
  repo="$(mktemp -d /var/tmp/lobo-repo.XXXXXX)"
  chmod 755 "$repo"
  bash construir-aur.sh "$repo" "${pacotes_aur[@]}"
  pacman -U --needed --noconfirm "$repo"/*.pkg.tar.*
  rm -rf "$repo"
fi

# Papel de parede em base64 (versão do GitHub): decodifica antes de copiar
if [ ! -f rootfs/usr/share/backgrounds/lobo-os.png ]; then
  mkdir -p rootfs/usr/share/backgrounds
  cat lobo-os.png.b64.part* | base64 -d > rootfs/usr/share/backgrounds/lobo-os.png
fi
mkdir -p rootfs/usr/share/backgrounds/lobo
[ -f rootfs/usr/share/backgrounds/lobo/lobo-os.png ] || cp rootfs/usr/share/backgrounds/lobo-os.png rootfs/usr/share/backgrounds/lobo/lobo-os.png

cp -r --no-preserve=ownership rootfs/usr rootfs/etc /
chmod 755 /usr/local/bin/lobo-wallpaper-xfce

# Papel de parede e tema Qt6 na tela de login (SDDM, tema elarun)
if [ -d /usr/share/sddm/themes/elarun ]; then
  install -Dm644 rootfs/usr/share/backgrounds/lobo-os.png /usr/share/sddm/themes/elarun/images/background.png
  grep -q '^QtVersion=' /usr/share/sddm/themes/elarun/metadata.desktop || sed -i '/^Theme-API=/a QtVersion=6' /usr/share/sddm/themes/elarun/metadata.desktop
  sed -i 's|^background=.*|background=/usr/share/sddm/themes/elarun/images/background.png|' /usr/share/sddm/themes/elarun/theme.conf
  if [ -d /usr/lib/qt6/qml/SddmComponents ]; then
    install -Dm644 /usr/share/sddm/themes/elarun/angle-down.png /usr/lib/qt6/qml/SddmComponents/angle-down.png
  fi
fi

# Copia o visual para o seu usuário (guarda cópia .bak do que já existia)
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  casa="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
  (cd rootfs/etc/skel && find . -type f) | while read -r f; do
    install -d -o "$SUDO_USER" "$casa/.config" "$(dirname "$casa/$f")"
    [ -f "$casa/$f" ] && cp -a "$casa/$f" "$casa/$f.bak"
    install -m644 -o "$SUDO_USER" "rootfs/etc/skel/$f" "$casa/$f"
  done
fi
systemctl enable NetworkManager
systemctl enable bluetooth
systemctl enable power-profiles-daemon
systemctl enable sddm || echo "Aviso: outra tela de login já está ativa; mantive a atual."
echo "Pronto. Reinicie e escolha 'Niri' na tela de login."
echo "Lembrete: para instalar a LOBO OS completa no disco, use a ISO (menu de boot ou sudo lobo-instalar)."
