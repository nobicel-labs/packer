#!/usr/bin/env bash
set -euo pipefail

CORE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${CORE_DIR}/.." && pwd)"
OUT_DIR="${ROOT_DIR}/out"
WORK_DIR="${ROOT_DIR}/.work"
ACTIVE_FILE="${ACTIVE_FILE:-${ROOT_DIR}/staged/active.json}"



FETCHED_META="${WORK_DIR}/active-config.json"
META_FILE="${META_FILE:-${FETCHED_META}}"

STEP_FILE="/tmp/task_step.name"
ERR_LOG="/tmp/task_error.log"

mkdir -p /tmp "${OUT_DIR}" "${WORK_DIR}"
: >> "${ERR_LOG}"



read_active_file() {

    local field="$1"

    [[ -f "${ACTIVE_FILE}" ]] || {
      echo "Active state file not found: ${ACTIVE_FILE}" >&2
      return 1
    }
    jq -e 'type == "array" and length > 0' "${ACTIVE_FILE}" >/dev/null
    jq -r ".[0].${field} // empty" "${ACTIVE_FILE}"
}





return





set_step() {
  printf '%s\n' "$1" > "${STEP_FILE}"
}

current_step() {
  cat "${STEP_FILE}" 2>/dev/null || echo "Unknown Step"
}

on_err() {
  local code=$?
  local step
  step=$(current_step)
  printf '[%s] Step: %s | Exit Code: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$step" "$code" >> "${ERR_LOG}"
  exit "$code"
}

trap 'on_err' ERR
exec 2>> "${ERR_LOG}"

require_bins() {
  local bin
  for bin in "$@"; do
    command -v "$bin" >/dev/null 2>&1 || {
      echo "Missing required binary: ${bin}" >&2
      return 1
    }
  done
}

read_active_entry() {

    local field="$1"
    [[ -f "${ACTIVE_FILE}" ]] || {
      echo "Active state file not found: ${ACTIVE_FILE}" >&2
      return 1
    }
    jq -e 'type == "array" and length > 0' "${ACTIVE_FILE}" >/dev/null
    jq -r ".[0].${field} // empty" "${ACTIVE_FILE}"
}

resolve_config_path() {
  local org="$1" repo="$2" target="$3"
  if [[ -n "${CONFIG_PATH:-}" ]]; then
    printf '%s\n' "${CONFIG_PATH}"
    return 0
  fi
  local pattern="${CONFIG_PATH_PATTERN:-configs/{org}/{repo}.json}"
  pattern="${pattern//\{org\}/$org}"
  pattern="${pattern//\{repo\}/$repo}"
  pattern="${pattern//\{target\}/$target}"
  printf '%s\n' "$pattern"
}

fetch_remote_config() {
  local org="$1" repo="$2" target="$3"
  local cfg_repo="${CONFIG_REPO:-}"
  local cfg_ref="${CONFIG_REF:-}"
  local cfg_path api_url

  [[ -n "$cfg_repo" ]] || {
    echo "CONFIG_REPO is not set" >&2
    return 1
  }

  cfg_path=$(resolve_config_path "$org" "$repo" "$target")
  api_url="repos/${cfg_repo}/contents/${cfg_path}"
  [[ -n "$cfg_ref" ]] && api_url="${api_url}?ref=${cfg_ref}"

  echo "Fetching config (${cfg_path}) from ${cfg_repo}${cfg_ref:+@${cfg_ref}}..."
  gh api "$api_url" --jq '.content // empty' \
    | tr -d '\n' \
    | base64 -d > "${FETCHED_META}"

  [[ -s "${FETCHED_META}" ]] || {
    echo "Config file is empty or not found: ${cfg_repo}/${cfg_path}" >&2
    return 1
  }

  jq -e . "${FETCHED_META}" >/dev/null
  META_FILE="${FETCHED_META}"
}

meta_get() {
  local query="$1"
  [[ -f "${META_FILE}" ]] || {
    echo "Metadata file not available: ${META_FILE}" >&2
    return 1
  }
  jq -r "$query // empty" "${META_FILE}"
}

validate_meta() {
  [[ -f "${META_FILE}" ]] || {
    echo "Metadata file not found: ${META_FILE}" >&2
    return 1
  }
  jq -e . "${META_FILE}" >/dev/null

  local kind mode
  kind=$(meta_get '.kind')
  mode=$(meta_get '.source.mode')

  case "$kind" in
    make|pack|sync|appimage) ;;
    *)
      echo "Invalid kind in config: ${kind}" >&2
      return 1
      ;;
  esac

  case "$mode" in
    main|aur|aur-bin|source|appimage) ;;
    *)
      echo "Invalid source.mode in config: ${mode}" >&2
      return 1
      ;;
  esac
}

get_repo_release_version() {
  local repo="${TARGET_REPO:-}"
  [[ -n "$repo" ]] || { echo ""; return 0; }
  gh api "repos/${repo}/releases/latest" --jq '.tag_name // empty' 2>/dev/null || true
}

get_upstream_version() {
  local mode="$1" type="$2" name="$3" repo="$4"
  case "$mode" in
    main)
      echo "upstream-${name}-${type}"
      ;;
    aur|aur-bin)
      curl -fsSL "https://aur.archlinux.org/rpc/v5/info?arg[]=${name}" \
        | jq -r '.results[0].Version // empty'
      ;;
    source|appimage)
      if [[ "$repo" == */* && "$repo" != http* ]]; then
        gh api "repos/${repo}/releases/latest" --jq '.tag_name // empty' 2>/dev/null || true
      fi
      ;;
  esac
}

should_run_build() {
  local force="${FORCE_BUILD:-false}"
  local repo_ver="$1"
  local up_ver="$2"

  [[ "$force" == "true" ]] && return 0
  [[ -z "$up_ver" || "$repo_ver" != "$up_ver" ]] && return 0
  return 1
}

publish_artifact() {
  local enabled="$1" dest="$2"
  [[ "$enabled" == "true" ]] || {
    echo "Publish disabled, skipping upload."
    return 0
  }

  case "$dest" in
    github-release)
      echo "Publishing artifacts from ${OUT_DIR} to GitHub Release (${TARGET_REPO:-unknown})"
      ;;
    *)
      echo "Unsupported publish destination: ${dest}" >&2
      return 1
      ;;
  esac
}

send_telegram() {
  local text="$1"
  local token="${TELEGRAM_BOT_TOKEN:-}"
  local chat_id="${TELEGRAM_CHAT_ID:-}"

  [[ -n "$token" && -n "$chat_id" ]] || {
    echo "TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID not set; skip Telegram." >&2
    return 0
  }

  curl -fsS -X POST "https://api.telegram.org/bot${token}/sendMessage" \
    -d "chat_id=${chat_id}" \
    -d "parse_mode=Markdown" \
    --data-urlencode "text=${text}" >/dev/null || true
}

notify_error() {
  local step log_tail target msg
  step=$(current_step)
  log_tail=$(tail -n 25 "${ERR_LOG}" 2>/dev/null || true)
  target=$(read_active_entry "target" 2>/dev/null || echo "${TARGET_REPO:-${GITHUB_REPOSITORY:-local}}")

  msg=$(printf '❌ *Make Workflow Failed*\n• Workflow: `%s`\n• Target: `%s`\n• Step: `%s`\n```\n%s\n```' \
    "${GITHUB_WORKFLOW:-make.yml}" \
    "$target" \
    "$step" \
    "$log_tail")

  send_telegram "$msg"
}