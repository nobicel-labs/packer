#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>

set -euo pipefail

MARK_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENGINE_DIR="${ENGINE_DIR:-$(cd -- "${MARK_SCRIPT_DIR}/.." && pwd)}"

ws_root="${TMPDIR:-/tmp}/pool-repo-workspace"
rep_base_dir="${rep_base_dir:-${ws_root}/repos}"

PACK_NAME="${PACK_NAME:-extra}"
START_LINE="${START_LINE:-1}"
MAX_REPOS="${MAX_REPOS:-0}"
README_FILE="${README_FILE:-README.md}"
COMMIT_CHANGES="${COMMIT_CHANGES:-false}"
SLEEP_SEC="${SLEEP_SEC:-1}"

github_orgs_names="${github_orgs_names:-${github_repo_owner:-}}"
github_repo_token="${github_repo_token:-${GH_TOKEN:-}}"
repo_name_prefixs="${repo_name_prefixs:-${REPO_PREFIX:-}}"

GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-Al Muhdil Karim}"
GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-null@yuros.org}"

if ! command -v curl >/dev/null 2>&1; then
    echo "Error: curl is required." >&2
    exit 1
fi

_mark_clean_pkg_name() {
    local name="$1"
    printf '%s' "$name" | tr -d '\r' | xargs
}

_mark_sanitize_repo_name() {
    local name="$1"
    name="$(_mark_clean_pkg_name "$name")"

    name="$(printf '%s' "$name" | sed -E 's/\++/ -plus- /g; s/[^A-Za-z0-9._-]+/-/g')"
    name="$(printf '%s' "$name" | xargs | tr ' ' '-')"
    name="$(printf '%s' "$name" | sed -E 's/-{2,}/-/g; s/^-+|-+$//g')"

    printf '%s' "$name"
}

_mark_detect_repo_root() {
    local repo_root
    repo_root="$(git -C "$MARK_SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
    if [[ -n "$repo_root" ]]; then
        printf '%s' "$repo_root"
        return 0
    fi
    (cd -- "${ENGINE_DIR}/.." && pwd)
}

