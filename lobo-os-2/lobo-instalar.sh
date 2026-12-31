#!/usr/bin/env bash
# LOBO OS 2.0 Neon - instalador offline no disco (copia o sistema live para o HD).
# Uso: sudo lobo-instalar  (ou escolha "Instalar LOBO OS 2.0 no HD" no menu de boot da ISO)
set -Eeuo pipefail

LOG="/tmp/lobo-instalar.log"
: > "$LOG" 2>/dev/null || true
exec > >(tee -a "$LOG") 2>&1

UEFI=0
DISK=""
USER_NAME=""
USER_FULLNAME=""
PASS=""
ROOT_UUID=""
ESP_UUID=""
PART_ESP=""
PART_ROOT=""
MOUNTED=0

msg() { printf '\n== %s ==\n' "$*"; }

erro() {
  local rc=$?
  trap - ERR
  echo
  echo "ERRO: a instalacao falhou (codigo $rc)."
  echo "Log salvo em $LOG."
  if [ "$MOUNTED" = 1 ] && [ -d /mnt/var/log ]; then
    cp -f "$LOG" /mnt/var/log/lobo-instalacao.log 2>/dev/null || true
  fi
  if [ -n "$DISK" ]; then
    echo "O disco $DISK pode ter ficado parcialmente gravado; rode o instalador de novo."
  fi
  if [ "${LOBO_INSTALL_MODE:-0}" = "1" ] && [ -t 0 ]; then
    echo "Abrindo shell de recuperacao. Digite 'exit' para voltar, ou 'reboot' para reiniciar."
    set +e
    /bin/bash -i
  fi
  exit "$rc"
}
trap erro ERR
trap 'set +e; [ "$MOUNTED" = 1 ] && umount -R /mnt 2>/dev/null || true' EXIT

cancelar() {
  echo
  echo "Instalacao cancelada. Nada foi alterado no disco."
  exit 0
}

banner() {
  cat <<'BANNER'
============================================================
  LOBO OS 2.0 Neon - Instalador no HD (offline)
============================================================
  Instala a LOBO OS completa no disco escolhido:
  Niri + Noctalia, Kitty, Starship, Vicinae, Firefox,
  XFCE reserva, Wi-Fi, Bluetooth e todos os programas.

  ATENCAO: o disco escolhido sera TOTALMENTE APAGADO.
  Nao precisa de internet. Nao e apenas modo live.
============================================================
BANNER
}

verificar_ambiente() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "Rode como root: sudo lobo-instalar"
    return 1
  fi
  local c
  for c in lsblk findmnt parted mkfs.ext4 mkfs.fat mount umount rsync blkid \
           blockdev arch-chroot wipefs tee sync; do
    if ! command -v "$c" >/dev/null 2>&1; then
      echo "ERRO: ferramenta ausente no sistema live: $c"
      return 1
    fi
  done
  if [ -d /sys/firmware/efi ]; then
    UEFI=1
  fi
  banner
  if [ "$UEFI" = 1 ]; then
    echo "Modo detectado: UEFI (boot systemd-boot)."
  else
    echo "Modo detectado: BIOS/Legacy (boot GRUB)."
    echo "Se o seu PC e UEFI, reinicie o pendrive escolhendo o modo UEFI na BIOS."
  fi
}

