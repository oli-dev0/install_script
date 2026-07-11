#!/usr/bin/env bash

required_commands nmcli grep
source_required_file "$ROOT_DIR/config/network/dns.sh" "network settings"

wifi_secrets_available() {
    declare -p SECRET_NETWORK_WIFI_PROFILES &>/dev/null || return 1
    [[ ${#SECRET_NETWORK_WIFI_PROFILES[@]} -gt 0 ]]
}

wifi_profile_matches() {
    local connection_name="$1" expected_ssid="$2" expected_password="$3"
    local actual_ssid actual_password

    actual_ssid="$(nmcli -s --show-secrets -g 802-11-wireless.ssid connection show "$connection_name" 2>/dev/null || true)"
    actual_password="$(nmcli -s --show-secrets -g 802-11-wireless-security.psk connection show "$connection_name" 2>/dev/null || true)"
    [[ "$actual_ssid" == "$expected_ssid" && "$actual_password" == "$expected_password" ]]
}

saved_wifi_profiles_are_restored() {
    local entry connection_name ssid password

    wifi_secrets_available || return 1
    for entry in "${SECRET_NETWORK_WIFI_PROFILES[@]}"; do
        IFS='|' read -r connection_name ssid password <<< "$entry"
        wifi_profile_matches "$connection_name" "$ssid" "$password" || return 1
    done
}

apply_saved_wifi_profiles() {
    local entry connection_name ssid password

    for entry in "${SECRET_NETWORK_WIFI_PROFILES[@]}"; do
        IFS='|' read -r connection_name ssid password <<< "$entry"

        if ! nmcli -t -f NAME connection show | grep -Fxq "$connection_name"; then
            nmcli connection add type wifi con-name "$connection_name" ifname "*" ssid "$ssid" || return 1
        fi

        nmcli connection modify "$connection_name" \
            connection.autoconnect yes \
            802-11-wireless.ssid "$ssid" || return 1

        if [[ -n "$password" ]]; then
            nmcli connection modify "$connection_name" \
                802-11-wireless-security.key-mgmt wpa-psk \
                802-11-wireless-security.psk "$password" || return 1
        fi
    done
}

managed_connection() {
    [[ "$1" == 802-11-wireless || "$1" == 802-3-ethernet ]]
}

connection_dns_is_configured() {
    local connection_name="$1"
    local ipv4_dns ipv4_ignore ipv6_dns ipv6_ignore

    ipv4_dns="$(nmcli -g ipv4.dns connection show "$connection_name" 2>/dev/null || true)"
    ipv4_ignore="$(nmcli -g ipv4.ignore-auto-dns connection show "$connection_name" 2>/dev/null || true)"
    ipv6_dns="$(nmcli -g ipv6.dns connection show "$connection_name" 2>/dev/null || true)"
    ipv6_ignore="$(nmcli -g ipv6.ignore-auto-dns connection show "$connection_name" 2>/dev/null || true)"

    [[ "$ipv4_dns" == "$NETWORK_DNS_IPV4" ]] || return 1
    [[ "$ipv4_ignore" == yes ]] || return 1
    [[ "${ipv6_dns//\\/}" == "$NETWORK_DNS_IPV6" ]] || return 1
    [[ "$ipv6_ignore" == yes ]]
}

all_connection_dns_is_configured() {
    local line connection_name connection_type

    while IFS= read -r line; do
        IFS=':' read -r connection_name connection_type <<< "$line"
        managed_connection "$connection_type" || continue
        connection_dns_is_configured "$connection_name" || return 1
    done < <(nmcli -t -f NAME,TYPE connection show)
}

apply_connection_dns() {
    local line connection_name connection_type

    while IFS= read -r line; do
        IFS=':' read -r connection_name connection_type <<< "$line"
        managed_connection "$connection_type" || continue
        nmcli connection modify "$connection_name" \
            ipv4.ignore-auto-dns yes \
            ipv4.dns "$NETWORK_DNS_IPV4" \
            ipv6.ignore-auto-dns yes \
            ipv6.dns "$NETWORK_DNS_IPV6" || return 1
    done < <(nmcli -t -f NAME,TYPE connection show)
}

section_start "Network Settings"

if wifi_secrets_available; then
    step "Restore saved Wi-Fi profiles" saved_wifi_profiles_are_restored apply_saved_wifi_profiles optional
else
    skip_step "Restore saved Wi-Fi profiles" "Missing config/secrets.sh Wi-Fi profile data"
fi

step "Set DNS for saved LAN and Wi-Fi profiles" \
    all_connection_dns_is_configured apply_connection_dns optional

section_end "Network Settings"
