#!/usr/bin/env bash

# Colors and short status labels used by the terminal UI.
RESET="\033[0m"
BOLD="\033[1m"
RED="\033[31m"
GREEN="\033[32m"
YELLOW="\033[33m"
BLUE="\033[34m"
CYAN="\033[36m"

DRY_RUN=false
YES_MODE=false
ONLY_SECTION=""
LOG_FILE=""
BACKUP_RUN_DIR=""

TOTAL_STEPS=0
SUCCESS_STEPS=0
ALREADY_STEPS=0
SKIPPED_STEPS=0
FAILED_STEPS=0
DRY_RUN_STEPS=0
CONTINUED_FAILURES=0
SECTION_STEPS=0

fatal() {
    echo -e "${RED}ERROR $*${RESET}" >&2
    [[ -n "$LOG_FILE" ]] && log_error "$*"
    exit 1
}

source_required_file() {
    local file_path="$1"
    local label="${2:-required file}"

    [[ -f "$file_path" ]] || fatal "Missing $label: $file_path"
    # shellcheck source=/dev/null
    source "$file_path" || fatal "Failed to load $label: $file_path"
}

source_optional_file() {
    local file_path="$1"

    if [[ -f "$file_path" ]]; then
        # shellcheck source=/dev/null
        source "$file_path" || fatal "Failed to load optional file: $file_path"
    fi
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --yes|-y)
                YES_MODE=true
                shift
                ;;
            --only)
                ONLY_SECTION="${2:-}"
                [[ -n "$ONLY_SECTION" ]] || fatal "--only requires a section name"
                shift 2
                ;;
            --help|-h)
                print_help
                exit 0
                ;;
            *)
                echo "Unknown option: $1" >&2
                print_help
                exit 1
                ;;
        esac
    done
}

print_help() {
    local section name _title _module

    cat <<'EOF'
Linux Mint Bootstrap

Usage:
  ./install.sh [--dry-run] [--yes] [--only NAME]

Options:
  --dry-run       Show pending changes without applying them
  --only NAME     Run one section
  --yes, -y       Automatically answer yes to prompts
  --help, -h      Show help

Sections:
EOF

    for section in "${SECTIONS[@]}"; do
        IFS='|' read -r name _title _module <<< "$section"
        printf '  %s\n' "$name"
    done
}

validate_only_section() {
    local section name _title _module

    [[ -z "$ONLY_SECTION" ]] && return 0

    for section in "${SECTIONS[@]}"; do
        IFS='|' read -r name _title _module <<< "$section"
        [[ "$ONLY_SECTION" == "$name" ]] && return 0
    done

    fatal "Unknown section '$ONLY_SECTION'. Run './install.sh --help' for the list."
}

init_runtime() {
    local timestamp suffix=""

    mkdir -p "$ROOT_DIR/logs" "$ROOT_DIR/backups"
    timestamp="$(date '+%Y-%m-%d_%H-%M-%S')"

    while true; do
        LOG_FILE="$ROOT_DIR/logs/install_${timestamp}${suffix}.log"
        BACKUP_RUN_DIR="$ROOT_DIR/backups/${timestamp}${suffix}"

        if [[ ! -e "$LOG_FILE" ]] && mkdir "$BACKUP_RUN_DIR" 2>/dev/null; then
            break
        fi

        if [[ -z "$suffix" ]]; then
            suffix="_2"
        else
            suffix="_$(( ${suffix#_} + 1 ))"
        fi
    done

    touch "$LOG_FILE"
    log_info "Linux Mint Bootstrap started"
    log_info "root=$ROOT_DIR dry_run=$DRY_RUN yes=$YES_MODE only=${ONLY_SECTION:-all}"
    log_info "backup_dir=$BACKUP_RUN_DIR"
}

log_line() {
    local level="$1"
    local message="$2"

    printf '[%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$level" "$message" >> "$LOG_FILE"
}

log_info() { log_line INFO "$1"; }
log_success() { log_line SUCCESS "$1"; }
log_warning() { log_line WARNING "$1"; }
log_error() { log_line ERROR "$1"; }

log_output() {
    local title="$1"
    local output="$2"

    [[ -z "$output" ]] && return 0
    {
        printf '\n----- %s -----\n' "$title"
        printf '%s\n' "$output"
        printf '%s\n' "----- end $title -----"
    } >> "$LOG_FILE"
}

