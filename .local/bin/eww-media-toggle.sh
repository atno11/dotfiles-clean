#!/usr/bin/env bash
EWW="eww"
SOURCE="$1"

TARGET=""
case "$SOURCE" in
  spotify) TARGET="media-popup-spotify" ;;
  youtube) TARGET="media-popup-youtube" ;;
  *)       TARGET="media-popup-generic" ;;
esac

ACTIVE_WINS=$($EWW active-windows 2>/dev/null)

for win in media-popup-spotify media-popup-youtube media-popup-generic; do
  if echo "$ACTIVE_WINS" | grep -q "^${win}:"; then
    $EWW close "$win"
    if [ "$win" = "$TARGET" ]; then
      pkill -f "eww-media-watch-click.sh" 2>/dev/null || true
      exit 0
    fi
  fi
done

$EWW open "$TARGET"
~/.local/bin/eww-media-watch-click.sh >/dev/null 2>&1 &
