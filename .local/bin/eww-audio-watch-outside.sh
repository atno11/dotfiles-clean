#!/usr/bin/env bash
EWW="eww"
PIDFILE="/tmp/eww-audio-watcher.pid"

if [ -f "$PIDFILE" ]; then
  old_pid=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
    kill "$old_pid" 2>/dev/null || true
  fi
fi
echo $$ > "$PIDFILE"
trap 'rm -f "$PIDFILE"' EXIT

sleep 0.35
command -v xdotool >/dev/null 2>&1 || exit 0

while true; do
  ACTIVE_WINS=$($EWW active-windows 2>/dev/null || true)
  if ! echo "$ACTIVE_WINS" | grep -q '^audio-popup:'; then
    exit 0
  fi

  eval "$(xdotool getmouselocation --shell 2>/dev/null || true)"
  X=${X:-0}
  Y=${Y:-0}
  WIN_ID=${WINDOW:-0}

  WIN_CLASS=""
  if [ -n "$WIN_ID" ] && [ "$WIN_ID" != "0" ] && command -v xprop >/dev/null 2>&1; then
    WIN_CLASS=$(xprop -id "$WIN_ID" WM_CLASS 2>/dev/null || true)
  fi

  if echo "$WIN_CLASS" | grep -qiE "eww"; then
    sleep 0.15
    continue
  fi

  # Área da cápsula direita e da janela audio-popup no canto superior direito
  IN_BAR=0
  if [ "$X" -ge 900 ] && [ "$Y" -ge 2 ] && [ "$Y" -le 42 ]; then
    IN_BAR=1
  fi

  IN_POPUP=0
  if [ "$X" -ge 900 ] && [ "$Y" -ge 36 ] && [ "$Y" -le 240 ]; then
    IN_POPUP=1
  fi

  if [ "$IN_BAR" -eq 0 ] && [ "$IN_POPUP" -eq 0 ]; then
    $EWW close audio-popup 2>/dev/null || true
    exit 0
  fi

  sleep 0.15
done
