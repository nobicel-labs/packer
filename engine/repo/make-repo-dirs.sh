#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>

set -euo pipefail

REPO_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENGINE_DIR="${ENGINE_DIR:-$(cd -- "${REPO_SCRIPT_DIR}/.." && pwd)}"

# shellcheck source=engine/help/send-tele-sign.sh
[[ -f "${ENGINE_DIR}/help/send-tele-sign.sh" ]] && source "${ENGINE_DIR}/help/send-tele-sign.sh"
# shellcheck source=engine/help/wait-task-help.sh
[[ -f "${ENGINE_DIR}/help/wait-task-help.sh" ]] && source "${ENGINE_DIR}/help/wait-task-help.sh"

ws_root="${TMPDIR:-/tmp}/pool-repo-workspace"
rep_base_dir="${rep_base_dir:-${ws_root}/repos}"

template_dir="${template_dir:-}"
template_url="${template_url:-https://github.com/rozard-labs/posture.git}"
repos_branch="${repos_branch:-main}"
strip_template_workflows="${strip_template_workflows:-true}"

git_author_names="${git_author_names:-Al Muhdil Karim}"
git_author_email="${git_author_email:-null@yuros.org}"
git_cores_branch="${git_cores_branch:-main}"
git_auto_pushing="${git_auto_pushing:-true}"

github_orgs_names="${github_orgs_names:-${github_repo_owner:-}}"
github_repo_token="${github_repo_token:-}"
repo_name_prefixs="${repo_name_prefixs:-}"
repo_private_stat="${repo_private_stat:-false}"
fetch_arch_desc="${fetch_arch_desc:-true}"
repo_sleep_sec="${repo_sleep_sec:-${SLEEP_SEC:-2}}"

bots_token="${bots_token:-${BOTS_TOKEN:-${TELEGRAM_BOT_TOKEN:-}}}"
team_chats="${team_chats:-${TEAM_CHATS:-${TELEGRAM_CHAT_ID:-}}}"

repo_notif_log="${repo_notif_log:-${ws_root}/telegram-repo-events.log}"
mkdir -p "$(dirname "$repo_notif_log")"
: > "$repo_notif_log"

_repo_trim_val() {
    local raw_in="${1:-}"
    raw_in="${raw_in//$'\r'/}"
    raw_in="${raw_in//$'\n'/}"
    printf '%s' "$raw_in" | xargs
}

bots_token="$(_repo_trim_val "$bots_token")"
team_chats="$(_repo_trim_val "$team_chats")"

_repo_record_notif() {
    local event_type="${1:-INFO}"
    local org_name="${2:--}"
    local repo_name="${3:-unknown}"
    local detail="${4:-}"

    local line_entry
    line_entry="[${event_type}] ${org_name}/${repo_name}"
    if [[ -n "$detail" ]]; then
        line_entry="${line_entry} - ${detail}"
    fi

    printf '%s\n' "$line_entry" >> "$repo_notif_log"
}

_repo_notify_duplicate() {
    local org_name="$1"
    local repo_name="$2"
    local detail="${3:-Repository already exists (HTTP 422)}"

    echo "Warning: duplicate repo ${org_name}/${repo_name} (${detail})" >&2
    _repo_record_notif "DUPLICATE REPO" "$org_name" "$repo_name" "$detail"
}

_repo_notify_create_failed() {
    local org_name="$1"
    local repo_name="$2"
    local detail="${3:-Failed creating repository}"

    echo "Error: failed creating repo ${org_name}/${repo_name} (${detail})" >&2
    _repo_record_notif "REPO CREATE FAILED" "$org_name" "$repo_name" "$detail"
}

