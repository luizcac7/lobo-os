#!/usr/bin/env bash
# LOBO OS: papel de parede no Niri/Noctalia e no XFCE. Rodar com sudo.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Rode com sudo."; exit 1; }
aqui="$(cd "$(dirname "$0")" && pwd)"
img=/usr/share/backgrounds/lobo-os.png
install -Dm644 "$aqui/lobo-os.png" "$img"

# XFCE: aplica uma vez por usuário, depois respeita a escolha dele
cat > /usr/local/bin/lobo-wallpaper-xfce <<'XF'
#!/bin/sh
marca="$HOME/.config/lobo-wallpaper-aplicado"
[ -f "$marca" ] && exit 0
sleep 5
props=$(xfconf-query -c xfce4-desktop -l | grep '/last-image$') || exit 0
for p in $props; do
    xfconf-query -c xfce4-desktop -p "$p" -s /usr/share/backgrounds/lobo-os.png
done
mkdir -p "$HOME/.config" && touch "$marca"
XF
chmod 755 /usr/local/bin/lobo-wallpaper-xfce
mkdir -p /etc/xdg/autostart
cat > /etc/xdg/autostart/lobo-wallpaper.desktop <<'DE'
[Desktop Entry]
Type=Application
Name=Papel de parede LOBO OS
Exec=/usr/local/bin/lobo-wallpaper-xfce
OnlyShowIn=XFCE;
DE

# Noctalia: usuários novos (/etc/skel) e quem chamou o sudo
configurar() {
    mkdir -p "$1/.config/noctalia"
    printf '[wallpaper]\nenabled = true\nfill_mode = "crop"\n\n[wallpaper.default]\npath = "%s"\n' "$img" \
        > "$1/.config/noctalia/lobo-wallpaper.toml"
}
configurar /etc/skel
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    casa="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
    novo=0; [ -d "$casa/.config" ] || novo=1
    configurar "$casa"
    chown -R "$SUDO_USER:" "$casa/.config/noctalia"
    [ "$novo" -eq 1 ] && chown "$SUDO_USER:" "$casa/.config"
fi
echo "Pronto. Saia da sessão e entre de novo."
