#!/usr/bin/env bash

set -u

# Never let Polybar or this detached launcher inherit the wallpaper lock.
exec 9>&-

CONFIG="$HOME/.config/polybar/config.ini"

# Encerra instâncias anteriores e dá um prazo definido para cada sinal.
if pgrep -x polybar >/dev/null 2>&1; then
    killall -TERM polybar 2>/dev/null || true
fi

# Aguarda até 3 segundos pelo encerramento.
for _ in {1..30}; do
    if ! pgrep -x polybar >/dev/null 2>&1; then
        break
    fi

    sleep 0.1
done

# Não inicia outra instância se a anterior continuar ativa.
if pgrep -x polybar >/dev/null 2>&1; then
    killall -KILL polybar 2>/dev/null || true
    for _ in {1..10}; do
        pgrep -x polybar >/dev/null 2>&1 || break
        sleep 0.1
    done
fi

if pgrep -x polybar >/dev/null 2>&1; then
    echo "Polybar: não foi possível encerrar a instância anterior." >&2
    exit 1
fi

# Prioriza a saída marcada como primary no RandR.
MONITOR="$(
    xrandr --query 2>/dev/null |
        awk '/ connected primary / { print $1; exit }'
)"

# Fallback: primeira saída conectada.
if [[ -z "$MONITOR" ]]; then
    MONITOR="$(
        xrandr --query 2>/dev/null |
            awk '/ connected/ { print $1; exit }'
    )"
fi

if [[ -z "$MONITOR" ]]; then
    echo "Polybar: nenhum monitor conectado encontrado." >&2
    exit 1
fi

MONITOR="$MONITOR" polybar \
    --config="$CONFIG" \
    --reload main &
