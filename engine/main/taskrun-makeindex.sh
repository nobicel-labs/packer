#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Update Archlinux Repository Package List Outside of Distro Package

set -euo pipefail



_verapol_filter_repository_based() {

    local repo_name="$1"
    local outs_file="$2"
    local excl_out_file="${3:-}"
    local core_pack="${DISTRO_PACK:-}"
    local filt_pack="${FILTER_PACK:-}"

    local temp_repo
    local temp_dist
    local temp_filt
    local temp_excl
    temp_repo="$(mktemp)"
    temp_dist="$(mktemp)"
    temp_filt="$(mktemp)"
    temp_excl="$(mktemp)"

    pacman -Sy --noconfirm >/dev/null
    pacman -Slq "$repo_name" | LC_ALL=C sort -u > "$temp_repo"

    : > "$temp_dist"
    if [[ -n "${core_pack//[[:space:]]/}" ]]; then
        printf '%s\n' "$core_pack" \
            | tr -d '\r' \
            | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
            | grep -v '^$' \
            | LC_ALL=C sort -u > "$temp_dist"
    fi

    : > "$temp_filt"
    if [[ -n "${filt_pack//[[:space:]]/}" ]]; then
        printf '%s\n' "$filt_pack" \
            | tr -d '\r' \
            | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
            | grep -v '^$' \
            | LC_ALL=C sort -u > "$temp_filt"
    fi

    # Gabungkan daftar paket dari DISTRO_PACK dan FILTER_PACK yang difilter/dikeluarkan
    LC_ALL=C sort -u "$temp_dist" "$temp_filt" > "$temp_excl"

    if [[ -n "$excl_out_file" ]]; then
        mkdir -p "$(dirname "$excl_out_file")"
        cp -f "$temp_excl" "$excl_out_file"
    fi

    # Ambil paket di repo yang TIDAK ada di DISTRO_PACK maupun FILTER_PACK
    LC_ALL=C comm -23 "$temp_repo" "$temp_excl" > "$outs_file"

    rm -f "$temp_repo" "$temp_dist" "$temp_filt" "$temp_excl"
}


_verapol_merged_repository_refin() {

    local outs_file="$1"
    local core_pack="${DISTRO_PACK:-}"
    local filt_pack="${FILTER_PACK:-}"

    local temp_dist
    local temp_filt
    temp_dist="$(mktemp)"
    temp_filt="$(mktemp)"

    : > "$temp_dist"
    if [[ -n "${core_pack//[[:space:]]/}" ]]; then
        printf '%s\n' "$core_pack" \
            | tr -d '\r' \
            | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
            | grep -v '^$' \
            | LC_ALL=C sort -u > "$temp_dist"
    fi

    : > "$temp_filt"
    if [[ -n "${filt_pack//[[:space:]]/}" ]]; then
        printf '%s\n' "$filt_pack" \
            | tr -d '\r' \
            | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
            | grep -v '^$' \
            | LC_ALL=C sort -u > "$temp_filt"
    fi

    mkdir -p "$(dirname "$outs_file")"
    LC_ALL=C sort -u "$temp_dist" "$temp_filt" > "$outs_file"

    rm -f "$temp_dist" "$temp_filt"
}


_verapol_source_repository_block() {

    local target_paths=$1
    local github_token="${GITHUB_TOKEN:-}"
    local custom_repos="${CUSTOM_REPOS:-}"
    local filter_files="$custom_repos/blocks.txt"
   
    echo "--[Step 1] - Fetching Distro Package Filter"
    echo "testing at : https://api.github.com/repos/${target_paths}/contents/${filter_files}"
 
    filter_items=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        ${github_token:+-H "Authorization: Bearer ${github_token}"} \
        "https://api.github.com/repos/${target_paths}/contents/${filter_files}")

   
    if [[ -z "${filter_items//[[:space:]]/}" ]]; then
        echo "::warning::Filter file (${filter_files}) in ${target_paths} is empty."
        return 0
    fi

    echo "--[Step 2] - Filter Environment Registration"

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        local eof_marker="EOF_DISTRO_${RANDOM}_${RANDOM}"
        {
            printf 'filter_pack<<%s\n%s\n%s\n' "$eof_marker" "$filter_items" "$eof_marker"
        } >> "$GITHUB_OUTPUT"
    fi

    echo "--[Step 7] - Filter Data Verification"
    echo "Filter Pack:"
    printf '%s\n' "$filter_items"
}


verapol_source_repository_check() {

    local -a candidates=()
    local distro_organ="${DISTRO_ORGAN:-}"
    local custom_organ="${CUSTOM_ORGAN:-}"
    local custom_repos="${CUSTOM_REPOS:-}"
    local owners_repos="${OWNERS_REPOS:-}"
    local github_token="${GITHUB_TOKEN:-}"
    local distro_files="$custom_repos/based.txt"
    local search_paths=""
    local distro_packs=""
    local target_paths=""
    local distro_items=""
    local target_finds="${distro_files#/}"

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
    distro_items=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        ${github_token:+-H "Authorization: Bearer ${github_token}"} \
        "https://api.github.com/repos/${target_paths}/contents/${target_finds}")

    if [[ -z "${distro_items//[[:space:]]/}" ]]; then
        echo "::error::Target file (${distro_files}) in ${target_paths} is empty." >&2
        return 1
    fi


    echo "--[Step 6] - Distro Environment Registration"

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        local eof_marker="EOF_DISTRO_${RANDOM}_${RANDOM}"
        {
            printf 'distro_dirs=%s\n' "$target_paths"
            printf 'distro_pack<<%s\n%s\n%s\n' "$eof_marker" "$distro_items" "$eof_marker"
        } >> "$GITHUB_OUTPUT"
    fi

    echo "--[Step 7] - Distro Data Verification"
    echo "Distro Dirs: $target_paths"
    echo "Distro Pack:"
    printf '%s\n' "$distro_items"
    

    _verapol_source_repository_block $target_paths
}


