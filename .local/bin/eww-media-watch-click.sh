#!/usr/bin/env bash
EWW="eww"
PIDFILE="/tmp/eww-media-watcher.pid"

if [ -f "$PIDFILE" ]; then
  old_pid=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
    kill "$old_pid" 2>/dev/null || true
  fi
fi
echo $$ > "$PIDFILE"
trap 'rm -f "$PIDFILE"' EXIT

sleep 0.35

close_all_popups() {
  for win in media-popup-spotify media-popup-youtube media-popup-generic; do
    $EWW close "$win" 2>/dev/null || true
  done
}

while true; do
  ACTIVE_WINS=$($EWW active-windows 2>/dev/null || true)
  if ! echo "$ACTIVE_WINS" | grep -qE '^media-popup-(spotify|youtube|generic):'; then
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

  # Mantém aberto se o cursor estiver sobre qualquer janela do Eww
  if echo "$WIN_CLASS" | grep -qiE "eww"; then
    sleep 0.15
    continue
  fi

  # Área da barra superior esquerda e área do popup
  IN_BAR=0
  if [ "$X" -ge 10 ] && [ "$X" -le 740 ] && [ "$Y" -ge 2 ] && [ "$Y" -le 42 ]; then
    IN_BAR=1
  fi

  IN_POPUP=0
  if [ "$X" -ge 275 ] && [ "$X" -le 650 ] && [ "$Y" -ge 38 ] && [ "$Y" -le 270 ]; then
    IN_POPUP=1
  fi

  # Se o cursor estiver fora da barra e do popup, fecha o popup
  if [ "$IN_BAR" -eq 0 ] && [ "$IN_POPUP" -eq 0 ]; then
    close_all_popups
    exit 0
  fi

  sleep 0.15
done