_repo_flush_telegram() {
    local header_label="${1:-make-repo-dirs}"

    if [[ ! -s "$repo_notif_log" ]]; then
        return 0
    fi

    local total_items shown_items extra_count body_text payload_text
    total_items="$(wc -l < "$repo_notif_log" | xargs)"
    shown_items="$(head -n 30 "$repo_notif_log")"
    body_text="$shown_items"

    if (( total_items > 30 )); then
        extra_count=$((total_items - 30))
        body_text="${body_text}
...and ${extra_count} more"
    fi

    payload_text="$(printf '%s (total: %s)\n%s' "$header_label" "$total_items" "$body_text" | cut -c 1-4000)"

    if declare -f send_tele_sign >/dev/null 2>&1; then
        send_tele_sign "$payload_text" && {
            : > "$repo_notif_log"
            return 0
        }
    fi

    if [[ -z "$bots_token" || -z "$team_chats" ]]; then
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        return 0
    fi

    curl -fsS --max-time 15 \
        -X POST "https://api.telegram.org/bot${bots_token}/sendMessage" \
        --data-urlencode "chat_id=${team_chats}" \
        --data-urlencode "text=${payload_text}" \
        --data-urlencode "disable_web_page_preview=true" >/dev/null 2>&1 || true

    : > "$repo_notif_log"
}

_repo_wait_interval() {
    local sec="${1:-1}"
    if declare -f wait_task_interval >/dev/null 2>&1; then
        wait_task_interval "$sec"
    else
        sleep "$sec"
    fi
}

_repo_require_curl() {
    if ! command -v curl >/dev/null 2>&1; then
        echo "Error: curl is required." >&2
        return 1
    fi
}

_repo_require_git() {
    if ! command -v git >/dev/null 2>&1; then
        echo "Error: git is required." >&2
        return 1
    fi
}

_repo_clean_pkg_name() {
    local name="$1"
    printf '%s' "$name" | tr -d '\r' | xargs
}

_repo_sanitize_repo_name() {
    local name="$1"
    name="$(_repo_clean_pkg_name "$name")"

    name="$(printf '%s' "$name" | sed -E 's/\++/ -plus- /g; s/[^A-Za-z0-9._-]+/-/g')"
    name="$(printf '%s' "$name" | xargs | tr ' ' '-')"
    name="$(printf '%s' "$name" | sed -E 's/-{2,}/-/g; s/^-+|-+$//g')"

    printf '%s' "$name"
}

_repo_json_escape() {
    local str="$1"
    str="${str//\\/\\\\}"
    str="${str//\"/\\\"}"
    str="${str//$'\n'/\\n}"
    str="${str//$'\r'/}"
    printf '%s' "$str"
}

_repo_decode_html_entities() {
    sed -E 's/&amp;/\&/g; s/&quot;/"/g; s/&#39;/'"'"'/g; s/&lt;/</g; s/&gt;/>/g'
}

_repo_detect_repo_root() {
    local repo_root
    repo_root="$(git -C "$REPO_SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
    if [[ -n "$repo_root" ]]; then
        printf '%s' "$repo_root"
        return 0
    fi
    (cd -- "${ENGINE_DIR}/.." && pwd)
}

