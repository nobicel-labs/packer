#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Matrix slice builder for repository pooler list and based compile list

set -euo pipefail

_verapol_registers_github_vars() {
    local out_key_name="$1"
    local out_val_data="${2:-}"
    out_val_data="${out_val_data//$'
'/}"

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
    local line_pos_num=0
    local item_idx_num=0
    local cur_line_txt=""
    local part_item_nm=""
    local base_item_nm=""
    local json_list_v1="["
    local json_comp_v1="["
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

        if [[ "$start_idx_nv" -gt "$max_limit_nv" ]]; then
            slice_end_nv=0
        elif [[ "$slice_end_nv" -gt "$max_limit_nv" ]]; then
            slice_end_nv="$max_limit_nv"
        fi
    fi

    if [[ "$slice_end_nv" -ge "$start_idx_nv" && -f "$src_file_pth" ]]; then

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
            part_item_nm="$(_verapol_clean_repository_name "$part_item_nm")"
            if [[ -n "$part_item_nm" ]]; then
                slice_arr_ls+=("$part_item_nm")
            fi
        done < "$src_file_pth"
    fi


    if [[ "$slice_end_nv" -ge "$start_idx_nv" && -f "$comp_file_p1" ]]; then

        line_pos_num=0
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
            part_item_nm="$(_verapol_clean_repository_name "$part_item_nm")"

            if [[ -n "$part_item_nm" ]]; then
                base_arr_ls1+=("$part_item_nm")
            fi

        done < "$comp_file_p1"
    fi

    for (( item_idx_num = 0; item_idx_num < ${#slice_arr_ls[@]}; item_idx_num++ )); do

        part_item_nm="${slice_arr_ls[$item_idx_num]}"
        base_item_nm="${base_arr_ls1[$item_idx_num]:-}"

        if [[ -n "$part_item_nm" && "$part_item_nm" == "$base_item_nm" ]]; then
            comp_arr_ls1+=("$part_item_nm")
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

    for (( item_idx_num = 0; item_idx_num < ${#comp_arr_ls1[@]}; item_idx_num++ )); do

        part_item_nm="${comp_arr_ls1[$item_idx_num]//\"/\\\"}"

        if [[ "$item_idx_num" -gt 0 ]]; then
            json_comp_v1+=","
        fi
        json_comp_v1+="\"${part_item_nm}\""
    done
    
    json_comp_v1+="]"

    _verapol_registers_github_vars "repo_lists" "$json_list_v1"
    _verapol_registers_github_vars "pack_lists" "$json_comp_v1"
    _verapol_registers_github_vars "runs_limit" "$max_runs_nv1"
    printf '%s\n' "$json_list_v1"
}

verapol_matrix_repository_init() {
    verapol_matrix_repo_slice_proc >/dev/null
}
