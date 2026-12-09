#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Register package name to replist.txt

set -euo pipefail


verapol_matrix_repository_replist() {

    local tgt_owner="${TARGET_ORGAN:-}"
    local src_names="${CUSTOM_REPOS:-source}"
    local pkg_title="${PACKAG_NAMES:-}"
    local ght_token="${GITHUB_TOKEN:-}"
    local work_path=""
    local repo_path=""
    local file_path=""
    local http_code=""
    local raw_b64_d=""
    local cur_lists=""
    local upd_lists=""
    local b64_encod=""
    local put_payld=""
    local put_resps=""
    local sha_value=""
    local step_loop=0
    local max_retry=8
    local wait_time=1
    local pkg_found=0
    local norm_line=""
    local -a cand_list=()

    if [[ -z "$pkg_title" ]]; then
        echo "::error::PACKAG_NAMES is empty; cannot register to replist.txt" >&2
        return 1
    fi

    if [[ -z "$ght_token" ]]; then
        echo "::error::GITHUB_TOKEN is empty; cannot update replist.txt" >&2
        return 1
    fi

    src_names="${src_names#/}"
    src_names="${src_names%/}"
    [[ -n "$src_names" ]] || src_names="source"
    file_path="${src_names}/replist.txt"

    if [[ -n "$tgt_owner" ]]; then
        cand_list+=("${tgt_owner}/${tgt_owner}.github.io")
        cand_list+=("${tgt_owner}/${src_names}")
        cand_list+=("${tgt_owner}/packers")
    fi

    for work_path in "${cand_list[@]}"; do
        http_code=$(curl -s -o /dev/null -w "%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            -H "Authorization: Bearer ${ght_token}" \
            "https://api.github.com/repos/${work_path}/contents/${file_path}" || echo "000")
        if [[ "$http_code" == "200" || "$http_code" == "404" ]]; then
            repo_path="$work_path"
            break
        fi
    done

    if [[ -z "$repo_path" ]]; then
        if [[ -n "$tgt_owner" ]]; then
            repo_path="${tgt_owner}/${tgt_owner}.github.io"
        else
            echo "::error::Target repository could not be resolved for replist.txt" >&2
            return 1
        fi
    fi

    for (( step_loop = 1; step_loop <= max_retry; step_loop++ )); do

        cur_lists=""
        sha_value=""
        pkg_found=0

        raw_b64_d=$(curl -sS -w "\n%{http_code}" \
            -H "Accept: application/vnd.github+json" \
            -H "Authorization: Bearer ${ght_token}" \
            "https://api.github.com/repos/${repo_path}/contents/${file_path}" || echo -e "\n000")

        http_code=$(printf '%s' "$raw_b64_d" | tail -n 1)
        raw_b64_d=$(printf '%s' "$raw_b64_d" | sed '$d')

        if [[ "$http_code" == "200" ]]; then
            sha_value=$(printf '%s' "$raw_b64_d" | tr -d '\r\n' | sed -n 's/.*"sha"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
            cur_lists=$(printf '%s' "$raw_b64_d" | tr -d '\r\n' | sed -n 's/.*"content"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | base64 -d 2>/dev/null || true)
        elif [[ "$http_code" != "404" ]]; then
            echo "::error::Failed to read ${repo_path}/${file_path} (HTTP ${http_code}) for ${pkg_title}" >&2
            return 1
        fi

        cur_lists=$(printf '%s\n' "$cur_lists" | tr -d '\r')

        while IFS= read -r norm_line || [[ -n "$norm_line" ]]; do
            [[ -z "$norm_line" ]] && continue
            if [[ "$norm_line" == "$pkg_title" ]]; then
                pkg_found=1
                break
            fi
        done <<< "$cur_lists"

        if [[ "$pkg_found" -eq 1 ]]; then
            echo "Package '${pkg_title}' already exists in ${repo_path}/${file_path}, skipping push."
            return 0
        fi

        if [[ -n "$cur_lists" ]]; then
            if [[ "${cur_lists: -1}" == $'\n' ]]; then
                upd_lists="${cur_lists}${pkg_title}"$'\n'
            else
                upd_lists="${cur_lists}"$'\n'"${pkg_title}"$'\n'
            fi
        else
            upd_lists="${pkg_title}"$'\n'
        fi

        b64_encod=$(printf '%s' "$upd_lists" | base64 -w 0)

        if [[ -n "$sha_value" ]]; then
            put_payld=$(printf '{"message":"chore(replist): register %s","content":"%s","sha":"%s"}' \
                "$pkg_title" "$b64_encod" "$sha_value")
        else
            put_payld=$(printf '{"message":"chore(replist): register %s","content":"%s"}' \
                "$pkg_title" "$b64_encod")
        fi

        put_resps=$(curl -sS -o /dev/null -w "%{http_code}" \
            -X PUT \
            -H "Accept: application/vnd.github+json" \
            -H "Authorization: Bearer ${ght_token}" \
            "https://api.github.com/repos/${repo_path}/contents/${file_path}" \
            -d "$put_payld")

        if [[ "$put_resps" == "200" || "$put_resps" == "201" ]]; then
            echo "Appended '${pkg_title}' into ${repo_path}/${file_path}"
            return 0
        fi

        if [[ "$put_resps" == "409" && "$step_loop" -lt "$max_retry" ]]; then
            wait_time=$(( step_loop + (RANDOM % 3) + 1 ))
            echo "Conflict (HTTP 409) updating ${file_path} for '${pkg_title}', retrying in ${wait_time}s (attempt ${step_loop}/${max_retry})..."
            sleep "$wait_time"
            continue
        fi

        echo "::error::Failed to update ${repo_path}/${file_path} (HTTP ${put_resps}) for ${pkg_title}" >&2
        return 1
    done
}