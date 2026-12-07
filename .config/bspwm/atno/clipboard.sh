#!/usr/bin/env bash

# Clipboard monitor for bspwm/X11. Keep text history and normalize BMP-only
# clipboard images to PNG for consumers that do not understand BMP.

if ! command -v clipnotify >/dev/null 2>&1 ||
   ! command -v xclip >/dev/null 2>&1 ||
   ! command -v cliphist >/dev/null 2>&1 ||
   ! command -v flock >/dev/null 2>&1 ||
   ! command -v grep >/dev/null 2>&1
then
    return 0 2>/dev/null || exit 0
fi

RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"
LOCK_FILE="$RUNTIME_DIR/atno-bspwm-clipboard-${UID}.lock"
MAX_IMAGE_BYTES=67108864

(
    exec 9>"$LOCK_FILE" || exit 0
    flock -n 9 || exit 0

    clipboard_targets() {
        xclip -selection clipboard -t TARGETS -o 2>/dev/null
    }

    has_target() {
        grep -Fxq -- "$1" <<< "$2"
    }

    first_text_target() {
        local targets="$1"
        local text_target

        for text_target in UTF8_STRING 'text/plain;charset=utf-8' text/plain TEXT STRING COMPOUND_TEXT; do
            if has_target "$text_target" "$targets"; then
                printf '%s' "$text_target"
                return 0
            fi
        done

        while IFS= read -r text_target; do
            if [[ "$text_target" == text/* ]]; then
                printf '%s' "$text_target"
                return 0
            fi
        done <<< "$targets"

        return 1
    }

    store_text_history() {
        local targets="$1"
        local text_target clipboard

        # Fail closed when TARGETS is unavailable or no explicit text type is
        # advertised. Never ask xclip to choose a potentially binary default.
        [[ -n "$targets" ]] || return 0
        text_target="$(first_text_target "$targets")" || return 0
        [[ -n "$text_target" ]] || return 0

        clipboard="$(xclip -selection clipboard -t "$text_target" -o 2>/dev/null)" || return 0
        [[ -n "$clipboard" ]] || return 0
        printf '%s' "$clipboard" | cliphist store
    }

    convert_bmp_to_png() {
        local targets="$1"
        local temp_dir

        has_target image/bmp "$targets" || return 1
        has_target image/png "$targets" && return 1

        # Missing optional image utilities disables conversion only. Text
        # handling remains available.
        command -v magick >/dev/null 2>&1 || return 1
        command -v stat >/dev/null 2>&1 || return 1
        command -v cmp >/dev/null 2>&1 || return 1
        command -v mktemp >/dev/null 2>&1 || return 1
        command -v head >/dev/null 2>&1 || return 1
        command -v rm >/dev/null 2>&1 || return 1
        command -v rmdir >/dev/null 2>&1 || return 1

        temp_dir="$(mktemp -d "$RUNTIME_DIR/deskflow-bmp.XXXXXXXX")" || return 1

        (
            trap 'rm -f -- "$temp_dir/image.bmp" "$temp_dir/image.png"; rmdir -- "$temp_dir" 2>/dev/null || true' EXIT
            set -o pipefail

            local bmp_file="$temp_dir/image.bmp"
            local png_file="$temp_dir/image.png"
            local bmp_size png_size download_status current_targets

            xclip -selection clipboard -t image/bmp -o 2>/dev/null |
                head -c "$((MAX_IMAGE_BYTES + 1))" > "$bmp_file"
            download_status=$?
            bmp_size="$(stat -c '%s' "$bmp_file" 2>/dev/null)" || return 1

            # Read at most one byte over the cap, so a large selection cannot
            # fill the runtime filesystem before it is rejected.
            (( bmp_size >= 54 && bmp_size <= MAX_IMAGE_BYTES )) || return 1
            (( download_status == 0 )) || return 1

            if ! magick -limit width 10000 -limit height 10000 \
                -limit memory 256MiB -limit disk 128MiB \
                "$bmp_file" "PNG:$png_file" 2>/dev/null; then
                return 1
            fi

            [[ -s "$png_file" ]] || return 1
            png_size="$(stat -c '%s' "$png_file" 2>/dev/null)" || return 1
            (( png_size <= MAX_IMAGE_BYTES )) || return 1

            # Recheck both advertised formats and the BMP bytes immediately
            # before taking clipboard ownership. A changed selection is left
            # untouched; the next notification processes it separately.
            current_targets="$(clipboard_targets)" || return 1
            [[ "$current_targets" == "$targets" ]] || return 1
            xclip -selection clipboard -t image/bmp -o 2>/dev/null |
                cmp -s - "$bmp_file" || return 1

            xclip -selection clipboard -t image/png -i "$png_file" 2>/dev/null
        )
    }

    while clipnotify; do
        if ! targets="$(clipboard_targets)" || [[ -z "$targets" ]]; then
            continue
        fi

        if has_target image/bmp "$targets" && ! has_target image/png "$targets"; then
            # Do not pass an image clipboard's default representation to
            # cliphist, even when conversion is unavailable or fails.
            store_text_history "$targets"
            convert_bmp_to_png "$targets"
            continue
        fi

        store_text_history "$targets"
    done
) &
