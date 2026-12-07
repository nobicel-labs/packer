#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>

set -euo pipefail

PURE_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENGINE_DIR="${ENGINE_DIR:-$(cd -- "${PURE_SCRIPT_DIR}/.." && pwd)}"

# shellcheck source=engine/help/send-tele-sign.sh
[[ -f "${ENGINE_DIR}/help/send-tele-sign.sh" ]] && source "${ENGINE_DIR}/help/send-tele-sign.sh"
# shellcheck source=engine/help/wait-task-help.sh
[[ -f "${ENGINE_DIR}/help/wait-task-help.sh" ]] && source "${ENGINE_DIR}/help/wait-task-help.sh"

github_orgs_names="${github_orgs_names:-${github_repo_owner:-}}"
github_repo_token="${github_repo_token:-}"
repo_name_prefixs="${repo_name_prefixs:-}"

delete_dry_run="${delete_dry_run:-${DRY_RUN:-true}}"
delete_sleep_sec="${delete_sleep_sec:-${SLEEP_SEC:-1}}"

bots_token="${bots_token:-${BOTS_TOKEN:-${TELEGRAM_BOT_TOKEN:-}}}"
team_chats="${team_chats:-${TEAM_CHATS:-${TELEGRAM_CHAT_ID:-}}}"

_repo_trim_val() {
    local raw_in="${1:-}"
    raw_in="${raw_in//$'\r'/}"
    raw_in="${raw_in//$'\n'/}"
    printf '%s' "$raw_in" | xargs
}

bots_token="$(_repo_trim_val "$bots_token")"
team_chats="$(_repo_trim_val "$team_chats")"

_repo_send_telegram() {
    local level="$1"
    local msg_text="${2:-}"

    [[ -z "$msg_text" ]] && return 0

    if declare -f send_tele_sign >/dev/null 2>&1; then
        send_tele_sign "[${level}] make-repo-dirs: ${msg_text}" && return 0
    fi

    if [[ -z "$bots_token" || -z "$team_chats" ]]; then
        return 0
    fi

    local payload_text
    payload_text="$(printf '[%s] make-repo-dirs\n%s' "$level" "$msg_text" | cut -c 1-4000)"

    if command -v curl >/dev/null 2>&1; then
        curl -fsS --max-time 15 \
            -X POST "https://api.telegram.org/bot${bots_token}/sendMessage" \
            --data-urlencode "chat_id=${team_chats}" \
            --data-urlencode "text=${payload_text}" \
            --data-urlencode "disable_web_page_preview=true" >/dev/null 2>&1 || true
    fi
}

_repo_notify_warning() {
    local msg_text="${1:-}"
    echo "Warning: ${msg_text}" >&2
    _repo_send_telegram "WARNING" "$msg_text"
}

_repo_notify_error() {
    local msg_text="${1:-}"
    echo "Error: ${msg_text}" >&2
    _repo_send_telegram "ERROR" "$msg_text"
}

