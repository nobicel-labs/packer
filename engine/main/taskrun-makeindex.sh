#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Build Arch Linux repository package lists and commit source files

set -euo pipefail


verapol_source_repository_checks() {

    local repos_name="${TARGET_REPOS:-source}"
    local organ_name="${TARGET_ORGAN:-}"
    local token_auth="${GITHUB_TOKEN:-}"
    local clean_path="${repos_name#/}"
    clean_path="${clean_path%/}"
    if [[ -z "$clean_path" ]]; then
        clean_path="source"
    fi

    local based_path="${clean_path}/based.txt"
    local block_path="${clean_path}/blocks.txt"
    local probe_path=""
    local code_httpa=""
    local found_repo=""
    local based_body=""
    local block_body=""
    local eof_tokena=""
    local pool_lista=""
    local auth_heada=""
    local fail_actor=""
    local fail_title=""
    local list_check=""
    local body_error=""
    local -a candidates=()
    local -a auth_args=()

    if [[ -n "$token_auth" ]]; then
        auth_args=(-H "Authorization: Bearer ${token_auth}")
        auth_heada="present"
    fi

    if [[ -n "$organ_name" ]]; then
        candidates+=("${organ_name}/${clean_path}")
        candidates+=("${organ_name}/${organ_name}.github.io")
        candidates+=("${organ_name}/packers")
        pool_lista="${candidates[*]}"
    fi

    for probe_path in "${candidates[@]}"; do
        echo "Checking repository: ${probe_path} (${based_path})"
        code_httpa=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            "${auth_args[@]}" \
            "https://api.github.com/repos/${probe_path}/contents/${based_path}")

        if [[ "$code_httpa" -eq 200 ]]; then
            found_repo="$probe_path"
            echo "Found repository: ${found_repo}"
            break
        fi
    done

    if [[ -z "$found_repo" ]]; then
        fail_actor="unknown"
        if [[ -n "$organ_name" ]]; then
            fail_actor="$organ_name"
        fi

        fail_title="${fail_actor} SOURCE BUILD FAILED"
        list_check="none"
        if [[ -n "$pool_lista" ]]; then
            list_check="$pool_lista"
        fi

        body_error=$(printf '%s\n\nTarget file (%s) was not found in any candidate repository.\nChecked candidates: %s\nWorkflow: %s (#%s)' \
            "$fail_title" \
            "$based_path" \
            "$list_check" \
            "${GITHUB_WORKFLOW:-Update Repository Sources}" \
            "${GITHUB_RUN_NUMBER:-0}")

        echo "::error::${fail_title}: ${based_path} not found in any candidate repository." >&2

        if declare -F send_telegram_nofitication >/dev/null 2>&1; then
            send_telegram_nofitication "$body_error" || true
        fi

        return 1
    fi

    based_body=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        "${auth_args[@]}" \
        "https://api.github.com/repos/${found_repo}/contents/${based_path}")

    if [[ -z "${based_body//[[:space:]]/}" ]]; then
        echo "::error::Target file (${based_path}) in ${found_repo} is empty." >&2
        return 1
    fi

    block_body=$(curl -fsSL \
        -H "Accept: application/vnd.github.raw+json" \
        "${auth_args[@]}" \
        "https://api.github.com/repos/${found_repo}/contents/${block_path}" 2>/dev/null || true)

    if [[ -z "${block_body//[[:space:]]/}" ]]; then
        echo "::warning::Filter file (${block_path}) in ${found_repo} is empty or not found."
        block_body=""
    fi

    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        eof_tokena="EOF_VERAPOL_${RANDOM}_${RANDOM}"
        {
            printf 'distro_dirs=%s\n' "$found_repo"
            printf 'distro_pack<<%s\n%s\n%s\n' "$eof_tokena" "$based_body" "$eof_tokena"
            printf 'filter_pack<<%s\n%s\n%s\n' "$eof_tokena" "$block_body" "$eof_tokena"
        } >> "$GITHUB_OUTPUT"
    fi

    export DISTRO_DIRS="$found_repo"
    export DISTRO_PACK="$based_body"
    export FILTER_PACK="$block_body"
    export TARGET_REPOS="$clean_path"

    if [[ -n "$auth_heada" ]]; then
        echo "Repository check complete: ${found_repo} (auth: ${auth_heada})"
    else
        echo "Repository check complete: ${found_repo}"
    fi

    mkdir -p /tmp/verapol-out
    verapol_source_repository_refine "/tmp/verapol-out/refine.txt"
    verapol_source_repository_corest "/tmp/verapol-out/corest.txt" "/tmp/verapol-out/refine.txt"
    verapol_source_repository_auxile "/tmp/verapol-out/auxile.txt" "/tmp/verapol-out/refine.txt"
    verapol_source_repository_pooler "/tmp/verapol-out/pooler.txt" "/tmp/verapol-out/corest.txt" "/tmp/verapol-out/auxile.txt"
    verapol_source_repository_commit \
        "/tmp/verapol-out/based.txt" \
        "/tmp/verapol-out/corest.txt" \
        "/tmp/verapol-out/auxile.txt" \
        "/tmp/verapol-out/refine.txt" \
        "/tmp/verapol-out/pooler.txt"
}


