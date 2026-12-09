#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Update Arch Linux repo databases (.db & .files) into GitHub Pages hooker/

set -euo pipefail

verapol_target_path="${VERAPOL_TARGET_PATH:-}"
verapol_refine_pack="${VERAPOL_REFINE_PACK:-}"

## REPODISTRO DATABASE
verapol_source_repolinux_baseed() {

    echo "database based"
    local target_path="$1"
    local refine_pack="$2"
    echo "database based | refine_pack count: $(printf '%s\n' "$refine_pack" | sed '/^[[:space:]]*$/d' | wc -l)"
}


verapol_source_repolinux_checks() {

    local -a candidates=()
    local distro_organ="${DISTRO_ORGAN:-}"
    local custom_organ="${CUSTOM_ORGAN:-}"
    local custom_repos="${CUSTOM_REPOS:-}"
    local owners_repos="${OWNERS_REPOS:-}"
    local github_token="${GITHUB_TOKEN:-}"
    local distro_files="$custom_repos/based.txt"
    local target_finds="${distro_files#/}"
    local search_paths=""
    local distro_packs=""
    local target_paths=""
    local distro_items=""
    

    # 1. distros_target + main_repository
    echo "--[Step 1] - Pool Condition 1"
    if [[ -n "$distro_organ" && -n "$custom_repos" ]]; then
        candidates+=("${distro_organ}/${custom_repos}")
    fi

    if [[ -n "$distro_organ" ]]; then
        candidates+=("${distro_organ}/${distro_organ}.github.io")
    fi

    if [[ -n "$distro_organ" ]]; then
        candidates+=("${distro_organ}/packers")
    fi

    # 2. custom_target + main_repository
    echo "--[Step 2] - Pool Condition 2"
    if [[ -n "$custom_organ" && -n "$custom_repos" ]]; then
        candidates+=("${custom_organ}/${custom_repos}")
    fi

    if [[ -n "$custom_organ" ]]; then
        candidates+=("${custom_organ}/${custom_organ}.github.io")
    fi

    if [[ -n "$custom_organ" ]]; then
        candidates+=("${custom_organ}/packers")
    fi


    # 3. current organization/user + main_repository
    echo "--[Step 3] - Pool Condition 3"
    if [[ -n "$owners_repos" && -n "$custom_repos" ]]; then
        candidates+=("${owners_repos}/${custom_repos}")
    fi

    if [[ -n "$owners_repos" ]]; then
        candidates+=("${owners_repos}/${owners_repos}.github.io")
    fi

    if [[ -n "$owners_repos" ]]; then
        candidates+=("${owners_repos}/packers")
    fi


    echo "--[Step 4] - Validation Pool Resource"
    for search_paths in "${candidates[@]}"; do

        echo "testing at : https://api.github.com/repos/${search_paths}/contents/${target_finds}"
        distro_packs=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            ${github_token:+-H "Authorization: Bearer ${github_token}"} \
            "https://api.github.com/repos/${search_paths}/contents/${target_finds}")

        if [[ "$distro_packs" -eq 200 ]]; then
            target_paths="$search_paths"
            echo "source found at : https://api.github.com/repos/${search_paths}/contents/${target_finds}"
            break
        fi
    done

    if [[ -z "$target_paths" ]]; then
        echo "--[Step 5] - Sent Error Notification"
        local fail_actor="${owners_repos:-${custom_organ:-${distro_organ:-unknown}}}"
        local fail_title="${fail_actor} SOURCE BUILD FAILED"
        local list_pools="${candidates[*]:-none}"
        local fail_body

        fail_body=$(printf '%s\n\nTarget file (%s) was not found in any candidate repository.\nChecked candidates: %s\nWorkflow: %s (#%s)' \
            "$fail_title" \
            "$distro_files" \
            "$list_pools" \
            "${GITHUB_WORKFLOW:-Update Repository Sources}" \
            "${GITHUB_RUN_NUMBER:-0}")

        echo "::error::${fail_title}: ${distro_files} not found in any candidate repository." >&2

        if declare -F send_telegram_nofitication >/dev/null 2>&1; then
            send_telegram_nofitication "$fail_body" || true
        fi

        return 1
    fi

    echo "--[Step 5] - Fetching Distro Package List"
    refine_items=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        ${github_token:+-H "Authorization: Bearer ${github_token}"} \
        "https://api.github.com/repos/${target_paths}/contents/${target_finds}")

    if [[ -z "${refine_items//[[:space:]]/}" ]]; then
        echo "::error::Target file (${distro_files}) in ${target_paths} is empty." >&2
        return 1
    fi


    echo "--[Step 6] - Distro Environment Registration"

    verapol_target_path="$target_paths"
    verapol_refine_pack="$refine_items"
    export verapol_target_path verapol_refine_pack

    echo "--[Step 6] - Refine Environment Validation"
    echo "Distro Dirs: $target_paths"
    echo "Distro Pack:"
    printf '%s\n' "$distro_items"


    verapol_source_repodistro_based $target_paths $refine_items
}



## ARCHLINUX DATABASE