format_call() {
    local formatted

    printf -v formatted '%q ' "$@"
    printf '%s' "${formatted% }"
}

ask_yes_no() {
    local question="$1"
    local default_answer="${2:-y}"
    local answer prompt

    if [[ "$YES_MODE" == true ]]; then
        log_info "Auto-yes: $question"
        return 0
    fi

    while true; do
        [[ "$default_answer" == y ]] && prompt='[Y/n]' || prompt='[y/N]'
        read -r -p "$question $prompt " answer
        answer="${answer:-$default_answer}"
        case "${answer,,}" in
            y|yes) return 0 ;;
            n|no) return 1 ;;
            *) echo "Please answer y or n." ;;
        esac
    done
}

ask_failure_action() {
    local criticality="$1"
    local answer

    if [[ "$YES_MODE" == true ]]; then
        [[ "$criticality" == critical ]] && return 2
        return 1
    fi

    while true; do
        if [[ "$criticality" == critical ]]; then
            read -r -p "Retry or quit? [r/q] " answer
            case "${answer,,}" in
                r|retry) return 0 ;;
                q|quit) return 2 ;;
                *) echo "Please answer r or q." ;;
            esac
        else
            read -r -p "Retry, continue, or quit? [r/c/q] " answer
            case "${answer,,}" in
                r|retry) return 0 ;;
                c|continue) return 1 ;;
                q|quit) return 2 ;;
                *) echo "Please answer r, c, or q." ;;
            esac
        fi
    done
}

print_header() {
    echo -e "${BOLD}${CYAN}"
    echo "========================================"
    echo "        Linux Mint Bootstrap"
    echo "========================================"
    echo -e "${RESET}"
    [[ "$DRY_RUN" == true ]] && echo -e "${YELLOW}Mode: dry-run${RESET}"
    [[ -n "$ONLY_SECTION" ]] && echo -e "${YELLOW}Only section: $ONLY_SECTION${RESET}"
    echo
}

warn_if_not_linux_mint_cinnamon() {
    local os_name="" desktop="${XDG_CURRENT_DESKTOP:-}"

    if [[ -f /etc/os-release ]]; then
        # shellcheck source=/dev/null
        source /etc/os-release
        os_name="${NAME:-}"
    fi

    if [[ "$os_name" == *"Linux Mint"* && "$desktop" == *"Cinnamon"* ]]; then
        return 0
    fi

    echo -e "${YELLOW}WARN This script is designed for Linux Mint Cinnamon.${RESET}"
    echo "Detected OS: ${os_name:-unknown}"
    echo "Detected desktop: ${desktop:-unknown}"
    echo

    ask_yes_no "Continue anyway?" n || fatal "Stopped on a non-target system"
}

request_sudo() {
    local password

    echo -e "\nSome steps may require sudo. Checking access now."
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${YELLOW}SKIP Dry-run: sudo authentication${RESET}"
        return 0
    fi

    if sudo -n -v 2>/dev/null; then
        echo -e "${BLUE}DONE sudo already authenticated${RESET}"
        return 0
    fi

    echo "Enter your sudo password. Nothing will be shown while typing."
    read -r -s -p "[sudo] password for $USER: " password
    echo
    if printf '%s\n' "$password" | sudo -S -p '' -v; then
        unset password
        return 0
    fi

    unset password
    fatal "sudo authentication failed"
}

required_commands() {
    local command missing=false

    for command in "$@"; do
        if ! command -v "$command" >/dev/null 2>&1; then
            echo "Missing required command: $command" >&2
            missing=true
        fi
    done

    [[ "$missing" == false ]] || fatal "A required command is unavailable"
}

section_start() {
    local title="$1"

    SECTION_STEPS=0
    echo
    echo -e "${BOLD}${CYAN}========================================${RESET}"
    echo -e "${BOLD}${CYAN}  $title${RESET}"
    echo -e "${BOLD}${CYAN}========================================${RESET}"
    log_info "SECTION START: $title"
}

section_end() {
    local title="$1"

    echo
    echo -e "${GREEN}OK Finished $title ($SECTION_STEPS steps)${RESET}"
    log_info "SECTION END: $title steps=$SECTION_STEPS"
}

