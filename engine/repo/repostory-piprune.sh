#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Slice pending package list into JSON matrix batch

set -euo pipefail

verapol_matrix_repository_slice() {
    
    local -a all_packs=()
    local max_count=""
    local beg_count=""
    local start_idx=0
    local total_len=0
    local json_data="["
    local added_num=0
    local cur_index=0
    local pkg_title=""
    local pkg_quote=""

    mapfile -t all_packs < <(
        printf '%s\n' "${PACKAG_LISTS:-}" \
            | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
            | grep -v '^$'
    )

    max_count="${MATRIX_RUNER:-5}"
    if [[ "$max_count" =~ ^[0-9]+$ ]] && (( max_count >= 1 )); then
        :
    else
        max_count=5
    fi

    beg_count="${BUILDS_FROMS:-1}"
    if [[ "$beg_count" =~ ^[0-9]+$ ]] && (( beg_count >= 1 )); then
        :
    else
        beg_count=1
    fi

    start_idx=$((beg_count - 1))
    total_len="${#all_packs[@]}"
    json_data="["
    added_num=0

    for (( cur_index = start_idx; cur_index < total_len && added_num < max_count; cur_index++ )); do
        pkg_title="${all_packs[$cur_index]}"
        pkg_quote="${pkg_title//\\/\\\\}"
        pkg_quote="${pkg_quote//\"/\\\"}"
        if (( added_num > 0 )); then
            json_data+=", "
        fi
        json_data+="\"${pkg_quote}\""
        added_num=$((added_num + 1))
    done
    json_data+="]"

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        {
            echo "matrix_items=${json_data}"
            echo "matrix_limit=${max_count}"
        } >> "$GITHUB_OUTPUT"
    fi

    return 0
}