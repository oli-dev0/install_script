#!/usr/bin/env bash

required_commands xrandr gsettings dconf grep cmp mktemp rm

display_internal_offset_x() {
    printf '%s\n' "${DISPLAY_RESOLUTION%x*}"
}

display_layout_is_configured() {
    local offset external internal

    external="$(xrandr --query | grep "^${DISPLAY_EXTERNAL_OUTPUT} connected primary" || true)"
    internal="$(xrandr --query | grep "^${DISPLAY_INTERNAL_OUTPUT} connected" || true)"

    [[ "$external" == *"${DISPLAY_RESOLUTION}+0+0"* ]] || return 1
    [[ "$external" == *"(normal "* ]] || return 1

    if [[ "$DISPLAY_INTERNAL_ENABLED" != true ]]; then
        [[ ! "$internal" =~ [0-9]+x[0-9]+\+[0-9]+\+[0-9]+ ]]
        return
    fi

    offset="$(display_internal_offset_x)"
    [[ "$internal" == *"${DISPLAY_RESOLUTION}+${offset}+0"* ]] || return 1
    [[ "$internal" == *"(normal "* ]]
}

apply_display_layout() {
    if [[ "$DISPLAY_INTERNAL_ENABLED" == true ]]; then
        xrandr \
            --output "$DISPLAY_EXTERNAL_OUTPUT" --primary --mode "$DISPLAY_RESOLUTION" --rate "$DISPLAY_REFRESH_RATE" --rotate normal \
            --output "$DISPLAY_INTERNAL_OUTPUT" --mode "$DISPLAY_RESOLUTION" --rate "$DISPLAY_REFRESH_RATE" --right-of "$DISPLAY_EXTERNAL_OUTPUT" --rotate normal
    else
        xrandr \
            --output "$DISPLAY_EXTERNAL_OUTPUT" --primary --mode "$DISPLAY_RESOLUTION" --rate "$DISPLAY_REFRESH_RATE" --rotate normal \
            --output "$DISPLAY_INTERNAL_OUTPUT" --off
    fi
}

section_start "Display Settings"

step "Set display layout" display_layout_is_configured apply_display_layout critical
gsettings_groups "$ROOT_DIR/config/display/misc.sh" DISPLAY_MISC_GSETTINGS_GROUPS critical
dconf_step \
    "Restore display night light settings" \
    "$ROOT_DIR/config/display/night-light.conf" \
    "/org/cinnamon/settings-daemon/plugins/color/"

section_end "Display Settings"
