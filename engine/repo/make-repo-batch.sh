#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Safe batch runner for Make Pool Repo with trial mode (no cool-down + auto-stop after max_runs)

set -euo pipefail

_batch_resolve_base_dir() {
    local script_dir repo_root

    script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    repo_root="$(git rev-parse --show-toplevel 2>/dev/null || true)"

    if [[ -n "$repo_root" && -d "${repo_root}/engine" ]]; then
        printf '%s' "$repo_root"
        return 0
    fi

    if [[ -d "${script_dir}/../.." && -d "${script_dir}/../../engine" ]]; then
        (cd -- "${script_dir}/../.." && pwd)
        return 0
    fi

    pwd
}

_batch_load_helpers() {
    local base_dir="$1"
    local f
    local files=(
        "${base_dir}/engine/make/make-repo-pool.sh"
        "${base_dir}/engine/help/send-tele-sign.sh"
        "${base_dir}/engine/help/wait-task-help.sh"
    )

    for f in "${files[@]}"; do
        if [[ ! -f "$f" ]]; then
            echo "Error: required helper script not found: $f" >&2
            return 1
        fi
        chmod +x "$f"
        # shellcheck source=/dev/null
        source "$f"
    done
}

repo_run_safe_batch() {
    local base_dir repo_root pack_dir list_file pool_script
    local start_ts now_ts line_no built last_line_processed stop_reason
    local clean_pkg next_start_line next_run_no chained next_wait_min next_chain_state
    local next_inputs_json outer_payload message

    base_dir="$(_batch_resolve_base_dir)"
    _batch_load_helpers "$base_dir"

    local org_name="${github_orgs_names:-${github_repo_owner:-}}"
    local target_list="${target:-extra}"
    local start_idx="${start_line:-1}"
    local max_repos="${repo_count:-10}"
    local step_delay="${delay_sec:-6}"
    local max_sec="${max_runtime_sec:-420}"
    local cool_down_min="${cool_down_minutes:-5}"
    local trial_max_runs="${max_runs:-0}"
    local run_seq="${current_run:-1}"
    local chain_enabled="${auto_chain:-false}"
    local pack_run_id="${pool_run_id:-}"
    local gh_token="${GITHUB_TOKEN:-}"
    local gh_repo="${GITHUB_REPOSITORY:-}"
    local gh_ref="${GITHUB_REF_NAME:-main}"

    if [[ -z "$org_name" ]]; then
        echo "Error: github_orgs_names (org) or github_repo_owner is required." >&2
        return 1
    fi

    repo_root="$(git rev-parse --show-toplevel 2>/dev/null || printf '%s' "$base_dir")"
    rm -rf "${repo_root}/.git/repos"
    pack_dir="${repo_root}/.git/pack"

    if [[ ! -f "${pack_dir}/core.txt" || ! -f "${pack_dir}/extra.txt" || ! -f "${pack_dir}/cover.txt" ]]; then
        pool_script="${base_dir}/engine/pool/pool-pack-name.sh"
        if [[ ! -f "$pool_script" ]]; then
            echo "Error: pool script not found: $pool_script" >&2
            return 1
        fi
        chmod +x "$pool_script"
        # shellcheck source=/dev/null
        source "$pool_script"
        pool_pack_getall "${pack_dir}/core.txt" "${pack_dir}/extra.txt" "${pack_dir}/cover.txt" "--sync"
    fi

    list_file="${pack_dir}/${target_list}.txt"
    if [[ ! -f "$list_file" ]]; then
        echo "Error: list file not found: $list_file" >&2
        return 1
    fi

    start_ts="$(date +%s)"
    line_no=0
    built=0
    last_line_processed=$((start_idx - 1))
    stop_reason="completed"

    while IFS= read -r pkg || [[ -n "$pkg" ]]; do
        clean_pkg="$(_repo_clean_pkg_name "$pkg")"
        [[ -z "$clean_pkg" || "$clean_pkg" == \#* ]] && continue

        line_no=$((line_no + 1))
        if (( line_no < start_idx )); then
            continue
        fi

        if (( max_repos > 0 && built >= max_repos )); then
            stop_reason="repo_count_reached"
            break
        fi

        now_ts="$(date +%s)"
        if (( max_sec > 0 && (now_ts - start_ts) >= max_sec )); then
            stop_reason="max_runtime_reached"
            break
        fi

        if ! repo_make_one "$clean_pkg" "$target_list"; then
            stop_reason="api_or_git_error"
            echo "Breaking run cleanly on line ${line_no} (${clean_pkg})" >&2
            break
        fi

        built=$((built + 1))
        last_line_processed="$line_no"

        if (( step_delay > 0 )); then
            sleep "$step_delay"
        fi
    done < "$list_file"

    next_start_line=$((last_line_processed + 1))
    next_run_no=$((run_seq + 1))
    chained="false"

    if [[ "$chain_enabled" == "true" && "$built" -gt 0 && ( "$stop_reason" == "repo_count_reached" || "$stop_reason" == "max_runtime_reached" ) ]]; then
        if (( trial_max_runs > 0 && run_seq >= trial_max_runs )); then
            stop_reason="trial_finished_stopped"
            chain_enabled="false"
            echo "Trial finished (${run_seq}/${trial_max_runs}). Runs turned off (auto_chain=false)."
        else
            if [[ -z "$gh_token" || -z "$gh_repo" ]]; then
                echo "Error: GITHUB_TOKEN and GITHUB_REPOSITORY are required for auto_chain." >&2
                return 1
            fi

            if (( trial_max_runs > 0 )); then
                next_wait_min="0"
                if (( next_run_no >= trial_max_runs )); then
                    next_chain_state="false"
                else
                    next_chain_state="true"
                fi
            else
                next_wait_min="$cool_down_min"
                next_chain_state="true"
            fi

            next_inputs_json=$(jq -cn \
                --arg org "$org_name" \
                --arg repo_count "$max_repos" \
                --arg target "$target_list" \
                --arg start_line "$next_start_line" \
                --arg delay_sec "$step_delay" \
                --arg max_runtime_sec "$max_sec" \
                --arg cool_down_minutes "$cool_down_min" \
                --arg max_runs "$trial_max_runs" \
                --arg current_run "$next_run_no" \
                --arg auto_chain "$next_chain_state" \
                --arg fetch_arch_desc "${fetch_arch_desc:-false}" \
                --arg pool_run_id "$pack_run_id" \
                '{
                    org: $org,
                    repo_count: $repo_count,
                    target: $target,
                    start_line: $start_line,
                    delay_sec: $delay_sec,
                    max_runtime_sec: $max_runtime_sec,
                    cool_down_minutes: $cool_down_min,
                    max_runs: $max_runs,
                    current_run: $current_run,
                    auto_chain: $auto_chain,
                    fetch_arch_desc: $fetch_arch_desc,
                    pool_run_id: $pool_run_id
                }')

            outer_payload=$(jq -cn \
                --arg ref "$gh_ref" \
                --arg workflow_file "make-repo.yml" \
                --arg wait_minutes "$next_wait_min" \
                --arg inputs_json "$next_inputs_json" \
                --arg queue_group "make-repo-${org_name}" \
                '{
                    ref: $ref,
                    inputs: {
                        workflow_file: $workflow_file,
                        wait_minutes: $wait_minutes,
                        ref: $ref,
                        inputs_json: $inputs_json,
                        queue_group: $queue_group
                    }
                }')

            curl -fsSL -X POST \
                -H "Authorization: Bearer ${gh_token}" \
                -H "Accept: application/vnd.github+json" \
                "https://api.github.com/repos/${gh_repo}/actions/workflows/wat-task.yml/dispatches" \
                -d "$outer_payload" >/dev/null
            chained="true"
        fi
    fi

    message=$(printf "ORG REPOS BATCH DONE\n\nOrg: %s\nTarget: %s\nRun: %s/%s\nStart Line: %s\nBuilt: %s\nStop Reason: %s\nNext Start Line: %s\nAuto-Chain State: %s\nAuto-Chained: %s\n" \
        "$org_name" \
        "$target_list" \
        "$run_seq" \
        "$trial_max_runs" \
        "$start_idx" \
        "$built" \
        "$stop_reason" \
        "$next_start_line" \
        "$chain_enabled" \
        "$chained")

    if command -v send_tele >/dev/null 2>&1; then
        send_tele "$message"
    else
        printf '%s\n' "$message"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    repo_run_safe_batch
fi