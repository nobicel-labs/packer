#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Matrix slice builder for repository packages

set -euo pipefail

_verapol_emit_matrix_out_data() {
    local out_key_name="$1"
    local out_val_data="$2"
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        printf '%s=%s\n' "$out_key_name" "$out_val_data" >> "$GITHUB_OUTPUT"
    fi
}

verapol_matrix_repo_slice_run() {
    local PACKAG_LISTS="${PACKAG_LISTS:-}"
    local BUILDS_FROMS="${BUILDS_FROMS:-1}"
    local MATRIX_RUNER="${MATRIX_RUNER:-5}"
    local raw_csv_data="${PACKAG_LISTS:-}"
    local start_idx_nv="${BUILDS_FROMS:-1}"
    local max_runs_nv1="${MATRIX_RUNER:-5}"
    local arr_total_nv=0
    local slice_end_nv=0
    local item_idx_num=0
    local part_item_nm=""
    local json_list_v1="["
    local -a items_arr_ls=()
    local -a slice_arr_ls=()

    if [[ ! "$start_idx_nv" =~ ^[0-9]+$ || "$start_idx_nv" -lt 1 ]]; then
        start_idx_nv=1
    fi
    if [[ ! "$max_runs_nv1" =~ ^[0-9]+$ || "$max_runs_nv1" -lt 1 ]]; then
        max_runs_nv1=1
    fi

    if [[ -n "$raw_csv_data" ]]; then
        IFS=',' read -r -a items_arr_ls <<< "$raw_csv_data"
    fi

    arr_total_nv="${#items_arr_ls[@]}"
    slice_end_nv=$((start_idx_nv + max_runs_nv1 - 1))
    if [[ "$slice_end_nv" -gt "$arr_total_nv" ]]; then
        slice_end_nv="$arr_total_nv"
    fi

    for (( item_idx_num = start_idx_nv; item_idx_num <= slice_end_nv; item_idx_num++ )); do
        part_item_nm="${items_arr_ls[$((item_idx_num - 1))]}"
        part_item_nm="${part_item_nm#"${part_item_nm%%[![:space:]]*}"}"
        part_item_nm="${part_item_nm%"${part_item_nm##*[![:space:]]}"}"
        if [[ -n "$part_item_nm" ]]; then
            slice_arr_ls+=("$part_item_nm")
        fi
    done

    for (( item_idx_num = 0; item_idx_num < ${#slice_arr_ls[@]}; item_idx_num++ )); do
        part_item_nm="${slice_arr_ls[$item_idx_num]//\"/\\\"}"
        if [[ "$item_idx_num" -gt 0 ]]; then
            json_list_v1+=","
        fi
        json_list_v1+="\"${part_item_nm}\""
    done
    json_list_v1+="]"

    _verapol_emit_matrix_out_data "matrix_items" "$json_list_v1"
    _verapol_emit_matrix_out_data "matrix_limit" "$max_runs_nv1"
    printf '%s\n' "$json_list_v1"
}