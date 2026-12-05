#!/usr/bin/env bash
set -euo pipefail

WORK_DIRS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIRS="$(cd "${WORK_DIRS}/.." && pwd)"
REPO_FILE="${REPO_FILE:-${ROOT_DIRS}/staged/active.json}"

# read current active file
read_active_file() {

    local field="$1"

    [[ -f "${REPO_FILE}" ]] || {
      echo "Active state file not found: ${REPO_FILE}" >&2
      return 1
    }
    jq -e 'type == "array" and length > 0' "${REPO_FILE}" >/dev/null
    jq -r ".[0].${field} // empty" "${REPO_FILE}"
}


local_repo=$(read_active_file "target")
local_vers=$(gh release view -R $local_repo --json tagName -q .tagName 2>/dev/null || echo "false" ) 
local_make=$(
	gh api "repos/${local_repo}/contents/configs/make.json" --jq '.content // empty' \
		| tr -d '\n' \
		| base64 -d \
		| jq -ec .
)


echo $local_repo;
echo $local_vers;
echo $local_make;

