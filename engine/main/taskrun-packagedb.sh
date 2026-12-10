#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Update Arch Linux repo databases (.db & .files) into GitHub Pages hooker/<arch>/

set -euo pipefail


## REPODISTRO DATABASE
verapol_source_repolinux_baseed() {

    echo "database based"
    local target_path="$1"
    local distro_pack="$2"
    echo "database based | distro_pack count: $(printf '%s\n' "$distro_pack" | sed '/^[[:space:]]*$/d' | wc -l)"
}


## ARCHLINUX DATABASE

verapol_source_archlinux_corest() {

    local target_path="$1"
    local filter_pack="$2"
    local architechtu="${ARCHIE_MODEL:-x86_64}"
    local commit_nows="${COMMIT_REPOS:-true}"
    local github_keys="${GITHUB_TOKEN:-}"
    local author_name="${AUTHOR_USERS:-almuhdilkarim}"
    local author_mail="${AUTHOR_MAILS:-null@yuros.org}"
    local target_organ="${TARGET_ORGAN:-}"
    local source_path=""
    local target_repo=""
    local hooker_rels=""
    local temp_folder=""
    local source_file=""
    local target_file=""
    local filter_list=""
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

    if [[ -n "$target_organ" ]]; then
        target_repo="${target_organ}/${target_organ}.github.io"
    elif [[ "$target_path" == *.github.io ]]; then
        target_repo="$target_path"
    elif [[ -n "$target_path" ]]; then
        source_path="${target_path%%/*}"
        target_repo="${source_path}/${source_path}.github.io"
    fi

    if [[ -z "$target_repo" ]]; then
        echo "::error::Target GitHub Pages repository could not be determined for corest (${architechtu})." >&2
        return 1
    fi

    hooker_rels="hooker/${architechtu}"

    temp_folder="$(mktemp -d)"
    source_file="${temp_folder}/core.db.tar.gz"
    target_file="${temp_folder}/corest.db.tar.gz"
    filter_list="${temp_folder}/filters.list"
    remove_list="${temp_folder}/remove.list"

    echo "--[corest Step 1] - Downloading core.db (${architechtu})"
    for source_path in "${mirrors[@]}"; do
        source_path="${source_path%/}"
        mirror_urls="${source_path}/core/os/${architechtu}/core.db"
        echo "Trying mirror: $mirror_urls"

        if curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 --retry-delay 2 \
            "$mirror_urls" -o "$source_file" && [[ -s "$source_file" ]]; then
            echo "Downloaded core.db from ${source_path}"
            fetch_state=1
            break
        fi

        rm -f "$source_file"
        echo "::warning::Failed to download from ${source_path}, trying fallback mirror..." >&2
    done

    if [[ "$fetch_state" -ne 1 ]]; then
        echo "::error::Failed to download core.db (${architechtu}) from all configured mirrors." >&2
        rm -rf "$temp_folder"
        return 1
    fi

    cp -f "$source_file" "$target_file"

    printf '%s\n' "$filter_pack" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | (grep -v '^$' || true) \
        | LC_ALL=C sort -u > "$filter_list"

    db_packages="$(tar -ztf "$source_file" | sed 's|/.*||' | sed -E 's/-[^-]+-[^-]+$//' | LC_ALL=C sort -u)"
    if [[ -s "$filter_list" ]]; then
        comm -12 <(printf '%s\n' "$db_packages") "$filter_list" > "$remove_list"
        mapfile -t remove_pkgs < "$remove_list"
    fi

    if [[ "${#remove_pkgs[@]}" -gt 0 ]]; then
        echo "Removing ${#remove_pkgs[@]} package(s) from corest.db (${architechtu})..."
        repo-remove -q "$target_file" "${remove_pkgs[@]}"
    else
        echo "No matching packages in filters.txt found in core.db (${architechtu})."
    fi

    ln -sf "corest.db.tar.gz" "${temp_folder}/corest.db"

    if [[ "$commit_nows" != "true" ]]; then
        echo "Skipping commit and push because COMMIT_REPOS is '${commit_nows}'."
        rm -rf "$temp_folder"
        return 0
    fi

    if [[ -z "$github_keys" ]]; then
        echo "::error::GITHUB_TOKEN is empty; failed to push corest.db (${architechtu}) to ${target_repo}." >&2
        rm -rf "$temp_folder"
        return 1
    fi

    echo "--[corest Step 3] - Pushing corest.db to ${target_repo}/${hooker_rels}/"
    git clone --depth=1 "https://x-access-token:${github_keys}@github.com/${target_repo}.git" "${temp_folder}/repo"

    mkdir -p "${temp_folder}/repo/${hooker_rels}"
    cp -f "$target_file" "${temp_folder}/repo/${hooker_rels}/corest.db.tar.gz"
    cp -P "${temp_folder}/corest.db" "${temp_folder}/repo/${hooker_rels}/corest.db"

    (
        cd "${temp_folder}/repo"
        git config user.name "$author_name"
        git config user.email "$author_mail"
        git add "${hooker_rels}/corest.db" "${hooker_rels}/corest.db.tar.gz"

        if git diff --cached --quiet; then
            echo "No changes detected in ${hooker_rels}/corest.db on ${target_repo}."
        else
            git commit -m "chore(hooker/${architechtu}): update corest.db from arch core.db"
            git push origin HEAD
            echo "Published corest.db to ${target_repo}/${hooker_rels}/."
        fi
    )

    rm -rf "$temp_folder"
}


