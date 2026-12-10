#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Helper to wait and dispatch GitHub Actions workflows via workflow_dispatch API

set -euo pipefail

_wait_json_escape() {
    local raw_str="$1"
    raw_str="${raw_str//\\/\\\\}"
    raw_str="${raw_str//\"/\\\"}"
    raw_str="${raw_str//$'\n'/\\n}"
    raw_str="${raw_str//$'\r'/\\r}"
    raw_str="${raw_str//$'\t'/\\t}"
    printf '%s' "$raw_str"
}

wait_build_dispatch_payload() {
    local ref_val="$1"
    local raw_inputs="$2"
    local escaped_ref trimmed

    trimmed="$(printf '%s' "$raw_inputs" | tr -d '[:space:]')"
    escaped_ref="$(_wait_json_escape "$ref_val")"

    if command -v jq >/dev/null 2>&1; then
        if [[ -z "$trimmed" || "$trimmed" == "{}" ]]; then
            jq -cn --arg ref "$ref_val" '{ref: $ref}'
            return 0
        fi

        if ! printf '%s' "$raw_inputs" | jq -e 'type == "object"' >/dev/null 2>&1; then
            echo "Error: inputs_json must be a valid JSON object" >&2
            return 1
        fi

        jq -cn --arg ref "$ref_val" --argjson inp "$raw_inputs" '
            {
                ref: $ref,
                inputs: (
                    $inp | with_entries(
                        .value = (
                            if (.value | type) == "boolean" then .value
                            elif (.value | type) == "string" then .value
                            else (.value | tostring)
                            end
                        )
                    )
                )
            }
        '
        return 0
    fi

    if [[ -z "$trimmed" || "$trimmed" == "{}" ]]; then
        printf '{"ref":"%s"}' "$escaped_ref"
        return 0
    fi

    if [[ "$trimmed" != \{* || "$trimmed" != *\} ]]; then
        echo "Error: inputs_json must be a JSON object" >&2
        return 1
    fi

    printf '{"ref":"%s","inputs":%s}' "$escaped_ref" "$raw_inputs"
}

wait_and_dispatch_workflow() {
    local workflow_file="${1:-make-pool-repo.yml}"
    local wait_minutes="${2:-5}"
    local target_ref="${3:-}"
    local inputs_json="${4:-{\}}"
    local gh_token="${ght_token_x:-${github_token:-${GITHUB_TOKEN:-}}}"
    local gh_repo="${github_repo:-${GITHUB_REPOSITORY:-}}"
    local default_ref="${github_refn:-${github_ref:-${GITHUB_REF_NAME:-main}}}"

    if [[ -z "$gh_token" || -z "$gh_repo" ]]; then
        echo "Error: ght_token_x / GITHUB_TOKEN and github_repo / GITHUB_REPOSITORY are required." >&2
        return 1
    fi

    if [[ ! "$wait_minutes" =~ ^[0-9]+$ ]]; then
        echo "Error: wait_minutes must be a non-negative integer, got '$wait_minutes'" >&2
        return 1
    fi

    local wait_sec=$(( wait_minutes * 60 ))
    if (( wait_sec > 0 )); then
        echo "Waiting ${wait_minutes} minute(s) (${wait_sec}s) before dispatching ${workflow_file}..."
        sleep "$wait_sec"
    fi

    local ref_to_use="${target_ref:-$default_ref}"
    local payload
    payload="$(wait_build_dispatch_payload "$ref_to_use" "$inputs_json")"

    curl -fsSL -X POST \
        -H "Authorization: Bearer ${gh_token}" \
        -H "Accept: application/vnd.github+json" \
        "https://api.github.com/repos/${gh_repo}/actions/workflows/${workflow_file}/dispatches" \
        -d "$payload" >/dev/null

    echo "Dispatched '${workflow_file}' on ref='${ref_to_use}' after ${wait_minutes}m wait."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    wait_and_dispatch_workflow "${1:-make-pool-repo.yml}" "${2:-5}" "${3:-}" "${4:-{\}}"
fi