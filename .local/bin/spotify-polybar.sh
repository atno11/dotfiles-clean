#!/usr/bin/env bash

set -u

PLAYER="spotify"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
metadata="$(playerctl -p "$PLAYER" metadata --format '{{title}}|{{artist}}' 2>/dev/null || true)"
status="$(playerctl -p "$PLAYER" status 2>/dev/null || true)"

[[ -n "$metadata" ]] || exit 0

title="${metadata%%|*}"
artist="${metadata#*|}"
track="$title"
[[ -n "$artist" ]] && track+=" — $artist"

# Keep metadata from being interpreted as Polybar action markup.
track="${track//%/％}"
track="${track//\{/（}"

if (( ${#track} > 30 )); then
    track="${track:0:29}…"
fi

actions="$SCRIPT_DIR/spotify-popup-actions.sh"
popup="$SCRIPT_DIR/spotify-popup.sh"
play_icon=""
[[ "$status" == "Playing" ]] && play_icon=""

printf '%%{A1:%s previous:}%%{A}  ' "$actions"
printf '%%{A1:%s play-pause:}%s%%{A}  ' "$actions" "$play_icon"
printf '%%{A1:%s next:}%%{A}  ' "$actions"
printf '%%{A1:%s:}  %s%%{A}\n' "$popup" "$track"
