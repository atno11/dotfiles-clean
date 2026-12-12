#!/usr/bin/env bash

set -euo pipefail
umask 077

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
PALETTE_CACHE_VERSION=3

CURRENT_WALL="$DATA_HOME/wallpapers/.current.wall"
PALETTE_DIR="$CACHE_HOME/dotfiles"
PALETTE_FILE="$PALETTE_DIR/colors.ini"
CACHE_DIR="$PALETTE_DIR/wallpapers"

log() {
    printf '[dotfiles-palette] %s\n' "$*"
}

for tool in sha256sum awk; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        log "Required command not found: $tool"
        exit 1
    fi
done

if [[ ! -f "$CURRENT_WALL" ]]; then
    log "Current wallpaper not found."
    exit 1
fi

wallpaper="$(readlink -f "$CURRENT_WALL")"

if [[ ! -f "$wallpaper" ]]; then
    log "Invalid wallpaper target."
    exit 1
fi

mkdir -p "$PALETTE_DIR"
mkdir -p "$CACHE_DIR"

wallpaper_hash="$(sha256sum -- "$wallpaper" | awk '{print $1}')"
if [[ ! "$wallpaper_hash" =~ ^[[:xdigit:]]{64}$ ]]; then
    log "Could not calculate wallpaper SHA-256."
    exit 1
fi
cached_palette="$CACHE_DIR/v$PALETTE_CACHE_VERSION-$wallpaper_hash.ini"

valid_palette() {
    local file="$1"
    [[ -s "$file" ]] || return 1

    awk '
        BEGIN {
            required["bg"] = required["sbg"] = required["text"] = 1
            required["accent"] = required["line"] = required["red"] = 1
            required["blue"] = required["sapphire"] = required["mauve"] = 1
            required["green"] = required["peach"] = required["lavender"] = 1
        }
        /^\[colors\]$/ {
            sections++
            in_colors = 1
            next
        }
        /^\[/ {
            in_colors = 0
            next
        }
        in_colors && /^[[:alnum:]_]+[[:space:]]*=/ {
            line = $0
            sub(/[[:space:]]*=.*/, "", line)
            key = line
            if (key in required) {
                counts[key]++
                value = $0
                sub(/^[^=]*=[[:space:]]*/, "", value)
                if (value !~ /^#[[:xdigit:]]{6}$/) invalid = 1
                values[key] = value
            }
        }
        END {
            if (sections != 1 || invalid) exit 1
            for (key in required) if (counts[key] != 1) exit 1
        }
    ' "$file"
}

install_palette_atomically() {
    local source="$1"
    local destination="$2"
    local staged

    staged="$(mktemp "$destination.XXXXXX")"
    chmod 600 "$staged"
    if ! cat -- "$source" > "$staged" || ! valid_palette "$staged"; then
        rm -f -- "$staged"
        return 1
    fi
    mv -f -- "$staged" "$destination"
}

if [[ -e "$cached_palette" ]] && valid_palette "$cached_palette"; then
    install_palette_atomically "$cached_palette" "$PALETTE_FILE" || {
        log "Could not activate cached palette."
        exit 1
    }
    log "Reused cached palette for: $wallpaper"
    exit 0
fi

if [[ -e "$cached_palette" ]]; then
    log "Invalid cached palette; rebuilding."
    rm -f -- "$cached_palette"
fi

for tool in magick ffmpeg ffprobe awk sort; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        log "Required command not found: $tool"
        exit 1
    fi
done

tmp_dir="$(mktemp -d)"
temporary_file=""

cleanup() {
    [[ -z "$temporary_file" ]] || rm -f "$temporary_file"
    rm -rf "$tmp_dir"
}

trap cleanup EXIT

extension="${wallpaper##*.}"
extension="${extension,,}"

case "$extension" in
    jpg|jpeg|png|webp)
        log "Analyzing static wallpaper."

        magick "$wallpaper" \
            -auto-orient \
            -resize 640x360 \
            "$tmp_dir/frame-0.png"
        ;;

    gif|mp4|webm|mkv|mov|m4v)
        log "Sampling animated wallpaper."

        duration="$(
            ffprobe \
                -v error \
                -show_entries format=duration \
                -of default=noprint_wrappers=1:nokey=1 \
                "$wallpaper"
        )"

        if [[ ! "$duration" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
            log "Could not determine video duration."
            exit 1
        fi

        if ! awk -v duration="$duration" 'BEGIN { exit !(duration > 0) }'; then
            log "Wallpaper duration must be positive."
            exit 1
        fi

        for index in 1 2 3 4 5; do
            timestamp="$(
                awk \
                    -v duration="$duration" \
                    -v frame="$index" \
                    'BEGIN { printf "%.9f", duration * frame / 6 }'
            )"

            if ! awk -v timestamp="$timestamp" -v duration="$duration" \
                'BEGIN { exit !(timestamp > 0 && timestamp < duration) }'; then
                log "Invalid frame sampling timestamp: ${timestamp}s."
                exit 1
            fi

            ffmpeg \
                -hide_banner \
                -loglevel error \
                -ss "$timestamp" \
                -i "$wallpaper" \
                -frames:v 1 \
                -vf "scale=640:360:force_original_aspect_ratio=decrease" \
                -y "$tmp_dir/frame-$index.png"

            if [[ ! -s "$tmp_dir/frame-$index.png" ]]; then
                log "Failed to extract frame at ${timestamp}s."
                exit 1
            fi
        done
        ;;

    *)
        log "Unsupported wallpaper format: $extension"
        exit 1
        ;;