escolher_disco() {
  local live_src real pk typ nome i opcao info bytes
  local -a live_disks=() discos=()

  # Descobre o disco onde esta a ISO em uso para nao oferecer ele como destino
  while read -r live_src _; do
    [ -n "$live_src" ] || continue
    real="$(readlink -f "$live_src" 2>/dev/null || printf '%s' "$live_src")"
    [ -b "$real" ] || continue
    typ="$(lsblk -dn -o TYPE "$real" 2>/dev/null | tr -d '[:space:]')"
    if [ "$typ" = "disk" ]; then
      live_disks+=("$(basename "$real")")
    else
      pk="$(lsblk -no PKNAME "$real" 2>/dev/null | head -n1 | tr -d '[:space:]')"
      [ -n "$pk" ] && live_disks+=("$pk")
    fi
  done < <(findmnt -rn -o SOURCE,TARGET 2>/dev/null | awk '$2 ~ /^\/run\/archiso(\/|$)/ {print $1, $2}')
  if [ -b /dev/disk/by-label/LOBO_OS_ARCH ]; then
    real="$(readlink -f /dev/disk/by-label/LOBO_OS_ARCH 2>/dev/null || true)"
    if [ -n "$real" ] && [ -b "$real" ]; then
      pk="$(lsblk -no PKNAME "$real" 2>/dev/null | head -n1 | tr -d '[:space:]')"
      if [ -n "$pk" ]; then
        live_disks+=("$pk")
      elif [ "$(lsblk -dn -o TYPE "$real" 2>/dev/null | tr -d '[:space:]')" = "disk" ]; then
        live_disks+=("$(basename "$real")")
      fi
    fi
  fi

  while IFS= read -r nome; do
    [ -n "$nome" ] || continue
    case "$nome" in
      /dev/loop*|/dev/ram*|/dev/zram*|/dev/sr*|/dev/fd*|/dev/nbd*|/dev/md*|/dev/dm-*) continue ;;
    esac
    local ignorar=0 ld
    for ld in "${live_disks[@]:-}"; do
      [ -n "$ld" ] || continue
      if [ "$(basename "$nome")" = "$ld" ]; then
        ignorar=1
        break
      fi
    done
    [ "$ignorar" = 1 ] && continue
    discos+=("$nome")
  done < <(lsblk -dnpo NAME,TYPE 2>/dev/null | awk '$2 == "disk" { print $1 }')

  echo
  echo "Discos disponiveis para instalar (o pendrive da ISO em uso e ignorado):"
  if [ "${#discos[@]}" -eq 0 ]; then
    echo "ERRO: nenhum disco encontrado. Conecte o disco destino (diferente do pendrive da ISO)."
    return 1
  fi
  i=1
  for nome in "${discos[@]}"; do
    info="$(lsblk -dn -o SIZE,MODEL,TRAN "$nome" 2>/dev/null | tr -s ' ' | sed 's/^ //; s/ $//')"
    printf '  %2d) %-14s %s\n' "$i" "$nome" "$info"
    i=$((i + 1))
  done
  if [ "${#live_disks[@]}" -gt 0 ]; then
    echo "  (ignorado por ser a midia da ISO em uso: ${live_disks[*]})"
  fi

  while true; do
    if ! read -rp "Numero do disco para instalar (0 = cancelar): " opcao; then
      echo
      return 1
    fi
    if [ "$opcao" = "0" ]; then
      cancelar
    fi
    if [[ "$opcao" =~ ^[0-9]+$ ]] && [ "$opcao" -ge 1 ] && [ "$opcao" -le "${#discos[@]}" ]; then
      DISK="${discos[$((opcao - 1))]}"
      break
    fi
    echo "Opcao invalida."
  done

  bytes="$(blockdev --getsize64 "$DISK" 2>/dev/null || echo 0)"
  if [ "${bytes:-0}" -lt $((16 * 1024 * 1024 * 1024)) ]; then
    echo "ERRO: disco pequeno demais (minimo 16 GB)."
    return 1
  fi
}