verapol_source_repository_cores() {

    local outs_file="${1:-corest.txt}"
    _verapol_filter_repository_based "core" "$outs_file"
    echo "Populated [cores] outside DISTRO_PACK: $(wc -l < "$outs_file") packages -> $outs_file"
}


verapol_source_repository_auxil() {

    local outs_file="${1:-auxile.txt}"
    _verapol_filter_repository_based "extra" "$outs_file"
    echo "Populated [auxile] outside DISTRO_PACK: $(wc -l < "$outs_file") packages -> $outs_file"
}


verapol_commit_repository_data() {

    local cores_file="$1"
    local auxil_file="$2"
    local packs_repo="${DISTRO_DIRS:-}"
    local packs_path="${CUSTOM_REPO:-source}"
    local repos_keys="${GITHUB_KEYS:-}"
    local commit_now="${COMMIT_NOWS:-true}"

    if [[ "$commit_now" != "true" ]]; then
        echo "Skipping commit/push because commit_changes is '$commit_now'."
        return 0
    fi

    if [[ -z "$packs_repo" ]]; then
        echo "::error::DISTRO_DIRS (target repository) is empty." >&2
        return 1
    fi

    if [[ -z "$repos_keys" ]]; then
        echo "::error::GITHUB_KEYS is empty; cannot push to ${packs_repo}." >&2
        return 1
    fi

    local clean_path="${packs_path#/}"
    clean_path="${clean_path%/}"

    if [[ -z "$clean_path" ]]; then
        clean_path="source"
    fi

    local author_name="${AUTHOR_NAME:-almuhdilkarim}"
    local author_mail="${AUTHOR_MAIL:-null@yuros.org}"

    if [[ -z "${author_name//[[:space:]]/}" ]]; then
        author_name="almuhdilkarim"
    fi
    if [[ -z "${author_mail//[[:space:]]/}" ]]; then
        author_mail="null@yuros.org"
    fi

    local work_dirs
    work_dirs="$(mktemp -d)"

    git clone --depth=1 "https://x-access-token:${repos_keys}@github.com/${packs_repo}.git" "$work_dirs/repo"

    mkdir -p "$work_dirs/repo/${clean_path}"
    cp -f "$cores_file" "$work_dirs/repo/${clean_path}/corest.txt"
    cp -f "$auxil_file" "$work_dirs/repo/${clean_path}/auxile.txt"

    (
        cd "$work_dirs/repo"
        git config user.name  "$author_name"
        git config user.email "$author_mail"

        git add "${clean_path}/corest.txt" "${clean_path}/auxile.txt"

        if git diff --cached --quiet; then
            echo "No changes in based.txt or extra.txt for ${packs_repo}."
        else
            git commit -m "chore(${clean_path}): update corest.txt and auxile.txt outside distro pack"
            git push origin HEAD
            echo "Pushed corest.txt and auxile.txt to ${packs_repo} (${clean_path}/)."
        fi
    )

    rm -rf "$work_dirs"
}


verapol_commit_repository_refi() {

    local refine_file="${1:-/tmp/verapol-out/refine.txt}"
    local packs_repo="${DISTRO_DIRS:-}"
    local packs_path="${CUSTOM_REPO:-source}"
    local repos_keys="${GITHUB_KEYS:-}"
    local commit_now="${COMMIT_NOWS:-true}"

    # Gabungkan isi based.txt (DISTRO_PACK) dan blocks.txt (FILTER_PACK)
    _verapol_merged_repository_refin "$refine_file"
    echo "Merged based.txt + blocks.txt: $(wc -l < "$refine_file") packages -> $refine_file"

    if [[ "$commit_now" != "true" ]]; then
        echo "Skipping commit/push of refine.txt because commit_changes is '$commit_now'."
        return 0
    fi

    if [[ -z "$packs_repo" ]]; then
        echo "::error::DISTRO_DIRS (target repository) is empty." >&2
        return 1
    fi

    if [[ -z "$repos_keys" ]]; then
        echo "::error::GITHUB_KEYS is empty; cannot push to ${packs_repo}." >&2
        return 1
    fi

    local clean_path="${packs_path#/}"
    clean_path="${clean_path%/}"

    if [[ -z "$clean_path" ]]; then
        clean_path="source"
    fi

    local author_name="${AUTHOR_NAME:-almuhdilkarim}"
    local author_mail="${AUTHOR_MAIL:-null@yuros.org}"

    if [[ -z "${author_name//[[:space:]]/}" ]]; then
        author_name="almuhdilkarim"
    fi
    if [[ -z "${author_mail//[[:space:]]/}" ]]; then
        author_mail="null@yuros.org"
    fi

    local work_dirs
    work_dirs="$(mktemp -d)"

    git clone --depth=1 "https://x-access-token:${repos_keys}@github.com/${packs_repo}.git" "$work_dirs/repo"

    mkdir -p "$work_dirs/repo/${clean_path}"
    cp -f "$refine_file" "$work_dirs/repo/${clean_path}/refine.txt"

    (
        cd "$work_dirs/repo"
        git config user.name  "$author_name"
        git config user.email "$author_mail"

        git add "${clean_path}/refine.txt"

        if git diff --cached --quiet; then
            echo "No changes in ${clean_path}/refine.txt for ${packs_repo}."
        else
            git commit -m "chore(${clean_path}): merge based.txt and blocks.txt into refine.txt"
            git push origin HEAD
            echo "Pushed refine.txt to ${packs_repo} (${clean_path}/)."
        fi
    )

    rm -rf "$work_dirs"
}