print_step() {
    local title="$1"

    TOTAL_STEPS=$((TOTAL_STEPS + 1))
    SECTION_STEPS=$((SECTION_STEPS + 1))
    echo
    echo -e "${BOLD}[$SECTION_STEPS] > $title${RESET}"
    log_info "STEP START: $title"
}

step() {
    local title="$1"
    local check_function="$2"
    local apply_function="$3"
    local criticality="${4:-optional}"
    local -a arguments=("${@:5}")
    local output result choice

    print_step "$title"
    log_info "CHECK: $(format_call "$check_function" "${arguments[@]}")"
    log_info "APPLY: $(format_call "$apply_function" "${arguments[@]}")"

    if output="$("$check_function" "${arguments[@]}" 2>&1)"; then
        echo -e "${BLUE}DONE Already configured${RESET}"
        log_success "$title already configured"
        log_output "check: $title" "$output"
        ALREADY_STEPS=$((ALREADY_STEPS + 1))
        return 0
    fi
    log_output "initial check: $title" "$output"

    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${YELLOW}SKIP Dry-run: change needed${RESET}"
        DRY_RUN_STEPS=$((DRY_RUN_STEPS + 1))
        return 0
    fi

    while true; do
        output="$("$apply_function" "${arguments[@]}" 2>&1)"
        result=$?
        log_output "apply: $title" "$output"

        if [[ $result -eq 0 ]] && output="$("$check_function" "${arguments[@]}" 2>&1)"; then
            echo -e "${GREEN}OK Success${RESET}"
            log_success "$title"
            log_output "final check: $title" "$output"
            SUCCESS_STEPS=$((SUCCESS_STEPS + 1))
            return 0
        fi

        echo -e "${RED}ERROR Failed${RESET}"
        log_error "$title failed"
        log_output "failed check: $title" "$output"

        ask_failure_action "$criticality"
        choice=$?
        case "$choice" in
            0) echo "Retrying..." ;;
            1)
                FAILED_STEPS=$((FAILED_STEPS + 1))
                CONTINUED_FAILURES=$((CONTINUED_FAILURES + 1))
                return 0
                ;;
            2)
                FAILED_STEPS=$((FAILED_STEPS + 1))
                fatal "Stopped after failed step: $title"
                ;;
        esac
    done
}

skip_step() {
    local title="$1"
    local reason="$2"

    print_step "$title"
    echo -e "${YELLOW}SKIP $reason${RESET}"
    log_warning "$title skipped: $reason"
    SKIPPED_STEPS=$((SKIPPED_STEPS + 1))
}

manual_step() {
    local title="$1"
    local instructions="$2"
    local check_function="$3"
    local criticality="${4:-optional}"
    local choice

    print_step "$title"
    echo "$instructions"

    while true; do
        if "$check_function" &>/dev/null; then
            echo -e "${BLUE}DONE Already configured${RESET}"
            ALREADY_STEPS=$((ALREADY_STEPS + 1))
            return 0
        fi

        if [[ "$DRY_RUN" == true ]]; then
            echo -e "${YELLOW}SKIP Dry-run: manual action may be needed${RESET}"
            DRY_RUN_STEPS=$((DRY_RUN_STEPS + 1))
            return 0
        fi

        if ask_yes_no "Have you completed this manual step?" n && "$check_function" &>/dev/null; then
            echo -e "${GREEN}OK Success${RESET}"
            SUCCESS_STEPS=$((SUCCESS_STEPS + 1))
            return 0
        fi

        echo -e "${RED}ERROR Manual verification failed${RESET}"
        ask_failure_action "$criticality"
        choice=$?
        case "$choice" in
            0) echo "Retrying..." ;;
            1)
                FAILED_STEPS=$((FAILED_STEPS + 1))
                CONTINUED_FAILURES=$((CONTINUED_FAILURES + 1))
                return 0
                ;;
            2)
                FAILED_STEPS=$((FAILED_STEPS + 1))
                fatal "Stopped after failed manual step: $title"
                ;;
        esac
    done
}