verapol_source_repository_refine() {

    local out_filea="${1:-/tmp/verapol-out/refine.txt}"
    local raw_based="${DISTRO_PACK:-}"
    local raw_block="${FILTER_PACK:-}"
    local tmp_based="$(mktemp)"
    local tmp_block="$(mktemp)"

    printf '%s\n' "$raw_based" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | (grep -v '^$' || true) \
        | LC_ALL=C sort -u > "$tmp_based"

    printf '%s\n' "$raw_block" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | (grep -v '^$' || true) \
        | LC_ALL=C sort -u > "$tmp_block"

    mkdir -p "$(dirname "$out_filea")"
    LC_ALL=C sort -u "$tmp_based" "$tmp_block" > "$out_filea"

    rm -f "$tmp_based" "$tmp_block"
    echo "Generated refine.txt ($(wc -l < "$out_filea") entries) -> ${out_filea}"
}


verapol_source_repository_corest() {

    local out_filea="${1:-/tmp/verapol-out/corest.txt}"
    local ref_filea="${2:-/tmp/verapol-out/refine.txt}"

    if [[ ! -f "$ref_filea" ]]; then
        verapol_source_repository_refine "$ref_filea"
    fi

    local tmp_packa="$(mktemp)"
    local tmp_refna="$(mktemp)"

    pacman -Sy --noconfirm >/dev/null
    pacman -Slq "core" | LC_ALL=C sort -u > "$tmp_packa"
    LC_ALL=C sort -u "$ref_filea" > "$tmp_refna"

    mkdir -p "$(dirname "$out_filea")"
    LC_ALL=C comm -23 "$tmp_packa" "$tmp_refna" > "$out_filea"

    rm -f "$tmp_packa" "$tmp_refna"
    echo "Generated corest.txt ($(wc -l < "$out_filea") packages) -> ${out_filea}"
}


verapol_source_repository_auxile() {

    local out_filea="${1:-/tmp/verapol-out/auxile.txt}"
    local ref_filea="${2:-/tmp/verapol-out/refine.txt}"

    if [[ ! -f "$ref_filea" ]]; then
        verapol_source_repository_refine "$ref_filea"
    fi

    local tmp_packa="$(mktemp)"
    local tmp_refna="$(mktemp)"

    pacman -Sy --noconfirm >/dev/null
    pacman -Slq "extra" | LC_ALL=C sort -u > "$tmp_packa"
    LC_ALL=C sort -u "$ref_filea" > "$tmp_refna"

    mkdir -p "$(dirname "$out_filea")"
    LC_ALL=C comm -23 "$tmp_packa" "$tmp_refna" > "$out_filea"

    rm -f "$tmp_packa" "$tmp_refna"
    echo "Generated auxile.txt ($(wc -l < "$out_filea") packages) -> ${out_filea}"
}


verapol_source_repository_pooler() {

    local out_filea="${1:-/tmp/verapol-out/pooler.txt}"
    local cor_filea="${2:-/tmp/verapol-out/corest.txt}"
    local aux_filea="${3:-/tmp/verapol-out/auxile.txt}"
    local raw_based="${DISTRO_PACK:-}"
    local tmp_based="$(mktemp)"
    local tmp_corst="$(mktemp)"
    local tmp_auxst="$(mktemp)"

    printf '%s\n' "$raw_based" \
        | tr -d '\r' \
        | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | (grep -v '^$' || true) \
        | LC_ALL=C sort -u > "$tmp_based"

    : > "$tmp_corst"
    if [[ -f "$cor_filea" ]]; then
        LC_ALL=C sort -u "$cor_filea" > "$tmp_corst"
    fi

    : > "$tmp_auxst"
    if [[ -f "$aux_filea" ]]; then
        LC_ALL=C sort -u "$aux_filea" > "$tmp_auxst"
    fi

    mkdir -p "$(dirname "$out_filea")"
    LC_ALL=C sort -u "$tmp_based" "$tmp_corst" "$tmp_auxst" > "$out_filea"

    rm -f "$tmp_based" "$tmp_corst" "$tmp_auxst"
    echo "Generated pooler.txt ($(wc -l < "$out_filea") packages) -> ${out_filea}"
}


