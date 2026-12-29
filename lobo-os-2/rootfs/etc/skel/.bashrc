# ~/.bashrc da LOBO OS 2.0 Neon
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias ll='ls -lah'
alias grep='grep --color=auto'
alias update='sudo pacman -Syu'

# Prompt neon
PS1='\[\e[38;2;34;211;238m\]\u@\h\[\e[0m\]:\[\e[38;2;59;130;246m\]\w\[\e[0m\]\$ '

# Logo e resumo do sistema ao abrir o terminal
if command -v fastfetch >/dev/null 2>&1 && [ -z "${LOBO_NO_FASTFETCH:-}" ]; then
  fastfetch
fi
