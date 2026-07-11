#!/usr/bin/env bash

required_commands apt-get dpkg find grep sudo touch

apt_update_completed() {
    [[ -f "$BACKUP_RUN_DIR/apt-update.done" ]]
}

update_apt() {
    sudo apt-get update && touch "$BACKUP_RUN_DIR/apt-update.done"
}

apt_package_is_installed() {
    dpkg -s "$1" >/dev/null 2>&1
}

install_apt_package() {
    sudo apt-get install -y "$1"
}

apt_cache_is_clean() {
    ! find /var/cache/apt/archives -maxdepth 1 -type f \( -name '*.deb' -o -name '*.bin' \) | grep -q .
}

clean_apt_cache() {
    sudo apt-get clean
}

apt_autoremove_is_not_needed() {
    ! sudo apt-get -s autoremove | grep -Eq '^Remv '
}

remove_unused_apt_packages() {
    sudo apt-get autoremove -y
}

section_start "Application Installs"

step "Update apt package index" apt_update_completed update_apt critical

for package in "${APT_APPS[@]}"; do
    step "Install $package" apt_package_is_installed install_apt_package critical "$package"
done

step "Clean apt cache" apt_cache_is_clean clean_apt_cache optional
step "Remove unused apt packages" apt_autoremove_is_not_needed remove_unused_apt_packages optional

section_end "Application Installs"