_repo_detect_default_org() {
    if [[ -n "${GITHUB_REPOSITORY_OWNER:-}" ]]; then
        printf '%s' "$GITHUB_REPOSITORY_OWNER"
        return 0
    fi

    local repo_root remote_url
    repo_root="$(_repo_detect_repo_root)"
    remote_url="$(git -C "$repo_root" remote get-url origin 2>/dev/null || true)"
    if [[ "$remote_url" =~ github\.com[:/]([^/]+)/[^/]+(\.git)?$ ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    fi
}

_repo_resolve_pack_list_file() {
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

_repo_fetch_arch_desc() {
    local pkg_name="$1"
    local repo_label="${2:-extra}"
    local fallback_desc="${repo_label} package ${pkg_name}"

    if [[ "$fetch_arch_desc" != "true" ]]; then
        printf '%s' "$fallback_desc"
        return 0
    fi

    _repo_require_curl

    local repos_to_try=("$repo_label" "extra" "core")
    local try_repo url html desc

    for try_repo in "${repos_to_try[@]}"; do
        [[ -z "$try_repo" ]] && continue
        url="https://archlinux.org/packages/${try_repo}/x86_64/${pkg_name}/"

        html="$(curl -fsSL --max-time 10 "$url" 2>/dev/null || true)"
        [[ -z "$html" ]] && continue

        desc="$(printf '%s' "$html" \
            | tr '\n' ' ' \
            | sed -n 's/.*<th[^>]*>[[:space:]]*Description:[[:space:]]*<\/th>[[:space:]]*<td[^>]*>\([^<]*\)<\/td>.*/\1/p' \
            | _repo_decode_html_entities \
            | xargs)"

        if [[ -z "$desc" ]]; then
            desc="$(printf '%s' "$html" \
                | tr '\n' ' ' \
                | sed -n 's/.*<meta[^>]*name=["'\'']description["'\''][^>]*content=["'\'']\([^"'\'']*\)["'\''].*/\1/p' \
                | _repo_decode_html_entities \
                | xargs)"
        fi

        if [[ -n "$desc" && "$desc" != "Arch Linux - Package Database" ]]; then
            printf '%s' "$desc"
            return 0
        fi
    done

    printf '%s' "$fallback_desc"
}

_repo_prepare_template() {
    _repo_require_git

    local cache_dir="${ws_root}/template-cache"
    local src_dir="${cache_dir}/src"

    if [[ -n "$template_dir" ]]; then
        if [[ ! -d "$template_dir" ]]; then
            echo "Error: template_dir not found: '$template_dir'" >&2
            return 1
        fi
        printf '%s' "$template_dir"
        return 0
    fi

    if [[ -n "$template_url" ]]; then
        mkdir -p "$cache_dir"
        if [[ ! -d "${src_dir}/.git" ]]; then
            echo "Cloning template from ${template_url} (branch: ${repos_branch})..." >&2
            if ! git clone --depth=1 --branch "$repos_branch" "$template_url" "$src_dir" >/dev/null 2>&1; then
                rm -rf "$src_dir"
                git clone --depth=1 "$template_url" "$src_dir" >/dev/null
            fi
        else
            echo "Updating cached template from ${template_url}..." >&2
            if git -C "$src_dir" fetch --depth=1 origin "$repos_branch" >/dev/null 2>&1; then
                git -C "$src_dir" reset --hard "origin/${repos_branch}" >/dev/null
            else
                git -C "$src_dir" fetch --depth=1 origin >/dev/null
                git -C "$src_dir" reset --hard FETCH_HEAD >/dev/null
            fi
        fi
        printf '%s' "$src_dir"
        return 0
    fi

    echo "Error: set template_dir (local path) or template_url (git url)." >&2
    return 1
}

_repo_create_on_github_org_curl() {
    local org_name="$1"
    local repo_name="$2"
    local description="$3"

    _repo_require_curl

    local attempt=1
    local max_attempts=5
    local escaped_name escaped_desc payload response_file header_file status_code retry_after

    escaped_name="$(_repo_json_escape "$repo_name")"
    escaped_desc="$(_repo_json_escape "$description")"
    payload=$(printf '{"name":"%s","private":%s,"description":"%s"}' \
        "$escaped_name" "$repo_private_stat" "$escaped_desc")

    while (( attempt <= max_attempts )); do
        response_file="$(mktemp)"
        header_file="$(mktemp)"

        status_code=$(curl -sS -D "$header_file" -o "$response_file" -w "%{http_code}" \
            -X POST \
            -H "Authorization: Bearer ${github_repo_token}" \
            -H "Accept: application/vnd.github+json" \
            -H "X-GitHub-Api-Version: 2022-11-28" \
            "https://api.github.com/orgs/${org_name}/repos" \
            -d "$payload") || status_code="000"

        case "$status_code" in
            201)
                rm -f "$response_file" "$header_file"
                echo "Created GitHub org repo: ${org_name}/${repo_name}"
                return 0
                ;;
            422)
                local dup_body
                dup_body="$(cat "$response_file" 2>/dev/null || true)"
                rm -f "$response_file" "$header_file"
                echo "GitHub org repo already exists (422): ${org_name}/${repo_name}"
                _repo_notify_duplicate "$org_name" "$repo_name" "HTTP 422 - ${dup_body:-repository already exists}"
                return 1
                ;;
            429|403|500|502|503|504|000)
                retry_after=$(awk -F': ' 'tolower($1)=="retry-after"{gsub(/\r/,"");print $2}' "$header_file" | tail -n1)
                local err_snippet
                err_snippet="$(cat "$response_file" 2>/dev/null || true)"
                rm -f "$response_file" "$header_file"
                local wait_sec="${retry_after:-$((attempt * 5))}"
                echo "Rate/server limit ($status_code) for ${org_name}/${repo_name}; sleeping ${wait_sec}s (attempt ${attempt}/${max_attempts})" >&2
                if (( attempt == max_attempts )); then
                    _repo_notify_create_failed "$org_name" "$repo_name" "HTTP ${status_code} after ${max_attempts} attempts: ${err_snippet}"
                fi
                _repo_wait_interval "$wait_sec"
                attempt=$((attempt + 1))
                ;;
            *)
                local err_body
                err_body="$(cat "$response_file" 2>/dev/null || true)"
                rm -f "$response_file" "$header_file"
                echo "Failed creating ${org_name}/${repo_name} (HTTP ${status_code}):" >&2
                printf '%s\n' "$err_body" >&2
                _repo_notify_create_failed "$org_name" "$repo_name" "HTTP ${status_code}: ${err_body}"
                return 1
                ;;
        esac
    done

    _repo_notify_create_failed "$org_name" "$repo_name" "Exceeded max retries (${max_attempts})"
    return 1
}

