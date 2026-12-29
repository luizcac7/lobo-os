# LOBO OS 2.0 — Neon (Arch Linux)

Projeto do Luiz: Arch Linux com Niri + Noctalia, XFCE como sessão reserva,
Firefox em português, Wi-Fi (NetworkManager) e Bluetooth (BlueZ + Blueman).
Usuário live: `lobo` / senha: `lobo`.

## O que vem na ISO

- Niri + Noctalia com cores tiradas do papel de parede do lobo
- Visual LOBO OS no menu de boot, no login (SDDM) e no terminal (`fastfetch`)
- Firefox em português (Google como página inicial e busca padrão)
- Wi-Fi, Bluetooth, montagem automática de pendrives (`udiskie`), teclas de mídia
- Utilitários: `btop`, `htop`, `mpv`, `imv`, `pavucontrol`, `mousepad`,
  `xfce4-taskmanager`, `xarchiver`/`thunar-archive-plugin`, `unzip`, `zip`, `7zip`
- `gnome-keyring` + portal configurado para armazenamento seguro de senhas
- XFCE como sessão reserva
- Google Chrome entra só gerando no PC; pelo GitHub a ISO sai sem Chrome (`SEM_CHROME=1`)

## Gerar a ISO no GitHub

Actions → **Gerar ISO da Lobo OS** → Run workflow (também roda a cada push na `main`).
Com o sinal verde, abra a execução e baixe **lobo-os-iso** em Artifacts (expira em 7 dias).

Pelo GitHub a ISO sai **sem o Google Chrome** (`SEM_CHROME=1`); gerando num PC com
Arch, o Chrome entra. Veja `lobo-os-2/LEIA-ME.txt`.

## Gerar no PC (Arch ou derivada, 15 GB livres)

```bash
cd lobo-os-2
bash gerar-no-meu-pc.sh
```

O papel de parede vai em `lobo-os-2/lobo-os.png.b64.part*` (base64 em 31 partes de 100 KB) e é decodificado
automaticamente pelos scripts.

## Atalhos (Mod = tecla Windows)

`Mod+B` Firefox · `Mod+G` Chrome/Firefox · `Mod+T` Terminal · `Mod+D` Lançador ·
`Mod+1..9` áreas · `Mod+Ctrl+1..9` mover coluna · `Mod+O` visão geral ·
`Print`/`Ctrl+Print`/`Alt+Print` capturas · `Mod+Shift+/` lista de atalhos ·
`Mod+Shift+E` sair.

Teste primeiro numa máquina virtual antes de gravar pendrive. Instalar pode
apagar o Windows — faça backup.
