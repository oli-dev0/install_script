#!/usr/bin/env bash

required_commands git grep touch

GIT_IGNORE_GLOBAL_FILE="$HOME/.gitignore_global"

git_identity_secrets_available() {
    [[ -n "${SECRET_GIT_USER_NAME:-}" && -n "${SECRET_GIT_USER_EMAIL:-}" ]]
}

git_identity_is_configured() {
    [[ "$(git config --global user.name 2>/dev/null || true)" == "$SECRET_GIT_USER_NAME" ]] || return 1
    [[ "$(git config --global user.email 2>/dev/null || true)" == "$SECRET_GIT_USER_EMAIL" ]]
}

apply_git_identity() {
    git config --global user.name "$SECRET_GIT_USER_NAME" &&
        git config --global user.email "$SECRET_GIT_USER_EMAIL"
}

git_ignore_secrets_available() {
    declare -p SECRET_GIT_IGNORE_GLOBAL_ENTRIES &>/dev/null || return 1
    [[ ${#SECRET_GIT_IGNORE_GLOBAL_ENTRIES[@]} -gt 0 ]]
}

git_ignore_is_configured() {
    local entry

    [[ -f "$GIT_IGNORE_GLOBAL_FILE" ]] || return 1
    for entry in "${SECRET_GIT_IGNORE_GLOBAL_ENTRIES[@]}"; do
        grep -Fxq "$entry" "$GIT_IGNORE_GLOBAL_FILE" || return 1
    done
    [[ "$(git config --global core.excludesfile 2>/dev/null || true)" == "$GIT_IGNORE_GLOBAL_FILE" ]]
}

apply_git_ignore() {
    local entry

    backup_path "$GIT_IGNORE_GLOBAL_FILE" || return 1
    touch "$GIT_IGNORE_GLOBAL_FILE" || return 1
    for entry in "${SECRET_GIT_IGNORE_GLOBAL_ENTRIES[@]}"; do
        grep -Fxq "$entry" "$GIT_IGNORE_GLOBAL_FILE" || printf '%s\n' "$entry" >> "$GIT_IGNORE_GLOBAL_FILE"
    done
    git config --global core.excludesfile "$GIT_IGNORE_GLOBAL_FILE"
}

git_default_branch_is_main() {
    [[ "$(git config --global init.defaultBranch 2>/dev/null || true)" == main ]]
}

set_git_default_branch_main() {
    git config --global init.defaultBranch main
}

section_start "Git Settings"

if git_identity_secrets_available; then
    step "Configure Git identity" git_identity_is_configured apply_git_identity optional
else
    skip_step "Configure Git identity" "Missing config/secrets.sh Git identity values"
fi

if git_ignore_secrets_available; then
    step "Configure global Git ignore file" git_ignore_is_configured apply_git_ignore optional
else
    skip_step "Configure global Git ignore file" "Missing config/secrets.sh Git ignore entries"
fi

step "Set Git default branch to main" git_default_branch_is_main set_git_default_branch_main optional

section_end "Git Settings"
