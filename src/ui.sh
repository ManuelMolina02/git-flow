
# [MODULE TARGET: src/ui.sh]
# Runtime state owned by terminal/UI lifecycle.
ui_enabled=0



# [MODULE TARGET: src/ui.sh]
# ---------- UI lifecycle ----------
start_ui() {
    [[ "$ui_enabled" == '1' ]] && return
    printf '%b' "$ALT_SCREEN_ON"
    printf '%b' "$HIDE_CURSOR"
    ui_enabled=1
}

cleanup_ui() {
    if [[ "$ui_enabled" == '1' ]]; then
        printf '%b' "$SHOW_CURSOR"
        printf '%b' "$ALT_SCREEN_OFF"
        ui_enabled=0
    fi
}

trap cleanup_ui EXIT
trap 'cleanup_ui; exit 130' INT TERM

# [MODULE TARGET: src/ui.sh]
# ---------- Output helpers ----------
print_ok() {
    printf '%b✓ %s%b\n' "$GREEN" "$1" "$RESET"
}

print_warn() {
    printf '%b⚠ %s%b\n' "$YELLOW" "$1" "$RESET"
}

print_error() {
    printf '%b✗ %s%b\n' "$RED" "$1" "$RESET" >&2
}