esac

shopt -s nullglob
frames=("$tmp_dir"/frame-*.png)

if (( ${#frames[@]} == 0 )); then
    log "No frames available for analysis."
    exit 1
fi

log "Combining ${#frames[@]} frame(s)."

magick "${frames[@]}" \
    -append \
    "$tmp_dir/combined.png"

# Keep chromatic pixels for the histogram; perceptual brightness and saturation
# thresholds are applied to each histogram color below.
magick "$tmp_dir/combined.png" \
    -colorspace HSL \
    -channel G \
    -separate +channel \
    -threshold 18% \
    "$tmp_dir/saturation-mask.png"

# Apply the saturation mask to the original image.
magick "$tmp_dir/combined.png" \
    "$tmp_dir/saturation-mask.png" \
    -alpha off \
    -compose CopyOpacity \
    -composite \
    "$tmp_dir/chromatic.png"

# Keep alpha in the histogram so transparent, desaturated pixels are excluded.
# The combined image contains every sampled frame; do not crop it back to one.
magick "$tmp_dir/chromatic.png" \
    -colors 32 \
    -depth 8 \
    -format '%c' \
    histogram:info:- \
    > "$tmp_dir/histogram.txt"

# Read color frequencies from ImageMagick's histogram, ignoring transparent
# pixels while retaining the actual pixel counts for each color.
histogram_colors() {
    local histogram="$1"
    awk '
        {
            line = $0
            sub(/^[[:space:]]*/, "", line)
            if (line !~ /^[0-9]+:/) next

            count = line
            sub(/:.*/, "", count)
            hex = line
            sub(/^[^#]*#/, "", hex)
            sub(/[^[:xdigit:]].*$/, "", hex)

            if (length(hex) == 8) {
                if (toupper(substr(hex, 7, 2)) == "00") next
                hex = substr(hex, 1, 6)
            } else if (length(hex) != 6) {
                next
            }

            rgb = "#" tolower(hex)
            counts[rgb] += count
        }
        END {
            for (rgb in counts) printf "%d %s\n", counts[rgb], rgb
        }
    ' "$histogram" | sort -k1,1nr -k2,2
}

mapfile -t colors < <(histogram_colors "$tmp_dir/histogram.txt")

# Classify colors in HSL. Frequency remains the primary ordering, so the
# selected accent is always an actual color from the sampled pixels.
classify_colors() {
    local input="$1"
    local output="$2"
    : > "$output"
    while read -r count candidate; do
        [[ -n "${candidate:-}" ]] || continue
        hsl="$(magick "xc:$candidate" -colorspace HSL -format '%[pixel:p{0,0}]' info:)"
        if [[ "$hsl" =~ ^hsl\(([0-9.]+),([0-9.]+)%,([0-9.]+)%\)$ ]]; then
            hue="${BASH_REMATCH[1]}"
            saturation="${BASH_REMATCH[2]%.*}"
            lightness="${BASH_REMATCH[3]%.*}"
        else
            continue
        fi
        printf '%s %s %s %s %s\n' "$count" "$candidate" "$hue" "$saturation" "$lightness" >> "$output"
    done < "$input"
}

classify_colors <(printf '%s\n' "${colors[@]}") "$tmp_dir/chromatic-ranked.txt"
log "Top 8 chromatic colors before perceptual filters (count hex H S L):"
head -n 8 "$tmp_dir/chromatic-ranked.txt" | while read -r count candidate hue saturation lightness; do
    log "  $count $candidate H=$hue S=$saturation% L=$lightness%"
done

# Choose the most frequent sufficiently saturated, visible, non-pale color.
# The lightness floor removes near-black shades; the ceiling avoids near-white
# accents. Saturation excludes gray tones while retaining vivid reds.
accent=""
 : > "$tmp_dir/chromatic-filtered.txt"
while read -r count candidate hue saturation lightness; do
    if (( saturation >= 30 && lightness >= 18 && lightness <= 88 )); then
        printf '%s %s %s %s %s\n' "$count" "$candidate" "$hue" "$saturation" "$lightness" >> "$tmp_dir/chromatic-filtered.txt"
    fi
done < "$tmp_dir/chromatic-ranked.txt"
log "Top 8 chromatic colors after perceptual filters (count hex H S L):"
head -n 8 "$tmp_dir/chromatic-filtered.txt" | while read -r count candidate hue saturation lightness; do
    log "  $count $candidate H=$hue S=$saturation% L=$lightness%"
done
if [[ -s "$tmp_dir/chromatic-filtered.txt" ]]; then
    read -r _ accent _ < "$tmp_dir/chromatic-filtered.txt"
fi
if [[ -n "$accent" ]]; then
    log "Dominant chromatic accent: $accent"
else
    log "No chromatic colors found; analyzing all visible pixels."

    magick "$tmp_dir/combined.png" \
        -alpha extract \
        -threshold 0 \
        "$tmp_dir/visible-mask.png"
    magick "$tmp_dir/combined.png" \
        "$tmp_dir/visible-mask.png" \
        -alpha off \
        -compose CopyOpacity \
        -composite \
        -colors 32 \
        -depth 8 \
        -format '%c' \
        histogram:info:- \
        > "$tmp_dir/full-histogram.txt"

    mapfile -t all_colors < <(histogram_colors "$tmp_dir/full-histogram.txt")
    classify_colors <(printf '%s\n' "${all_colors[@]}") "$tmp_dir/visible-ranked.txt"
    log "Top 8 visible-pixel colors before fallback filters (count hex H S L):"
    head -n 8 "$tmp_dir/visible-ranked.txt" | while read -r count candidate hue saturation lightness; do
        log "  $count $candidate H=$hue S=$saturation% L=$lightness%"
    done
    # Grayscale wallpapers remain supported. Prefer visible midtones and avoid
    # near-black/near-white fallback colors when possible.
    while read -r count candidate hue saturation lightness; do
        if (( lightness >= 12 && lightness <= 90 )); then
            accent="$candidate"
            break
        fi
    done < "$tmp_dir/visible-ranked.txt"
    if [[ -z "$accent" ]]; then
        log "No suitable visible midtones found; using neutral accent."
        accent="#a6a6aa"
    else
        log "Dominant visible-pixel fallback accent: $accent"
    fi
fi

# Generate a private candidate first, validate it, then install both files.
temporary_file="$(mktemp "$PALETTE_DIR/colors.ini.XXXXXX")"

cat > "$temporary_file" <<EOF
[colors]
; Base
bg = #111214
sbg = #202124
text = #e4e4e7

; Dynamic wallpaper accent
accent = $accent
line = $accent

; Semantic colors (stable)
red = #f38ba8
blue = #89b4fa
sapphire = #74c7ec
mauve = #cba6f7
green = #a6e3a1
peach = #fab387
lavender = #b4befe
EOF

if ! valid_palette "$temporary_file"; then
    log "Generated palette is incomplete or invalid."
    exit 1
fi

if ! install_palette_atomically "$temporary_file" "$cached_palette"; then
    log "Could not save palette cache: $cached_palette"
    exit 1
fi
log "Saved palette cache: $cached_palette"

if ! install_palette_atomically "$temporary_file" "$PALETTE_FILE"; then
    log "Palette cache was saved, but activation failed: $PALETTE_FILE"
    exit 1
fi

log "Palette updated from: $wallpaper"
log "Analyzed ${#frames[@]} frame(s)."
log "Accent: $accent"
