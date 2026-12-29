# LOBO OS 2.0 — Neon (Arch Linux)

Projeto do Luiz: Arch Linux com Niri + Noctalia, XFCE como sessão reserva,
Firefox em português, Wi-Fi (NetworkManager) e Bluetooth (BlueZ + Blueman).
Usuário live: `lobo` / senha: `lobo`.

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

O papel de parede vai em `lobo-os-2/lobo-os.png.b64.part*` (base64 em 4 partes) e é decodificado
automaticamente pelos scripts.

Teste primeiro numa máquina virtual antes de gravar pendrive. Instalar pode
apagar o Windows — faça backup.
