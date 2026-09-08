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
    local record status path original=''
    local status_fd status_pid read_failed=0
    local bucket found total=0
    local max_label_width=4
    local bar_width=20
    local count percent filled empty
    local -a bucket_names=()
    local -a bucket_counts=()
    local -a sorted_names=()
    local -a sorted_counts=()
    local i j best_index tmp_name tmp_count

    exec {status_fd}< <(git status --porcelain=v1 -z --untracked-files=all) || return 1
    status_pid=$!
    while IFS= read -r -d '' record; do
        [[ -z "$record" ]] && continue

        status="${record:0:2}"
        path="${record:3}"
        original=''

        # Rename/copy entries contain a second NUL-separated path.
        # We consume it so the git-status stream remains correctly aligned.
        if [[ "$status" == *R* || "$status" == *C* ]]; then
            IFS= read -r -d '' original || read_failed=1
        fi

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
        fi

        ((total++))
    done <&"$status_fd"
    exec {status_fd}<&-
    if ! wait "$status_pid" || (( read_failed )) || [[ -n "$record" ]]; then
        print_error 'Could not read change distribution.'
        return 1
    fi

    (( total == 0 )) && return 0

    # Work on copies so collection and presentation remain independent.
    sorted_names=("${bucket_names[@]}")
    sorted_counts=("${bucket_counts[@]}")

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

    printf '  %-*s  %b' \
        "$max_label_width" \
        "$bucket" \
        "$CYAN"

    repeat_char '█' "$filled"

    printf '%b' "$RESET"
    printf '%b' "$DIM"

    repeat_char '░' "$empty"

    printf '%b  %3d%%  %2d file(s)\n' \
        "$RESET" \
        "$percent" \
        "$count"
done
    echo

    printf '  %bTotal%b  %d changed file(s)\n' \
        "$DIM" \
        "$RESET" \
        "$total"
}