_repo_require_curl() {
    if ! command -v curl >/dev/null 2>&1; then
        _repo_notify_error "curl is required."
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

_repo_detect_repo_root() {
    local repo_root
    repo_root="$(git -C "$PURE_SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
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

_repo_github_has_make_json() {
    local org_name="$1"
    local repo_name="$2"

    _repo_require_curl

    local status_code
    status_code=$(curl -sS -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${github_repo_token}" \
        -H "Accept: application/vnd.github+json" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "https://api.github.com/repos/${org_name}/${repo_name}/contents/configs/make.json") || status_code="000"

    [[ "$status_code" == "200" ]]
}

_repo_delete_on_github_org_curl() {
    local org_name="$1"
    local repo_name="$2"

    _repo_require_curl

    if [[ "$delete_dry_run" == "true" ]]; then
        echo "[DRY-RUN] Would delete GitHub org repo: ${org_name}/${repo_name}"
        return 0
    fi

    local attempt=1
    local max_attempts=5
    local response_file header_file status_code retry_after

    while (( attempt <= max_attempts )); do
        response_file="$(mktemp)"
        header_file="$(mktemp)"

        status_code=$(curl -sS -D "$header_file" -o "$response_file" -w "%{http_code}" \
            -X DELETE \
            -H "Authorization: Bearer ${github_repo_token}" \
            -H "Accept: application/vnd.github+json" \
            -H "X-GitHub-Api-Version: 2022-11-28" \
            "https://api.github.com/repos/${org_name}/${repo_name}") || status_code="000"

        case "$status_code" in
            204)
                rm -f "$response_file" "$header_file"
                echo "Deleted GitHub org repo: ${org_name}/${repo_name}"
                return 0
                ;;
            404)
                rm -f "$response_file" "$header_file"
                _repo_notify_warning "GitHub org repo not found (404), skipping: ${org_name}/${repo_name}"
                return 0
                ;;
            429|403|500|502|503|504|000)
                retry_after=$(awk -F': ' 'tolower($1)=="retry-after"{gsub(/\r/,"");print $2}' "$header_file" | tail -n1)
                rm -f "$response_file" "$header_file"
                local wait_sec="${retry_after:-$((attempt * 5))}"
                _repo_notify_warning "Rate/server limit ($status_code) deleting ${org_name}/${repo_name}; sleeping ${wait_sec}s (attempt ${attempt}/${max_attempts})"
                if declare -f wait_task_interval >/dev/null 2>&1; then
                    wait_task_interval "$wait_sec"
                else
                    sleep "$wait_sec"
                fi
                attempt=$((attempt + 1))
                ;;
            *)
                local err_body
                err_body="$(cat "$response_file" 2>/dev/null || true)"
                rm -f "$response_file" "$header_file"
                _repo_notify_error "Failed deleting ${org_name}/${repo_name} (HTTP ${status_code}): ${err_body}"
                return 1
                ;;
        esac
    done

    _repo_notify_error "Exceeded max retries deleting ${org_name}/${repo_name}"
    return 1
}

repo_delete_one() {
    local raw_pkg="$1"

    local target_org="${github_orgs_names:-${github_repo_owner:-${GH_ORG:-$(_repo_detect_default_org || true)}}}"
    if [[ -z "$target_org" ]]; then
        _repo_notify_error "target GitHub organization is empty."
        return 1
    fi

    if [[ -z "${github_repo_token:-}" ]]; then
        _repo_notify_error "github_repo_token (ORGZ_TOKEN) is required to delete organization repositories."
        return 1
    fi

    raw_pkg="$(_repo_clean_pkg_name "$raw_pkg")"
    [[ -z "$raw_pkg" ]] && return 0

    local sanitized_repo_name org_repo_name
    sanitized_repo_name="$(_repo_sanitize_repo_name "$raw_pkg")"
    org_repo_name="${repo_name_prefixs}${sanitized_repo_name}"

    if _repo_github_has_make_json "$target_org" "$org_repo_name"; then
        _repo_notify_warning "Skipping deletion: found 'configs/make.json' in ${target_org}/${org_repo_name}"
        return 0
    fi

    _repo_delete_on_github_org_curl "$target_org" "$org_repo_name"
}

repo_delete_pack() {
    local pack_name="${1:-${PACK_NAME:-extra}}"
    local start_idx="${2:-${START_LINE:-1}}"
    local max_count="${3:-${MAX_REPOS:-0}}"
    local sleep_sec="${4:-${delete_sleep_sec:-1}}"

    local repo_root list_file line_num processed clean_pkg
    repo_root="$(_repo_detect_repo_root)"
    list_file="$(_repo_resolve_pack_list_file "$repo_root" "$pack_name")"

    github_orgs_names="${github_orgs_names:-${GH_ORG:-$(_repo_detect_default_org || true)}}"
    github_repo_token="${github_repo_token:-${GH_TOKEN:-}}"
    repo_name_prefixs="${repo_name_prefixs:-${REPO_PREFIX:-}}"
    delete_dry_run="${delete_dry_run:-${DRY_RUN:-true}}"

    if [[ ! -f "$list_file" ]]; then
        _repo_notify_error "pack list file not found: '$list_file' (checked staged/arch/*.txt)"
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

        repo_delete_one "$clean_pkg"
        processed=$((processed + 1))

        if (( sleep_sec > 0 )); then
            if declare -f wait_task_interval >/dev/null 2>&1; then
                wait_task_interval "$sleep_sec"
            else
                sleep "$sleep_sec"
            fi
        fi
    done < "$list_file"

    echo "Completed delete batch: processed ${processed} entries from ${list_file} (dry_run=${delete_dry_run})."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [[ -n "${1:-}" ]]; then
        repo_delete_one "$1"
    else
        repo_delete_pack "${PACK_NAME:-extra}" "${START_LINE:-1}" "${MAX_REPOS:-0}" "${delete_sleep_sec:-1}"
    fi
fi