verapol_source_archlinux_corest() {

    echo "database corest"
    
    local target_path="$1"
    local refine_pack="$2"

    echo "database corest | refine_pack count: $(printf '%s\n' "$refine_pack" | sed '/^[[:space:]]*$/d' | wc -l)"
}


verapol_source_archlinux_auxile() {

    echo "database axuile"
    local target_path="$1"
    local refine_pack="$2"

    echo "database auxile | refine_pack count: $(printf '%s\n' "$refine_pack" | sed '/^[[:space:]]*$/d' | wc -l)"
}


verapol_source_archlinux_checks() {

    local -a candidates=()
    local distro_organ="${DISTRO_ORGAN:-}"
    local custom_organ="${CUSTOM_ORGAN:-}"
    local custom_repos="${CUSTOM_REPOS:-}"
    local owners_repos="${OWNERS_REPOS:-}"
    local github_token="${GITHUB_TOKEN:-}"
    local distro_files="$custom_repos/refine.txt"
    local target_finds="${distro_files#/}"
    local search_paths=""
    local distro_packs=""
    local target_paths=""
    local distro_items=""
    

    # 1. distros_target + main_repository
    echo "--[Step 1] - Pool Condition 1"
    if [[ -n "$distro_organ" && -n "$custom_repos" ]]; then
        candidates+=("${distro_organ}/${custom_repos}")
    fi

    if [[ -n "$distro_organ" ]]; then
        candidates+=("${distro_organ}/${distro_organ}.github.io")
    fi

    if [[ -n "$distro_organ" ]]; then
        candidates+=("${distro_organ}/packers")
    fi

    # 2. custom_target + main_repository
    echo "--[Step 2] - Pool Condition 2"
    if [[ -n "$custom_organ" && -n "$custom_repos" ]]; then
        candidates+=("${custom_organ}/${custom_repos}")
    fi

    if [[ -n "$custom_organ" ]]; then
        candidates+=("${custom_organ}/${custom_organ}.github.io")
    fi

    if [[ -n "$custom_organ" ]]; then
        candidates+=("${custom_organ}/packers")
    fi


    # 3. current organization/user + main_repository
    echo "--[Step 3] - Pool Condition 3"
    if [[ -n "$owners_repos" && -n "$custom_repos" ]]; then
        candidates+=("${owners_repos}/${custom_repos}")
    fi

    if [[ -n "$owners_repos" ]]; then
        candidates+=("${owners_repos}/${owners_repos}.github.io")
    fi

    if [[ -n "$owners_repos" ]]; then
        candidates+=("${owners_repos}/packers")
    fi


    echo "--[Step 4] - Validation Pool Resource"
    for search_paths in "${candidates[@]}"; do

        echo "testing at : https://api.github.com/repos/${search_paths}/contents/${target_finds}"
        distro_packs=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            ${github_token:+-H "Authorization: Bearer ${github_token}"} \
            "https://api.github.com/repos/${search_paths}/contents/${target_finds}")

        if [[ "$distro_packs" -eq 200 ]]; then
            target_paths="$search_paths"
            echo "source found at : https://api.github.com/repos/${search_paths}/contents/${target_finds}"
            break
        fi
    done

    if [[ -z "$target_paths" ]]; then
        echo "--[Step 5] - Sent Error Notification"
        local fail_actor="${owners_repos:-${custom_organ:-${distro_organ:-unknown}}}"
        local fail_title="${fail_actor} SOURCE BUILD FAILED"
        local list_pools="${candidates[*]:-none}"
        local fail_body

        fail_body=$(printf '%s\n\nTarget file (%s) was not found in any candidate repository.\nChecked candidates: %s\nWorkflow: %s (#%s)' \
            "$fail_title" \
            "$distro_files" \
            "$list_pools" \
            "${GITHUB_WORKFLOW:-Update Repository Sources}" \
            "${GITHUB_RUN_NUMBER:-0}")

        echo "::error::${fail_title}: ${distro_files} not found in any candidate repository." >&2

        if declare -F send_telegram_nofitication >/dev/null 2>&1; then
            send_telegram_nofitication "$fail_body" || true
        fi

        return 1
    fi

    echo "--[Step 5] - Fetching Refine Package List"
    refine_items=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        ${github_token:+-H "Authorization: Bearer ${github_token}"} \
        "https://api.github.com/repos/${target_paths}/contents/${target_finds}")

    if [[ -z "${refine_items//[[:space:]]/}" ]]; then
        echo "::error::Target file (${distro_files}) in ${target_paths} is empty." >&2
        return 1
    fi


    echo "--[Step 6] - Refine Environment Registration"

    verapol_target_path="$target_paths"
    verapol_refine_pack="$refine_items"
    export verapol_target_path verapol_refine_pack

    echo "--[Step 6] - Refine Environment Validation"
    echo "Distro Dirs: $target_paths"
    echo "Distro Pack:"
    printf '%s\n' "$distro_items"


    verapol_source_archlinux_corest $target_paths $refine_items
    verapol_source_archlinux_auxile $target_paths $refine_items
}