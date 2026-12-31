#!/usr/bin/env bash
# LOBO OS (Arch Linux): gera a ISO bootável (BIOS + UEFI) com archiso (releng).
# Uso: sudo bash finalizar-iso.sh
set -euo pipefail

die() { echo "ERRO: $*" >&2; exit 1; }
log() { printf '\n== %s ==\n' "$*"; }

AQUI="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" -eq 0 ] || die "rode com sudo"
[ "$(uname -m)" = x86_64 ] || die "precisa de um computador x86_64"
command -v mkarchiso >/dev/null 2>&1 || die "falta mkarchiso: sudo pacman -S archiso"
command -v mksquashfs >/dev/null 2>&1 || die "falta mksquashfs: sudo pacman -S squashfs-tools"

RELENG="/usr/share/archiso/configs/releng"
[ -d "$RELENG" ] || die "perfil oficial não encontrado em $RELENG"

# Papel de parede: no GitHub ele vai em base64 em partes; junta e decodifica se faltar o PNG
if [ ! -f "$AQUI/lobo-os.png" ]; then
  cat "$AQUI"/lobo-os.png.b64.part* | base64 -d > "$AQUI/lobo-os.png"
fi
mkdir -p "$AQUI/rootfs/usr/share/backgrounds/lobo"
[ -f "$AQUI/rootfs/usr/share/backgrounds/lobo-os.png" ] || cp "$AQUI/lobo-os.png" "$AQUI/rootfs/usr/share/backgrounds/lobo-os.png"
[ -f "$AQUI/rootfs/usr/share/backgrounds/lobo/lobo-os.png" ] || cp "$AQUI/lobo-os.png" "$AQUI/rootfs/usr/share/backgrounds/lobo/lobo-os.png"

for f in pacotes.txt construir-aur.sh instalar.sh lobo-instalar.sh lobo-os.png rootfs/etc/skel/.config/niri/config.kdl; do
  [ -f "$AQUI/$f" ] || die "falta o arquivo $f nesta pasta"
done

SAIDA="$AQUI/lobo-os-arch-x86_64.iso"
W="$(mktemp -d "$AQUI/trabalho.XXXXXX")"
PROFILE="$W/profile"
WORK="$W/work"
OUT="$W/out"

limpar() {
  set +e
  if findmnt -rn -o TARGET | grep -qF "$W/"; then
    echo "AVISO: ainda há montagens em $W; verifique antes de apagar a pasta"
  else
    rm -rf "$W" ${REPO:+"$REPO"}
  fi
}
trap limpar EXIT

LIVRE_GB="$(df --output=avail -BG "$W" | tail -1 | tr -dc '0-9')"
[ "${LIVRE_GB:-0}" -ge 15 ] || die "libere pelo menos 15 GB em disco Linux (encontrado: ${LIVRE_GB:-0} GB)"

log "1. Copiando perfil oficial Archiso (releng)"
cp -a "$RELENG" "$PROFILE"
mkdir -p "$WORK" "$OUT"

log "2. Ajustando pacotes"
{ echo; cat "$AQUI/pacotes.txt"; } >> "$PROFILE/packages.x86_64"
REPO=""
pacotes_aur=()
[ "${SEM_VICINAE:-0}" = 1 ] || pacotes_aur+=(vicinae-bin)
[ "${SEM_CHROME:-0}" = 1 ] || pacotes_aur+=(google-chrome)
if [ "${#pacotes_aur[@]}" -gt 0 ]; then
  log "2b. Montando pacotes do AUR: ${pacotes_aur[*]}"
  REPO="$(mktemp -d /var/tmp/lobo-repo.XXXXXX)"
  chmod 755 "$REPO"
  bash "$AQUI/construir-aur.sh" "$REPO" "${pacotes_aur[@]}"
  printf '\n[lobo]\nSigLevel = Optional TrustAll\nServer = file://%s\n' "$REPO" >> "$PROFILE/pacman.conf"
  printf '%s\n' "${pacotes_aur[@]}" >> "$PROFILE/packages.x86_64"
fi
awk '!NF || /^#/ || !seen[$0]++' "$PROFILE/packages.x86_64" > "$PROFILE/packages.x86_64.tmp"
mv "$PROFILE/packages.x86_64.tmp" "$PROFILE/packages.x86_64"

log "3. Configurando idioma pt_BR, teclado brasileiro e papel de parede"
AI="$PROFILE/airootfs"

