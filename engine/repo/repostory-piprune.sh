set -euo pipefail

function verapol_matrix_repository_slice() {
    mapfile -t all_packs < <(printf '%s\n' "${PACKAG_LISTS:-}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -v '^$')

    max_runn="${MATRIX_RUNER:-5}"
    [[ "$max_runn" =~ ^[0-9]+$ ]] && (( max_runn >= 1 )) || max_runn=5

    start_at="${BUILDS_FROMS:-1}"
    [[ "$start_at" =~ ^[0-9]+$ ]] && (( start_at >= 1 )) || start_at=1

    start_idx=$((start_at - 1))
    total_len="${#all_packs[@]}"
    json_arr="["
    added_cnt=0

    for (( idx = start_idx; idx < total_len && added_cnt < max_runn; idx++ )); do
    pkg_name="${all_packs[$idx]}"
    pkg_esc="${pkg_name//\\/\\\\}"
    pkg_esc="${pkg_esc//\"/\\\"}"
    if (( added_cnt > 0 )); then
        json_arr+=", "
    fi
    json_arr+="\"${pkg_esc}\""
    added_cnt=$((added_cnt + 1))
    done
    json_arr+="]"

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
        echo "matrix_items=${json_arr}"
        echo "matrix_limit=${max_runn}"
    } >> "$GITHUB_OUTPUT"
    fi
}