#!/usr/bin/env bash

set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CONFIG_FILE="$ROOT_DIR/config/config.sh"
SECRETS_FILE="$ROOT_DIR/config/secrets.sh"

SECTIONS=(
    "display|Display Settings|modules/display.sh"
    "network|Network Settings|modules/network.sh"
    "apps|Application Installs|modules/apps.sh"
    "terminal|Terminal Settings|modules/terminal.sh"
    "git|Git Settings|modules/git.sh"
    "system|System Settings|modules/system.sh"
)

# shellcheck source=libs/core.sh
source "$ROOT_DIR/libs/core.sh" || {
    echo "Fatal: failed to load $ROOT_DIR/libs/core.sh" >&2
    exit 1
}

main() {
    parse_args "$@"
    validate_only_section
    init_runtime
    source_required_file "$CONFIG_FILE" "config file"
    source_optional_file "$SECRETS_FILE"

    [[ -t 1 ]] && clear
    print_header
    warn_if_not_linux_mint_cinnamon
    ask_yes_no "Start the install?" y || { echo "Install cancelled."; exit 0; }
    
    request_sudo
    run_all_sections
    print_summary
    finish
}

main "$@"
