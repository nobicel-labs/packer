#!/usr/bin/env bash
set -euo pipefail

WORK_DIRS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIRS="$(cd "${WORK_DIRS}/.." && pwd)"
REPO_FILE="${REPO_FILE:-${ROOT_DIRS}/staged/active.json}"

# read current active file
read_pool_file() {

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

read_repo_file() {

	local field="$1"
	local file="${REPO_FILE}"

	# 1. Validasi file ada dan berbentuk JSON object
	if [[ ! -f "${file}" ]] || ! jq -e 'type == "object"' "${file}" >/dev/null 2>&1; then
		echo "false"
		return 1
	fi

	# 2. Ambil nilai berdasarkan path field (mendukung nested seperti .builder.script)
	local value
	value=$(jq -r --arg path "${field}" '
		getpath($path | split(".")) // empty
	' "${file}")

	if [[ -z "${value}" ]]; then
		echo "false"
		return 1
	fi

	echo "${value}"
}


local_repo=$(read_pool_file "target")
local_vers=$(gh release view -R $local_repo --json tagName -q .tagName 2>/dev/null || echo "false" ) 
local_make=$(
	gh api "repos/${local_repo}/contents/configs/make.json" --jq '.content // empty' \
		| tr -d '\n' \
		| base64 -d \
		| jq -ec .
)

build_type=$(read_repo_file )

echo $local_repo;
echo $local_vers;
echo $local_make;