_mark_detect_default_org() {
    if [[ -n "${GITHUB_REPOSITORY_OWNER:-}" ]]; then
        printf '%s' "$GITHUB_REPOSITORY_OWNER"
        return 0
    fi

    local repo_root remote_url
    repo_root="$(_mark_detect_repo_root)"
    remote_url="$(git -C "$repo_root" remote get-url origin 2>/dev/null || true)"
    if [[ "$remote_url" =~ github\.com[:/]([^/]+)/[^/]+(\.git)?$ ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    fi
}

_mark_resolve_pack_list_file() {
    local repo_root="$1"
    local pack_name="$2"

    if [[ -n "${LIST_FILE:-}" ]]; then
        printf '%s' "$LIST_FILE"
        return 0
    fi

    local staged_file="${repo_root}/staged/arch/${pack_name}.txt"
    local legacy_file="${repo_root}/.git/pack/${pack_name}.txt"

    if [[ -f "$staged_file" ]]; then
        printf '%s' "$staged_file"
        return 0
    fi

    if [[ -f "$legacy_file" ]]; then
        printf '%s' "$legacy_file"
        return 0
    fi

    printf '%s' "$staged_file"
}

_mark_has_make_json() {
    local pkg_name="$1"
    local repo_label="$2"
    local sanitized_name org_repo_name target_org readme_dir repo_root

    sanitized_name="$(_mark_sanitize_repo_name "$pkg_name")"
    org_repo_name="${repo_name_prefixs}${sanitized_name}"
    readme_dir="$(dirname -- "$README_FILE")"
    repo_root="$(_mark_detect_repo_root)"

    local local_candidates=(
        "${readme_dir}/configs/make.json"
        "${rep_base_dir}/${repo_label}/${sanitized_name}/configs/make.json"
        "${repo_root}/${org_repo_name}/configs/make.json"
    )

    local candidate
    for candidate in "${local_candidates[@]}"; do
        if [[ -f "$candidate" ]]; then
            echo "Skipping '${pkg_name}': found local '${candidate}'."
            return 0
        fi
    done

    target_org="${github_orgs_names:-${GH_ORG:-$(_mark_detect_default_org || true)}}"
    if [[ -n "$target_org" && -n "$github_repo_token" ]]; then
        local status_code
        status_code=$(curl -sS -o /dev/null -w "%{http_code}" \
            -H "Authorization: Bearer ${github_repo_token}" \
            -H "Accept: application/vnd.github+json" \
            -H "X-GitHub-Api-Version: 2022-11-28" \
            "https://api.github.com/repos/${target_org}/${org_repo_name}/contents/configs/make.json") || status_code="000"

        if [[ "$status_code" == "200" ]]; then
            echo "Skipping '${pkg_name}': found 'configs/make.json' in ${target_org}/${org_repo_name}."
            return 0
        fi
    fi

    return 1
}

_mark_strip_tags_and_unescape() {
    sed -E 's/<[^>]+>//g' \
        | sed -E 's/&amp;/\&/g; s/&quot;/"/g; s/&#39;/'"'"'/g; s/&lt;/</g; s/&gt;/>/g; s/&nbsp;/ /g' \
        | tr -s '[:space:]' ' ' \
        | xargs
}

_mark_extract_meta_field() {
    local html_file="$1"
    local label="$2"
    local fallback="${3:--}"
    local val

    val="$(tr '\n' ' ' < "$html_file" \
        | sed -n "s/.*<th[^>]*>[[:space:]]*${label}[[:space:]]*<\/th>[[:space:]]*<td[^>]*>\(.*\)<\/td>.*/\1/p" \
        | sed -E 's/<\/td>.*$//' \
        | _mark_strip_tags_and_unescape)"

    if [[ -z "$val" ]]; then
        printf '%s' "$fallback"
    else
        printf '%s' "$val"
    fi
}

_mark_extract_dep_section() {
    local html_file="$1"
    local heading_prefix="$2"
    local out_file="$3"

    : > "$out_file"

    tr '\n' ' ' < "$html_file" \
        | sed -E 's/>/>\n/g' \
        | awk -v prefix="$heading_prefix" '
            BEGIN {
                IGNORECASE = 1
                in_sec = 0
                in_ul = 0
                in_li = 0
                in_heading = 0
                buf = ""
                h_buf = ""
            }
            /^<h[234][^>]*>/ {
                if (in_sec == 1 && in_ul == 1) {
                    exit
                }
                in_heading = 1
                h_buf = ""
                next
            }
            in_heading == 1 {
                if ($0 ~ /^<\/h[234]>/) {
                    in_heading = 0
                    gsub(/^[[:space:]]+|[[:space:]]+$/, "", h_buf)
                    if (index(tolower(h_buf), tolower(prefix)) == 1) {
                        in_sec = 1
                    } else if (in_sec == 1) {
                        exit
                    }
                    h_buf = ""
                    next
                }
                if ($0 !~ /^</) {
                    h_buf = h_buf " " $0
                }
                next
            }
            in_sec == 1 && /^<ul[^>]*>/ {
                in_ul = 1
                next
            }
            in_sec == 1 && in_ul == 1 && /^<li[^>]*>/ {
                in_li = 1
                buf = ""
                next
            }
            in_sec == 1 && in_ul == 1 && in_li == 1 {
                if ($0 ~ /^<\/li>/) {
                    in_li = 0
                    gsub(/^[[:space:]]+|[[:space:]]+$/, "", buf)
                    gsub(/[[:space:]]+/, " ", buf)
                    if (buf != "") {
                        print buf
                    }
                    buf = ""
                    next
                }
                if ($0 !~ /^</) {
                    buf = buf " " $0
                }
                next
            }
            in_sec == 1 && in_ul == 1 && /^<\/ul>/ {
                exit
            }
        ' \
        | sed -E 's/&amp;/\&/g; s/&quot;/"/g; s/&#39;/'"'"'/g; s/&lt;/</g; s/&gt;/>/g; s/&nbsp;/ /g' \
        | awk '!seen[$0]++' > "$out_file"
}

_mark_escape_sed_repl() {
    printf '%s' "$1" | sed -e 's/[&|]/\\&/g'
}

_mark_readme_for_pkg() {
    local pkg_name="$1"
    local repo_label="$2"

    pkg_name="$(_mark_clean_pkg_name "$pkg_name")"
    [[ -z "$pkg_name" ]] && return 0

    if [[ ! -f "$README_FILE" ]]; then
        echo "Error: README file not found: '$README_FILE'" >&2
        return 1
    fi

    if _mark_has_make_json "$pkg_name" "$repo_label"; then
        return 0
    fi

    local tmp_html="" f_deps="" f_makedeps="" f_optdeps="" f_checkdeps="" f_reqby=""
    local meta_file="" dep_file="" out_file=""

    tmp_html="$(mktemp)"
    f_deps="$(mktemp)"
    f_makedeps="$(mktemp)"
    f_optdeps="$(mktemp)"
    f_checkdeps="$(mktemp)"
    f_reqby="$(mktemp)"
    meta_file="$(mktemp)"
    dep_file="$(mktemp)"
    out_file="$(mktemp)"

    trap 'rm -f -- "${tmp_html:-}" "${f_deps:-}" "${f_makedeps:-}" "${f_optdeps:-}" "${f_checkdeps:-}" "${f_reqby:-}" "${meta_file:-}" "${dep_file:-}" "${out_file:-}"' RETURN

    local fetched_repo=""
    local candidate_repo url
    for candidate_repo in "$repo_label" "extra" "core" "multilib"; do
        [[ -z "$candidate_repo" ]] && continue
        url="https://archlinux.org/packages/${candidate_repo}/x86_64/${pkg_name}/"
        if curl -fsSL --max-time 15 "$url" -o "$tmp_html" 2>/dev/null; then
            if grep -q "Description:" "$tmp_html"; then
                fetched_repo="$candidate_repo"
                break
            fi
        fi
    done

    if [[ -z "$fetched_repo" ]]; then
        echo "Warning: failed fetching Arch Linux package page for '${pkg_name}', skipping." >&2
        return 0
    fi

    local description package_lead architecture repository upstream licenses
    local maintainers package_size installed_size last_build signature_date last_updated

    description="$(_mark_extract_meta_field "$tmp_html" "Description:" "${fetched_repo} package ${pkg_name}")"
    package_lead="Arch Linux \`x86_64\` package from \`${fetched_repo}\`"
    architecture="$(_mark_extract_meta_field "$tmp_html" "Architecture:" "x86_64")"
    repository="$fetched_repo"
    upstream="$(_mark_extract_meta_field "$tmp_html" "Upstream URL:" "-")"
    licenses="$(_mark_extract_meta_field "$tmp_html" "Licenses:" "-")"
    maintainers="$(_mark_extract_meta_field "$tmp_html" "Maintainers:" "-")"
    package_size="$(_mark_extract_meta_field "$tmp_html" "Package Size:" "-")"
    installed_size="$(_mark_extract_meta_field "$tmp_html" "Installed Size:" "-")"
    last_build="$(_mark_extract_meta_field "$tmp_html" "Build Date:" "-")"
    signature_date="$(_mark_extract_meta_field "$tmp_html" "Signature Date:" "-")"
    last_updated="$(_mark_extract_meta_field "$tmp_html" "Last Updated:" "-")"

    _mark_extract_dep_section "$tmp_html" "Dependencies (" "$f_deps"
    _mark_extract_dep_section "$tmp_html" "Make Dependencies (" "$f_makedeps"
    _mark_extract_dep_section "$tmp_html" "Optional Dependencies (" "$f_optdeps"
    _mark_extract_dep_section "$tmp_html" "Check Dependencies (" "$f_checkdeps"
    _mark_extract_dep_section "$tmp_html" "Required By (" "$f_reqby"

    local c_deps c_makedeps c_optdeps c_checkdeps c_reqby max_rows cnt
    c_deps="$(wc -l < "$f_deps")"
    c_makedeps="$(wc -l < "$f_makedeps")"
    c_optdeps="$(wc -l < "$f_optdeps")"
    c_checkdeps="$(wc -l < "$f_checkdeps")"
    c_reqby="$(wc -l < "$f_reqby")"

    max_rows="$c_deps"
    for cnt in "$c_makedeps" "$c_optdeps" "$c_checkdeps" "$c_reqby"; do
        if (( cnt > max_rows )); then
            max_rows="$cnt"
        fi
    done

    cat > "$meta_file" <<EOF
| Meta              | Description   |
|-------------------|---------------|
| Architecture      | ${architecture} |
| Repository        | ${repository} |
| Upstream          | ${upstream} |
| License(s)        | ${licenses} |
| Maintainers       | ${maintainers} |
| Package Size      | ${package_size} |
| Installed Sise    | ${installed_size} |
| Last Buid         | ${last_build} |
| Signature Date    | ${signature_date} |
| Last Updated      | ${last_updated} |
EOF

    local i v1 v2 v3 v4 v5
    {
        echo "| Dependencies      | Make Dependencies   | Optional Dependencies | Check Dependencies  | Required By  |"
        echo "|-------------------|---------------------|-----------------------| --------------------| -------------|"
        for (( i = 1; i <= max_rows; i++ )); do
            v1="$(sed -n "${i}p" "$f_deps")"
            v2="$(sed -n "${i}p" "$f_makedeps")"
            v3="$(sed -n "${i}p" "$f_optdeps")"
            v4="$(sed -n "${i}p" "$f_checkdeps")"
            v5="$(sed -n "${i}p" "$f_reqby")"
            [[ -z "$v1" ]] && v1="-"
            [[ -z "$v2" ]] && v2="-"
            [[ -z "$v3" ]] && v3="-"
            [[ -z "$v4" ]] && v4="-"
            [[ -z "$v5" ]] && v5="-"
            printf '| %s | %s | %s | %s | %s |\n' "$v1" "$v2" "$v3" "$v4" "$v5"
        done
    } > "$dep_file"

    local esc_pkg esc_lead esc_desc
    esc_pkg="$(_mark_escape_sed_repl "$pkg_name")"
    esc_lead="$(_mark_escape_sed_repl "$package_lead")"
    esc_desc="$(_mark_escape_sed_repl "$description")"

    sed -e "s|\[PACKAGE_NAME\]|${esc_pkg}|g" \
        -e "s|\[PACKAGE_LEAD\]|${esc_lead}|g" \
        -e "s|\[PACKAGE_DESCRIPTION\]|${esc_desc}|g" \
        "$README_FILE" > "$out_file"

    awk -v meta_path="$meta_file" -v dep_path="$dep_file" '
        BEGIN {
            while ((getline line < meta_path) > 0) {
                meta_block = (meta_block == "" ? line : meta_block "\n" line)
            }
            close(meta_path)

            while ((getline line < dep_path) > 0) {
                dep_block = (dep_block == "" ? line : dep_block "\n" line)
            }
            close(dep_path)

            in_meta = 0
            in_dep = 0
        }
        /^\|[[:space:]]*Meta[[:space:]]*\|[[:space:]]*Description[[:space:]]*\|/ {
            print meta_block
            in_meta = 1
            next
        }
        in_meta == 1 {
            if ($0 ~ /^[[:space:]]*\|/) next
            in_meta = 0
        }
        /^\|[[:space:]]*Dependencies[[:space:]]*\|[[:space:]]*Make Dependencies[[:space:]]*\|/ {
            print dep_block
            in_dep = 1
            next
        }
        in_dep == 1 {
            if ($0 ~ /^[[:space:]]*\|/) next
            in_dep = 0
        }
        {
            print $0
        }
    ' "$out_file" > "$README_FILE"

    echo "Updated ${README_FILE} for '${pkg_name}' (${max_rows} dep rows) from https://archlinux.org/packages/${fetched_repo}/x86_64/${pkg_name}/"
}

_mark_run_staged_pack() {
    local pack_name="${1:-$PACK_NAME}"
    local start_idx="${2:-$START_LINE}"
    local max_count="${3:-$MAX_REPOS}"

    local repo_root list_file repo_label processed clean_pkg raw_line
    repo_root="$(_mark_detect_repo_root)"
    list_file="$(_mark_resolve_pack_list_file "$repo_root" "$pack_name")"
    repo_label="${REPO_LABEL:-$(basename "$list_file" .txt)}"

    if [[ ! -f "$list_file" ]]; then
        echo "Error: staged pack file not found: '$list_file' (checked staged/arch/*.txt)" >&2
        exit 1
    fi

    mapfile -t lines < <(sed -n "${start_idx},\$p" "$list_file")
    processed=0

    for raw_line in "${lines[@]:-}"; do
        clean_pkg="$(_mark_clean_pkg_name "$raw_line")"
        [[ -z "$clean_pkg" || "$clean_pkg" == \#* ]] && continue

        if (( max_count > 0 && processed >= max_count )); then
            echo "Reached MAX_REPOS (${max_count})."
            break
        fi

        _mark_readme_for_pkg "$clean_pkg" "$repo_label"
        processed=$((processed + 1))

        if (( SLEEP_SEC > 0 )); then
            sleep "$SLEEP_SEC"
        fi
    done

    echo "Completed README batch: processed ${processed} packages from ${list_file}."

    if [[ "$COMMIT_CHANGES" == "true" ]] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        if ! git diff --quiet -- "$README_FILE"; then
            git config user.name "$GIT_AUTHOR_NAME"
            git config user.email "$GIT_AUTHOR_EMAIL"
            git add "$README_FILE"
            git commit -q -m "docs: populate README from staged/${pack_name}.txt"
            git push -q
            echo "Committed and pushed changes to ${README_FILE}."
        else
            echo "No changes detected in ${README_FILE}."
        fi
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [[ -n "${1:-}" ]]; then
        _mark_readme_for_pkg "$1" "${2:-$PACK_NAME}"
    else
        _mark_run_staged_pack "$PACK_NAME" "$START_LINE" "$MAX_REPOS"
    fi
fi