confirmar_e_usuario() {
  local confirma pass2
  echo
  lsblk -o NAME,SIZE,TYPE,FSTYPE,MODEL,MOUNTPOINTS "$DISK" 2>/dev/null || true
  echo
  echo "ATENCAO: TODOS OS DADOS DE $DISK SERAO APAGADOS (inclusive Windows, se houver)!"
  if ! read -rp "Para confirmar, digite APAGAR (em maiusculas): " confirma; then
    echo
    return 1
  fi
  if [ "$confirma" != "APAGAR" ]; then
    cancelar
  fi

  echo
  while true; do
    if ! read -rp "Nome de usuario (padrao: lobo): " USER_NAME; then
      echo
      return 1
    fi
    USER_NAME="${USER_NAME:-lobo}"
    if [ "${#USER_NAME}" -gt 32 ] || ! [[ "$USER_NAME" =~ ^[a-z][a-z0-9_]*$ ]]; then
      echo "Invalido: use letras minusculas, numeros e _ (comecando por letra); maximo 32."
      continue
    fi
    if [ "$USER_NAME" != "lobo" ] && getent passwd "$USER_NAME" >/dev/null 2>&1; then
      echo "Invalido: ja existe um usuario do sistema com esse nome."
      continue
    fi
    if [ "$USER_NAME" != "lobo" ] && getent group "$USER_NAME" >/dev/null 2>&1; then
      echo "Invalido: ja existe um grupo do sistema com esse nome; escolha outro."
      continue
    fi
    case "$USER_NAME" in
      root|daemon|bin|sys|sync|games|man|lp|mail|news|uucp|proxy|www-data|backup|list|irc|_apt|nobody|systemd-*) echo "Invalido: nome reservado."; continue ;;
    esac
    break
  done

  if ! read -rp "Nome completo (padrao: LOBO OS): " USER_FULLNAME; then
    echo
    return 1
  fi
  USER_FULLNAME="${USER_FULLNAME:-LOBO OS}"
  case "$USER_FULLNAME" in
    *:*|*$'\n'*)
      echo "O nome completo nao pode conter ':' nem quebra de linha."
      return 1
      ;;
  esac

  while true; do
    if ! IFS= read -rsp "Senha de $USER_NAME (tambem sera a senha do root): " PASS; then
      echo
      return 1
    fi
    echo
    if ! IFS= read -rsp "Repita a senha: " pass2; then
      echo
      return 1
    fi
    echo
    if [ "$PASS" != "$pass2" ]; then
      echo "As senhas nao conferem. Tente de novo."
      continue
    fi
    if [ -z "$PASS" ]; then
      echo "A senha nao pode ficar vazia."
      continue
    fi
    case "$PASS" in
      *:*|*$'\n'*)
        echo "A senha nao pode conter ':' nem quebra de linha."
        continue
        ;;
    esac
    break
  done
  unset pass2
}

particionar_e_montar() {
  local dev mp sw nome partn p1 p2
  msg "Particionando e formatando $DISK"
  umount -R /mnt 2>/dev/null || true
  # Evita que o montador automatico do modo live remonte o disco durante a instalacao
  pkill -f '[u]diskie' 2>/dev/null || true

  while IFS= read -r dev; do
    [ -n "$dev" ] || continue
    while IFS= read -r mp; do
      [ -n "$mp" ] || continue
      umount -R "$mp" 2>/dev/null || true
    done < <(findmnt -rn -o TARGET -S "$dev" 2>/dev/null || true)
  done < <(lsblk -nrpo NAME "$DISK" 2>/dev/null || true)

  for sw in $(lsblk -nrpo NAME,FSTYPE "$DISK" 2>/dev/null | awk '$2 == "swap" { print $1 }'); do
    swapoff "$sw" 2>/dev/null || true
  done

  wipefs -a "$DISK" >/dev/null 2>&1 || true
  parted -s "$DISK" mklabel gpt
  if [ "$UEFI" = 1 ]; then
    parted -s "$DISK" mkpart ESP fat32 1MiB 513MiB
    parted -s "$DISK" set 1 esp on
    parted -s "$DISK" mkpart root ext4 513MiB 100%
  else
    parted -s "$DISK" mkpart bios_grub 1MiB 3MiB
    parted -s "$DISK" set 1 bios_grub on
    parted -s "$DISK" mkpart root ext4 3MiB 100%
  fi
  command -v partprobe >/dev/null 2>&1 && partprobe "$DISK" >/dev/null 2>&1 || true
  command -v udevadm >/dev/null 2>&1 && udevadm settle 2>/dev/null || true

  p1=""
  p2=""
  for _ in $(seq 1 20); do
    while read -r nome partn; do
      case "$partn" in
        1) p1="$nome" ;;
        2) p2="$nome" ;;
      esac
    done < <(lsblk -nrpo NAME,PARTN "$DISK" 2>/dev/null | awk '$2 != "" { print $1, $2 }')
    if [ -n "$p1" ] && [ -n "$p2" ] && [ -b "$p1" ] && [ -b "$p2" ]; then
      break
    fi
    sleep 1
  done
  if [ -z "$p1" ] || [ -z "$p2" ] || [ ! -b "$p1" ] || [ ! -b "$p2" ]; then
    echo "ERRO: as particoes novas nao apareceram no sistema."
    return 1
  fi

  wipefs -a "$p1" >/dev/null 2>&1 || true
  wipefs -a "$p2" >/dev/null 2>&1 || true
  if [ "$UEFI" = 1 ]; then
    mkfs.fat -F32 -n LOBO_ESP "$p1" >/dev/null
    PART_ESP="$p1"
    PART_ROOT="$p2"
  else
    PART_ROOT="$p2"
  fi
  mkfs.ext4 -F -q -L LOBO_ROOT "$PART_ROOT"

  ROOT_UUID="$(blkid -p -s UUID -o value "$PART_ROOT" 2>/dev/null || true)"
  if [ -z "$ROOT_UUID" ]; then
    echo "ERRO: nao foi possivel obter o UUID da particao raiz."
    return 1
  fi
  if [ "$UEFI" = 1 ]; then
    ESP_UUID="$(blkid -p -s UUID -o value "$PART_ESP" 2>/dev/null || true)"
    if [ -z "$ESP_UUID" ]; then
      echo "ERRO: nao foi possivel obter o UUID da particao EFI."
      return 1
    fi
  fi

  # Se algum automount pegou a particao recem-formatada, desmonta antes de usar
  for dev in ${PART_ESP:+"$PART_ESP"} "$PART_ROOT"; do
    [ -n "$dev" ] && [ -b "$dev" ] || continue
    while IFS= read -r mp; do
      [ -n "$mp" ] && umount "$mp" 2>/dev/null || true
    done < <(findmnt -rn -o TARGET -S "$dev" 2>/dev/null || true)
  done

  mkdir -p /mnt
  mount "$PART_ROOT" /mnt
  MOUNTED=1
  mkdir -p /mnt/boot
  if [ "$UEFI" = 1 ]; then
    mount "$PART_ESP" /mnt/boot
  fi
}

