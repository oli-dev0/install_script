#!/usr/bin/env bash

required_commands mkdir install stat cmp cp

projects_directory_exists() {
    [[ -d "$PROJECTS_DIR" ]]
}

create_projects_directory() {
    mkdir -p "$PROJECTS_DIR"
}

restore_optional_secret_file() {
    local title="$1" source_file="$2" target_file="$3" mode="$4"

    if [[ -f "$source_file" ]]; then
        file_step "$title" "$source_file" "$target_file" "$mode"
    else
        skip_step "$title" "Missing $source_file"
    fi
}

section_start "Terminal Settings"

step "Create projects directory" projects_directory_exists create_projects_directory optional
file_step \
    "Restore Ghostty config" \
    "$ROOT_DIR/config/ghostty/config" \
    "$HOME/.config/ghostty/config"

restore_optional_secret_file "Restore SSH config" \
    "$ROOT_DIR/config/secrets/ssh/config" "$HOME/.ssh/config" 600
restore_optional_secret_file "Restore SSH private key" \
    "$ROOT_DIR/config/secrets/ssh/id_ed25519" "$HOME/.ssh/id_ed25519" 600
restore_optional_secret_file "Restore SSH public key" \
    "$ROOT_DIR/config/secrets/ssh/id_ed25519.pub" "$HOME/.ssh/id_ed25519.pub" 644

section_end "Terminal Settings"
