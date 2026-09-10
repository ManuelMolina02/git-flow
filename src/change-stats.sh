# [MODULE TARGET: src/change-stats.sh]
# Read-only change distribution summary for the initial branch workflow screen.

# ---------- Change distribution ----------
repeat_char() {
    local char="$1"
    local count="$2"
    local output=''
    local i

    for ((i = 0; i < count; i++)); do
        output+="$char"
    done

    printf '%s' "$output"
}

print_change_distribution() {
    local path label color segment_width remainder_key
    local -a distribution_files=() distribution_statuses=() distribution_originals=()
    local bucket found total=0
    local max_label_width=4
    local bar_width=20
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
    local i j best_index tmp_name tmp_count

    read_changes distribution_files distribution_statuses distribution_originals || return 1
    for i in "${!distribution_files[@]}"; do
        path="${distribution_files[$i]}"
        label=$(status_label "${distribution_statuses[$i]}")

        # Only the first directory below the project root matters.
        #
        # app/page.tsx                   -> app
        # components/ui/button.tsx      -> components
        # lib/utils/date.ts             -> lib
        # package.json                  -> root
        if [[ "$path" == */* ]]; then
            bucket="${path%%/*}"
        else
            bucket='root'
        fi

        found=-1

        for i in "${!bucket_names[@]}"; do
            if [[ "${bucket_names[$i]}" == "$bucket" ]]; then
                found=$i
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

    (( total == 0 )) && return 0

    # Work on copies so collection and presentation remain independent.
    sorted_names=("${bucket_names[@]}")
    sorted_counts=("${bucket_counts[@]}")
    sorted_added=("${bucket_added[@]}")
    sorted_modified=("${bucket_modified[@]}")
    sorted_deleted=("${bucket_deleted[@]}")
    sorted_renamed=("${bucket_renamed[@]}")
    sorted_copied=("${bucket_copied[@]}")
    sorted_untracked=("${bucket_untracked[@]}")

    # Highest concentration first.
    # Equal counts are sorted alphabetically.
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

    # Dynamic alignment based on the longest root directory name.
    for bucket in "${sorted_names[@]}"; do
        if (( ${#bucket} > max_label_width )); then
            max_label_width=${#bucket}
        fi
    done

    printf '%bChange distribution%b\n\n' \
    "$BOLD" \
    "$RESET"

    for i in "${!sorted_names[@]}"; do
        bucket="${sorted_names[$i]}"
        count="${sorted_counts[$i]}"

        # Rounded percentage.
        percent=$(( (count * 100 + total / 2) / total ))

        # Same proportion mapped to a 20-character bar.
        filled=$(( (count * bar_width + total / 2) / total ))

        (( filled > bar_width )) &&
        filled=$bar_width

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

        printf '  %-*s  %b' \
        "$max_label_width" \
        "$bucket" \
        "$RESET"

        for j in "${!segment_widths[@]}"; do
            (( segment_widths[j] > 0 )) || continue
            label="${segment_labels[$j]}"
            color=$(status_color "$label")
            printf '%b' "$color"
            repeat_char '█' "${segment_widths[$j]}"
        done

        printf '%b' "$RESET"
        printf '%b' "$DIM"

        repeat_char '░' "$empty"

        printf '%b  %3d%%  %2d file(s)\n' \
        "$RESET" \
        "$percent" \
        "$count"
    done
    echo
}
