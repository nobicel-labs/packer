#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Target Package repository existence at target host

set -euo pipefail


verapol_source_repository_pools() {

    local target_paths="$1"
    local pack_listess="$2"
    local repo_listess="$3"
    local temp_folders=""
    local pack_filters=""
    local repo_filters=""
    local target_lists=""
    local package_item=""
    local create_count="0"
    local create_skips="true"
    local create_repos=""
    local -a new_packages=()

    temp_folders="$(mktemp -d)"
    pack_filters="${temp_folders}/packs.norm"
    repo_filters="${temp_folders}/repos.norm"
    target_lists="${temp_folders}/create.list"

    printf '%s\n' "$pack_listess" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | grep -v '^$' \
        | LC_ALL=C sort -u > "$pack_filters"

    printf '%s\n' "$repo_listess" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | grep -v '^$' \
        | LC_ALL=C sort -u > "$repo_filters"

    # Keep only packages in pack_listess that are not yet registered in repo_listess
    comm -23 "$pack_filters" "$repo_filters" > "$target_lists"
    mapfile -t new_packages < "$target_lists"

    echo "--[Pool Filter] - Target: ${target_paths}"
    echo "Total normalized packs : $(wc -l < "$pack_filters")"
    echo "Total registered repos : $(wc -l < "$repo_filters")"
    echo "Pending new repos      : ${#new_packages[@]}"

    create_count="${#new_packages[@]}"

    if [[ "${#new_packages[@]}" -eq 0 ]]; then
        create_skips="true"
        create_repos=""
        echo "All packages in pack_listess are already registered in repo_listess. No new repositories to create."
    else
        create_skips="false"
        create_repos="$(printf '%s\n' "${new_packages[@]}")"

        echo "Packages queued for new repository creation:"
        for package_item in "${new_packages[@]}"; do
            echo "  - ${package_item}"
        done
    fi

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        {
            echo "pack_count=${create_count}"
            echo "skip_build=${create_skips}"
            echo "pack_build<<EOF"
            printf '%s\n' "${create_repos}"
            echo "EOF"
        } >> "$GITHUB_OUTPUT"
    fi

    if [[ "$create_skips" == "true" ]]; then
        exit 0
    fi

    rm -rf "$temp_folders"
    return 0
}


verapol_source_repository_lists() {

    local -a candidates=()
    local target_organ="${TARGET_ORGAN:-}"
    local custom_repos="${CUSTOM_REPOS:-}"
    local github_token="${GITHUB_TOKEN:-}"
    local packer_group="${PACKAG_GROUP:-}"
    local distro_repos="$custom_repos/replist.txt"
    local distro_files="$custom_repos/$packer_group.txt"
    local search_paths=""
    local distro_packs=""
    local target_paths=""
    local packs_lists=""
    local repos_lists=""
    local packer_finds="${distro_files#/}"
    local repost_finds="${distro_repos#/}"

    # 1. distros_target + main_repository
    echo "--[Step 1] - Pool Condition 1"
    if [[ -n "$target_organ" && -n "$custom_repos" ]]; then
        candidates+=("${target_organ}/${custom_repos}")
    fi

    if [[ -n "$target_organ" ]]; then
        candidates+=("${target_organ}/${target_organ}.github.io")
    fi

    if [[ -n "$target_organ" ]]; then
        candidates+=("${target_organ}/packers")
    fi

    echo "--[Step 4] - Validation Pool Resource"
    for search_paths in "${candidates[@]}"; do

        echo "testing at : https://api.github.com/repos/${search_paths}/contents/${packer_finds}"
        distro_packs=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            ${github_token:+-H "Authorization: Bearer ${github_token}"} \
            "https://api.github.com/repos/${search_paths}/contents/${packer_finds}")

        if [[ "$distro_packs" -eq 200 ]]; then
            target_paths="$search_paths"
            echo "source found at : https://api.github.com/repos/${search_paths}/contents/${packer_finds}"
            break
        fi
    done

    if [[ -z "$target_paths" ]]; then
        echo "::error::Target file (${distro_files}) was not found in any candidate repository." >&2
        return 1
    fi

    echo "--[Step 5] - Fetching Distro Package Group"
    packs_lists=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        ${github_token:+-H "Authorization: Bearer ${github_token}"} \
        "https://api.github.com/repos/${target_paths}/contents/${packer_finds}")

    if [[ -z "${packs_lists//[[:space:]]/}" ]]; then
        echo "::error::Target file (${distro_files}) in ${target_paths} is empty." >&2
        return 1
    fi

    echo "--[Step 6] - Fetching Distro Repolist"
    repos_lists=$(curl -sSL \
        -H "Accept: application/vnd.github.raw+json" \
        ${github_token:+-H "Authorization: Bearer ${github_token}"} \
        "https://api.github.com/repos/${target_paths}/contents/${repost_finds}" || true)

    if [[ "$repos_lists" == *"\"message\":"* && "$repos_lists" == *"\"status\":"* ]]; then
        echo "Info: Target file (${distro_repos}) not found in ${target_paths}, treating registered repo list as empty."
        repos_lists=""
    elif [[ -z "${repos_lists//[[:space:]]/}" ]]; then
        echo "Info: Target file (${distro_repos}) in ${target_paths} is empty, treating registered repo list as empty."
        repos_lists=""
    fi

    echo "--[Step 6] - Distro Environment Registration"
    echo "Distro Dirs: $target_paths"
    echo "Distro Pack:"
    printf '%s\n' "$packs_lists"
    echo "Distro Repo:"
    printf '%s\n' "$repos_lists"

    verapol_source_repository_pools "$target_paths" "$packs_lists" "$repos_lists"
}
