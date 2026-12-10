#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Matrix slice builder for repository pooler list and based compile list

set -euo pipefail

_verapol_registers_github_vars() {
    local out_key_name="$1"
    local out_val_data="${2:-}"
    out_val_data="${out_val_data//$'\r'/}"
    out_val_data="${out_val_data//$'\n'/}"

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        printf '%s=%s\n' "$out_key_name" "$out_val_data" >> "$GITHUB_OUTPUT"
    fi
}

_verapol_clean_repository_name() {
    local raw_name_txt="${1:-}"
    local str_len_num1="${#raw_name_txt}"
    local char_pos_idx=0
    local cur_char_val=""
    local emit_tok_str=""

    if [[ "$str_len_num1" -eq 0 ]]; then
        printf '%s' ""
        return 0
    fi

    for (( char_pos_idx = 0; char_pos_idx < str_len_num1; char_pos_idx++ )); do
        cur_char_val="${raw_name_txt:char_pos_idx:1}"
        if [[ "$cur_char_val" == "." ]]; then
            if [[ "$char_pos_idx" -gt 0 && "$char_pos_idx" -lt $((str_len_num1 - 1)) ]]; then
                emit_tok_str+="-"
            fi
        elif [[ "$cur_char_val" == "+" ]]; then
            if [[ "$char_pos_idx" -eq 0 ]]; then
                emit_tok_str+="plus-"
            elif [[ "$char_pos_idx" -eq $((str_len_num1 - 1)) ]]; then
                emit_tok_str+="-plus"
            else
                emit_tok_str+="-plus-"
            fi
        else
            emit_tok_str+="$cur_char_val"
        fi
    done

    printf '%s' "$emit_tok_str"
}

_verapol_read_sliced_items() {
    local file_path_val="$1"
    local start_idx_val="$2"
    local end_idx_val="$3"
    local out_array_name="$4"
    local line_pos_num=0
    local cur_line_txt=""
    local part_item_nm=""
    local -n target_arr_ref="$out_array_name"

    target_arr_ref=()

    if [[ "$end_idx_val" -lt "$start_idx_val" || ! -f "$file_path_val" ]]; then
        return 0
    fi

    while IFS= read -r cur_line_txt || [[ -n "$cur_line_txt" ]]; do
        line_pos_num=$((line_pos_num + 1))

        if [[ "$line_pos_num" -lt "$start_idx_val" ]]; then
            continue
        fi

        if [[ "$line_pos_num" -gt "$end_idx_val" ]]; then
            break
        fi

        part_item_nm="${cur_line_txt#"${cur_line_txt%%[![:space:]]*}"}"
        part_item_nm="${part_item_nm%"${part_item_nm##*[![:space:]]}"}"
        part_item_nm="$(_verapol_clean_repository_name "$part_item_nm")"

        if [[ -n "$part_item_nm" ]]; then
            target_arr_ref+=("$part_item_nm")
        fi
    done < "$file_path_val"
}

_verapol_encode_json_array() {
    local array_name_ref="$1"
    local -n src_arr_ref="$array_name_ref"
    local idx_pos_num=0
    local esc_item_str=""
    local json_out_str="["

    for (( idx_pos_num = 0; idx_pos_num < ${#src_arr_ref[@]}; idx_pos_num++ )); do
        esc_item_str="${src_arr_ref[$idx_pos_num]//\"/\\\"}"
        if [[ "$idx_pos_num" -gt 0 ]]; then
            json_out_str+=","
        fi
        json_out_str+="\"${esc_item_str}\""
    done

    json_out_str+="]"
    printf '%s' "$json_out_str"
}

verapol_matrix_repo_slice_proc() {
    local STATE_FOLDER="${STATE_FOLDER:-/tmp/verapol-repobulker}"
    local POOLS_TARGET="${POOLS_TARGET:-${STATE_FOLDER}/pooler.list}"
    local BASED_TARGET="${BASED_TARGET:-${STATE_FOLDER}/based.list}"
    local BUILDS_FROMS="${BUILDS_FROMS:-1}"
    local MATRIX_RUNER="${MATRIX_RUNER:-5}"
    local LIMITS_TESTS="${LIMITS_TESTS:-0}"
    local src_file_pth="${POOLS_TARGET}"
    local comp_file_p1="${BASED_TARGET}"
    local start_idx_nv="${BUILDS_FROMS:-1}"
    local max_runs_nv1="${MATRIX_RUNER:-5}"
    local max_limit_nv="${LIMITS_TESTS:-0}"
    local slice_end_nv=0
    local item_idx_num=0
    local base_scan_idx=0
    local base_found_f=0
    local part_item_nm=""
    local json_list_v1=""
    local json_comp_v1=""
    local -a slice_arr_ls=()
    local -a base_arr_ls1=()
    local -a comp_arr_ls1=()

    if [[ ! "$start_idx_nv" =~ ^[0-9]+$ || "$start_idx_nv" -lt 1 ]]; then
        start_idx_nv=1
    fi

    if [[ ! "$max_runs_nv1" =~ ^[0-9]+$ || "$max_runs_nv1" -lt 1 ]]; then
        max_runs_nv1=1
    fi

    slice_end_nv=$((start_idx_nv + max_runs_nv1 - 1))

    if [[ "$max_limit_nv" =~ ^[0-9]+$ && "$max_limit_nv" -gt 0 ]]; then
        if [[ "$slice_end_nv" -gt "$max_limit_nv" ]]; then
            slice_end_nv="$max_limit_nv"
        fi
        if [[ "$start_idx_nv" -le "$max_limit_nv" && "$slice_end_nv" -lt "$start_idx_nv" ]]; then
            slice_end_nv="$start_idx_nv"
        fi
    fi

    _verapol_read_sliced_items "$src_file_pth" "$start_idx_nv" "$slice_end_nv" "slice_arr_ls"
    _verapol_read_sliced_items "$comp_file_p1" "$start_idx_nv" "$slice_end_nv" "base_arr_ls1"

    for (( item_idx_num = 0; item_idx_num < ${#slice_arr_ls[@]}; item_idx_num++ )); do
        part_item_nm="${slice_arr_ls[$item_idx_num]}"
        base_found_f=0

        for (( base_scan_idx = 0; base_scan_idx < ${#base_arr_ls1[@]}; base_scan_idx++ )); do
            if [[ "$part_item_nm" == "${base_arr_ls1[$base_scan_idx]}" ]]; then
                base_found_f=1
                break
            fi
        done

        if [[ -n "$part_item_nm" && "$base_found_f" -eq 1 ]]; then
            comp_arr_ls1+=("$part_item_nm")
        fi
    done

    json_list_v1="$(_verapol_encode_json_array "slice_arr_ls")"
    json_comp_v1="$(_verapol_encode_json_array "comp_arr_ls1")"

    _verapol_registers_github_vars "repo_lists" "$json_list_v1"
    _verapol_registers_github_vars "pack_lists" "$json_comp_v1"
    _verapol_registers_github_vars "runs_limit" "$max_runs_nv1"
    printf '%s\n' "$json_list_v1"
}

verapol_matrix_repository_init() {
    verapol_matrix_repo_slice_proc >/dev/null
}