copiar_sistema() {
  msg "Copiando a LOBO OS para o disco (pode levar de 3 a 10 minutos)"
  rsync -aHAX --one-file-system --no-inc-recursive --info=progress2 \
    --exclude=/proc --exclude=/sys --exclude=/dev --exclude=/run \
    --exclude=/tmp --exclude=/mnt --exclude=/media --exclude=/lost+found \
    --exclude=/boot --exclude=/home --exclude=/root \
    --exclude=/var/cache --exclude=/var/log --exclude=/var/tmp \
    --exclude=/etc/.lobo-initialized \
    / /mnt/

  # O rsync exclui estes diretorios; eles precisam existir no sistema instalado
  # (mountpoints de /proc, /sys, /dev, /run usados pelo boot e pelo arch-chroot)
  mkdir -p /mnt/proc /mnt/sys /mnt/dev/pts /mnt/dev/shm /mnt/run /mnt/home \
           /mnt/root /mnt/tmp /mnt/var/tmp /mnt/var/cache/pacman/pkg /mnt/var/log \
           /mnt/var/spool/mail /mnt/media /mnt/mnt /mnt/srv /mnt/opt
  chmod 555 /mnt/proc /mnt/sys
  chmod 755 /mnt/dev /mnt/dev/pts /mnt/dev/shm /mnt/run /mnt/home \
            /mnt/var/cache /mnt/var/cache/pacman /mnt/var/cache/pacman/pkg \
            /mnt/var/log /mnt/var/spool/mail /mnt/media /mnt/mnt /mnt/srv /mnt/opt
  chmod 700 /mnt/root
  chmod 1777 /mnt/tmp /mnt/var/tmp /mnt/var/spool/mail
  if [ "$UEFI" = 0 ]; then
    mkdir -p /mnt/boot
    chmod 755 /mnt/boot
  fi
}