echo "lobo-os" > "$AI/etc/hostname"
echo "KEYMAP=br-abnt2" > "$AI/etc/vconsole.conf"
echo "LANG=pt_BR.UTF-8" > "$AI/etc/locale.conf"
ln -sf /usr/share/zoneinfo/America/Sao_Paulo "$AI/etc/localtime"

mkdir -p "$AI/etc"
touch "$AI/etc/locale.gen"
grep -q '^pt_BR.UTF-8 UTF-8' "$AI/etc/locale.gen" || echo 'pt_BR.UTF-8 UTF-8' >> "$AI/etc/locale.gen"
grep -q '^en_US.UTF-8 UTF-8' "$AI/etc/locale.gen" || echo 'en_US.UTF-8 UTF-8' >> "$AI/etc/locale.gen"

# Teclado brasileiro no X11 / XFCE / SDDM
mkdir -p "$AI/etc/X11/xorg.conf.d"
cat > "$AI/etc/X11/xorg.conf.d/00-keyboard.conf" <<'XKB'
Section "InputClass"
    Identifier "system-keyboard"
    MatchIsKeyboard "on"
    Option "XkbLayout" "br"
    Option "XkbModel" "abnt2"
EndSection
XKB

# Permissão sudo para grupo wheel
mkdir -p "$AI/etc/sudoers.d"
echo '%wheel ALL=(ALL:ALL) ALL' > "$AI/etc/sudoers.d/10-wheel"
chmod 440 "$AI/etc/sudoers.d/10-wheel"

# Visual Lobo OS (Niri, Noctalia, terminal, lançador, Firefox, papel de parede)
cp -r "$AQUI/rootfs/." "$AI/"

# Instalador no HD (roda pelo menu de boot ou pelo atalho no lançador)
install -Dm755 "$AQUI/lobo-instalar.sh" "$AI/usr/local/bin/lobo-instalar"
mkdir -p "$AI/usr/share/applications"
cat > "$AI/usr/share/applications/lobo-instalar.desktop" <<'LOBO_DESKTOP'
[Desktop Entry]
Type=Application
Name=Instalar LOBO OS no HD
Name[pt_BR]=Instalar LOBO OS no HD
Comment=Instala a LOBO OS 2.0 no disco (apaga o disco escolhido)
Exec=kitty --hold -e sudo /usr/local/bin/lobo-instalar
Icon=drive-harddisk
Terminal=false
Categories=System;
Keywords=instalar;install;disco;hd;
LOBO_DESKTOP
chmod 644 "$AI/usr/share/applications/lobo-instalar.desktop"

# Ajustes feitos depois que o mkarchiso instala os pacotes, para não conflitar
# com arquivos pertencentes aos pacotes filesystem, bash e sddm no airootfs:
#   - /usr/lib/os-release (identidade LOBO OS, preservando IMAGE_ID/IMAGE_VERSION)
#   - /etc/skel/.bashrc (prompt neon e fastfetch)
#   - papel de parede do lobo na tela de login (tema elarun do SDDM)
rm -f "$AI/usr/lib/os-release" "$AI/etc/skel/.bashrc"
mkdir -p "$AI/usr/share/lobo-os" "$AI/root"
cp "$AQUI/rootfs/usr/lib/os-release" "$AI/usr/share/lobo-os/os-release"
cp "$AQUI/rootfs/etc/skel/.bashrc" "$AI/usr/share/lobo-os/bashrc"
cat > "$AI/root/customize_airootfs.sh" <<'LOBO_CUSTOM'
#!/usr/bin/env bash
set -euo pipefail
IMG="$(grep -E '^(IMAGE_ID|IMAGE_VERSION)=' /usr/lib/os-release || true)"
install -Dm644 /usr/share/lobo-os/os-release /usr/lib/os-release
if [ -n "$IMG" ]; then
  printf '%s\n' "$IMG" >> /usr/lib/os-release
