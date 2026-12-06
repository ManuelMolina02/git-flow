# [MODULE TARGET: src/change-stats.sh]
# Read-only change distribution summary and precomputed cache for the selector.

CHANGE_DISTRIBUTION_CACHE=''
CHANGE_DISTRIBUTION_LINE_COUNT=0
CHANGE_DISTRIBUTION_WIDTH=0
CHANGE_STATUS_SUMMARY_LINE=''

# ---------- Change distribution ----------
repeat_char_into() {
    local -n out_var=$1
    local char="$2"
    local count="$3"
    local i
    out_var=''
    for ((i = 0; i < count; i++)); do
        out_var+="$char"
    done
}

repeat_char() {
    local output=''
    repeat_char_into output "$1" "$2"
    printf '%s' "$output"
}

# Format one status count token, preserving exact "<LABEL> <COUNT>" plain text.
format_status_count_into() {
    local -n __fsc_out=$1
    local __fsc_label=$2 __fsc_count=$3 __fsc_color=$4
    if (( __fsc_count > 0 )); then
        __fsc_out="${__fsc_color}${BOLD}${__fsc_label}${RESET} ${C_TEXT}${__fsc_count}${RESET}"
    else
        __fsc_out="${C_FAINT}${__fsc_label} ${__fsc_count}${RESET}"
    fi
}

