#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Target Package repository existence at target host

set -euo pipefail

_verapol_clean_line_data_run() {

    local raw_line_txt="${1:-}"

    printf '%s\n' "$raw_line_txt" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | (grep -v '^$' || true)
}

_verapol_build_repo_path_run() {

    local CUSTOM_REPOS="${CUSTOM_REPOS:-source}"
    local repo_dir_val="${CUSTOM_REPOS:-source}"
    repo_dir_val="${repo_dir_val#/}"
    repo_dir_val="${repo_dir_val%/}"

    printf '%s' "${repo_dir_val:-source}"
}

_verapol_fetch_file_data_run() {

    local file_rel_pth="$1"
    local TARGET_ORGAN="${TARGET_ORGAN:-}"
    local GITHUB_TOKEN="${GITHUB_TOKEN:-}"
    local organ_name_v="${TARGET_ORGAN:-}"
    local auth_tok_val="${GITHUB_TOKEN:-}"
    local cand_repo_nm=""
    local http_code_st=""
    local body_payload=""
    local base_file_nm=""
    local -a cand_list_ar=()
    local -a auth_head_ar=()

    base_file_nm="${file_rel_pth##*/}"

    if [[ -f "$file_rel_pth" ]]; then
        cat "$file_rel_pth"
        return 0
    fi

    if [[ -f "$base_file_nm" ]]; then
        cat "$base_file_nm"
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        echo "::warning::curl not found while fetching ${file_rel_pth}" >&2
        return 1
    fi

    if [[ -n "$auth_tok_val" ]]; then
        auth_head_ar=(-H "Authorization: Bearer ${auth_tok_val}")
    fi

    if [[ -n "$organ_name_v" ]]; then
        cand_list_ar=(
            "${organ_name_v}/$(_verapol_build_repo_path_run)"
            "${organ_name_v}/${organ_name_v}.github.io"
            "${organ_name_v}/packers"
        )
    fi

    for cand_repo_nm in "${cand_list_ar[@]}"; do
        http_code_st=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            "${auth_head_ar[@]}" \
            "https://api.github.com/repos/${cand_repo_nm}/contents/${file_rel_pth}" || true)
        if [[ "$http_code_st" == "200" ]]; then
            body_payload=$(curl -fsSL \
                -H "Accept: application/vnd.github.raw+json" \
                "${auth_head_ar[@]}" \
                "https://api.github.com/repos/${cand_repo_nm}/contents/${file_rel_pth}" || true)
            printf '%s\n' "$body_payload"
            return 0
        fi
    done

    return 1
}

_verapol_write_out_line_data() {

    local out_key_name="$1"
    local out_val_data="${2:-}"
    out_val_data="${out_val_data//$'\r'/}"

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        printf '%s=%s\n' "$out_key_name" "$out_val_data" >> "$GITHUB_OUTPUT"
    fi
}

verapol_source_repo_prep_run() {

    local GITHUB_TOKEN="${GITHUB_TOKEN:-}"
    local TARGET_ORGAN="${TARGET_ORGAN:-radova-packs}"
    local POSTUR_REPOS="${POSTUR_REPOS:-https://github.com/rozard-labs/posture}"
    local CUSTOM_EMAIL="${CUSTOM_EMAIL:-null@yuros.org}"
    local CUSTOM_USERS="${CUSTOM_USERS:-almuhdilkarim}"
    local README_PATHS="${README_PATHS:-README.md}"
    local ARCHIE_MODEL="${ARCHIE_MODEL:-x86_64}"
    local RELASE_FORCE="${RELASE_FORCE:-false}"
    local PACKAG_GROUP="${PACKAG_GROUP:-based}"
    local MATRIX_RUNER="${MATRIX_RUNER:-5}"
    local CUSTOM_REPOS="${CUSTOM_REPOS:-source}"
    local LIMITS_TESTS="${LIMITS_TESTS:-20}"
    local BUILDS_FROMS="${BUILDS_FROMS:-1}"
    local RELEAS_MODEL="${RELEAS_MODEL:-production}"
    local COOLER_TIMER="${COOLER_TIMER:-2}"
    local TELE_BOTKEYS="${TELE_BOTKEYS:-}"
    local TELE_BOTCHAT="${TELE_BOTCHAT:-}"
    local TELE_BOTPOOL="${TELE_BOTPOOL:-}"
    local STATE_FOLDER="${STATE_FOLDER:-/tmp/verapol-repobulker}"
    local BASED_TARGET="${BASED_TARGET:-${STATE_FOLDER}/based.list}"
    local POOLS_TARGET="${POOLS_TARGET:-${STATE_FOLDER}/pooler.list}"
    local BASED_MARKED="${BASED_MARKED:-${STATE_FOLDER}/based.done}"
    local POOLS_MARKED="${POOLS_MARKED:-${STATE_FOLDER}/pooler.done}"

    mkdir -p "$STATE_FOLDER"

    export GITHUB_TOKEN TARGET_ORGAN POSTUR_REPOS CUSTOM_EMAIL CUSTOM_USERS \
           README_PATHS ARCHIE_MODEL RELASE_FORCE PACKAG_GROUP MATRIX_RUNER \
           CUSTOM_REPOS LIMITS_TESTS BUILDS_FROMS RELEAS_MODEL COOLER_TIMER \
           TELE_BOTKEYS TELE_BOTCHAT TELE_BOTPOOL STATE_FOLDER BASED_TARGET \
           POOLS_TARGET BASED_MARKED POOLS_MARKED
}

