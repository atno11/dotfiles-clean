#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHON="/usr/bin/python3"

if [[ ! -x "$PYTHON" ]]; then
    echo "Spotify Quick Access: /usr/bin/python3 não foi encontrado." >&2
    exit 1
fi

exec "$PYTHON" "$SCRIPT_DIR/spotify-popup.py" "$@"
