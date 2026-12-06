#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

WORK_DIRS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIRS="$(cd "${WORK_DIRS}/.." && pwd)"

read_repo_stat() {
	local json_str="$1"
	local field="$2"
	local value

	value=$(printf '%s' "$json_str" | jq -r --arg path "${field}" '
		getpath($path | split(".")) // empty
	')

	if [[ -z "${value}" ]]; then
		echo "Read repo stat value is empty: ${field}" >&2
		return 1
	fi

	printf '%s\n' "${value}"
}

resolve_local_repo() {
	if [[ -n "${TARGET_REPO:-}" ]]; then
		printf '%s\n' "${TARGET_REPO}"
		return 0
	fi

	if [[ -n "${1:-}" ]]; then
		printf '%s\n' "$1"
		return 0
	fi

	if [[ -n "${GITHUB_REPOSITORY:-}" ]]; then
		printf '%s\n' "${GITHUB_REPOSITORY}"
		return 0
	fi

	echo "Target repository is not set (set TARGET_REPO or pass argument)" >&2
	return 1
}

echo "prep step 1"
local_repo=$(resolve_local_repo "${1:-}")
echo "$local_repo"

echo "prep step 2"
local_vers=$(gh release view -R "$local_repo" --json tagName -q .tagName 2>/dev/null || echo "false")
echo "$local_vers"

echo "prep step 3"
encoded_make=$(gh api "repos/${local_repo}/contents/configs/make.json" --jq '.content // empty' 2>/dev/null || true)

if [[ -z "$encoded_make" ]]; then
  echo "[ERROR] configs/make.json not found or empty in repository: ${local_repo}" >&2
  exit 1
fi

local_make=$(
  printf '%s' "$encoded_make" \
    | tr -d '\n' \
    | base64 -d \
    | jq -ec .
)

echo "prep step 4"
packs_name=$(read_repo_stat "$local_make" "name")
echo "$packs_name"

echo "prep step 5"
packs_kind=$(read_repo_stat "$local_make" "kind")
echo "$packs_kind"

echo "prep step 6"
packs_mode=$(read_repo_stat "$local_make" "mode")
echo "$packs_mode"

echo "prep step 7"
packs_repo=$(read_repo_stat "$local_make" "repo")
echo "$packs_repo"

run_id="${GITHUB_RUN_ID:-$$}"
packs_dirs="/tmp/build-${packs_name}-${run_id}"
packs_outs="${packs_dirs}/outs"
mkdir -p "$packs_dirs" "$packs_outs"

pack_vers=""
if ! gh release list -R "$local_repo" --limit 1 2>/dev/null | grep -q .; then
	echo "[INFO] Target repository ($local_repo) does not have a release yet."
fi

echo "prep step 9"
if [[ "$packs_kind" == "aur" ]]; then
	echo "prep step 9.1"
	su - builder -c '
		set -euo pipefail
		cd /home/builder
		git clone https://aur.archlinux.org/yay-bin.git
		cd yay-bin
		makepkg -si --noconfirm
	'
	rm -rf /home/builder/yay-bin

	echo "prep step 9.3"
	if [[ -z "$(su - builder -c "yay -Si --aur \"${packs_name}\" 2>/dev/null" || true)" ]]; then
		echo "error: package not found on remote resources" >&2
		exit 1
	fi

	echo "prep step 9.4"
	su - builder -c "cd /home/builder && yay -G \"${packs_name}\""
	cp -a "/home/builder/${packs_name}/." "$packs_dirs/"

	echo "prep step 9.5"
	if [[ ! -d "$packs_dirs" || -z "$(ls -A "$packs_dirs" 2>/dev/null)" ]]; then
		echo "[ERROR] Failed build, target directory not found or empty" >&2
		exit 1
	fi
fi

if [[ "$packs_kind" == "core" ]]; then
	echo "prep step 9.1 -- core download"
	if ! pacman -Si "${packs_name}" >/dev/null 2>&1; then
		echo "package not found" >&2
		exit 1
	fi

	chown -R alpm:alpm "$packs_outs"
	pacman -Swdd --noconfirm --cachedir "$packs_outs" "${packs_name}"
	chown -R root:root "$packs_outs"

	if [[ -z "$(ls -A "$packs_outs" 2>/dev/null)" ]]; then
		echo "[ERROR] Failed download, output directory is empty" >&2
		exit 1
	fi

	if [[ "$packs_mode" != "sync" ]]; then
		packs_mode="pack"
	fi
fi

if [[ "$packs_kind" == "source" ]]; then
	if gh repo view "$packs_repo" >/dev/null 2>&1; then
		echo "prep step 9.1"
		if [[ "$packs_mode" == "make" ]]; then
			gh repo clone "$packs_repo" "${packs_dirs}/src"
			packs_mode="compile"
		fi

		echo "prep step 9.3"
		if [[ ! -d "${packs_dirs}/src" || -z "$(ls -A "${packs_dirs}/src" 2>/dev/null)" ]]; then
			echo "[ERROR] Failed clone, source directory not found or empty" >&2
			exit 1
		fi
	else
		echo "[ERROR] Source repository not accessible: $packs_repo" >&2
		exit 1
	fi
fi

if [[ "$packs_kind" == "appimage" ]]; then
	if gh repo view "$packs_repo" >/dev/null 2>&1; then
		dl_dir="${packs_dirs}/dl"
		mkdir -p "$dl_dir"

		echo "prep step 9.2"
		gh release download --repo "$packs_repo" --pattern "*.AppImage" --dir "$dl_dir"
		files=( "$dl_dir"/*.AppImage )

		if [[ "${#files[@]}" -gt 1 ]]; then
			rm -f "${files[@]:1}"
		fi

		echo "prep step 9.3"
		if [[ ! -f "${files[0]:-}" ]]; then
			echo "[ERROR] Failed build, file appimage not found" >&2
			exit 1
		fi

		cp -f "${files[0]}" "$packs_outs/"
		packs_mode="pack"
	else
		echo "[ERROR] AppImage repository not accessible: $packs_repo" >&2
		exit 1
	fi
fi

if [[ -z "$packs_dirs" || ! -d "$packs_dirs" ]]; then
	echo "[ERROR] Build package directory not found or empty" >&2
	exit 1
fi

if [[ "$packs_mode" == "make" || "$packs_mode" == "compile" ]]; then
	echo "[BUILD] ${packs_mode} mode"
fi

if [[ "$packs_mode" == "pack" ]]; then
	echo "[BUILD] pack mode"
fi

if [[ "$packs_mode" == "sync" ]]; then
	echo "[BUILD] just bypass build mode"
fi

echo "[RELEASE] Preparing upload from ${packs_outs}"
assets=( "$packs_outs"/*.pkg.tar.* "$packs_outs"/*.AppImage )
if [[ ${#assets[@]} -eq 0 ]]; then
	assets=( "$packs_outs"/* )
fi

if [[ ${#assets[@]} -eq 0 ]]; then
	echo "[ERROR] No package files found in ${packs_outs} to upload" >&2
	exit 1
fi

first_file=$(basename "${assets[0]}")
versi_tag="${pack_vers:-$first_file}"
versi_tag="${versi_tag//:/-}"

echo "[INFO] Uploading assets to ${local_repo} (tag: ${versi_tag})..."
if gh release view "$versi_tag" --repo "$local_repo" >/dev/null 2>&1; then
	gh release upload "$versi_tag" "${assets[@]}" \
		--repo "$local_repo" \
		--clobber
else
	gh release create "$versi_tag" "${assets[@]}" \
		--repo "$local_repo" \
		--title "${packs_name} ${versi_tag}" \
		--notes "Automated package release for ${packs_name}"
fi

echo "[SUCCESS] Upload completed."