backup_path() {
    local source_path="$1"
    local privilege="${2:-user}"
    local destination

    [[ -e "$source_path" ]] || return 0
    destination="$BACKUP_RUN_DIR/${source_path#/}"
    [[ -e "$destination" ]] && return 0
    mkdir -p "$(dirname "$destination")"

    if [[ "$privilege" == root ]]; then
        sudo cp -a "$source_path" "$destination"
    else
        cp -a "$source_path" "$destination"
    fi
}

file_matches() {
    local source_file="$1" target_file="$2" mode="$3" privilege="$4"
    local actual_mode

    [[ -f "$source_file" && -f "$target_file" ]] || return 1
    if [[ "$privilege" == root ]]; then
        sudo cmp -s "$source_file" "$target_file" || return 1
        [[ -z "$mode" ]] && return 0
        actual_mode="$(sudo stat -c '%a' "$target_file")"
    else
        cmp -s "$source_file" "$target_file" || return 1
        [[ -z "$mode" ]] && return 0
        actual_mode="$(stat -c '%a' "$target_file")"
    fi
    [[ "$actual_mode" == "$mode" ]]
}

apply_file() {
    local source_file="$1" target_file="$2" mode="$3" privilege="$4"

    [[ -f "$source_file" ]] || { echo "Missing source file: $source_file"; return 1; }
    backup_path "$target_file" "$privilege" || return 1

    if [[ "$privilege" == root ]]; then
        sudo mkdir -p "$(dirname "$target_file")" || return 1
        if [[ -n "$mode" ]]; then
            sudo install -m "$mode" "$source_file" "$target_file"
        else
            sudo cp "$source_file" "$target_file"
        fi
    else
        mkdir -p "$(dirname "$target_file")" || return 1
        if [[ -n "$mode" ]]; then
            install -m "$mode" "$source_file" "$target_file"
        else
            cp "$source_file" "$target_file"
        fi
    fi
}

file_step() {
    local title="$1" source_file="$2" target_file="$3"
    local mode="${4:-}" privilege="${5:-user}" criticality="${6:-optional}"

    step "$title" file_matches apply_file "$criticality" \
        "$source_file" "$target_file" "$mode" "$privilege"
}

directory_matches() {
    local source_dir="$1" target_dir="$2"

    [[ -d "$source_dir" && -d "$target_dir" ]] || return 1
    diff -qr "$source_dir" "$target_dir" >/dev/null 2>&1
}

apply_directory() {
    local source_dir="$1" target_dir="$2"

    [[ -d "$source_dir" ]] || { echo "Missing source directory: $source_dir"; return 1; }
    backup_path "$target_dir" || return 1
    mkdir -p "$(dirname "$target_dir")" || return 1
    rm -rf "$target_dir"
    cp -a "$source_dir" "$target_dir"
}

directory_step() {
    local title="$1" source_dir="$2" target_dir="$3" criticality="${4:-optional}"

    step "$title" directory_matches apply_directory "$criticality" "$source_dir" "$target_dir"
}

dconf_matches() {
    local source_file="$1" dconf_path="$2"
    local current_dump result

    [[ -f "$source_file" ]] || return 1
    current_dump="$(mktemp)" || return 1
    if ! dconf dump "$dconf_path" > "$current_dump" 2>/dev/null; then
        rm -f "$current_dump"
        return 1
    fi
    cmp -s "$source_file" "$current_dump"
    result=$?
    rm -f "$current_dump"
    return "$result"
}

apply_dconf() {
    local source_file="$1" dconf_path="$2"
    local backup_file

    [[ -f "$source_file" ]] || { echo "Missing source file: $source_file"; return 1; }
    backup_file="$BACKUP_RUN_DIR/dconf/${dconf_path#/}"
    backup_file="${backup_file%/}.conf"
    mkdir -p "$(dirname "$backup_file")"
    if [[ ! -e "$backup_file" ]]; then
        dconf dump "$dconf_path" > "$backup_file" 2>/dev/null || return 1
    fi
    dconf load "$dconf_path" < "$source_file"
}

dconf_step() {
    local title="$1" source_file="$2" dconf_path="$3" criticality="${4:-optional}"

    step "$title" dconf_matches apply_dconf "$criticality" "$source_file" "$dconf_path"
}

