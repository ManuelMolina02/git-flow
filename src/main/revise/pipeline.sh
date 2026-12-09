# [MODULE TARGET: src/main/revise/pipeline.sh]
# Silent Node AST pipeline bridge, TSV parser, and framed findings distribution cache.

REVISE_DISTRIBUTION_CACHE=''
REVISE_DISTRIBUTION_LINE_COUNT=0
REVISE_DISTRIBUTION_WIDTH=0
REVISE_STATUS_SUMMARY_LINE=''
declare -a revise_root_keys=()
declare -A revise_root_pending_counts=()

revise_to_node_path() {
    local input="$1"
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -m "$input" 2>/dev/null || printf '%s' "$input"
    else
        printf '%s' "$input"
    fi
}

revise_init_tmpdir() {
    if [[ -n "${REVISE_TMPDIR:-}" && -d "$REVISE_TMPDIR" ]]; then
        REVISE_TMPDIR_NODE=$(revise_to_node_path "$REVISE_TMPDIR")
        return 0
    fi
    REVISE_TMPDIR=$(mktemp -d "${TMPDIR:-/tmp}/gitflow-revise.XXXXXX") || return 1
    REVISE_TMPDIR_NODE=$(revise_to_node_path "$REVISE_TMPDIR")
}

revise_run_scan() {
    local root_cwd
    root_cwd=$(pwd -P)
    revise_init_tmpdir || return 1
    run_git_step \
        'Scanning TypeScript AST, reference graph & Git history...' \
        'AST analysis complete' \
        node "$PACKAGE_ROOT/src/engine/dist/root/revise.js" \
        --root "$root_cwd" \
        --out-dir "$REVISE_TMPDIR_NODE" \
        "$@"
}

revise_reset_items() {
    revise_ids=()
    revise_kinds=()
    revise_badges=()
    revise_files=()
    revise_lines=()
    revise_symbols=()
    revise_meta=()
    revise_targets=()
    revise_recoverable=()
    revise_origins=()
    revise_previews=()
    revise_details=()
    revise_root_keys=()
    revise_root_pending_counts=()
    revise_states=()
    revise_dirs=()
    revise_expanded=()
    revise_dir_total_counts=()
    revise_vis_types=()
    revise_vis_vals=()
    revise_vis_idxs=()
    revise_vis_prefixes=()
}

revise_add_dir() {
    local dir="$1" existing
    [[ -z "$dir" || "$dir" == '.' ]] && return
    for existing in "${revise_dirs[@]}"; do
        [[ "$existing" == "$dir" ]] && return
    done
    revise_dirs+=("$dir")
}