configurar_sistema() {
  msg "Configurando usuario, initramfs, bootloader e servicos"
  cat > /mnt/root/.lobo-postinstall.sh <<'POSTINSTALL'
#!/usr/bin/env bash
set -Eeuo pipefail
trap 'echo "ERRO no pos-instalacao (linha $LINENO): $BASH_COMMAND" >&2' ERR
export HOME=/root

: "${LOBO_USER:?}"
: "${LOBO_FULLNAME:?}"
: "${LOBO_PASS:?}"
: "${LOBO_ROOT_UUID:?}"
: "${LOBO_ESP_UUID:-}"
: "${LOBO_UEFI:?}"
: "${LOBO_DISK:?}"

# Remove o usuario live 'lobo' e restos da sessao live que foram copiados
for f in /etc/passwd /etc/shadow /etc/subuid /etc/subgid; do
  if [ -f "$f" ]; then sed -i '/^lobo:/d' "$f"; fi
done
for f in /etc/group /etc/gshadow; do
  [ -f "$f" ] || continue
  awk -F: -v OFS=: '
    $1 == "lobo" { next }
    {
      if (NF >= 4) {
        n = split($4, a, ",")
        out = ""
        for (i = 1; i <= n; i++) {
          if (a[i] != "" && a[i] != "lobo") out = (out == "" ? a[i] : out "," a[i])
        }
        $4 = out
      }
      print
    }
  ' "$f" > "$f.lobo-tmp"
  chmod --reference="$f" "$f.lobo-tmp"
  chown --reference="$f" "$f.lobo-tmp"
  mv -f "$f.lobo-tmp" "$f"
done
rm -rf /home/lobo /var/spool/mail/lobo
# Estado de login do usuario live que nao deve ir para o sistema instalado
rm -f /var/lib/sddm/state.conf /var/lib/AccountsService/users/lobo \
      /var/lib/systemd/random-seed

# Limpa arquivos e servicos exclusivos do sistema live
rm -f /etc/.lobo-initialized
rm -f /usr/local/bin/lobo-instalar /usr/share/applications/lobo-instalar.desktop
rm -f /usr/local/bin/lobo-live-setup /usr/local/bin/choose-mirror \
      /usr/local/bin/livecd-sound /usr/local/bin/Installation_guide
rm -rf /usr/local/share/livecd-sound /root/lobo-os-2
rm -f /etc/systemd/system/lobo-live-setup.service \
      /etc/systemd/system/lobo-install-mode.service \
      /etc/systemd/system/multi-user.target.wants/lobo-live-setup.service \
      /etc/systemd/system/multi-user.target.wants/lobo-install-mode.service \
      /etc/systemd/system/pacman-init.service \
      /etc/systemd/system/etc-pacman.d-gnupg.mount \
      /etc/systemd/system/choose-mirror.service \
      /etc/systemd/system/livecd-talk.service \
      /etc/systemd/system/livecd-alsa-unmuter.service
rm -f /etc/systemd/system/multi-user.target.wants/choose-mirror.service \
      /etc/systemd/system/multi-user.target.wants/pacman-init.service \
      /etc/systemd/system/multi-user.target.wants/livecd-talk.service \
      /etc/systemd/system/sound.target.wants/livecd-alsa-unmuter.service \
      /etc/systemd/system/multi-user.target.wants/sshd.service \
      /etc/systemd/system/multi-user.target.wants/ModemManager.service \
      /etc/systemd/system/multi-user.target.wants/hv_fcopy_daemon.service \
      /etc/systemd/system/multi-user.target.wants/hv_kvp_daemon.service \
      /etc/systemd/system/multi-user.target.wants/hv_vss_daemon.service \
      /etc/systemd/system/multi-user.target.wants/vboxservice.service \
      /etc/systemd/system/multi-user.target.wants/vmtoolsd.service \
      /etc/systemd/system/multi-user.target.wants/vmware-vmblock-fuse.service \
      /etc/systemd/system/multi-user.target.wants/systemd-networkd.service \
      /etc/systemd/system/multi-user.target.wants/iwd.service \
      /etc/systemd/system/sockets.target.wants/systemd-networkd.socket \
      /etc/systemd/system/network-online.target.wants/systemd-networkd-wait-online.service \
      /etc/systemd/system/dbus-org.freedesktop.network1.service \
      /etc/systemd/system/dbus-org.freedesktop.ModemManager1.service \
      /etc/systemd/system/sysinit.target.wants/systemd-time-wait-sync.service
rm -rf /etc/systemd/system/getty@tty1.service.d
rm -rf /etc/systemd/system/cloud-init.target.wants \
       /etc/systemd/system/network-online.target.wants \
       /etc/systemd/system/systemd-networkd-wait-online.service.d
rm -rf /etc/systemd/network /etc/systemd/networkd.conf.d
rm -f /etc/systemd/journald.conf.d/volatile-storage.conf \
      /etc/systemd/logind.conf.d/do-not-suspend.conf \
      /etc/systemd/resolved.conf.d/archiso.conf
rm -f /etc/ssh/sshd_config.d/10-archiso.conf
rm -f /etc/mkinitcpio.conf.d/archiso.conf
rm -f /etc/pacman.d/hooks/uncomment-mirrors.hook \
      /etc/pacman.d/hooks/zzzz99-remove-custom-hooks-from-airootfs.hook
rm -f /root/.automated_script.sh /root/.zlogin

# cloud-init nao e necessario num PC comum (era usado apenas no boot live)
mkdir -p /etc/cloud
: > /etc/cloud/cloud-init.disabled

# Identidade da maquina
echo lobo-os > /etc/hostname
cat > /etc/hosts <<'HOSTS'
127.0.0.1 localhost
::1 localhost
127.0.1.1 lobo-os.localdomain lobo-os
HOSTS
rm -f /etc/machine-id
systemd-machine-id-setup >/dev/null 2>&1 || true

# fstab do disco novo
{
  echo "# /etc/fstab: LOBO OS 2.0 Neon"
  echo "# <file system> <dir> <type> <options> <dump> <pass>"
  echo "UUID=$LOBO_ROOT_UUID / ext4 rw,relatime 0 1"
  if [ "$LOBO_UEFI" = 1 ]; then
    echo "UUID=$LOBO_ESP_UUID /boot vfat rw,relatime,fmask=0022,dmask=0022,codepage=437,iocharset=ascii,shortname=mixed,utf8,errors=remount-ro 0 2"
  fi
} > /etc/fstab

cat > /etc/motd <<'MOTD_INST'
   __    ___  ____  ____    ___  ____
  / /   / _ \/ __ )/ __ \  / _ \/ __/
 / /__ / // / __  / /_/ / / // /\ \
