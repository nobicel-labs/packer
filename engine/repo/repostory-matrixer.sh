#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Matrix slice builder for repository packages

set -euo pipefail

_verapol_emit_matrix_out_data_() {
    local out_key_name="$1"
    local out_val_data="${2:-}"
    out_val_data="${out_val_data//$'\r'/}"
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        printf '%s=%s\n' "$out_key_name" "$out_val_data" >> "$GITHUB_OUTPUT"
    fi
}

verapol_matrix_repo_slice_run1() {
    local STATE_FOLDER="${STATE_FOLDER:-/tmp/verapol-repobulker}"
    local BASED_TARGET="${BASED_TARGET:-${STATE_FOLDER}/based.list}"
    local BUILDS_FROMS="${BUILDS_FROMS:-1}"
    local MATRIX_RUNER="${MATRIX_RUNER:-5}"
    local src_file_pth="${BASED_TARGET:-/tmp/verapol-repobulker/based.list}"
    local start_idx_nv="${BUILDS_FROMS:-1}"
    local max_runs_nv1="${MATRIX_RUNER:-5}"
    local slice_end_nv=0
    local line_pos_num=0
    local item_idx_num=0
    local cur_line_txt=""
    local part_item_nm=""
    local json_list_v1="["
    local -a slice_arr_ls=()

    if [[ ! "$start_idx_nv" =~ ^[0-9]+$ || "$start_idx_nv" -lt 1 ]]; then
        start_idx_nv=1
    fi
    if [[ ! "$max_runs_nv1" =~ ^[0-9]+$ || "$max_runs_nv1" -lt 1 ]]; then
        max_runs_nv1=1
    fi

    slice_end_nv=$((start_idx_nv + max_runs_nv1 - 1))

    if [[ -f "$src_file_pth" ]]; then
        while IFS= read -r cur_line_txt || [[ -n "$cur_line_txt" ]]; do
            line_pos_num=$((line_pos_num + 1))
            if [[ "$line_pos_num" -lt "$start_idx_nv" ]]; then
                continue
            fi
            if [[ "$line_pos_num" -gt "$slice_end_nv" ]]; then
                break
            fi
            part_item_nm="${cur_line_txt#"${cur_line_txt%%[![:space:]]*}"}"
            part_item_nm="${part_item_nm%"${part_item_nm##*[![:space:]]}"}"
            if [[ -n "$part_item_nm" ]]; then
                slice_arr_ls+=("$part_item_nm")
            fi
        done < "$src_file_pth"
    fi

    for (( item_idx_num = 0; item_idx_num < ${#slice_arr_ls[@]}; item_idx_num++ )); do
        part_item_nm="${slice_arr_ls[$item_idx_num]//\"/\\\"}"
        if [[ "$item_idx_num" -gt 0 ]]; then
            json_list_v1+=","
        fi
        json_list_v1+="\"${part_item_nm}\""
    done
    json_list_v1+="]"

    _verapol_emit_matrix_out_data_ "matrix_items" "$json_list_v1"
    _verapol_emit_matrix_out_data_ "matrix_limit" "$max_runs_nv1"
    printf '%s\n' "$json_list_v1"
}

verapol_matrix_repo_build_run1() {
    verapol_matrix_repo_slice_run1 >/dev/null
}