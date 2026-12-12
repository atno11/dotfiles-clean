#!/usr/bin/env bash
EWW="eww"
TARGET="$1"
VAL="${2%.*}"

[ -z "$VAL" ] && exit 0
if [ "$VAL" -lt 0 ]; then VAL=0; fi
if [ "$VAL" -gt 100 ]; then VAL=100; fi

case "$TARGET" in
  sink)
    $EWW update ui_out_vol="$VAL" 2>/dev/null || true
    pactl set-sink-volume @DEFAULT_SINK@ "${VAL}%" >/dev/null 2>&1 || true
    ;;
  source)
    $EWW update ui_in_vol="$VAL" 2>/dev/null || true
    pactl set-source-volume @DEFAULT_SOURCE@ "${VAL}%" >/dev/null 2>&1 || true
    ;;
  spotify)
    $EWW update ui_sp_vol="$VAL" 2>/dev/null || true
    playerctl -p spotify volume "$(awk -v v="$VAL" 'BEGIN { printf "%.2f", v / 100 }')" >/dev/null 2>&1 || true
    ;;
esac