/____//____/____/ \____/  \___/___/

        LOBO OS 2.0 · Neon (Arch Linux)

Atalhos (Mod = tecla Windows):
  Mod+Espaço Vicinae   Mod+B Firefox   Mod+T Terminal
  Mod+D Lançador       Mod+O Visão geral   Mod+Q Fechar
Wi-Fi: NetworkManager (nmtui ou ícone do Noctalia)
Bluetooth: Blueman (blueman-manager ou ícone do Noctalia)
MOTD_INST

# Usuario novo (as configuracoes do /etc/skel da LOBO OS sao copiadas para a casa dele)
grupos=""
for g in wheel video audio input storage power network; do
  if getent group "$g" >/dev/null 2>&1; then
    grupos="${grupos:+$grupos,}$g"
  fi
done
if [ -n "$grupos" ]; then
  useradd -m -U -s /bin/bash -G "$grupos" -c "$LOBO_FULLNAME" "$LOBO_USER"
else
  useradd -m -U -s /bin/bash -c "$LOBO_FULLNAME" "$LOBO_USER"
fi
printf '%s:%s\n' "$LOBO_USER" "$LOBO_PASS" | chpasswd
printf 'root:%s\n' "$LOBO_PASS" | chpasswd
unset LOBO_PASS
chmod 644 /etc/passwd /etc/group
chmod 400 /etc/shadow
chmod 600 /etc/gshadow

# Sudo para o grupo wheel
install -d -m 750 /etc/sudoers.d
printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/10-wheel.tmp
chmod 440 /etc/sudoers.d/10-wheel.tmp
mv -f /etc/sudoers.d/10-wheel.tmp /etc/sudoers.d/10-wheel

# Locale pt_BR (garante as linhas e gera o arquivo de locales)
touch /etc/locale.gen
grep -q '^pt_BR.UTF-8 UTF-8' /etc/locale.gen || echo 'pt_BR.UTF-8 UTF-8' >> /etc/locale.gen
grep -q '^en_US.UTF-8 UTF-8' /etc/locale.gen || echo 'en_US.UTF-8 UTF-8' >> /etc/locale.gen
locale-gen
if [ ! -s /etc/locale.conf ] || ! grep -q '^LANG=' /etc/locale.conf; then
  echo 'LANG=pt_BR.UTF-8' > /etc/locale.conf