verapol_source_repository_commit() {

    local bas_filea="${1:-/tmp/verapol-out/based.txt}"
    local cor_filea="${2:-/tmp/verapol-out/corest.txt}"
    local aux_filea="${3:-/tmp/verapol-out/auxile.txt}"
    local ref_filea="${4:-/tmp/verapol-out/refine.txt}"
    local pol_filea="${5:-/tmp/verapol-out/pooler.txt}"
    local repo_desta="${DISTRO_DIRS:-}"
    local path_desta="${TARGET_REPOS:-${CUSTOM_REPO:-source}}"
    local auth_token="${GITHUB_KEYS:-${GITHUB_TOKEN:-}}"
    local flag_cmta="${COMMIT_REPOS:-${COMMIT_NOWS:-true}}"
    local name_autha="${AUTHOR_NAMES:-${AUTHOR_NAME:-almuhdilkarim}}"
    local mail_autha="${AUTHOR_MAILS:-${AUTHOR_MAIL:-null@yuros.org}}"
    local clean_path="${path_desta#/}"
    clean_path="${clean_path%/}"
    if [[ -z "$clean_path" ]]; then
        clean_path="source"
    fi

    local raw_baseda="${DISTRO_PACK:-}"
    local work_diraa=""

    if [[ "$flag_cmta" != "true" ]]; then
        echo "Skipping commit/push because commit_changes is '$flag_cmta'."
        return 0
    fi

    if [[ -z "$repo_desta" ]]; then
        echo "::error::DISTRO_DIRS is empty; cannot commit source files." >&2
        return 1
    fi

    if [[ -z "$auth_token" ]]; then
        echo "::error::GITHUB_KEYS / GITHUB_TOKEN is empty; cannot push to ${repo_desta}." >&2
        return 1
    fi

    if [[ -z "${name_autha//[[:space:]]/}" ]]; then
        name_autha="almuhdilkarim"
    fi

    if [[ -z "${mail_autha//[[:space:]]/}" ]]; then
        mail_autha="null@yuros.org"
    fi

    if [[ ! -f "$ref_filea" ]]; then
        verapol_source_repository_refine "$ref_filea"
    fi

    if [[ ! -f "$bas_filea" ]]; then
        mkdir -p "$(dirname "$bas_filea")"
        printf '%s\n' "$raw_baseda" \
            | tr -d '\r' \
            | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
            | (grep -v '^$' || true) \
            | LC_ALL=C sort -u > "$bas_filea"
    fi

    if [[ ! -f "$cor_filea" ]]; then
        verapol_source_repository_corest "$cor_filea" "$ref_filea"
    fi

    if [[ ! -f "$aux_filea" ]]; then
        verapol_source_repository_auxile "$aux_filea" "$ref_filea"
    fi

    if [[ ! -f "$pol_filea" ]]; then
        verapol_source_repository_pooler "$pol_filea" "$cor_filea" "$aux_filea"
    fi

    work_diraa="$(mktemp -d)"
    git clone --depth=1 "https://x-access-token:${auth_token}@github.com/${repo_desta}.git" "${work_diraa}/repo"

    mkdir -p "${work_diraa}/repo/${clean_path}"
    cp -f "$bas_filea" "${work_diraa}/repo/${clean_path}/based.txt"
    cp -f "$cor_filea" "${work_diraa}/repo/${clean_path}/corest.txt"
    cp -f "$aux_filea" "${work_diraa}/repo/${clean_path}/auxile.txt"
    cp -f "$ref_filea" "${work_diraa}/repo/${clean_path}/refine.txt"
    cp -f "$pol_filea" "${work_diraa}/repo/${clean_path}/pooler.txt"

    (
        cd "${work_diraa}/repo"
        git config user.name "$name_autha"
        git config user.email "$mail_autha"

        git add \
            "${clean_path}/based.txt" \
            "${clean_path}/corest.txt" \
            "${clean_path}/auxile.txt" \
            "${clean_path}/refine.txt" \
            "${clean_path}/pooler.txt"

        if git diff --cached --quiet; then
            echo "No changes detected in ${clean_path}/ for ${repo_desta}."
        else
            git commit -m "chore(${clean_path}): update based.txt, corest.txt, auxile.txt, refine.txt, and pooler.txt"
            git push origin HEAD
            echo "Pushed based.txt, corest.txt, auxile.txt, refine.txt, and pooler.txt to ${repo_desta} (${clean_path}/)."
        fi
    )

    rm -rf "$work_diraa"
}