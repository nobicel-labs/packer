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

echo "prep step 1"
local_repo=$(read_stat_file "target")
echo $local_repo

echo "prep step 2"
local_vers=$(gh release view -R "$local_repo" --json tagName -q .tagName 2>/dev/null || echo "false")
echo $local_vers

echo "prep step 3"
local_make=$(
  gh api "repos/${local_repo}/contents/configs/make.json" --jq '.content // empty' \
    | tr -d '\n' \
    | base64 -d \
    | jq -ec .
)

read_repo_make() {
	local field="$1"
	printf '%s' "$local_make" | jq -r $field
}

echo "prep step 4"
packs_name=$(read_repo_stat "$local_make" "name")
echo $packs_name

echo "prep step 5"
packs_kind=$(read_repo_stat "$local_make" "kind")
echo $packs_kind

echo "prep step 6"
packs_mode=$(read_repo_stat "$local_make" "mode")
echo $packs_mode

echo "prep step 6"
packs_repo=$(read_repo_stat "$local_make" "repo")
echo $packs_repo


# check version
if [[! -z local_vers ]];then

	if [[ 'aur' == $packs_kind ]];then

	fi

	if [[ 'core' == $packs_kind ]];then

	fi

	if [[ 'source' == $packs_kind ]];then

	fi

	if [[ 'appimage' == $packs_kind ]];then

	fi
fi


# prepare sources
if [[ 'aur' == $packs_kind ]];then

	echo "prep step 7.1"
	su - builder -c "git clone https://aur.archlinux.org/yay-bin.git && cd yay-bin && makepkg -si --noconfirm"
	rm -rf /home/builder/yay-bin

	echo "prep step 7.3"
	if [[ -z $(yay -Si --aur "$packs_name" 2>/dev/null) ]]; then
		return 0
	fi

	echo "prep step 7.4"
	su - builder -c "yay -G $packs_name"

	echo "prep step 7.5"
	if [[ ! -d /home/builder/$packs_name ]];then
		echo "error: package not found"
		exit 0
	fi

	echo "prep step 7.6"
	ls -la "/home/builder/$packs_name"
fi


if [[ 'core' == $packs_kind ]];then

	echo "prep step 7.1"
	if [[ -z $(pacman -Si "${packs_name}" 2> /dev/null) ]]; then
    	echo "package not found";
		exit 0;
	fi

	pacman -Swdd --noconfirm --cachedir /home/builder/ "$packs_name"

	echo "prep step 7.2"
	ls -la "/home/builder/$packs_name"
fi


if [[ 'source' == $packs_kind ]];then

	echo "prep step 7.1"
	if gh repo view "$packs_repo" >/dev/null 2>&1; then

		echo "prep step 7.2"
   		gh repo clone "$packs_repo" "/home/builder/$packs_name"
		ls "/home/builder/$packs_name"
	fi
fi


if [[ 'appimage' == $packs_kind ]];then

	echo "prep appimage"
	echo "prep step 7.1"

	if gh repo view "$packs_repo" >/dev/null 2>&1; then

		echo "prep step 7.2"
		mkdir -p "/home/builder/$packs_name"

		if gh release download --repo "$packs_repo" --pattern "*.AppImage" --dir "/home/builder/$packs_name"; then
			ls -lh "/home/builder/$packs_name"/*.AppImage
			packs_mode="pack";
		fi
	fi
fi


# builds sources

if [[ 'aur' == $packs_kind ]];then

	echo "prep step 7.1"
	if [[ -z $(pacman -Si "${packs_name}" 2> /dev/null) ]]; then
    	echo "package not found";
		exit 0;
	fi

	pacman -Swdd --noconfirm --cachedir /home/builder/ "$packs_name"

	echo "prep step 7.2"
	ls -la "/home/builder/$packs_name"
fi