fi
if [ ! -s /etc/vconsole.conf ]; then
  echo 'KEYMAP=br-abnt2' > /etc/vconsole.conf
fi

# Chaveiro do pacman (normalmente ja vem pronto do live; se nao, cria offline)
if [ ! -s /etc/pacman.d/gnupg/trustdb.gpg ]; then
  rm -rf /etc/pacman.d/gnupg
  pacman-key --init
  pacman-key --populate archlinux
fi

# Kernel e initramfs do sistema instalado (sem os hooks do archiso)
KVER="$(ls -1 /usr/lib/modules 2>/dev/null | grep -E '^[0-9]' | head -n1 || true)"
if [ -z "$KVER" ] || [ ! -s "/usr/lib/modules/$KVER/vmlinuz" ]; then
  echo "ERRO: kernel linux nao encontrado em /usr/lib/modules."
  exit 1
fi
install -Dm644 "/usr/lib/modules/$KVER/vmlinuz" /boot/vmlinuz-linux
if grep -q 'archiso' /etc/mkinitcpio.conf 2>/dev/null; then
  cat > /etc/mkinitcpio.conf <<'MKINIT'
MODULES=()
BINARIES=()
FILES=()
HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole block filesystems fsck)
MKINIT
fi
echo "Gerando initramfs (mkinitcpio -P)..."
mkinitcpio -P
if [ ! -s /boot/initramfs-linux.img ]; then
  echo "ERRO: /boot/initramfs-linux.img nao foi gerado."
  exit 1
fi

# Bootloader
if [ "$LOBO_UEFI" = 1 ]; then
  if [ ! -f /usr/lib/systemd/boot/efi/systemd-bootx64.efi ]; then
    echo "ERRO: systemd-bootx64.efi nao encontrado."
    exit 1
  fi
  mkdir -p /boot/EFI/BOOT /boot/EFI/systemd /boot/loader/entries
  install -m 644 /usr/lib/systemd/boot/efi/systemd-bootx64.efi /boot/EFI/systemd/systemd-bootx64.efi
  install -m 644 /usr/lib/systemd/boot/efi/systemd-bootx64.efi /boot/EFI/BOOT/BOOTX64.EFI
  cat > /boot/loader/loader.conf <<'LOADER'
timeout 3
default lobo.conf
editor no
LOADER
  cat > /boot/loader/entries/lobo.conf <<ENTRY
title    LOBO OS 2.0 Neon (Arch Linux)
linux    /vmlinuz-linux
initrd   /initramfs-linux.img
options  root=UUID=$LOBO_ROOT_UUID rw quiet loglevel=3
ENTRY
  if command -v efibootmgr >/dev/null 2>&1 && [ -d /sys/firmware/efi/efivars ]; then
    if ! efibootmgr -c -d "$LOBO_DISK" -p 1 -L "LOBO OS" -l '\EFI\systemd\systemd-bootx64.efi'; then
      echo "Aviso: nao foi possivel criar a entrada UEFI; o boot usara o caminho de fallback EFI/BOOT/BOOTX64.EFI."
    fi
  else
    echo "Aviso: efibootmgr/efivars indisponivel; o boot UEFI usara o caminho de fallback EFI/BOOT/BOOTX64.EFI."
  fi
else
  mkdir -p /boot/grub
  if [ -f /etc/default/grub ]; then
    sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="LOBO OS"/' /etc/default/grub
    grep -q '^GRUB_DISTRIBUTOR=' /etc/default/grub || echo 'GRUB_DISTRIBUTOR="LOBO OS"' >> /etc/default/grub
    sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=3/' /etc/default/grub
    grep -q '^GRUB_TIMEOUT=' /etc/default/grub || echo 'GRUB_TIMEOUT=3' >> /etc/default/grub
    sed -i 's/^#GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=menu/' /etc/default/grub
    sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="quiet loglevel=3"/' /etc/default/grub
    grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub || echo 'GRUB_CMDLINE_LINUX_DEFAULT="quiet loglevel=3"' >> /etc/default/grub
  else
    printf 'GRUB_DISTRIBUTOR="LOBO OS"\nGRUB_TIMEOUT=3\nGRUB_TIMEOUT_STYLE=menu\nGRUB_CMDLINE_LINUX_DEFAULT="quiet loglevel=3"\n' > /etc/default/grub
  fi
  grub-install --target=i386-pc --recheck "$LOBO_DISK"
  if ! grub-mkconfig -o /boot/grub/grub.cfg; then
    cat > /boot/grub/grub.cfg <<GRUBCFG