load_settings_array() {
    local settings_file="$1" array_name="$2"

    source_required_file "$settings_file" "settings file"
    declare -p "$array_name" &>/dev/null || fatal "Missing settings array $array_name in $settings_file"
}

gsettings_entry_matches() {
    local entry="$1" schema key expected

    IFS='|' read -r schema key expected <<< "$entry"
    [[ "$(gsettings get "$schema" "$key")" == "$expected" ]]
}

gsettings_array_matches() {
    local array_name="$1" entry
    local -n entries="$array_name"

    [[ ${#entries[@]} -gt 0 ]] || return 1
    for entry in "${entries[@]}"; do
        gsettings_entry_matches "$entry" || return 1
    done
}

apply_gsettings_array() {
    local array_name="$1" entry schema key value
    local -n entries="$array_name"

    [[ ${#entries[@]} -gt 0 ]] || return 1
    for entry in "${entries[@]}"; do
        IFS='|' read -r schema key value <<< "$entry"
        gsettings set "$schema" "$key" "$value" || return 1
    done
}

gsettings_step() {
    local title="$1" settings_file="$2" array_name="$3" criticality="${4:-optional}"

    load_settings_array "$settings_file" "$array_name"
    step "$title" gsettings_array_matches apply_gsettings_array "$criticality" "$array_name"
}

gsettings_group_matches() {
    local group="$1" entry
    local -a entries

    IFS=';' read -r -a entries <<< "${group#*;}"
    for entry in "${entries[@]}"; do
        gsettings_entry_matches "$entry" || return 1
    done
}

apply_gsettings_group() {
    local group="$1" entry schema key value
    local -a entries

    IFS=';' read -r -a entries <<< "${group#*;}"
    for entry in "${entries[@]}"; do
        IFS='|' read -r schema key value <<< "$entry"
        gsettings set "$schema" "$key" "$value" || return 1
    done
}

gsettings_groups() {
    local settings_file="$1" array_name="$2" criticality="${3:-optional}"
    local group title
    local -n groups="$array_name"

    load_settings_array "$settings_file" "$array_name"
    for group in "${groups[@]}"; do
        title="${group%%;*}"
        step "$title" gsettings_group_matches apply_gsettings_group "$criticality" "$group"
    done
}

run_section() {
    local name="$1" title="$2" module="$3"

    [[ -n "$ONLY_SECTION" && "$ONLY_SECTION" != "$name" ]] && return 0
    if ! ask_yes_no "Start $title?" y; then
        TOTAL_STEPS=$((TOTAL_STEPS + 1))
        SKIPPED_STEPS=$((SKIPPED_STEPS + 1))
        echo -e "${YELLOW}SKIP $title${RESET}"
        return 0
    fi

    source_required_file "$ROOT_DIR/$module" "section module"
}

run_all_sections() {
    local section name title module

    for section in "${SECTIONS[@]}"; do
        IFS='|' read -r name title module <<< "$section"
        run_section "$name" "$title" "$module"
    done
}

print_summary() {
    echo
    echo -e "${BOLD}${CYAN}========================================${RESET}"
    echo -e "${BOLD}${CYAN}  Summary${RESET}"
    echo -e "${BOLD}${CYAN}========================================${RESET}"
    echo -e "Total steps:  ${BOLD}$TOTAL_STEPS${RESET}"
    echo -e "Success:      ${GREEN}$SUCCESS_STEPS${RESET}"
    echo -e "Already done: ${BLUE}$ALREADY_STEPS${RESET}"
    echo -e "Skipped:      ${YELLOW}$SKIPPED_STEPS${RESET}"
    echo -e "Failed:       ${RED}$FAILED_STEPS${RESET}"
    [[ "$DRY_RUN" == true ]] && echo -e "Dry-run:      ${YELLOW}$DRY_RUN_STEPS${RESET}"
    echo
    echo "Log:    $LOG_FILE"
    echo "Backup: $BACKUP_RUN_DIR"

    log_info "SUMMARY total=$TOTAL_STEPS success=$SUCCESS_STEPS already=$ALREADY_STEPS skipped=$SKIPPED_STEPS failed=$FAILED_STEPS dry_run=$DRY_RUN_STEPS"
}

finish() {
    log_info "Install finished"
    (( CONTINUED_FAILURES == 0 )) || exit 2
}
