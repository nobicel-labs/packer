#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Update Arch Linux repo databases (.db & .files) into GitHub Pages hooker/

set -euo pipefail


## REPODISTRO DATABASE
verapol_source_repolinux_baseed() {

    echo "database based"
    local target_path="$1"
    local distro_pack="$2"
    echo "database based | distro_pack count: $(printf '%s\n' "$distro_pack" | sed '/^[[:space:]]*$/d' | wc -l)"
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
    distro_items=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        ${github_token:+-H "Authorization: Bearer ${github_token}"} \
        "https://api.github.com/repos/${target_paths}/contents/${target_finds}")

    if [[ -z "${distro_items//[[:space:]]/}" ]]; then
        echo "::error::Target file (${distro_files}) in ${target_paths} is empty." >&2
        return 1
    fi


    echo "--[Step 6] - Distro Environment Registration"
    echo "Distro Dirs: $target_paths"
    echo "Distro Pack:"
    printf '%s\n' "$distro_items"

    verapol_source_repolinux_baseed $target_paths $distro_items
}



## ARCHLINUX DATABASE

verapol_source_archlinux_corest() {

    local target_path="$1"
    local refine_pack="$2"
    local architechtu="${ARCHIE_MODEL:-${ARCH_ARCH:-x86_64}}"
    local commit_nows="${COMMIT_REPOS:-true}"
    local github_keys="${GITHUB_KEYS:-${GITHUB_TOKEN:-}}"
    local author_name="${AUTHOR_USERS:-almuhdilkarim}"
    local author_mail="${AUTHOR_MAILS:-null@yuros.org}"
    local source_path=""
    local target_repo=""
    local temp_folder=""
    local source_file=""
    local target_file=""
    local refine_list=""
    local remove_list=""
    local db_packages=""
    local mirror_urls=""
    local fetch_state=0
    local -a mirrors=(
        "https://geo.mirror.pkgbuild.com"
        "https://mirror.rackspace.com/archlinux"
        "https://archlinux.mailtunnel.eu"
    )
    local -a remove_pkgs=()

    # Override the default mirror list when ARCH_MIRRORS is provided
    if [[ -n "${ARCH_MIRRORS:-}" ]]; then
        read -r -a mirrors <<< "$ARCH_MIRRORS"
    fi

    # Determine the target GitHub Pages repository from explicit config or distro context
    if [[ -n "${PAGES_REPO:-}" ]]; then
        target_repo="$PAGES_REPO"
    elif [[ "$target_path" == *.github.io ]]; then
        target_repo="$target_path"
    elif [[ -n "${DISTRO_ORGAN:-}" ]]; then
        target_repo="${DISTRO_ORGAN}/${DISTRO_ORGAN}.github.io"
    elif [[ -n "$target_path" ]]; then
        source_path="${target_path%%/*}"
        target_repo="${source_path}/${source_path}.github.io"
    fi

    if [[ -z "$target_repo" ]]; then
        echo "::error::Target repository GitHub Pages tidak dapat ditentukan." >&2
        return 1
    fi

    # Create an isolated temporary workspace and define working file paths
    temp_folder="$(mktemp -d)"
    source_file="${temp_folder}/core.db.tar.gz"
    target_file="${temp_folder}/corest.db.tar.gz"
    refine_list="${temp_folder}/refine.list"
    remove_list="${temp_folder}/remove.list"

    # Download core.db across configured mirrors until one succeeds
    echo "--[corest Step 1] - Downloading core.db"
    for source_path in "${mirrors[@]}"; do
        source_path="${source_path%/}"
        mirror_urls="${source_path}/core/os/${architechtu}/core.db"
        echo "Mencoba mirror: $mirror_urls"

        if curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 --retry-delay 2 \
            "$mirror_urls" -o "$source_file" && [[ -s "$source_file" ]]; then
            echo "Berhasil mengunduh core.db dari ${source_path}"
            fetch_state=1
            break
        fi

        rm -f "$source_file"
        echo "::warning::Gagal mengunduh dari ${source_path}, mencoba fallback..." >&2
    done

    if [[ "$fetch_state" -ne 1 ]]; then
        echo "::error::Semua mirror gagal mengunduh core.db" >&2
        rm -rf "$temp_folder"
        return 1
    fi

    cp -f "$source_file" "$target_file"

    # Parse refine_pack entries and remove matching packages from the database archive
    printf '%s\n' "$refine_pack" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | grep -v '^$' \
        | LC_ALL=C sort -u > "$refine_list"

    db_packages="$(tar -ztf "$source_file" | sed 's|/.*||' | sed -E 's/-[^-]+-[^-]+$//' | LC_ALL=C sort -u)"
    if [[ -s "$refine_list" ]]; then
        comm -12 <(printf '%s\n' "$db_packages") "$refine_list" > "$remove_list"
        mapfile -t remove_pkgs < "$remove_list"
    fi

    if [[ "${#remove_pkgs[@]}" -gt 0 ]]; then
        echo "Menghapus ${#remove_pkgs[@]} paket dari corest.db..."
        repo-remove -q "$target_file" "${remove_pkgs[@]}"
    else
        echo "Tidak ada paket di refine_pack yang cocok di core.db."
    fi

    # Create the corest.db symlink and publish updated files to hooker/
    ln -sf "corest.db.tar.gz" "${temp_folder}/corest.db"

    if [[ "$commit_nows" != "true" ]]; then
        echo "Lewati push karena commit_changes='$commit_nows'."
        rm -rf "$temp_folder"
        return 0
    fi

    if [[ -z "$github_keys" ]]; then
        echo "::error::Token GitHub kosong; gagal push ke ${target_repo}." >&2
        rm -rf "$temp_folder"
        return 1
    fi

    echo "--[corest Step 3] - Pushing corest.db to ${target_repo}/hooker/"
    git clone --depth=1 "https://x-access-token:${github_keys}@github.com/${target_repo}.git" "${temp_folder}/repo"

    mkdir -p "${temp_folder}/repo/hooker"
    cp -f "$target_file" "${temp_folder}/repo/hooker/corest.db.tar.gz"
    cp -P "${temp_folder}/corest.db" "${temp_folder}/repo/hooker/corest.db"

    (
        cd "${temp_folder}/repo"
        git config user.name "$author_name"
        git config user.email "$author_mail"
        git add hooker/corest.db hooker/corest.db.tar.gz

        # Only commit and push when staged changes exist
        if git diff --cached --quiet; then
            echo "Tidak ada perubahan pada hooker/corest.db di ${target_repo}."
        else
            git commit -m "chore(hooker): update corest.db from arch core.db"
            git push origin HEAD
            echo "Berhasil mengunggah corest.db ke ${target_repo}/hooker/."
        fi
    )

    # Remove temporary workspace before exiting
    rm -rf "$temp_folder"
}


