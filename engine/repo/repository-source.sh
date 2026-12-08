#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Update Archlinux Repository Package List Outside of Distro Package

set -euo pipefail


verapol_source_repository_check() {

    local -a candidates=()
    local distro_organ="${DISTRO_ORGAN:-}"
    local custom_organ="${CUSTOM_ORGAN:-}"
    local custom_repos="${CUSTOM_REPOS:-}"
    local owners_repos="${OWNERS_REPOS:-}"
    local github_token="${GITHUB_TOKEN:-}"
    local search_paths=""
    local distro_packs=""
    local target_paths=""

    local distro_dirs="/sources"
    local distro_file="/sources/distro.txt"
    local apis_target="${distro_file#/}"

    # 1. distros_target + main_repository
    echo "--[Step 1] - Pool Condition 1"
    if [[ -n "$distro_organ" && -n "$custom_repos" ]]; then
        candidates+=("${distro_organ}/${custom_repos}")
    fi

    # 2. custom_target + main_repository
    echo "--[Step 2] - Pool Condition 2"
    if [[ -n "$custom_organ" && -n "$custom_repos" ]]; then
        candidates+=("${custom_organ}/${custom_repos}")
    fi

    # 3. current organization/user + main_repository
    echo "--[Step 3] - Pool Condition 3"
    if [[ -n "$owners_repos" && -n "$custom_repos" ]]; then
        candidates+=("${owners_repos}/${custom_repos}")
    fi

    # 4. current organization/user + <owner>.github.io
    echo "--[Step 4] - Pool Condition 4"
    if [[ -n "$owners_repos" ]]; then
        candidates+=("${owners_repos}/${owners_repos}.github.io")
    fi

    # 5. current organization/user + geraldo
    echo "--[Step 5] - Pool Condition 5"
    if [[ -n "$owners_repos" ]]; then
        candidates+=("${owners_repos}/packers")
    fi

    echo "--[Step 6] - Validation Pool Resource"
    for search_paths in "${candidates[@]}"; do

        echo "testing at : https://api.github.com/repos/${search_paths}/contents/${apis_target}"
        distro_packs=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            ${github_token:+-H "Authorization: Bearer ${github_token}"} \
            "https://api.github.com/repos/${search_paths}/contents/${apis_target}")

        if [[ "$distro_packs" -eq 200 ]]; then
            target_paths="$search_paths"
            echo "source found at : https://api.github.com/repos/${search_paths}/contents/${apis_target}"
            break
        fi
    done

    echo "--[Step 7] - Sent Error Notification"
    if [[ -z "$target_paths" ]]; then
        local fail_actor="${owners_repos:-${custom_organ:-${distro_organ:-unknown}}}"
        local fail_title="${fail_actor} SOURCE BUILD FAILED"
        local list_pools="${candidates[*]:-none}"
        local fail_body

        fail_body=$(printf '%s\n\nTarget file (%s) was not found in any candidate repository.\nChecked candidates: %s\nWorkflow: %s (#%s)' \
            "$fail_title" \
            "$distro_file" \
            "$list_pools" \
            "${GITHUB_WORKFLOW:-Update Repository Sources}" \
            "${GITHUB_RUN_NUMBER:-0}")

        echo "::error::${fail_title}: ${distro_file} not found in any candidate repository." >&2

        if declare -F send_telegram_nofitication >/dev/null 2>&1; then
            send_telegram_nofitication "$fail_body" || true
        fi

        return 1
    fi

    echo "--[Step 7] - Verification Success"
    if [[ -n "${GITHUB_ENV:-}" ]]; then
        {
            printf 'PARENT_PAGES=%s\n' "$target_paths"
            printf 'distro_file=%s\n' "$distro_file"
            printf 'distro_dirs=%s\n' "$distro_dirs"
        } >> "$GITHUB_ENV"
    fi

    echo "Selected PARENT_PAGES: $target_paths"
    echo "distro_dirs: $distro_dirs"
    echo "distro_file: $distro_file"
}