verapol_source_archlinux_auxile() {

    local target_path="$1"
    local filter_pack="$2"
    local architechtu="${ARCHIE_MODEL:-x86_64}"
    local commit_nows="${COMMIT_REPOS:-true}"
    local github_keys="${GITHUB_TOKEN:-}"
    local author_name="${AUTHOR_USERS:-almuhdilkarim}"
    local author_mail="${AUTHOR_MAILS:-null@yuros.org}"
    local target_organ="${TARGET_ORGAN:-}"
    local source_path=""
    local target_repo=""
    local hooker_rels=""
    local temp_folder=""
    local source_file=""
    local target_file=""
    local filter_list=""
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

    if [[ -n "$target_organ" ]]; then
        target_repo="${target_organ}/${target_organ}.github.io"
    elif [[ "$target_path" == *.github.io ]]; then
        target_repo="$target_path"
    elif [[ -n "$target_path" ]]; then
        source_path="${target_path%%/*}"
        target_repo="${source_path}/${source_path}.github.io"
    fi

    if [[ -z "$target_repo" ]]; then
        echo "::error::Target GitHub Pages repository could not be determined for auxile (${architechtu})." >&2
        return 1
    fi

    hooker_rels="hooker/${architechtu}"

    temp_folder="$(mktemp -d)"
    source_file="${temp_folder}/extra.db.tar.gz"
    target_file="${temp_folder}/auxile.db.tar.gz"
    filter_list="${temp_folder}/filters.list"
    remove_list="${temp_folder}/remove.list"

    echo "--[auxile Step 1] - Downloading extra.db (${architechtu})"
    for source_path in "${mirrors[@]}"; do
        source_path="${source_path%/}"
        mirror_urls="${source_path}/extra/os/${architechtu}/extra.db"
        echo "Trying mirror: $mirror_urls"

        if curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 --retry-delay 2 \
            "$mirror_urls" -o "$source_file" && [[ -s "$source_file" ]]; then
            echo "Downloaded extra.db from ${source_path}"
            fetch_state=1
            break
        fi

        rm -f "$source_file"
        echo "::warning::Failed to download from ${source_path}, trying fallback mirror..." >&2
    done

    if [[ "$fetch_state" -ne 1 ]]; then
        echo "::error::Failed to download extra.db (${architechtu}) from all configured mirrors." >&2
        rm -rf "$temp_folder"
        return 1
    fi

    cp -f "$source_file" "$target_file"

    printf '%s\n' "$filter_pack" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | (grep -v '^$' || true) \
        | LC_ALL=C sort -u > "$filter_list"

    db_packages="$(tar -ztf "$source_file" | sed 's|/.*||' | sed -E 's/-[^-]+-[^-]+$//' | LC_ALL=C sort -u)"
    if [[ -s "$filter_list" ]]; then
        comm -12 <(printf '%s\n' "$db_packages") "$filter_list" > "$remove_list"
        mapfile -t remove_pkgs < "$remove_list"
    fi

    if [[ "${#remove_pkgs[@]}" -gt 0 ]]; then
        echo "Removing ${#remove_pkgs[@]} package(s) from auxile.db (${architechtu})..."
        repo-remove -q "$target_file" "${remove_pkgs[@]}"
    else
        echo "No matching packages in filters.txt found in extra.db (${architechtu})."
    fi

    ln -sf "auxile.db.tar.gz" "${temp_folder}/auxile.db"

    if [[ "$commit_nows" != "true" ]]; then
        echo "Skipping commit and push because COMMIT_REPOS is '${commit_nows}'."
        rm -rf "$temp_folder"
        return 0
    fi

    if [[ -z "$github_keys" ]]; then
        echo "::error::GITHUB_TOKEN is empty; failed to push auxile.db (${architechtu}) to ${target_repo}." >&2
        rm -rf "$temp_folder"
        return 1
    fi

    echo "--[auxile Step 3] - Pushing auxile.db to ${target_repo}/${hooker_rels}/"
    git clone --depth=1 "https://x-access-token:${github_keys}@github.com/${target_repo}.git" "${temp_folder}/repo"

    mkdir -p "${temp_folder}/repo/${hooker_rels}"
    cp -f "$target_file" "${temp_folder}/repo/${hooker_rels}/auxile.db.tar.gz"
    cp -P "${temp_folder}/auxile.db" "${temp_folder}/repo/${hooker_rels}/auxile.db"

    (
        cd "${temp_folder}/repo"
        git config user.name "$author_name"
        git config user.email "$author_mail"
        git add "${hooker_rels}/auxile.db" "${hooker_rels}/auxile.db.tar.gz"

        if git diff --cached --quiet; then
            echo "No changes detected in ${hooker_rels}/auxile.db on ${target_repo}."
        else
            git commit -m "chore(hooker/${architechtu}): update auxile.db from arch extra.db"
            git push origin HEAD
            echo "Published auxile.db to ${target_repo}/${hooker_rels}/."
        fi
    )

    rm -rf "$temp_folder"
}


