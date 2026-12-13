#!/usr/bin/env bash
# Take a screenshot without selection, save it to ~/Pictures/Screenshots and copy it.
# Usage: capture-screenshot.sh window|screen|all
# Prints one JSON object: {"kind", "path", "label"} or {"kind", "error"}.
set -uo pipefail

kind="${1:-}"
fail() {
    jq -cn --arg kind "$kind" --arg error "$1" '{kind: $kind, error: $error}'
    exit 1
}

dir="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
mkdir -p "$dir" || fail "Cannot create $dir"
path="$dir/Screenshot_$(date +%Y-%m-%d_%H.%M.%S).png"
[[ -e "$path" ]] && path="${path%.png}_$(date +%N | cut -c1-3).png"

# Transparent window corners shaped like Hyprland's rounding (superellipse with the rounding power)
round_corners() {
    local input="$1" output="$2" radius="$3" power="$4"
    local fx="clamp(0.5+(1-pow(pow((${radius}-i-0.5)/${radius},${power})+pow((${radius}-j-0.5)/${radius},${power}),1/${power}))*${radius})"
    magick "$input" \( -size "${radius}x${radius}" xc:black -fx "$fx" -write mpr:corner +delete \) \
        \( +clone -alpha off -fill white -colorize 100 \
           mpr:corner -gravity northwest -composite \( mpr:corner -flop \) -gravity northeast -composite \
           \( mpr:corner -flip \) -gravity southwest -composite \( mpr:corner -flip -flop \) -gravity southeast -composite \) \
        -alpha off -compose CopyOpacity -composite "png:$output"
}

case "$kind" in
    window)
        window="$(hyprctl activewindow -j)"
        [[ -n "$(jq -r '.address // empty' <<<"$window" 2>/dev/null)" ]] || fail "No focused window"
        monitor="$(hyprctl monitors -j | jq -c --argjson id "$(jq '.monitor' <<<"$window")" '.[] | select(.id == $id)')"
        # The visible part of the window: on a scrolling workspace it can stick out of its monitor
        read -r x y w h clipped < <(jq -rn --argjson win "$window" --argjson mon "$monitor" '
            ($mon.width / $mon.scale) as $mw | ($mon.height / $mon.scale) as $mh
            | ([$win.at[0], $mon.x] | max) as $x | ([$win.at[1], $mon.y] | max) as $y
            | ([$win.at[0] + $win.size[0], $mon.x + $mw] | min) as $r
            | ([$win.at[1] + $win.size[1], $mon.y + $mh] | min) as $b
            | "\($x | floor) \($y | floor) \($r - $x | floor) \($b - $y | floor) \($x != $win.at[0] or $y != $win.at[1] or $r - $x != $win.size[0] or $b - $y != $win.size[1])"')
        (( w > 0 && h > 0 )) || fail "The focused window is off screen"
        radius=0
        if [[ "$clipped" == false && "$(jq '.fullscreen > 0' <<<"$window")" == false ]]; then
            rounding="$(hyprctl getoption decoration:rounding -j | jq '.int // 0')"
            power="$(hyprctl getoption decoration:rounding_power -j | jq '.float // 2')"
            radius="$(jq -n --argjson r "$rounding" --argjson s "$(jq '.scale' <<<"$monitor")" '$r * $s | round')"
        fi
        if (( radius > 0 )); then
            # Capture uncompressed and encode the PNG once, after masking the corners
            raw="$(mktemp --suffix=.ppm)"
            grim -t ppm -g "$x,$y ${w}x$h" "$raw" && round_corners "$raw" "$path" "$radius" "$power"
            status=$?
            rm -f "$raw"
            (( status == 0 )) || fail "Capturing the window failed"
        else
            grim -g "$x,$y ${w}x$h" "$path" || fail "grim failed"
        fi
        label="$(jq -r '(.title // "") as $t | (.class // "") as $c
            | if $t == "" then (if $c == "" then "Window" else $c end)
              elif $c == "" or ($t | ascii_downcase | contains($c | ascii_downcase)) then $t
              else "\($t) · \($c)" end' <<<"$window")"
        ;;
    screen)
        name="$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')"
        [[ -n "$name" ]] || fail "No focused screen"
        grim -o "$name" "$path" || fail "grim failed"
        label="$name"
        ;;
    all)
        grim "$path" || fail "grim failed"
        count="$(hyprctl monitors -j | jq 'length')"
        label="$count $([[ "$count" == 1 ]] && echo screen || echo screens)"
        ;;
    *)
        fail "Unknown screenshot kind: $kind"
        ;;
esac

wl-copy --type image/png < "$path" >/dev/null 2>&1 || fail "Saved, but copying failed"
jq -cn --arg kind "$kind" --arg path "$path" --arg label "$label" '{kind: $kind, path: $path, label: $label}'
