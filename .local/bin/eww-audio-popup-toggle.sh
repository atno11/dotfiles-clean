#!/usr/bin/env bash
EWW="eww"

if $EWW active-windows 2>/dev/null | grep -q '^audio-popup:'; then
  $EWW close audio-popup 2>/dev/null || true
  pkill -f "eww-audio-watch-outside.sh" 2>/dev/null || true
  exit 0
fi

$EWW open audio-popup
~/.local/bin/eww-audio-watch-outside.sh >/dev/null 2>&1 &