_repo_push_to_github_org() {
    local org_name="$1"
    local local_repo_dir="$2"
    local repo_name="$3"
    local remote_url

    _repo_require_git

    remote_url="https://x-access-token:${github_repo_token}@github.com/${org_name}/${repo_name}.git"

    if git -C "$local_repo_dir" remote get-url origin >/dev/null 2>&1; then
        git -C "$local_repo_dir" remote set-url origin "$remote_url"
    else
        git -C "$local_repo_dir" remote add origin "$remote_url"
    fi

    if [[ "$git_auto_pushing" == "true" ]]; then
        git -C "$local_repo_dir" push -u origin "$git_cores_branch" --quiet
        echo "Pushed initial template -> ${org_name}/${repo_name}"
    fi
}

repo_make_one() {
    local raw_pkg="$1"
    local repo_label="${2:-extra}"
    local dest_dir="${3:-}"

    local target_org="${github_orgs_names:-${github_repo_owner:-$(_repo_detect_default_org || true)}}"
    if [[ -z "$target_org" ]]; then
        echo "Error: target GitHub organization is empty." >&2
        _repo_notify_create_failed "-" "${raw_pkg:-unknown}" "Target GitHub organization is empty"
        return 1
    fi

    if [[ -z "${github_repo_token:-}" ]]; then
        echo "Error: github_repo_token (ORGZ_TOKEN) is required to create organization repositories." >&2
        _repo_notify_create_failed "$target_org" "${raw_pkg:-unknown}" "github_repo_token (ORGZ_TOKEN) is empty"
        return 1
    fi

    raw_pkg="$(_repo_clean_pkg_name "$raw_pkg")"
    if [[ -z "$raw_pkg" ]]; then
        echo "Error: package name is required." >&2
        _repo_notify_create_failed "$target_org" "unknown" "Package name is empty"
        return 1
    fi

    local sanitized_repo_name
    sanitized_repo_name="$(_repo_sanitize_repo_name "$raw_pkg")"

    if [[ -z "$dest_dir" ]]; then
        dest_dir="${rep_base_dir}/${repo_label}/${sanitized_repo_name}"
    fi

    local template_src
    template_src="$(_repo_prepare_template)"

    rm -rf "$dest_dir"
    mkdir -p "$(dirname "$dest_dir")"

    if [[ -d "${template_src}/.git" ]]; then
        git clone --quiet --no-hardlinks "$template_src" "$dest_dir"
        rm -rf "${dest_dir}/.git"
    else
        cp -a "$template_src" "$dest_dir"
        rm -rf "${dest_dir}/.git"
    fi

    if [[ "$strip_template_workflows" == "true" && -d "${dest_dir}/.github/workflows" ]]; then
        rm -rf "${dest_dir}/.github/workflows"
    fi

    while IFS= read -r -d '' file; do
        if grep -qE '__PKG_NAME__|__REPO_NAME__|__SANITIZED_PKG_NAME__' "$file" 2>/dev/null; then
            sed -i \
                -e "s|__PKG_NAME__|${raw_pkg}|g" \
                -e "s|__SANITIZED_PKG_NAME__|${sanitized_repo_name}|g" \
                -e "s|__REPO_NAME__|${repo_label}|g" \
                "$file"
        fi
    done < <(find "$dest_dir" -type f -not -path '*/.git/*' -print0)

    git -C "$dest_dir" init -q -b "$git_cores_branch" 2>/dev/null || {
        git -C "$dest_dir" init -q
        git -C "$dest_dir" checkout -q -b "$git_cores_branch"
    }
    git -C "$dest_dir" config user.name "$git_author_names"
    git -C "$dest_dir" config user.email "$git_author_email"
    git -C "$dest_dir" add -A
    git -C "$dest_dir" commit -q -m "chore: init ${raw_pkg} (${repo_label})"

    local org_repo_name="${repo_name_prefixs}${sanitized_repo_name}"
    local repo_desc
    repo_desc="$(_repo_fetch_arch_desc "$raw_pkg" "$repo_label")"

    if _repo_create_on_github_org_curl "$target_org" "$org_repo_name" "$repo_desc" \
        && _repo_push_to_github_org "$target_org" "$dest_dir" "$org_repo_name"; then
        rm -rf "$dest_dir"
    else
        rm -rf "$dest_dir"
        return 1
    fi

    echo "Done: pkg='${raw_pkg}' -> org repo '${target_org}/${org_repo_name}' (${repo_label})"
}