fi
install -Dm644 /usr/share/lobo-os/bashrc /etc/skel/.bashrc
install -Dm644 /usr/share/backgrounds/lobo-os.png /usr/share/sddm/themes/elarun/images/background.png
# Tema elarun no greeter Qt6 (o pacote sddm do Arch só traz as bibliotecas Qt6;
# sem QtVersion o SDDM tenta abrir o greeter Qt5 e a tela de login fica preta)
if [ -f /usr/share/sddm/themes/elarun/metadata.desktop ]; then
  grep -q '^QtVersion=' /usr/share/sddm/themes/elarun/metadata.desktop || sed -i '/^Theme-API=/a QtVersion=6' /usr/share/sddm/themes/elarun/metadata.desktop
  sed -i 's|^background=.*|background=/usr/share/sddm/themes/elarun/images/background.png|' /usr/share/sddm/themes/elarun/theme.conf
  if [ -d /usr/lib/qt6/qml/SddmComponents ]; then
    install -Dm644 /usr/share/sddm/themes/elarun/angle-down.png /usr/lib/qt6/qml/SddmComponents/angle-down.png
  fi
fi
LOBO_CUSTOM
chmod 755 "$AI/root/customize_airootfs.sh"

# Cópia do kit dentro da ISO, para aplicar depois da instalação no HD
mkdir -p "$AI/root/lobo-os-2"
cp -r "$AQUI/rootfs" "$AQUI/pacotes.txt" "$AQUI/construir-aur.sh" "$AQUI/instalar.sh" "$AQUI/lobo-instalar.sh" "$AQUI/lobo-os.png" "$AI/root/lobo-os-2/"
chmod 755 "$AI/root/lobo-os-2/lobo-instalar.sh"
cp "$AQUI"/lobo-os.png.b64.part* "$AI/root/lobo-os-2/" 2>/dev/null || true

log "4. Configurando usuário live (lobo/lobo), SDDM e rede"
cat > "$AI/usr/local/bin/lobo-live-setup" <<'LIVE'
#!/usr/bin/env bash
set -euo pipefail

if [ -f /etc/.lobo-initialized ]; then
  exit 0
fi

# Gera locale pt_BR.UTF-8 se ainda não estiver pronto
if command -v locale-gen >/dev/null 2>&1; then
  locale-gen || true
fi

# Cria usuário live lobo (senha: lobo) copiando /etc/skel
if ! id lobo >/dev/null 2>&1; then
  GRUPOS=""
  for g in wheel video audio input storage power network; do
    if getent group "$g" >/dev/null 2>&1; then
      GRUPOS="${GRUPOS:+$GRUPOS,}$g"
    fi
  done
  if [ -n "$GRUPOS" ]; then
    useradd -m -s /bin/bash -G "$GRUPOS" -c "LOBO OS Live" lobo
  else
    useradd -m -s /bin/bash -c "LOBO OS Live" lobo
  fi
  echo "lobo:lobo" | chpasswd
fi

touch /etc/.lobo-initialized
LIVE
chmod 755 "$AI/usr/local/bin/lobo-live-setup"

mkdir -p "$AI/etc/systemd/system/multi-user.target.wants"
cat > "$AI/etc/systemd/system/lobo-live-setup.service" <<'SVC'
[Unit]
Description=Configuração inicial da sessão live LOBO OS
Before=display-manager.service sddm.service systemd-user-sessions.service
ConditionPathExists=!/etc/.lobo-initialized

[Service]
Type=oneshot
ExecStart=/usr/local/bin/lobo-live-setup
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
SVC

# Modo instalar no HD: ativado pela entrada "Instalar LOBO OS 2.0 no HD" do menu de boot
# (kernel com lobo.install=1). Roda o instalador no tty1 antes da sessão gráfica.
cat > "$AI/etc/systemd/system/lobo-install-mode.service" <<'INSTALL_SVC'
[Unit]
Description=Instalador da LOBO OS 2.0 no HD (modo de boot lobo.install=1)
ConditionKernelCommandLine=lobo.install=1
ConditionPathExists=/usr/local/bin/lobo-instalar
After=systemd-vconsole-setup.service lobo-live-setup.service getty@tty1.service
Before=display-manager.service
Conflicts=getty@tty1.service

[Service]
Type=oneshot
Environment=TERM=linux
Environment=LOBO_INSTALL_MODE=1
StandardInput=tty
StandardOutput=tty
StandardError=tty
TTYPath=/dev/tty1
TTYReset=yes
TTYVHangup=yes
TTYVTDisallocate=no
ExecStart=/usr/local/bin/lobo-instalar
TimeoutSec=0

[Install]
WantedBy=multi-user.target
INSTALL_SVC
chmod 644 "$AI/etc/systemd/system/lobo-install-mode.service"

# SDDM lembra última sessão e permite escolher Niri ou Xfce Session
mkdir -p "$AI/etc/sddm.conf.d"
cat > "$AI/etc/sddm.conf.d/10-lobo.conf" <<'SDDM'
[General]
DisplayServer=x11

