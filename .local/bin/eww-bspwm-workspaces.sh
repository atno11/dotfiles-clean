#!/usr/bin/env bash

set -u

# `report` is emitted initially and whenever desktop/window state changes.
# bspwm's report flags: O/o = occupied focused/unfocused, F/f = empty
# focused/unfocused, U/u = urgent occupied focused/unfocused.
bspc subscribe report | while IFS= read -r report; do
    declare -A workspaces=()
    active=""
    IFS=':' read -ra fields <<< "$report"

    for field in "${fields[@]}"; do
        [[ "$field" =~ ^([ofOFuU])([0-9]+)$ ]] || continue

        state="${BASH_REMATCH[1]}"
        name="${BASH_REMATCH[2]}"
        [[ "$name" =~ ^[1-9]$ ]] || continue

        case "$state" in
            O|F) active="$name" ;;
            o|u|U) workspaces["$name"]="occupied" ;;
        esac
    done

    printf '['
    separator=""
    for name in {1..9}; do
        state="${workspaces[$name]-}"
        if [[ "$name" == "$active" ]]; then
            state="active"
        fi
        [[ -n "$state" ]] || continue
        printf '%s{"name":"%s","state":"%s"}' \
            "$separator" "$name" "$state"
        separator=','
    done
    printf ']\n'
done