repo_run_pack() {
    local pack_name="${1:-${PACK_NAME:-extra}}"
    local start_idx="${2:-${START_LINE:-1}}"
    local max_count="${3:-${MAX_REPOS:-0}}"
    local sleep_sec="${4:-${repo_sleep_sec:-2}}"

    local repo_root list_file repo_label line_num processed clean_pkg
    repo_root="$(_repo_detect_repo_root)"
    list_file="$(_repo_resolve_pack_list_file "$repo_root" "$pack_name")"
    repo_label="${REPO_LABEL:-$(basename "$list_file" .txt)}"

    github_orgs_names="${github_orgs_names:-${GH_ORG:-$(_repo_detect_default_org || true)}}"
    github_repo_token="${github_repo_token:-${GH_TOKEN:-}}"
    repo_name_prefixs="${repo_name_prefixs:-${REPO_PREFIX:-}}"
    repo_private_stat="${repo_private_stat:-${REPO_PRIVATE:-false}}"

    if [[ ! -f "$list_file" ]]; then
        echo "Error: pack list file not found: '$list_file' (checked staged/arch/*.txt)" >&2
        _repo_notify_create_failed "${github_orgs_names:-'-'}" "$pack_name" "Pack list file not found: '$list_file'"
        _repo_flush_telegram "make-repo-dirs (${pack_name})"
        return 1
    fi

    line_num=0
    processed=0

    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
        line_num=$((line_num + 1))
        clean_pkg="$(_repo_clean_pkg_name "$raw_line")"
        [[ -z "$clean_pkg" || "$clean_pkg" == \#* ]] && continue

        if (( line_num < start_idx )); then
            continue
        fi

        if (( max_count > 0 && processed >= max_count )); then
            echo "Reached MAX_REPOS (${max_count}) at line ${line_num}."
            break
        fi

        repo_make_one "$clean_pkg" "$repo_label" || true
        processed=$((processed + 1))

        if (( sleep_sec > 0 )); then
            _repo_wait_interval "$sleep_sec"
        fi
    done < "$list_file"

    echo "Completed: processed ${processed} packages (${repo_label}) from ${list_file}."
    _repo_flush_telegram "make-repo-dirs (${repo_label})"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [[ -n "${1:-}" ]]; then
        repo_make_one "$1" "${2:-extra}" "${3:-}"
        _repo_flush_telegram "make-repo-dirs (${2:-extra})"
    else
        repo_run_pack "${PACK_NAME:-extra}" "${START_LINE:-1}" "${MAX_REPOS:-0}" "${repo_sleep_sec:-2}"
    fi
fi