verapol_source_repo_skip_run() {
    local STATE_FOLDER="${STATE_FOLDER:-/tmp/verapol-repobulker}"
    local LIMITS_TESTS="${LIMITS_TESTS:-0}"
    local BUILDS_FROMS="${BUILDS_FROMS:-1}"
    local MATRIX_RUNER="${MATRIX_RUNER:-5}"
    local limits_num_v="${LIMITS_TESTS:-0}"
    local froms_nums_v="${BUILDS_FROMS:-1}"
    local runers_num_v="${MATRIX_RUNER:-5}"
    local checks_num_v="${1:-$froms_nums_v}"

    mkdir -p "$STATE_FOLDER"

    if [[ ! "$limits_num_v" =~ ^[0-9]+$ ]]; then
        limits_num_v=0
    fi
    if [[ ! "$checks_num_v" =~ ^[0-9]+$ ]]; then
        checks_num_v=0
    fi
    if [[ ! "$runers_num_v" =~ ^[0-9]+$ || "$runers_num_v" -lt 1 ]]; then
        runers_num_v=5
    fi

    if [[ "$limits_num_v" -eq 0 ]]; then
        _verapol_write_out_line_data "skip_build" "false"
        return 0
    fi

    # For BUILDS_FROMS=1, MATRIX_RUNER=5, LIMITS_TESTS=20:
    # iter 1: 1, iter 2: 6, iter 3: 11, iter 4: 16, iter 5: 21, iter 6: 26 (> 20 -> stop at iter 6)
    if [[ "$checks_num_v" -gt "$limits_num_v" ]]; then
        _verapol_write_out_line_data "skip_build" "true"
        _verapol_write_out_line_data "pack_build" "ready"
        _verapol_write_out_line_data "repo_build" "ready"
        _verapol_write_out_line_data "repo_count" "0"
        return 0
    fi

    _verapol_write_out_line_data "skip_build" "false"
}

verapol_source_repo_pack_run() {
    
    local STATE_FOLDER="${STATE_FOLDER:-/tmp/verapol-repobulker}"
    local BASED_TARGET="${BASED_TARGET:-${STATE_FOLDER}/based.list}"
    local BASED_MARKED="${BASED_MARKED:-${STATE_FOLDER}/based.done}"
    local CUSTOM_REPOS="${CUSTOM_REPOS:-source}"
    local repo_dir_val=""
    local file_rel_pth=""
    local body_payload=""
    local clean_list_v=""
    local item_total_n=0
    local csv_line_str="file:${BASED_TARGET}"

    mkdir -p "$STATE_FOLDER"

    if [[ -f "$BASED_MARKED" && -f "$BASED_TARGET" ]]; then

        clean_list_v=$(cat "$BASED_TARGET")
    else

        repo_dir_val="$(_verapol_build_repo_path_run)"
        file_rel_pth="${repo_dir_val}/based.txt"
        body_payload=$(_verapol_fetch_file_data_run "$file_rel_pth" || true)
        clean_list_v=$(_verapol_clean_line_data_run "$body_payload")

        if [[ -n "$clean_list_v" ]]; then
            printf '%s\n' "$clean_list_v" > "$BASED_TARGET"
            : > "$BASED_MARKED"
        fi
    fi

    if [[ -n "$clean_list_v" ]]; then
        item_total_n=$(printf '%s\n' "$clean_list_v" | wc -l)
    fi

    _verapol_write_out_line_data "pack_build" "$csv_line_str"
    printf '%s\n' "$item_total_n"
}

verapol_source_repo_pool_run() {

    local STATE_FOLDER="${STATE_FOLDER:-/tmp/verapol-repobulker}"
    local POOLS_TARGET="${POOLS_TARGET:-${STATE_FOLDER}/pooler.list}"
    local POOLS_MARKED="${POOLS_MARKED:-${STATE_FOLDER}/pooler.done}"
    local CUSTOM_REPOS="${CUSTOM_REPOS:-source}"
    local repo_dir_val=""
    local file_rel_pth=""
    local body_payload=""
    local clean_list_v=""
    local item_total_n=0
    local csv_line_str="file:${POOLS_TARGET}"

    mkdir -p "$STATE_FOLDER"

    if [[ -f "$POOLS_MARKED" && -f "$POOLS_TARGET" ]]; then
        clean_list_v=$(cat "$POOLS_TARGET")
    else
        repo_dir_val="$(_verapol_build_repo_path_run)"
        file_rel_pth="${repo_dir_val}/pooler.txt"
        body_payload=$(_verapol_fetch_file_data_run "$file_rel_pth" || true)
        clean_list_v=$(_verapol_clean_line_data_run "$body_payload")
        if [[ -n "$clean_list_v" ]]; then
            printf '%s\n' "$clean_list_v" > "$POOLS_TARGET"
            : > "$POOLS_MARKED"
        fi
    fi

    if [[ -n "$clean_list_v" ]]; then
        item_total_n=$(printf '%s\n' "$clean_list_v" | wc -l)
    fi

    _verapol_write_out_line_data "repo_build" "$csv_line_str"
    _verapol_write_out_line_data "repo_count" "$item_total_n"
    printf '%s\n' "$item_total_n"
}


verapol_source_repository_init() {
    local BUILDS_FROMS="${BUILDS_FROMS:-1}"
    local LIMITS_TESTS="${LIMITS_TESTS:-0}"
    local checks_num_v="${1:-$BUILDS_FROMS}"
    local limits_num_v="${LIMITS_TESTS:-0}"

    verapol_source_repo_prep_run
    verapol_source_repo_skip_run "$checks_num_v"

    if [[ "$limits_num_v" =~ ^[0-9]+$ && "$limits_num_v" -gt 0 && "$checks_num_v" -gt "$limits_num_v" ]]; then
        return 0
    fi

    verapol_source_repo_pack_run >/dev/null
    verapol_source_repo_pool_run >/dev/null
}