# Precompute the framed change distribution card and status summary once
# from the already-loaded files[] and statuses[] arrays (zero subshells, zero git calls).
build_change_distribution_cache() {
    local path status label color segment_width remainder_key
    local bucket found total=0
    local max_label_width=6 bar_width=24 box_w inner
    local count percent filled empty used_segments
    local -a bucket_names=()
    local -a bucket_counts=()
    local -a bucket_added=()
    local -a bucket_modified=()
    local -a bucket_deleted=()
    local -a bucket_renamed=()
    local -a bucket_copied=()
    local -a bucket_untracked=()
    local -a sorted_names=()
    local -a sorted_counts=()
    local -a sorted_added=()
    local -a sorted_modified=()
    local -a sorted_deleted=()
    local -a sorted_renamed=()
    local -a sorted_copied=()
    local -a sorted_untracked=()
    local -a segment_labels=('A' 'M' 'D' 'R' 'C' '?')
    local -a segment_counts=()
    local -a segment_widths=()
    local total_a=0 total_m=0 total_d=0 total_r=0 total_c=0 total_u=0
    local i j best_index tmp_name tmp_count seg_str empty_str
    local buf='' line='' row_content='' row_w=0 line_count=0
    local disp_bucket='' disp_w=0 padded_bucket='' pct_str='' cnt_str='' unit=''
    local title_styled='' right_plain='' right_styled=''
    local tok_a='' tok_m='' tok_d='' tok_r='' tok_c='' tok_u=''

    CHANGE_DISTRIBUTION_CACHE=''
    CHANGE_DISTRIBUTION_LINE_COUNT=0
    CHANGE_DISTRIBUTION_WIDTH=$UI_WIDTH
    CHANGE_STATUS_SUMMARY_LINE=''

    for i in "${!files[@]}"; do
        path="${files[$i]}"
        status="${statuses[$i]}"

        if [[ "$status" == '??' ]]; then
            label='?'
            ((total_u++))
        elif [[ "$status" == *R* ]]; then
            label='R'
            ((total_r++))
        elif [[ "$status" == *C* ]]; then
            label='C'
            ((total_c++))
        elif [[ "$status" == *D* ]]; then
            label='D'
            ((total_d++))
        elif [[ "$status" == *A* ]]; then
            label='A'
            ((total_a++))
        else
            label='M'
            ((total_m++))
        fi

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
            bucket_added+=(0)
            bucket_modified+=(0)
            bucket_deleted+=(0)
            bucket_renamed+=(0)
            bucket_copied+=(0)
            bucket_untracked+=(0)
            found=$((${#bucket_names[@]} - 1))
        fi

        case "$label" in
            A) bucket_added[$found]=$((bucket_added[$found] + 1)) ;;
            M) bucket_modified[$found]=$((bucket_modified[$found] + 1)) ;;
            D) bucket_deleted[$found]=$((bucket_deleted[$found] + 1)) ;;
            R) bucket_renamed[$found]=$((bucket_renamed[$found] + 1)) ;;
            C) bucket_copied[$found]=$((bucket_copied[$found] + 1)) ;;
            '?') bucket_untracked[$found]=$((bucket_untracked[$found] + 1)) ;;
        esac

        ((total++))
    done

    format_status_count_into tok_a 'A' "$total_a" "$C_ADDED"
    format_status_count_into tok_m 'M' "$total_m" "$C_MODIFIED"
    format_status_count_into tok_d 'D' "$total_d" "$C_DELETED"
    format_status_count_into tok_r 'R' "$total_r" "$C_RENAMED"
    format_status_count_into tok_c 'C' "$total_c" "$C_COPIED"
    format_status_count_into tok_u '?' "$total_u" "$C_UNTRACKED"
    CHANGE_STATUS_SUMMARY_LINE="${UI_GUTTER}${C_MUTED}Changes:${RESET}  ${tok_a}  ${tok_m}  ${tok_d}  ${tok_r}  ${tok_c}  ${tok_u}"

    (( total == 0 )) && return 0

    sorted_names=("${bucket_names[@]}")
    sorted_counts=("${bucket_counts[@]}")
    sorted_added=("${bucket_added[@]}")
    sorted_modified=("${bucket_modified[@]}")
    sorted_deleted=("${bucket_deleted[@]}")
    sorted_renamed=("${bucket_renamed[@]}")
    sorted_copied=("${bucket_copied[@]}")
    sorted_untracked=("${bucket_untracked[@]}")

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

            tmp_count="${sorted_added[$i]}"
            sorted_added[$i]="${sorted_added[$best_index]}"
            sorted_added[$best_index]="$tmp_count"

            tmp_count="${sorted_modified[$i]}"
            sorted_modified[$i]="${sorted_modified[$best_index]}"
            sorted_modified[$best_index]="$tmp_count"

            tmp_count="${sorted_deleted[$i]}"
            sorted_deleted[$i]="${sorted_deleted[$best_index]}"
            sorted_deleted[$best_index]="$tmp_count"

            tmp_count="${sorted_renamed[$i]}"
            sorted_renamed[$i]="${sorted_renamed[$best_index]}"
            sorted_renamed[$best_index]="$tmp_count"

            tmp_count="${sorted_copied[$i]}"
            sorted_copied[$i]="${sorted_copied[$best_index]}"
            sorted_copied[$best_index]="$tmp_count"

            tmp_count="${sorted_untracked[$i]}"
            sorted_untracked[$i]="${sorted_untracked[$best_index]}"
            sorted_untracked[$best_index]="$tmp_count"
        fi
    done

    for bucket in "${sorted_names[@]}"; do
        ui_strwidth_into disp_w "$bucket"
        (( disp_w > max_label_width )) && max_label_width=$disp_w
    done
    (( max_label_width <= 18 )) || max_label_width=18

    box_w=$UI_WIDTH
    inner=$((box_w - 4))
    # Row layout inside box: " " + label + "  " + bar + "  " + "100%"(4) + "  " + " 12 files"(9) + " "
    bar_width=$((inner - max_label_width - 21))
    (( bar_width <= 46 )) || bar_width=46
    if (( bar_width < 8 )); then
        bar_width=8
        max_label_width=$((inner - bar_width - 21))
        (( max_label_width >= 4 )) || max_label_width=4
    fi

    if (( total == 1 )); then
        right_plain='1 file'
    else
        right_plain="${total} files"
    fi
    title_styled="${BOLD}${C_TEXT}Change distribution${RESET}"
    right_styled="${C_MUTED}${right_plain}${RESET}"

    ui_box_top_into line "$box_w" "$title_styled" 19 "$right_styled" "${#right_plain}"
    buf+="${line}${CLEAR_EOL}"$'\n'
    line_count=1

    for i in "${!sorted_names[@]}"; do
        bucket="${sorted_names[$i]}"
        count="${sorted_counts[$i]}"

        percent=$(( (count * 100 + total / 2) / total ))
        filled=$(( (count * bar_width + total / 2) / total ))
        (( filled > bar_width )) && filled=$bar_width
        empty=$((bar_width - filled))

        segment_counts=(
            "${sorted_added[$i]}"
            "${sorted_modified[$i]}"
            "${sorted_deleted[$i]}"
            "${sorted_renamed[$i]}"
            "${sorted_copied[$i]}"
            "${sorted_untracked[$i]}"
        )
        segment_widths=(0 0 0 0 0 0)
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
            label="${segment_labels[$j]}"
            ui_status_color_into color "$label"
            repeat_char_into seg_str "$ICON_BAR_FULL" "${segment_widths[$j]}"
            row_content+="${color}${seg_str}"
        done

        repeat_char_into empty_str "$ICON_BAR_EMPTY" "$empty"
        if (( count == 1 )); then
            unit='file '
        else
            unit='files'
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

    CHANGE_DISTRIBUTION_CACHE="$buf"
    CHANGE_DISTRIBUTION_LINE_COUNT=$line_count
    return 0
}

print_change_distribution() {
    if [[ -z "$CHANGE_DISTRIBUTION_CACHE" ]]; then
        build_change_distribution_cache || return 1
    fi
    printf '%s' "$CHANGE_DISTRIBUTION_CACHE"
}