verapol_source_archlinux_auxile() {

    local target_path="$1"
    local refine_pack="$2"
    local architechtu="${ARCHIE_MODEL:-${ARCH_ARCH:-x86_64}}"
    local commit_nows="${COMMIT_REPOS:-true}"
    local github_keys="${GITHUB_KEYS:-${GITHUB_TOKEN:-}}"
    local author_name="${AUTHOR_USERS:-almuhdilkarim}"
    local author_mail="${AUTHOR_MAILS:-null@yuros.org}"
    local source_path=""
    local target_repo=""
    local temp_folder=""
    local source_file=""
    local target_file=""
    local refine_list=""
    local remove_list=""
    local db_packages=""
    local mirror_urls=""
    local fetch_state=0
    local -a mirrors=(
        "https://geo.mirror.pkgbuild.com"
        "https://mirror.rackspace.com/archlinux"
        "https://archlinux.mailtunnel.eu"
    )
    local -a remove_pkgs=()

    # Override the default mirror list when ARCH_MIRRORS is provided
    if [[ -n "${ARCH_MIRRORS:-}" ]]; then
        read -r -a mirrors <<< "$ARCH_MIRRORS"
    fi

    # Determine the target GitHub Pages repository from explicit config or distro context
    if [[ -n "${PAGES_REPO:-}" ]]; then
        target_repo="$PAGES_REPO"
    elif [[ "$target_path" == *.github.io ]]; then
        target_repo="$target_path"
    elif [[ -n "${DISTRO_ORGAN:-}" ]]; then
        target_repo="${DISTRO_ORGAN}/${DISTRO_ORGAN}.github.io"
    elif [[ -n "$target_path" ]]; then
        source_path="${target_path%%/*}"
        target_repo="${source_path}/${source_path}.github.io"
    fi

    if [[ -z "$target_repo" ]]; then
        echo "::error::Target repository GitHub Pages tidak dapat ditentukan." >&2
        return 1
    fi

    # Create an isolated temporary workspace and define working file paths
    temp_folder="$(mktemp -d)"
    source_file="${temp_folder}/extra.db.tar.gz"
    target_file="${temp_folder}/auxile.db.tar.gz"
    refine_list="${temp_folder}/refine.list"
    remove_list="${temp_folder}/remove.list"

    # Download extra.db across configured mirrors until one succeeds
    echo "--[auxile Step 1] - Downloading extra.db"
    for source_path in "${mirrors[@]}"; do
        source_path="${source_path%/}"
        mirror_urls="${source_path}/extra/os/${architechtu}/extra.db"
        echo "Mencoba mirror: $mirror_urls"

        if curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 --retry-delay 2 \
            "$mirror_urls" -o "$source_file" && [[ -s "$source_file" ]]; then
            echo "Berhasil mengunduh extra.db dari ${source_path}"
            fetch_state=1
            break
        fi

        rm -f "$source_file"
        echo "::warning::Gagal mengunduh dari ${source_path}, mencoba fallback..." >&2
    done

    if [[ "$fetch_state" -ne 1 ]]; then
        echo "::error::Semua mirror gagal mengunduh extra.db" >&2
        rm -rf "$temp_folder"
        return 1
    fi

    cp -f "$source_file" "$target_file"

    # Parse refine_pack entries and remove matching packages from the database archive
    printf '%s\n' "$refine_pack" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | grep -v '^$' \
        | LC_ALL=C sort -u > "$refine_list"

    db_packages="$(tar -ztf "$source_file" | sed 's|/.*||' | sed -E 's/-[^-]+-[^-]+$//' | LC_ALL=C sort -u)"
    if [[ -s "$refine_list" ]]; then
        comm -12 <(printf '%s\n' "$db_packages") "$refine_list" > "$remove_list"
        mapfile -t remove_pkgs < "$remove_list"
    fi

    if [[ "${#remove_pkgs[@]}" -gt 0 ]]; then
        echo "Menghapus ${#remove_pkgs[@]} paket dari auxile.db..."
        repo-remove -q "$target_file" "${remove_pkgs[@]}"
    else
        echo "Tidak ada paket di refine_pack yang cocok di extra.db."
    fi

    # Create the auxile.db symlink and publish updated files to hooker/
    ln -sf "auxile.db.tar.gz" "${temp_folder}/auxile.db"

    if [[ "$commit_nows" != "true" ]]; then
        echo "Lewati push karena commit_changes='$commit_nows'."
        rm -rf "$temp_folder"
        return 0
    fi

    if [[ -z "$github_keys" ]]; then
        echo "::error::Token GitHub kosong; gagal push ke ${target_repo}." >&2
        rm -rf "$temp_folder"
        return 1
    fi

    echo "--[auxile Step 3] - Pushing auxile.db to ${target_repo}/hooker/"
    git clone --depth=1 "https://x-access-token:${github_keys}@github.com/${target_repo}.git" "${temp_folder}/repo"

    mkdir -p "${temp_folder}/repo/hooker"
    cp -f "$target_file" "${temp_folder}/repo/hooker/auxile.db.tar.gz"
    cp -P "${temp_folder}/auxile.db" "${temp_folder}/repo/hooker/auxile.db"

    (
        cd "${temp_folder}/repo"
        git config user.name "$author_name"
        git config user.email "$author_mail"
        git add hooker/auxile.db hooker/auxile.db.tar.gz

        # Only commit and push when staged changes exist
        if git diff --cached --quiet; then
            echo "Tidak ada perubahan pada hooker/auxile.db di ${target_repo}."
        else
            git commit -m "chore(hooker): update auxile.db from arch extra.db"
            git push origin HEAD
            echo "Berhasil mengunggah auxile.db ke ${target_repo}/hooker/."
        fi
    )

    # Remove temporary workspace before exiting
    rm -rf "$temp_folder"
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

    echo "--[Step 6] - Refine Environment Validation"
    echo "Distro Dirs: $target_paths"
    echo "Distro Pack:"
    printf '%s\n' "$refine_items"


    verapol_source_archlinux_corest $target_paths $refine_items
    verapol_source_archlinux_auxile $target_paths $refine_items
}