[Theme]
Current=elarun

[Users]
RememberLastUser=true
RememberLastSession=true
SDDM

# Remove autologin de root no tty1 (releng) e serviços de rede que conflitam com NetworkManager
# (mantém systemd-resolved para o DNS continuar funcionando com o NetworkManager)
rm -rf "$AI/etc/systemd/system/getty@tty1.service.d"
find "$AI/etc/systemd/system" -maxdepth 3 \
  \( -name 'systemd-networkd*' -o -name 'iwd.service' \) \
  -exec rm -rf {} +

# Habilita SDDM (alvo gráfico), NetworkManager, Bluetooth e setup inicial do usuário live
ln -sf /usr/lib/systemd/system/sddm.service "$AI/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/graphical.target "$AI/etc/systemd/system/default.target"
ln -sf /usr/lib/systemd/system/NetworkManager.service "$AI/etc/systemd/system/multi-user.target.wants/NetworkManager.service"
ln -sf /usr/lib/systemd/system/bluetooth.service "$AI/etc/systemd/system/multi-user.target.wants/bluetooth.service"
ln -sf /etc/systemd/system/lobo-live-setup.service "$AI/etc/systemd/system/multi-user.target.wants/lobo-live-setup.service"
ln -sf /etc/systemd/system/lobo-install-mode.service "$AI/etc/systemd/system/multi-user.target.wants/lobo-install-mode.service"
ln -sf /usr/lib/systemd/system/power-profiles-daemon.service "$AI/etc/systemd/system/multi-user.target.wants/power-profiles-daemon.service"

# Valida config do Niri se o binário já estiver instalado no host
if command -v niri >/dev/null 2>&1; then
  log "Validando configuração Niri"
  niri validate -c "$AI/etc/skel/.config/niri/config.kdl"
fi

log "5. Ajustando metadados da ISO em profiledef.sh"
VERSAO="2.0-$(date +%Y.%m.%d)"
cat >> "$PROFILE/profiledef.sh" <<PROF

# LOBO OS overrides
iso_name="lobo-os-arch"
iso_label="LOBO_OS_ARCH"
iso_publisher="LOBO OS"
iso_application="LOBO OS 2.0 Neon - Instalador/Live (Arch Linux)"
iso_version="${VERSAO}"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '15')
file_permissions+=(
  ["/etc/sudoers.d"]="0:0:750"
  ["/etc/sudoers.d/10-wheel"]="0:0:440"
  ["/usr/local/bin/lobo-wallpaper-xfce"]="0:0:755"
  ["/usr/local/bin/lobo-live-setup"]="0:0:755"
  ["/usr/local/bin/lobo-instalar"]="0:0:755"
  ["/usr/share/applications/lobo-instalar.desktop"]="0:0:644"
)
PROF

