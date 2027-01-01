#!/usr/bin/env bash
# LOBO OS: adiciona a sessão Niri + Noctalia e mantém o XFCE.
# Para Ubuntu 26.04 LTS. Rodar com sudo, no sistema instalado ou no chroot do build.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Rode com sudo."; exit 1; }
# shellcheck disable=SC1091
. /etc/os-release
[ "${VERSION_CODENAME:-}" = "resolute" ] || { echo "Este script é só para o Ubuntu 26.04."; exit 1; }
export DEBIAN_FRONTEND=noninteractive
# Na ISO live existe fonte file:///cdrom; no chroot ela quebra o apt-get update
rm -f /etc/apt/sources.list.d/cdrom.sources

apt-get update
apt-get install -y software-properties-common wget ca-certificates
add-apt-repository -y universe

# Niri: PPA indicado na wiki oficial do projeto (mantido por terceiros).
# Fonte escrita a mao: add-apt-repository ppa:... trava esperando a API
# do Launchpad em alguns ambientes (container/proxy).
mkdir -p /usr/share/keyrings
wget -O /usr/share/keyrings/duxlabs-dux-repo.asc \
  "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x6354D7C7146C2DD8F98892895ABFA2A5F21E824E"
cat > /etc/apt/sources.list.d/duxlabs-dux-repo.sources <<'SRC'
Types: deb
URIs: https://ppa.launchpadcontent.net/duxlabs/dux-repo/ubuntu
Suites: resolute
Components: main
Signed-By: /usr/share/keyrings/duxlabs-dux-repo.asc
SRC

# Noctalia: repositório APT indicado na documentação
tmp="$(mktemp -d)"
wget -O "$tmp/keyring.deb" https://pkg.noctalia.dev/deb/nickh-archive-keyring.deb
dpkg -i "$tmp/keyring.deb"
wget -O /etc/apt/sources.list.d/noctalia-resolute.sources \
  https://pkg.noctalia.dev/deb/noctalia-resolute.sources
rm -rf "$tmp"

apt-get update || echo "Aviso: alguns repositorios falharam; seguindo com pacotes locais."
# Baixa os .deb do Niri/Noctalia com wget e instala local: o apt via
# HTTPS quebra em alguns proxies ("Could not wait for server fd"),
# enquanto wget funciona. Os repositorios acima ficam configurados
# para atualizacoes futuras no sistema instalado.
mkdir -p /tmp/lobo-debs
baixar_deb() { # baixar_deb <url-base> <url-indice> <pacote> [gz]
  local base="$1" indice="$2" pacote="$3" gz="${4:-}"
  local info arquivo soma
  if [ "$gz" = gz ]; then
    info="$(wget -qO- "$indice" | gzip -dc | awk -v p="$pacote" '
      $0 == "Package: " p { achou=1 }
      achou && /^Filename:/ { f=$2 }
      achou && /^SHA256:/ { s=$2 }
      achou && /^$/ { print f, s; exit }')"
  else
    info="$(wget -qO- "$indice" | awk -v p="$pacote" '
      $0 == "Package: " p { achou=1 }
      achou && /^Filename:/ { f=$2 }
      achou && /^SHA256:/ { s=$2 }
      achou && /^$/ { print f, s; exit }')"
  fi
  arquivo="${info%% *}"; soma="${info##* }"
  if [ -z "$arquivo" ] || [ "$arquivo" = "$info" ]; then echo "ERRO: pacote $pacote nao achado no indice."; exit 1; fi
  wget -O "/tmp/lobo-debs/$(basename "$arquivo")" "$base/$arquivo"
  echo "$soma  /tmp/lobo-debs/$(basename "$arquivo")" | sha256sum -c -
}
PPA=https://ppa.launchpadcontent.net/duxlabs/dux-repo/ubuntu
baixar_deb "$PPA" "$PPA/dists/resolute/main/binary-amd64/Packages.gz" niri gz
baixar_deb "$PPA" "$PPA/dists/resolute/main/binary-amd64/Packages.gz" xwayland-satellite gz
NOCTALIA=https://pkg.noctalia.dev/deb
baixar_deb "$NOCTALIA" "$NOCTALIA/resolute/Packages" noctalia
baixar_deb "$NOCTALIA" "$NOCTALIA/resolute/Packages" noctalia-data
baixar_deb "$NOCTALIA" "$NOCTALIA/resolute/Packages" fonts-noctalia-tabler
apt-get install -y /tmp/lobo-debs/*.deb fuzzel xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk wl-clipboard
rm -rf /tmp/lobo-debs

# Configuração padrão para todos os usuários
mkdir -p /etc/niri
[ -f /etc/niri/config.kdl ] && cp /etc/niri/config.kdl /etc/niri/config.kdl.bak
mkdir -p /etc/niri /etc/skel/.config/niri
cat > /etc/niri/config.kdl <<'EOF'
input {
    keyboard { xkb { layout "br"; }; }
    touchpad { tap; }
}

layout {
    gaps 14
    default-column-width { proportion 0.5; }
    focus-ring { width 3; active-gradient from="#22d3ee" to="#2563eb" angle=45; inactive-color "#0f2a44"; }
}

spawn-at-startup "noctalia"
spawn-at-startup "/usr/local/bin/lobo-instalar-aviso"
spawn-at-startup "nm-applet" "--indicator"
spawn-at-startup "sh" "-c" "rfkill unblock wifi 2>/dev/null; true"
spawn-at-startup "/usr/lib/policykit-1-gnome/polkit-gnome-authentication-agent-1"
spawn-at-startup "vicinae" "server"

binds {
    Mod+T { spawn "kitty"; }
    Mod+Return { spawn "kitty"; }
    Mod+D { spawn "fuzzel"; }
    Mod+Space { spawn "vicinae" "toggle"; }
    Mod+B { spawn "firefox"; }
    Mod+O { toggle-overview; }
    Print { screenshot; }
    Mod+Q { close-window; }

    Mod+Left  { focus-column-left; }
    Mod+Right { focus-column-right; }
    Mod+Up    { focus-window-up; }
    Mod+Down  { focus-window-down; }
    Mod+Ctrl+Left  { move-column-left; }
    Mod+Ctrl+Right { move-column-right; }

    Mod+Page_Up   { focus-workspace-up; }
    Mod+Page_Down { focus-workspace-down; }

    Mod+R { switch-preset-column-width; }
    Mod+F { maximize-column; }
    Mod+Shift+F { fullscreen-window; }
    Mod+Shift+E { quit; }
    XF86AudioRaiseVolume { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%+"; }
    XF86AudioLowerVolume { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%-"; }
    XF86AudioMute { spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"; }
    XF86MonBrightnessUp { spawn "brightnessctl" "set" "5%+"; }
    XF86MonBrightnessDown { spawn "brightnessctl" "set" "5%-"; }
}
EOF

chmod 755 /etc/niri
chmod 644 /etc/niri/config.kdl
# usuarios novos (e o live) leem ~/.config/niri/config.kdl; sem isto o
# niri-session gera a config padrao e o Noctalia nunca abre
cp /etc/niri/config.kdl /etc/skel/.config/niri/config.kdl
niri validate -c /etc/niri/config.kdl
command -v noctalia >/dev/null || { echo "ERRO: binario noctalia nao encontrado apos instalar."; exit 1; }
[ -f /usr/share/wayland-sessions/niri.desktop ] || { echo "ERRO: sessao Niri nao registrada em /usr/share/wayland-sessions/."; exit 1; }
echo "Pronto. Saia da sessão e escolha 'Niri' na tela de login."