revise_build_directories() {
    local file path dir i count total=${#revise_files[@]}
    revise_dirs=()
    revise_expanded=()
    revise_dir_total_counts=()

    for file in "${revise_files[@]}"; do
        path="$file"
        while [[ "$path" == */* ]]; do
            path="${path%/*}"
            revise_add_dir "$path"
        done
    done

    for dir in "${revise_dirs[@]}"; do
        if (( total <= 30 )); then
            revise_expanded["$dir"]=1
        else
            revise_expanded["$dir"]=0
        fi
        count=0
        for i in "${!revise_files[@]}"; do
            [[ "${revise_files[$i]}" == "$dir/"* ]] && ((count++))
        done
        revise_dir_total_counts["$dir"]=$count
    done
}

revise_badge_color_into() {
    local -n __rbc_out=$1
    case "$2" in
        R) __rbc_out=$C_RENAMED ;;
        B) __rbc_out=$C_DELETED ;;
        D) __rbc_out=$C_MODIFIED ;;
        *) __rbc_out=$C_SUBTLE ;;
    esac
}

build_revise_distribution_cache() {
    local path badge color segment_width remainder_key
    local bucket found total=0
    local max_label_width=6 bar_width=24 box_w inner
    local count percent filled empty used_segments
    local -a bucket_names=() bucket_counts=()
    local -a bucket_r=() bucket_b=() bucket_d=()
    local -a sorted_names=() sorted_counts=()
    local -a sorted_r=() sorted_b=() sorted_d=()
    local -a segment_labels=('R' 'B' 'D')
    local -a segment_counts=() segment_widths=()
    local i j best_index tmp_name tmp_count seg_str empty_str
    local buf='' line='' row_content='' row_w=0 line_count=0
    local disp_bucket='' disp_w=0 padded_bucket='' pct_str='' cnt_str='' unit=''
    local title_styled='' right_plain='' right_styled=''
    local tok_r='' tok_b='' tok_d=''

    REVISE_DISTRIBUTION_CACHE=''
    REVISE_DISTRIBUTION_LINE_COUNT=0
    REVISE_DISTRIBUTION_WIDTH=$UI_WIDTH
    REVISE_STATUS_SUMMARY_LINE=''

    format_status_count_into tok_r 'R' "$REVISE_COUNT_R" "$C_RENAMED"
    format_status_count_into tok_b 'B' "$REVISE_COUNT_B" "$C_DELETED"
    format_status_count_into tok_d 'D' "$REVISE_COUNT_D" "$C_MODIFIED"
    REVISE_STATUS_SUMMARY_LINE="${UI_GUTTER}${C_MUTED}Findings:${RESET}  ${tok_r}  ${tok_b}  ${tok_d}"

    for i in "${!revise_files[@]}"; do
        path="${revise_files[$i]}"
        badge="${revise_badges[$i]}"

        if [[ "$path" == */* ]]; then
            bucket="${path%%/*}"
        else
            bucket='root'
        fi

        found=-1
        for j in "${!bucket_names[@]}"; do
            if [[ "${bucket_names[$j]}" == "$bucket" ]]; then
                found=$j
                break
            fi
        done

        if (( found >= 0 )); then
            bucket_counts[$found]=$((bucket_counts[$found] + 1))
        else
            bucket_names+=("$bucket")
            bucket_counts+=(1)
            bucket_r+=(0)
            bucket_b+=(0)
            bucket_d+=(0)
            found=$((${#bucket_names[@]} - 1))
        fi

        case "$badge" in
            R) bucket_r[$found]=$((bucket_r[$found] + 1)) ;;
            B) bucket_b[$found]=$((bucket_b[$found] + 1)) ;;
            D) bucket_d[$found]=$((bucket_d[$found] + 1)) ;;
        esac

        ((total++))
    done

    (( total == 0 )) && return 0

    sorted_names=("${bucket_names[@]}")
    sorted_counts=("${bucket_counts[@]}")
    sorted_r=("${bucket_r[@]}")
    sorted_b=("${bucket_b[@]}")
    sorted_d=("${bucket_d[@]}")

    for ((i = 0; i < ${#sorted_names[@]}; i++)); do
        best_index=$i
        for ((j = i + 1; j < ${#sorted_names[@]}; j++)); do
            if (( sorted_counts[j] > sorted_counts[best_index] )); then
                best_index=$j
            elif (( sorted_counts[j] == sorted_counts[best_index] )) &&
                [[ "${sorted_names[$j]}" < "${sorted_names[$best_index]}" ]]; then
                best_index=$j
            fi
        done

        if (( best_index != i )); then
            tmp_name="${sorted_names[$i]}"
            sorted_names[$i]="${sorted_names[$best_index]}"
            sorted_names[$best_index]="$tmp_name"

            tmp_count="${sorted_counts[$i]}"
            sorted_counts[$i]="${sorted_counts[$best_index]}"
            sorted_counts[$best_index]="$tmp_count"

            tmp_count="${sorted_r[$i]}"
            sorted_r[$i]="${sorted_r[$best_index]}"
            sorted_r[$best_index]="$tmp_count"

            tmp_count="${sorted_b[$i]}"
            sorted_b[$i]="${sorted_b[$best_index]}"
            sorted_b[$best_index]="$tmp_count"

            tmp_count="${sorted_d[$i]}"
            sorted_d[$i]="${sorted_d[$best_index]}"
            sorted_d[$best_index]="$tmp_count"
        fi
    done

    for bucket in "${sorted_names[@]}"; do
        ui_strwidth_into disp_w "$bucket"
        (( disp_w > max_label_width )) && max_label_width=$disp_w
    done
    (( max_label_width <= 18 )) || max_label_width=18

    box_w=$UI_WIDTH
    inner=$((box_w - 4))
    bar_width=$((inner - max_label_width - 21))
    (( bar_width <= 46 )) || bar_width=46
    if (( bar_width < 8 )); then
        bar_width=8
        max_label_width=$((inner - bar_width - 21))
        (( max_label_width >= 4 )) || max_label_width=4
    fi

    if (( total == 1 )); then
        right_plain='1 item'
    else
        right_plain="${total} items"
    fi
    title_styled="${BOLD}${C_TEXT}Findings distribution${RESET}"
    right_styled="${C_MUTED}${right_plain}${RESET}"

    ui_box_top_into line "$box_w" "$title_styled" 21 "$right_styled" "${#right_plain}"
    buf+="${line}${CLEAR_EOL}"$'\n'
    line_count=1

    for i in "${!sorted_names[@]}"; do
        bucket="${sorted_names[$i]}"
        count="${sorted_counts[$i]}"

        percent=$(( (count * 100 + total / 2) / total ))
        filled=$(( (count * bar_width + total / 2) / total ))
        (( filled > bar_width )) && filled=$bar_width
        empty=$((bar_width - filled))

        segment_counts=("${sorted_r[$i]}" "${sorted_b[$i]}" "${sorted_d[$i]}")
        segment_widths=(0 0 0)
        used_segments=0
        remainder_key=-1

        for j in "${!segment_counts[@]}"; do
            (( segment_counts[j] > 0 )) || continue
            segment_width=$(( (segment_counts[j] * filled) / count ))
            if (( segment_width == 0 && filled > 0 )); then
                segment_width=1
            fi
            segment_widths[$j]=$segment_width
            used_segments=$((used_segments + segment_width))
            if (( remainder_key < 0 || segment_counts[j] > segment_counts[remainder_key] )); then
                remainder_key=$j
            fi
        done

        while (( used_segments > filled )); do
            for j in "${!segment_widths[@]}"; do
                (( used_segments > filled )) || break
                (( segment_widths[j] > 0 )) || continue
                segment_widths[$j]=$((segment_widths[j] - 1))
                used_segments=$((used_segments - 1))
            done
        done

        if (( used_segments < filled && remainder_key >= 0 )); then
            segment_widths[$remainder_key]=$((segment_widths[remainder_key] + (filled - used_segments)))
        fi

        ui_truncate_into disp_bucket "$bucket" "$max_label_width"
        ui_strwidth_into disp_w "$disp_bucket"
        ui_pad_into padded_bucket "${C_TEXT}${disp_bucket}${RESET}" "$disp_w" "$max_label_width"

        row_content=" ${padded_bucket}  "
        for j in "${!segment_widths[@]}"; do
            (( segment_widths[j] > 0 )) || continue
            revise_badge_color_into color "${segment_labels[$j]}"
            ui_repeat_into seg_str "$ICON_BAR_FULL" "${segment_widths[$j]}"
            row_content+="${color}${seg_str}"
        done

        ui_repeat_into empty_str "$ICON_BAR_EMPTY" "$empty"
        if (( count == 1 )); then
            unit='item '
        else
            unit='items'
        fi
        printf -v pct_str '%3d%%' "$percent"
        printf -v cnt_str '%3d %s' "$count" "$unit"
        row_content+="${C_FAINT}${empty_str}${RESET}  ${C_SUBTLE}${pct_str}${RESET}  ${C_MUTED}${cnt_str}${RESET} "
        row_w=$((1 + max_label_width + 2 + bar_width + 2 + 4 + 2 + 9 + 1))

        ui_box_row_into line "$box_w" "$row_content" "$row_w"
        buf+="${line}${CLEAR_EOL}"$'\n'
        ((line_count++))
    done

    ui_box_bottom_into line "$box_w"
    buf+="${line}${CLEAR_EOL}"$'\n'
    ((line_count++))

    REVISE_DISTRIBUTION_CACHE="$buf"
    REVISE_DISTRIBUTION_LINE_COUNT=$line_count
}

revise_recompute_root_counts() {
    local i rk
    revise_root_pending_counts=()
    for i in "${!revise_ids[@]}"; do
        [[ "${revise_states[$i]}" == 'pending' ]] || continue
        [[ "${revise_badges[$i]}" == 'R' || "${revise_badges[$i]}" == 'B' ]] || continue
        rk="${revise_root_keys[$i]:-}"
        [[ -n "$rk" && "$rk" != '-' ]] || continue
        revise_root_pending_counts["$rk"]=$(( ${revise_root_pending_counts["$rk"]:-0} + 1 ))
    done
}

revise_load_results() {
    local summary_file="$REVISE_TMPDIR/summary.tsv"
    local items_file="$REVISE_TMPDIR/items.tsv"
    local raw_line rest id kind badge file line symbol meta target rec origin preview detail root_key

    revise_reset_items
    REVISE_SCAN_STATUS='ERROR'
    REVISE_TSCONFIG_REL='-'
    REVISE_FILES_COUNT=0
    REVISE_EXPORTS_COUNT=0
    REVISE_COUNT_R=0
    REVISE_COUNT_B=0
    REVISE_COUNT_D=0

    [[ -r "$summary_file" ]] || return 1
    IFS=$'\t' read -r \
        REVISE_SCAN_STATUS REVISE_TSCONFIG_REL REVISE_FILES_COUNT \
        REVISE_EXPORTS_COUNT REVISE_COUNT_R REVISE_COUNT_B REVISE_COUNT_D \
        < "$summary_file"

    if [[ -r "$items_file" ]]; then
        while IFS= read -r raw_line || [[ -n "${raw_line:-}" ]]; do
            raw_line="${raw_line%$'\r'}"
            [[ -n "$raw_line" ]] || continue
            rest="$raw_line"
            id="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            [[ -n "$id" ]] || continue
            kind="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            badge="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            file="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            line="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            symbol="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            meta="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            target="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            rec="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            origin="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            preview="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
            if [[ "$rest" == *$'\t'* ]]; then
                detail="${rest%%$'\t'*}"
                root_key="${rest#*$'\t'}"
            else
                detail="$rest"
                root_key='-'
            fi
            revise_ids+=("$id")
            revise_kinds+=("$kind")
            revise_badges+=("$badge")
            revise_files+=("$file")
            revise_lines+=("$line")
            revise_symbols+=("$symbol")
            revise_meta+=("$meta")
            revise_targets+=("$target")
            revise_recoverable+=("$rec")
            revise_origins+=("$origin")
            revise_previews+=("$preview")
            revise_details+=("$detail")
            revise_root_keys+=("$root_key")
            revise_states+=('pending')
        done < "$items_file"
    fi

    revise_build_directories
    revise_recompute_root_counts
    build_revise_distribution_cache
    return 0
}

revise_exec_action() {
    local root_cwd
    root_cwd=$(pwd -P)
    node "$PACKAGE_ROOT/src/engine/dist/root/revise-action.js" \
        --root "$root_cwd" \
        "$@"
}

revise_exec_verify_tool() {
    local root_cwd
    root_cwd=$(pwd -P)
    node "$PACKAGE_ROOT/src/engine/dist/root/revise-verify.js" \
        --root "$root_cwd" \
        "$@"
}

revise_load_verify_results() {
    local status_file="$REVISE_TMPDIR/verify-status.tsv"
    local errors_file="$REVISE_TMPDIR/verify-errors.tsv"
    local err_file err_line err_code err_msg

    REVISE_VERIFY_STATUS='ERROR'
    REVISE_VERIFY_BASELINE=0
    REVISE_VERIFY_AFTER=0
    REVISE_VERIFY_NEW_ERRORS=0
    REVISE_VERIFY_JOURNAL_COUNT=0
    revise_err_files=()
    revise_err_lines=()
    revise_err_codes=()
    revise_err_msgs=()

    [[ -r "$status_file" ]] || return 1
    IFS=$'\t' read -r \
        REVISE_VERIFY_STATUS REVISE_VERIFY_BASELINE REVISE_VERIFY_AFTER \
        REVISE_VERIFY_NEW_ERRORS REVISE_VERIFY_JOURNAL_COUNT \
        < "$status_file"

    if [[ -r "$errors_file" ]]; then
        while IFS=$'\t' read -r err_file err_line err_code err_msg || [[ -n "${err_file:-}" ]]; do
            [[ -n "$err_file" ]] || continue
            revise_err_files+=("$err_file")
            revise_err_lines+=("$err_line")
            revise_err_codes+=("$err_code")
            revise_err_msgs+=("$err_msg")
        done < "$errors_file"
    fi
    return 0
}

revise_run_verify() {
    local root_cwd
    root_cwd=$(pwd -P)
    run_git_step \
        'Verifying TypeScript diagnostics against baseline...' \
        'TypeScript verification complete' \
        node "$PACKAGE_ROOT/src/engine/dist/root/revise-verify.js" \
        --root "$root_cwd" \
        --verify \
        --journal "$REVISE_TMPDIR_NODE/journal.json" \
        --baseline "$REVISE_TMPDIR_NODE/baseline-diagnostics.json" \
        --out-dir "$REVISE_TMPDIR_NODE" || return 1
    revise_load_verify_results
}

revise_export_journal_summary() {
    local out_path=''
    REVISE_JOURNAL_SAVED=0
    [[ -n "${REVISE_TMPDIR:-}" && -f "$REVISE_TMPDIR/journal.json" ]] || return 0
    out_path=$(revise_exec_verify_tool \
        --export-summary \
        --journal "$REVISE_TMPDIR_NODE/journal.json" \
        --verify-status "$REVISE_TMPDIR_NODE/verify-status.tsv" 2>/dev/null) || return 0
    if [[ -n "$out_path" ]]; then
        REVISE_JOURNAL_SAVED=1
    fi
}