verapol_source_archlinux_system() {

    local target_path="$1"
    local architechtu="${ARCHIE_MODEL:-x86_64}"
    local commit_nows="${COMMIT_REPOS:-true}"
    local github_keys="${GITHUB_TOKEN:-}"
    local author_name="${AUTHOR_USERS:-almuhdilkarim}"
    local author_mail="${AUTHOR_MAILS:-null@yuros.org}"
    local target_organ="${TARGET_ORGAN:-}"
    local source_path=""
    local target_repo=""
    local hooker_rels=""
    local temp_folder=""
    local target_file=""

    if [[ -n "$target_organ" ]]; then
        target_repo="${target_organ}/${target_organ}.github.io"
    elif [[ "$target_path" == *.github.io ]]; then
        target_repo="$target_path"
    elif [[ -n "$target_path" ]]; then
        source_path="${target_path%%/*}"
        target_repo="${source_path}/${source_path}.github.io"
    fi

    if [[ -z "$target_repo" ]]; then
        echo "::error::Target GitHub Pages repository could not be determined for system (${architechtu})." >&2
        return 1
    fi

    hooker_rels="hooker/${architechtu}"

    temp_folder="$(mktemp -d)"
    target_file="${temp_folder}/system.db.tar.gz"

    echo "--[system Step 1] - Creating empty system.db (${architechtu})"
    tar -czf "$target_file" -T /dev/null
    ln -sf "system.db.tar.gz" "${temp_folder}/system.db"

    if [[ "$commit_nows" != "true" ]]; then
        echo "Skipping commit and push because COMMIT_REPOS is '${commit_nows}'."
        rm -rf "$temp_folder"
        return 0
    fi

    if [[ -z "$github_keys" ]]; then
        echo "::error::GITHUB_TOKEN is empty; failed to push system.db (${architechtu}) to ${target_repo}." >&2
        rm -rf "$temp_folder"
        return 1
    fi

    echo "--[system Step 2] - Pushing system.db to ${target_repo}/${hooker_rels}/"
    git clone --depth=1 "https://x-access-token:${github_keys}@github.com/${target_repo}.git" "${temp_folder}/repo"

    mkdir -p "${temp_folder}/repo/${hooker_rels}"
    cp -f "$target_file" "${temp_folder}/repo/${hooker_rels}/system.db.tar.gz"
    cp -P "${temp_folder}/system.db" "${temp_folder}/repo/${hooker_rels}/system.db"

    (
        cd "${temp_folder}/repo"
        git config user.name "$author_name"
        git config user.email "$author_mail"
        git add "${hooker_rels}/system.db" "${hooker_rels}/system.db.tar.gz"

        if git diff --cached --quiet; then
            echo "No changes detected in ${hooker_rels}/system.db on ${target_repo}."
        else
            git commit -m "chore(hooker/${architechtu}): initialize empty system.db"
            git push origin HEAD
            echo "Published system.db to ${target_repo}/${hooker_rels}/."
        fi
    )

    rm -rf "$temp_folder"
}


