#!/usr/bin/env bash
set -euo pipefail

WORK_DIRS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIRS="$(cd "${WORK_DIRS}/.." && pwd)"
REPO_FILE="${REPO_FILE:-${ROOT_DIRS}/staged/active.json}"

# read current active file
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


local_repo=$(read_stat_file "target")
echo $local_repo;

local_vers=$(gh release view -R $local_repo --json tagName -q .tagName 2>/dev/null || echo "false" ) 

echo $local_vers;

local_make=$(
	gh api "repos/${local_repo}/configs/make.json" --jq '.content // empty' \
		| tr -d '\n' \
		| base64 -d \
		| jq -ec .
)



echo $local_make;


read_repo_stat() {

	local field="$1"

	# 2. Ambil nilai berdasarkan path field (mendukung nested seperti .builder.script)
	local value
	value=$(jq -r --arg path "${field}" '
		getpath($path | split(".")) // empty
	' "${local_make}")

	if [[ -z "${value}" ]]; then
		echo "false"
		return 1
	fi

	echo "${value}"
}



build_type=$(read_repo_stat "name")
echo $build_type;


