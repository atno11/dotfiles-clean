#!/usr/bin/env bash

set -u

PLAYER="spotify"
action="${1:-}"

case "$action" in
    previous)
        playerctl -p "$PLAYER" previous
        ;;
    play-pause)
        playerctl -p "$PLAYER" play-pause
        ;;
    next)
        playerctl -p "$PLAYER" next
        ;;
    shuffle)
        current="$(playerctl -p "$PLAYER" shuffle 2>/dev/null || echo Off)"
        if [[ "$current" == "On" || "$current" == "true" ]]; then
            playerctl -p "$PLAYER" shuffle Off
        else
            playerctl -p "$PLAYER" shuffle On
        fi
        ;;
    repeat)
        current="$(playerctl -p "$PLAYER" loop 2>/dev/null || echo None)"
        case "$current" in
            None) playerctl -p "$PLAYER" loop Track ;;
            Track) playerctl -p "$PLAYER" loop Playlist ;;
            *) playerctl -p "$PLAYER" loop None ;;
        esac
        ;;
    volume)
        value="${2:-}"
        if [[ "$value" =~ ^[0-9]{1,3}$ ]] && (( value <= 100 )); then
            playerctl -p "$PLAYER" volume \
                "$(awk -v v="$value" 'BEGIN { printf "%.2f", v / 100 }')"
        else
            exit 2
        fi
        ;;
    *)
        echo "Uso: $0 {previous|play-pause|next|shuffle|repeat|volume 0..100}" >&2
        exit 2
        ;;
esac
