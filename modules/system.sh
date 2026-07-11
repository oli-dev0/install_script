#!/usr/bin/env bash

required_commands \
    gsettings dconf locale locale-gen timedatectl stat grep sudo mkdir chmod \
    cmp diff install mktemp cp rm readlink cat

LOCALE_SOURCE="$ROOT_DIR/config/system/default-locale"
LOCALE_TARGET="/etc/default/locale"
SUPPORTED_LOCALES_SOURCE="$ROOT_DIR/config/system/supported-locales"
SUPPORTED_LOCALES_TARGET="/var/lib/locales/supported.d/install-script"
TIMESHIFT_SOURCE="$ROOT_DIR/config/timeshift/timeshift.json"
TIMESHIFT_TARGET="/etc/timeshift/timeshift.json"

system_language_is_configured() {
    file_matches "$LOCALE_SOURCE" "$LOCALE_TARGET" "" root || return 1
    file_matches "$SUPPORTED_LOCALES_SOURCE" "$SUPPORTED_LOCALES_TARGET" "" root || return 1
    locale -a | grep -Fxq 'en_US.utf8' || return 1
    locale -a | grep -Fxq 'en_AU.utf8' || return 1
    locale -a | grep -Fxq 'nl_BE.utf8'
}

apply_system_language() {
    apply_file "$LOCALE_SOURCE" "$LOCALE_TARGET" "" root || return 1
    apply_file "$SUPPORTED_LOCALES_SOURCE" "$SUPPORTED_LOCALES_TARGET" "" root || return 1
    sudo locale-gen
}

system_timezone_is_configured() {
    [[ -f /etc/timezone ]] || return 1
    [[ "$(cat /etc/timezone)" == "$SYSTEM_TIMEZONE" ]] || return 1
    [[ "$(readlink -f /etc/localtime)" == "/usr/share/zoneinfo/$SYSTEM_TIMEZONE" ]]
}

apply_system_timezone() {
    sudo timedatectl set-timezone "$SYSTEM_TIMEZONE"
}

wireguard_directory_is_configured() {
    [[ -d /etc/wireguard && "$(stat -c '%a' /etc/wireguard)" == 755 ]]
}

apply_wireguard_directory() {
    sudo mkdir -p /etc/wireguard && sudo chmod 755 /etc/wireguard
}

timeshift_backup_device_is_selected() {
    [[ -f "$TIMESHIFT_TARGET" ]] || return 1
    sudo grep -Eq '"backup_device_uuid"[[:space:]]*:[[:space:]]*"[^"]+"' "$TIMESHIFT_TARGET"
}

timeshift_settings_are_configured() {
    timeshift_backup_device_is_selected || file_matches "$TIMESHIFT_SOURCE" "$TIMESHIFT_TARGET" "" root
}

apply_timeshift_settings() {
    apply_file "$TIMESHIFT_SOURCE" "$TIMESHIFT_TARGET" "" root
}

section_start "System Settings"

file_step \
    "Restore Nemo desktop metadata" \
    "$ROOT_DIR/config/nemo/desktop-metadata" \
    "$HOME/.config/nemo/desktop-metadata"

dconf_step "Restore Nemo dconf settings" \
    "$ROOT_DIR/config/nemo/nemo-settings.conf" "/org/nemo/"
dconf_step "Restore keyboard shortcuts" \
    "$ROOT_DIR/config/system/keyboard-shortcuts.conf" "/org/cinnamon/desktop/keybindings/"

gsettings_groups "$ROOT_DIR/config/system/misc.sh" SYSTEM_MISC_GSETTINGS_GROUPS
gsettings_step "Set notifications" \
    "$ROOT_DIR/config/system/notifications.sh" SYSTEM_NOTIFICATIONS_GSETTINGS
gsettings_step "Set keyboard settings" \
    "$ROOT_DIR/config/system/keyboard.sh" SYSTEM_KEYBOARD_GSETTINGS
gsettings_step "Set mouse and touchpad settings" \
    "$ROOT_DIR/config/system/mouse.sh" SYSTEM_MOUSE_GSETTINGS
gsettings_step "Set power settings" \
    "$ROOT_DIR/config/system/power.sh" SYSTEM_POWER_GSETTINGS
gsettings_step "Set panel" \
    "$ROOT_DIR/config/system/panel.sh" SYSTEM_PANEL_GSETTINGS

step "Set language and region" system_language_is_configured apply_system_language optional
step "Set timezone" system_timezone_is_configured apply_system_timezone optional
step "Prepare WireGuard directory" wireguard_directory_is_configured apply_wireguard_directory optional
step "Restore Timeshift settings" timeshift_settings_are_configured apply_timeshift_settings optional

if [[ -f "$ROOT_DIR/config/secrets/hosts" ]]; then
    file_step "Restore hosts file" \
        "$ROOT_DIR/config/secrets/hosts" "/etc/hosts" 644 root
else
    skip_step "Restore hosts file" "Missing $ROOT_DIR/config/secrets/hosts"
fi

gsettings_step "Set window preferences" \
    "$ROOT_DIR/config/system/windows.sh" SYSTEM_WINDOWS_GSETTINGS
gsettings_step "Set window effects" \
    "$ROOT_DIR/config/system/window-effects.sh" SYSTEM_WINDOW_EFFECTS_GSETTINGS

file_step "Restore calendar applet custom formats" \
    "$ROOT_DIR/config/applets/calendar@cinnamon.org/13.json" \
    "$HOME/.config/cinnamon/spices/calendar@cinnamon.org/13.json"
file_step "Restore grouped window list applet config" \
    "$ROOT_DIR/config/applets/grouped-window-list@cinnamon.org/2.json" \
    "$HOME/.config/cinnamon/spices/grouped-window-list@cinnamon.org/2.json"
file_step "Restore menu applet config" \
    "$ROOT_DIR/config/applets/menu@cinnamon.org/0.json" \
    "$HOME/.config/cinnamon/spices/menu@cinnamon.org/0.json"
file_step "Restore power applet config" \
    "$ROOT_DIR/config/applets/power@cinnamon.org/power@cinnamon.org.json" \
    "$HOME/.config/cinnamon/spices/power@cinnamon.org/power@cinnamon.org.json"
file_step "Create reminders file" \
    "$ROOT_DIR/config/system/reminders.md" "$HOME/Desktop/REMINDER.md"

directory_step "Restore WireGuard applet" \
    "$ROOT_DIR/config/applets/wireguard@nicoulaj.net" \
    "$HOME/.local/share/cinnamon/applets/wireguard@nicoulaj.net"

manual_step \
    "Select Timeshift backup device" \
    "Open Timeshift, select the snapshot device, and confirm the settings. This is complete when Timeshift writes a non-empty backup device UUID." \
    timeshift_backup_device_is_selected \
    optional

section_end "System Settings"