insmod part_gpt
insmod ext2
insmod search_fs_uuid
search --no-floppy --fs-uuid --set=root $LOBO_ROOT_UUID
set timeout=3
set default=0
menuentry "LOBO OS 2.0 Neon (Arch Linux)" {
    linux /boot/vmlinuz-linux root=UUID=$LOBO_ROOT_UUID rw quiet loglevel=3
    initrd /boot/initramfs-linux.img
}
GRUBCFG
  fi
fi

# Servicos essenciais da LOBO OS
enable_unit() {
  local unit="$1" target="$2"
  if [ -f "/usr/lib/systemd/system/$unit" ]; then
    mkdir -p "/etc/systemd/system/$target.wants"
    ln -sf "/usr/lib/systemd/system/$unit" "/etc/systemd/system/$target.wants/$unit"
  fi
}
enable_unit NetworkManager.service multi-user.target
enable_unit bluetooth.service multi-user.target
enable_unit power-profiles-daemon.service multi-user.target
enable_unit systemd-resolved.service multi-user.target
enable_unit systemd-timesyncd.service sysinit.target
ln -sf /usr/lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service
ln -sf /usr/lib/systemd/system/graphical.target /etc/systemd/system/default.target
mkdir -p /etc/systemd/system/multi-user.target.wants

echo "Sistema instalado configurado com sucesso."
POSTINSTALL
  chmod 700 /mnt/root/.lobo-postinstall.sh

  arch-chroot /mnt env \
    LOBO_USER="$USER_NAME" \
    LOBO_FULLNAME="$USER_FULLNAME" \
    LOBO_PASS="$PASS" \
    LOBO_ROOT_UUID="$ROOT_UUID" \
    LOBO_ESP_UUID="${ESP_UUID:-}" \
    LOBO_UEFI="$UEFI" \
    LOBO_DISK="$DISK" \
    /bin/bash /root/.lobo-postinstall.sh

  rm -f /mnt/root/.lobo-postinstall.sh
  if [ ! -s /mnt/boot/initramfs-linux.img ]; then
    echo "ERRO: initramfs nao foi gerado no disco."
    return 1
  fi
  if [ "$UEFI" = 1 ]; then
    if [ ! -s /mnt/boot/EFI/BOOT/BOOTX64.EFI ] || [ ! -s /mnt/boot/loader/entries/lobo.conf ]; then
      echo "ERRO: arquivos do systemd-boot ausentes no disco."
      return 1
    fi
  else
    if [ ! -s /mnt/boot/grub/grub.cfg ]; then
      echo "ERRO: grub.cfg ausente no disco."
      return 1
    fi
  fi
}

finalizar() {
  msg "Finalizando"
  mkdir -p /mnt/var/log
  cp -f "$LOG" /mnt/var/log/lobo-instalacao.log 2>/dev/null || true
  chmod 644 /mnt/var/log/lobo-instalacao.log 2>/dev/null || true
  sync
  umount -R /mnt 2>/dev/null || true
  MOUNTED=0
  echo
  echo "============================================================"
  echo " LOBO OS 2.0 Neon instalada com sucesso em $DISK!"
  echo " Usuario: $USER_NAME (sudo com a senha escolhida)"
  echo " Senha do root: a mesma escolhida para $USER_NAME"
  if [ "$UEFI" = 1 ]; then
    echo " Boot: UEFI (systemd-boot)"
  else
    echo " Boot: BIOS/Legacy (GRUB)"
  fi
  echo " Remova o pendrive/ISO e pressione Enter para reiniciar."
  echo "============================================================"
  if ! read -rp "" _; then
    :
  fi
  sync
  reboot || true
}

main() {
  verificar_ambiente
  escolher_disco
  confirmar_e_usuario
  particionar_e_montar
  copiar_sistema
  configurar_sistema
  finalizar
}

main "$@"
