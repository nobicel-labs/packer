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
		echo "Read repo stat value is empty"
		exit 1
	fi

	printf '%s\n' "${value}"
}

echo "prep step 1"
local_repo=$(read_stat_file "target")
echo $local_repo

echo "prep step 2"
local_vers=$(gh release view -R "$local_repo" --json tagName -q .tagName 2>/dev/null || echo "false")
echo $local_repo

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

echo "prep step 7"
packs_repo=$(read_repo_stat "$local_make" "repo")
echo $packs_repo

echo "prep step 8"
packs_dirs="/tmp/$packs_name"

echo "prep step 9"
packs_outs="$packs_dirs/outs"


# end step when condition doest meet.
skip_step=false;
eror_step=false;


# check local package version 
echo "prep step 8"
pack_vers="";
if ! gh release list -R rozard-labs/posture --limit 1 2>/dev/null | grep -q .; then
    echo "[INFO] Target repository does not have a release yet."
fi

echo "prep step 8"
if [[ ! -z $pack_vers ]];then

	if [[ $packs_mode == "aur" ]];then
		echo 'version aur'
	fi

	if [[ $packs_mode == "core" ]];then

		echo 'version core'
	fi

	if [[ $packs_mode == "source" ]];then

		echo 'version source'
	fi

	if [[ $packs_mode == 'appimage' ]];then

		echo 'version appimage'
	fi
fi



# check sources
echo "prep step 9"

if [[ $packs_kind == "aur" ]];then

	echo "prep step 9.1"
	su - builder -c "git clone https://aur.archlinux.org/yay-bin.git && cd yay-bin && makepkg -si --noconfirm"
	rm -rf /home/builder/yay-bin

	echo "prep step 9.3"
	if [[ -z $(su - builder -c "yay -Si --aur \"$packs_name\" 2>/dev/null") ]]; then
	echo "error: package not found on remote resources" >&2
	exit 1
	fi

	echo "prep step 9.4"
	su - builder -c "yay -G $packs_name"

	echo "prep step 9.5"
	if [[ ! -d "$packs_dirs" || -z "$(ls -A "$packs_dirs" 2>/dev/null)" ]]; then
		echo "[ERROR] Failed build, target directory not found or empty" >&2
		exit 1
	fi
fi


if [[ $packs_kind == "core" ]];then

	echo "prep step 9.1 -- core downlaod "
	if [[ -z $(pacman -Si "${packs_name}" 2> /dev/null) ]]; then
    	echo "package not found" >&2
		exit ;
	fi

	if [[ "sync" == "$packs_mode" ]]; then
		mkdir -p "$packs_outs"
		pacman -Swdd --noconfirm --cachedir "$packs_outs" "${packs_name}"
	fi

	if [[ "sync" != "$packs_mode" ]]; then
		mkdir -p "$packs_dirs"
		pacman -Swdd --noconfirm --cachedir "$packs_dirs" "${packs_name}"
	fi

	echo "prep step 9.2"
	# validate source directory is exist 
	echo "prep step 9.3"

	if [[ ! -d "$packs_dirs" || -z "$(ls -A "$packs_dirs" 2>/dev/null)" ]]; then
		echo "[ERROR] Failed build, target directory not found or empty" >&2
		exit 1
	fi

	packs_mode="pack";
fi


if [[ $packs_kind == "source" ]];then

	if gh repo view "$packs_repo" >/dev/null 2>&1; then

		# clone repository and retrive souce code 
		echo "prep step 9.1"

		if [[ "make" -eq $pack_mode  ]];then
   			gh repo clone "$packs_repo" "$packs_dirs"
			packs_mode="compile";
		fi

		# validate source directory is exist 
		echo "prep step 9.3"

		if [[ ! -d "$packs_dirs" || -z "$(ls -A "$packs_dirs" 2>/dev/null)" ]]; then
			echo "[ERROR] Failed build, target directory not found or empty" >&2
			exit 1
		fi
	fi
fi


if [[ "$packs_kind" == "appimage" ]]; then

  if gh repo view "$packs_repo" >/dev/null 2>&1; then

    echo "prep step 9.1"
    mkdir -p "$packs_dirs"

    echo "prep step 9.2"
    if gh release download --repo "$packs_repo" --pattern "*.AppImage" --dir "$packs_dirs"; then
	
		files=( "$packs_dirs"/*.AppImage )

		if [ "${#files[@]}" -gt 1 ]; then
			rm -f "${files[@]:1}"
		fi

		echo "prep step 9.3"
		if [[ ! -f "${files[0]:-}" ]]; then
			echo "[ERROR] Failed build, file appimage not found" >&2
			exit 1
		fi

		packs_mode="pack"
    fi
  fi
fi

# validation source
if [[ -z $packs_dirs ]];then
	echo "[ERROR] Build package directory not found or empty" >&2
	exit 1;
fi


# build sources
if [[ "make" == "$packs_mode" ]]; then
  echo "[BUILD] make mode"
fi

if [[ "pack" == "$packs_mode" ]]; then
  echo "[BUILD] pack mode"
fi

if [[ "sync" == "$packs_mode" ]]; then
	echo "[BUILD] just by pass build mode"
fi


# release pack
echo "[BUILD] pack mode"

# ambil semua file di direktori hasil download ($packs_dirs)
shopt -s nullglob
assets=( "$packs_outs"/* )

if [[ ${#assets[@]} -eq 0 ]]; then
	echo "[ERROR] No package files found in $packs_outs to upload" >&2
	exit 1
fi

# mentukan tag release
first_file=$(basename "${assets[0]}")
versi_tag="${pack_vers:-$first_file}"


# cleaning charater karakter ':' 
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

rm $REPO_FILE;