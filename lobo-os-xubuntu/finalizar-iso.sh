#!/usr/bin/env bash
# LOBO OS: gera a ISO a partir de uma ISO Xubuntu 26.04 amd64.
# Uso: sudo bash finalizar-iso.sh /caminho/xubuntu-26.04-desktop-amd64.iso
set -euo pipefail

die() { echo "ERRO: $*" >&2; exit 1; }
log() { printf '\n== %s ==\n' "$*"; }

AQUI="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" -eq 0 ] || die "rode com sudo"
[ "$(uname -m)" = x86_64 ] || die "precisa de um computador x86_64"
if [ $# -ne 1 ] || [ ! -f "$1" ]; then die "informe o caminho da ISO original"; fi
ORIG="$(readlink -f "$1")"
SAIDA="$AQUI/lobo-os-xubuntu-26.04-amd64.iso"
[ "$ORIG" != "$SAIDA" ] || die "a ISO original não pode ser a de saída"
for c in xorriso unsquashfs mksquashfs python3; do
  command -v "$c" >/dev/null || die "falta $c: sudo apt install xorriso squashfs-tools python3"
done
for f in 1-niri-noctalia.sh 2-papel-de-parede.sh 3-projeto-lobo.sh lobo-os.png lobo-icone.png; do
  [ -f "$AQUI/$f" ] || die "falta o arquivo $f nesta pasta"
done

# pasta de trabalho nova a cada execução, em disco Linux (ext4, btrfs ou xfs)
W="$(mktemp -d "$AQUI/trabalho.XXXXXX")"
M="$W/root"
limpar() {
  set +e
  mountpoint -q "$M" && umount -R -l "$M"
  if findmnt -rn -o TARGET | grep -qF "$W/"; then
    echo "AVISO: ainda há montagens em $W; reinicie antes de apagar a pasta"
  else
    rm -rf "$W"
  fi
}
trap limpar EXIT
[ "$(df --output=avail -BG "$W" | tail -1 | tr -dc 0-9)" -ge 25 ] || die "libere pelo menos 25 GB"

log "1. Extraindo da ISO original"
xorriso -osirrox on -indev "$ORIG" -extract /casper "$W/casper" -extract /md5sum.txt "$W/md5sum.txt"
chmod -R u+w "$W/casper" "$W/md5sum.txt"

# camada instalada no sistema; as anteriores ficam por baixo, só leitura
if   [ -f "$W/casper/minimal.standard.squashfs" ]; then CAMADA=minimal.standard; BASES=(minimal)
elif [ -f "$W/casper/minimal.squashfs" ];          then CAMADA=minimal;          BASES=()
elif [ -f "$W/casper/filesystem.squashfs" ];       then CAMADA=filesystem;       BASES=()
else ls "$W/casper"; die "camadas não reconhecidas (lista acima)"
fi

extrair() { # extrair <squashfs> <destino>
  # Sem xattrs trusted.*: em container sem CAP_SYS_ADMIN a extracao
  # morria com "write_xattr: trusted.overlay.origin". exit 2 = avisos
  # nao fatais (ex.: nos de /dev); o resto e fatal.
  unsquashfs -no-progress -xattrs-exclude '^trusted\.' -d "$2" "$1" && return 0
  [ $? -eq 2 ] || die "falha ao extrair $1"
  echo "AVISO: extracao de $1 com avisos nao fatais (continuando)"
}

log "2. Abrindo a camada $CAMADA"
extrair "$W/casper/$CAMADA.squashfs" "$W/camada"
mkdir -p "$M"
if [ ${#BASES[@]} -gt 0 ]; then
  # base extraida em pasta (mount loop falha sem /dev/loop) e overlay
  # com userxattr (marcadores em user.overlay.*)
  extrair "$W/casper/${BASES[0]}.squashfs" "$W/base0"
  mkdir "$W/ovl"
  mount -t overlay overlay -o "userxattr,lowerdir=$W/base0,upperdir=$W/camada,workdir=$W/ovl" "$M" \
    || mount -t overlay overlay -o "lowerdir=$W/base0,upperdir=$W/camada,workdir=$W/ovl" "$M"
else
  mount --bind "$W/camada" "$M"
fi
[ -x "$M/usr/bin/xfce4-session" ] || die "esta ISO não tem XFCE; use a do Xubuntu 26.04"
grep -q '^VERSION_CODENAME=resolute' "$M/etc/os-release" || die "a ISO não é 26.04"

log "3. Preparando o chroot"
mkdir -p "$M/proc" "$M/sys" "$M/dev"
mount -t proc proc "$M/proc"
mount --rbind /sys "$M/sys"
mount --make-rslave "$M/sys"
mount --rbind /dev "$M/dev"
mount --make-rslave "$M/dev"
mv "$M/etc/resolv.conf" "$W/resolv.orig"
cp -L /etc/resolv.conf "$M/etc/resolv.conf"
# hosts do hospedeiro tambem (proxy local pode so existir nele); restaurado no fim
mv "$M/etc/hosts" "$W/hosts.orig"
cp -L /etc/hosts "$M/etc/hosts"
chmod 644 "$M/etc/hosts" "$M/etc/resolv.conf"
printf '#!/bin/sh\nexit 101\n' > "$M/usr/sbin/policy-rc.d"
chmod 755 "$M/usr/sbin/policy-rc.d"
mkdir -p "$M/tmp/lobo"
cp "$AQUI/1-niri-noctalia.sh" "$AQUI/2-papel-de-parede.sh" "$AQUI/3-projeto-lobo.sh" "$AQUI/lobo-os.png" "$AQUI/lobo-icone.png" "$M/tmp/lobo/"

# repassa proxy do ambiente, se houver (rede de container/empresa)
PROXY=()
for v in http_proxy https_proxy HTTP_PROXY HTTPS_PROXY; do
  [ -n "${!v:-}" ] && PROXY+=("$v=${!v}")
done

# CA de proxy do ambiente (se houver), so durante a instalacao
CA_PROXY=""
FONTE_CA=""
[ -f /usr/local/share/ca-certificates/hatch-egress-ca.crt ] && FONTE_CA=/usr/local/share/ca-certificates/hatch-egress-ca.crt
[ -z "$FONTE_CA" ] && [ -n "${SSL_CERT_FILE:-}" ] && [ -f "$SSL_CERT_FILE" ] && FONTE_CA="$SSL_CERT_FILE"
if [ -n "$FONTE_CA" ]; then
  CA_PROXY=/usr/local/share/ca-certificates/lobo-build-proxy-ca.crt
  mkdir -p "$M/usr/local/share/ca-certificates"
  cp "$FONTE_CA" "$M$CA_PROXY"
  chmod 644 "$M$CA_PROXY"
  chroot "$M" update-ca-certificates >/dev/null 2>&1 || true
fi

# apt serial e IPv4 durante o build (proxy/IPv6 quebra download paralelo)
cat > "$M/etc/apt/apt.conf.d/99lobo-build" <<'APT'
Acquire::Queue-Mode "access";
Acquire::ForceIPv4 "true";
Acquire::http::Pipeline-Depth "0";
Acquire::https::Pipeline-Depth "0";
APT

log "4. Instalando Niri, Noctalia e papel de parede"
for s in 1-niri-noctalia.sh 2-papel-de-parede.sh 3-projeto-lobo.sh; do
  chroot "$M" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root "${PROXY[@]}" bash "/tmp/lobo/$s"
done

log "4b. Identidade LOBO OS e sessao padrao"
# Mantem ID=ubuntu/VERSION_CODENAME (instalador e apt dependem disso);
# muda so o nome exibido, hostname e a sessao padrao do LightDM.
sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="LOBO OS 2 Neon 26.04 (base Xubuntu)"/' "$M/etc/os-release"
echo lobo-os > "$M/etc/hostname"
mkdir -p "$M/etc/lightdm/lightdm.conf.d"
cat > "$M/etc/lightdm/lightdm.conf.d/99-lobo-os.conf" <<'LDM'
[Seat:*]
user-session=niri
autologin-session=niri
LDM
printf 'LANG=pt_BR.UTF-8\n' > "$M/etc/default/locale"
cat > "$M/etc/default/keyboard" <<'KB'
XKBMODEL="pc105"
XKBLAYOUT="br"
XKBVARIANT=""
XKBOPTIONS=""
BACKSPACE="guess"
KB

log "5. Limpando"
rm -f "$M/etc/apt/apt.conf.d/99lobo-build"
if [ -n "$CA_PROXY" ]; then
  rm -f "$M$CA_PROXY"
  chroot "$M" update-ca-certificates --fresh >/dev/null 2>&1 || true
fi
chroot "$M" apt-get clean
rm -rf "$M/tmp/lobo" "$M/usr/sbin/policy-rc.d" "$M/etc/resolv.conf" "$M/etc/hosts"
mv "$W/resolv.orig" "$M/etc/resolv.conf"
mv "$W/hosts.orig" "$M/etc/hosts"
umount -R -l "$M/dev" || true
umount -R -l "$M/sys" || true
umount "$M/proc" || true

log "6. Recompactando (demora)"
du -sx --block-size=1 "$M" | cut -f1 > "$W/tamanho-total"
du -sx --block-size=1 "$W/camada" | cut -f1 > "$W/tamanho-camada"
umount -R -l "$M" || true

# marcadores do overlay (user.overlay.*) viram trusted.overlay.* na imagem
python3 - "$W/camada" > "$W/pseudo-xattrs" <<'PYEOF'
import os, sys
raiz = sys.argv[1]
for base, dirs, arquivos in os.walk(raiz):
    for nome in dirs + arquivos:
        caminho = os.path.join(base, nome)
        try:
            attrs = os.listxattr(caminho, follow_symlinks=False)
        except OSError:
            continue
        for attr in attrs:
            # so opaque importa; origin/impure sao internos do overlay
            if attr == 'user.overlay.opaque':
                rel = os.path.relpath(caminho, raiz)
                print(f"{rel} x trusted.overlay.opaque=y")
PYEOF
PSEUDO=()
[ -s "$W/pseudo-xattrs" ] && PSEUDO=(-pf "$W/pseudo-xattrs")
echo "marcadores overlay convertidos: $(wc -l < "$W/pseudo-xattrs")"

rm "$W/casper/$CAMADA.squashfs"
# zstd em vez de xz: bem mais rapido de gerar, kernel do Ubuntu le igual
mksquashfs "$W/camada" "$W/casper/$CAMADA.squashfs" \
  -comp zstd -Xcompression-level 15 -b 1M -noappend \
  -xattrs-exclude '^user\.overlay\.' "${PSEUDO[@]}"

MAPAS=(-map "$W/casper/$CAMADA.squashfs" "/casper/$CAMADA.squashfs")
ALTERADOS=("casper/$CAMADA.squashfs")
if [ -f "$W/casper/$CAMADA.size" ]; then
  if [ "$CAMADA" = filesystem ]; then t=tamanho-total; else t=tamanho-camada; fi
  cp "$W/$t" "$W/casper/$CAMADA.size"
  MAPAS+=(-map "$W/casper/$CAMADA.size" "/casper/$CAMADA.size")
  ALTERADOS+=("casper/$CAMADA.size")
fi
for a in "${ALTERADOS[@]}"; do
  soma="$(md5sum "$W/$a" | cut -d' ' -f1)"
  sed -i "s#^[0-9a-f]\{32\}\(  \./$a\)\$#$soma\1#" "$W/md5sum.txt"
  grep -q "^$soma  \./$a\$" "$W/md5sum.txt" || die "nao consegui atualizar o md5 de $a"
done

log "7. Gerando a ISO com o boot da original"
rm -f "$SAIDA"
printf 'LOBO OS 2 Neon 26.04 "Xubuntu" - Release amd64\n' > "$W/info"
xorriso -indev "$ORIG" -outdev "$SAIDA" -boot_image any replay -volid LOBO_OS_2_NEON \
  "${MAPAS[@]}" -map "$W/md5sum.txt" /md5sum.txt -map "$W/info" /.disk/info
(cd "$AQUI" && sha256sum "$(basename "$SAIDA")" > "$(basename "$SAIDA").sha256")

log "ISO gerada, ainda sem teste de boot: $SAIDA"
