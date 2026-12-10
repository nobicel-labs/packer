#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Slice package list into matrix chunks

set -euo pipefail


verapol_matrix_repository_slice() {

    local raw_packs="${PACKAG_LISTS:-}"
    local slice_size="${MATRIX_RUNER:-5}"
    local start_from="${BUILDS_FROMS:-1}"
    local norm_packs=""
    local total_item=0
    local start_idx=0
    local end_idx=0
    local item_name=""
    local json_items="[]"
    local max_limit=1
    local skip_flag="false"
    local -a pkg_array=()
    local -a slice_array=()

    if [[ ! "$slice_size" =~ ^[0-9]+$ || "$slice_size" -le 0 ]]; then
        slice_size=5
    fi

    if [[ ! "$start_from" =~ ^[0-9]+$ || "$start_from" -le 0 ]]; then
        start_from=1
    fi

    norm_packs=$(
        printf '%s\n' "$raw_packs" \
            | tr -d '\r' \
            | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d' \
            | LC_ALL=C sort -u
    )

    if [[ -n "$norm_packs" ]]; then
        mapfile -t pkg_array <<< "$norm_packs"
    fi

    total_item="${#pkg_array[@]}"
    start_idx=$(( start_from - 1 ))

    if [[ "$total_item" -eq 0 || "$start_idx" -ge "$total_item" ]]; then
        skip_flag="true"
        json_items="[]"
        max_limit=1
    else
        skip_flag="false"
        end_idx=$(( start_idx + slice_size ))
        if [[ "$end_idx" -gt "$total_item" ]]; then
            end_idx="$total_item"
        fi

        slice_array=("${pkg_array[@]:start_idx:end_idx-start_idx}")
        max_limit="${#slice_array[@]}"
        [[ "$max_limit" -gt 0 ]] || max_limit=1

        json_items="["
        local first_item=1
        for item_name in "${slice_array[@]}"; do
            item_name="${item_name//\\/\\\\}"
            item_name="${item_name//\"/\\\"}"
            if [[ "$first_item" -eq 1 ]]; then
                json_items="${json_items}\"${item_name}\""
                first_item=0
            else
                json_items="${json_items},\"${item_name}\""
            fi
        done
        json_items="${json_items}]"
    fi

    echo "--[Matrix Slice] - Total: ${total_item}, From: ${start_from}, Size: ${slice_size}, Active: ${max_limit}"

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        {
            echo "skip_build=${skip_flag}"
            echo "matrix_items=${json_items}"
            echo "matrix_limit=${max_limit}"
        } >> "$GITHUB_OUTPUT"
    fi

    return 0
}