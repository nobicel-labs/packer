#!/usr/bin/env bash
set -euo pipefail

WORK_DIRS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIRS="$(cd "${WORK_DIRS}/.." && pwd)"
REPO_FILE="${REPO_FILE:-${ROOT_DIRS}/staged/active.json}"

read_stat_file() {
  local field="$1"

  if [[ ! -f "${REPO_FILE}" ]]; then
    echo "Active state file not found: ${REPO_FILE}" >&2
    return 1
  fi

  if ! jq -e 'type == "array" and length > 0' "${REPO_FILE}" >/dev/null 2>&1; then
    echo "Invalid or empty JSON array in: ${REPO_FILE}" >&2
    return 1
  fi

  jq -r ".[0].${field} // empty" "${REPO_FILE}"
}

read_repo_stat() {
  local json_str="$1"
  local field="$2"
  local value

  value=$(printf '%s' "$json_str" | jq -r --arg path "${field}" '
    getpath($path | split(".")) // empty
  ')

  if [[ -z "${value}" ]]; then
    echo "false"
    return 1
  fi

  printf '%s\n' "${value}"
}

local_repo=$(read_stat_file "target")
[[ -n "$local_repo" ]] || {
  echo "Target not found in ${REPO_FILE}" >&2
  exit 1
}

local_vers=$(gh release view -R "$local_repo" --json tagName -q .tagName 2>/dev/null || echo "false")

local_make=$(
  gh api "repos/${local_repo}/contents/configs/make.json" --jq '.content // empty' \
    | tr -d '\n' \
    | base64 -d \
    | jq -ec .
)

printf 'Repo: %s\n' "$local_repo"
printf 'Vers: %s\n' "$local_vers"
printf 'Make JSON: %s\n' "$local_make"

packs_name=$(read_repo_stat "$local_make" "name")
packs_kind=$(read_repo_stat "$local_make" "kind")
packs_mode=$(read_repo_stat "$local_make" "mode")
printf 'Build Type: %s\n' "$packs_mode"