verapol_source_databases_builds() {

    local fallback_repo="${1:-}"
    local target_organ="${TARGET_ORGAN:-}"
    local target_repos="${TARGET_REPOS:-source}"
    local github_token="${GITHUB_TOKEN:-}"
    local clean_repos="${target_repos#/}"
    clean_repos="${clean_repos%/}"
    if [[ -z "$clean_repos" ]]; then
        clean_repos="source"
    fi

    local based_file="${clean_repos}/based.txt"
    local filter_file="${clean_repos}/filters.txt"
    local search_paths=""
    local http_code=""
    local target_paths=""
    local based_items=""
    local filter_items=""
    local -a candidates=()
    local -a auth_args=()

    if [[ -n "$github_token" ]]; then
        auth_args=(-H "Authorization: Bearer ${github_token}")
    fi

    echo "--[Step 1] - Pool Condition"
    if [[ -n "$target_organ" ]]; then
        candidates+=("${target_organ}/${clean_repos}")
        candidates+=("${target_organ}/${target_organ}.github.io")
        candidates+=("${target_organ}/packers")
    fi

    echo "--[Step 2] - Validation Pool Resource"
    for search_paths in "${candidates[@]}"; do
        echo "Testing candidate repository: https://api.github.com/repos/${search_paths}/contents/${based_file}"
        http_code=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            "${auth_args[@]}" \
            "https://api.github.com/repos/${search_paths}/contents/${based_file}")

        if [[ "$http_code" -eq 200 ]]; then
            target_paths="$search_paths"
            echo "Found target file at: https://api.github.com/repos/${search_paths}/contents/${based_file}"
            break
        fi
    done

    if [[ -z "$target_paths" && -n "$fallback_repo" ]]; then
        target_paths="$fallback_repo"
        echo "Using fallback repository: ${target_paths}"
    fi

    if [[ -z "$target_paths" ]]; then
        echo "--[Step 3] - Sending Error Notification"
        local fail_actor="${target_organ:-unknown}"
        local fail_title="${fail_actor} SOURCE BUILD FAILED"
        local list_pools="${candidates[*]:-none}"
        local fail_body

        fail_body=$(printf '%s\n\nTarget file (%s) was not found in any candidate repository.\nChecked candidates: %s\nWorkflow: %s (#%s)' \
            "$fail_title" \
            "$based_file" \
            "$list_pools" \
            "${GITHUB_WORKFLOW:-Update Repository Database}" \
            "${GITHUB_RUN_NUMBER:-0}")

        echo "::error::${fail_title}: ${based_file} not found in any candidate repository." >&2

        if declare -F send_telegram_nofitication >/dev/null 2>&1; then
            send_telegram_nofitication "$fail_body" || true
        fi

        return 1
    fi

    echo "--[Step 4] - Fetching Based & Filters Package Lists"
    based_items=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        "${auth_args[@]}" \
        "https://api.github.com/repos/${target_paths}/contents/${based_file}")

    if [[ -z "${based_items//[[:space:]]/}" ]]; then
        echo "::error::Target file (${based_file}) in ${target_paths} is empty." >&2
        return 1
    fi

    filter_items=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        "${auth_args[@]}" \
        "https://api.github.com/repos/${target_paths}/contents/${filter_file}" 2>/dev/null || true)

    if [[ -z "${filter_items//[[:space:]]/}" ]]; then
        echo "::warning::Filter file (${filter_file}) in ${target_paths} is empty or not found; continuing with empty filter list." >&2
        filter_items=""
    fi

    echo "--[Step 5] - Database Environment Registration"
    echo "Target Repo: $target_paths"

    verapol_source_repolinux_baseed "$target_paths" "$based_items"
    verapol_source_archlinux_corest "$target_paths" "$filter_items"
    verapol_source_archlinux_auxile "$target_paths" "$filter_items"
    verapol_source_archlinux_system "$target_paths"
}