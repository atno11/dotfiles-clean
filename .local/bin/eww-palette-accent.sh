#!/usr/bin/env bash
set -u

palette_file="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/colors.ini"

hex_to_rgb() {
    local hex="${1#\#}"
    printf '%d, %d, %d' "0x${hex:0:2}" "0x${hex:2:2}" "0x${hex:4:2}"
}

while true; do
    accent="$(awk -F '=' '
        /^[[:space:]]*accent[[:space:]]*=/ {
            value = $2
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
            if (value ~ /^#[[:xdigit:]]{6}$/) print value
            exit
        }
    ' "$palette_file" 2>/dev/null || true)"

    if [[ -n "$accent" ]]; then
        rgb="$(hex_to_rgb "$accent")"
        printf '{"hex":"%s","rgba":"%s"}\n' "$accent" "$rgb"
    fi

    sleep 1
done