log "5b. Personalizando os menus de boot (LOBO OS)"
for f in "$PROFILE"/syslinux/*.cfg "$PROFILE"/grub/*.cfg; do
  [ -f "$f" ] || continue
  sed -i \
    -e 's/Arch Linux/LOBO OS/g' \
    -e 's/^TIMEOUT 150$/TIMEOUT 80/' \
    -e 's/^timeout=15$/timeout=8/' \
    -e 's/^set timeout=15$/set timeout=8/' \
    "$f"
done
if [ -d "$PROFILE/efiboot" ]; then
  find "$PROFILE/efiboot" -type f -name '*.conf' -exec sed -i \
    -e 's/Arch Linux/LOBO OS/g' \
    -e 's/^timeout 15$/timeout 8/' {} +
fi

# Textos em português e entrada para instalar no HD (padrão do menu: instalar; ao cancelar abre o live)
sed -i \
  -e 's/Boot the LOBO OS install medium on BIOS\./Inicia a LOBO OS 2.0 no modo Live\/Instalador (BIOS)./' \
  -e 's/Boot the LOBO OS install medium on BIOS with speakup screen reader\./Inicia a LOBO OS 2.0 Live\/Instalador (BIOS) com leitor de tela (acessibilidade)./' \
  -e 's/It allows you to install LOBO OS or perform system maintenance\./Use o instalador no menu ou o atalho "Instalar LOBO OS no HD" no desktop./g' \
  -e 's/It allows you to install LOBO OS or perform system maintenance with speech feedback\./Use o instalador no menu ou o atalho "Instalar LOBO OS no HD" no desktop./g' \
  -e 's/ with \^speech/ com leitor de tela/g' \
  "$PROFILE"/syslinux/*.cfg 2>/dev/null || true
for f in "$PROFILE"/syslinux/*.cfg "$PROFILE"/grub/*.cfg; do
  [ -f "$f" ] || continue
  sed -i \
    -e 's/LOBO OS install medium/LOBO OS 2.0 Live\/Instalador/g' \
    -e 's/ with speakup screen reader/ (acessibilidade)/g' \
    "$f"
done
if [ -d "$PROFILE/efiboot" ]; then
  find "$PROFILE/efiboot" -type f -name '*.conf' -exec sed -i \
    -e 's/LOBO OS install medium/LOBO OS 2.0 Live\/Instalador/g' \
    -e 's/ with speakup screen reader/ (acessibilidade)/g' \
    -e 's/ with speech/ (acessibilidade)/g' {} +
fi

# Entrada de boot que roda o instalador direto no tty1 (modo UEFI/systemd-boot)
if [ -d "$PROFILE/efiboot/loader/entries" ]; then
  cat > "$PROFILE/efiboot/loader/entries/00-lobo-instalar.conf" <<'EFIINSTALL'
title    Instalar LOBO OS 2.0 no HD (APAGA o disco todo)
sort-key 00
linux    /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux
initrd   /%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img
options  archisobasedir=%INSTALL_DIR% archisosearchuuid=%ARCHISO_UUID% lobo.install=1 %KERNEL_PARAMS%
EFIINSTALL
  LOADER_CONF="$PROFILE/efiboot/loader/loader.conf"
  if [ -f "$LOADER_CONF" ]; then
    sed -i 's/^timeout [0-9][0-9]*$/timeout 8/' "$LOADER_CONF"
    if grep -q '^default ' "$LOADER_CONF"; then
      sed -i 's/^default .*/default 00-lobo-instalar.conf/' "$LOADER_CONF"
    else
      echo 'default 00-lobo-instalar.conf' >> "$LOADER_CONF"
    fi
  fi
fi

# Entrada de boot que roda o instalador direto no tty1 (modo BIOS/syslinux)
if [ -d "$PROFILE/syslinux" ]; then
  cat > "$PROFILE/syslinux/lobo-instalar.cfg" <<'SYSINSTALL'
LABEL loboinstall
TEXT HELP
Instalador offline da LOBO OS 2.0: escolha o disco, usuario e senha.
ATENCAO: o disco escolhido sera totalmente apagado. Se cancelar, a sessao live abre.
ENDTEXT
MENU LABEL ^Instalar LOBO OS 2.0 no HD (apaga o disco)
LINUX /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux
INITRD /%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img
APPEND archisobasedir=%INSTALL_DIR% archisosearchuuid=%ARCHISO_UUID% lobo.install=1 %KERNEL_PARAMS%
SYSINSTALL
  SYS_CFG="$PROFILE/syslinux/archiso_sys.cfg"
  if [ -f "$SYS_CFG" ]; then
    if ! grep -q '^INCLUDE lobo-instalar.cfg$' "$SYS_CFG"; then
      if grep -q '^INCLUDE archiso_sys-linux.cfg$' "$SYS_CFG"; then
        sed -i 's|^INCLUDE archiso_sys-linux.cfg$|INCLUDE lobo-instalar.cfg\nINCLUDE archiso_sys-linux.cfg|' "$SYS_CFG"
      else
        echo 'INCLUDE lobo-instalar.cfg' >> "$SYS_CFG"
      fi
    fi
    sed -i 's/^DEFAULT arch$/DEFAULT loboinstall/' "$SYS_CFG"
  fi
fi

log "6. Executando mkarchiso (pode demorar)"
mkarchiso -v -w "$WORK" -o "$OUT" "$PROFILE"

GERADA="$(find "$OUT" -maxdepth 1 -name '*.iso' | head -n 1)"
[ -n "$GERADA" ] && [ -f "$GERADA" ] || die "mkarchiso não gerou o arquivo ISO"

rm -f "$SAIDA" "$SAIDA.sha256"
mv "$GERADA" "$SAIDA"
(cd "$AQUI" && sha256sum "$(basename "$SAIDA")" > "$(basename "$SAIDA").sha256")

log "ISO LOBO OS gerada (faça teste de boot em VM): $SAIDA"
