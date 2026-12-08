#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Update Archlinux Repository Package List Outside of Distro Package


set -euo pipefail


### REPOSITORY CHECK

verapol_source_repository_check() {

    candidates=()

        # 1. distro target
        if [ -n "$DISTROS_TARGET" ] && [ -n "$MAIN_REPO" ]; then
            candidates+=("${DISTROS_TARGET}/${MAIN_REPO}")
        fi

        if [ -n "$DISTROS_TARGET" ]; then
            candidates+=("${DISTROS_TARGET}/${DISTROS_TARGET}.github.io")
        fi

        if [ -n "$DISTROS_TARGET" ]; then
            candidates+=("${DISTROS_TARGET}/packers")
        fi


        # 2. custom_target
        if [ -n "$CUSTOM_TARGET" ] && [ -n "$MAIN_REPO" ]; then
            candidates+=("${CUSTOM_TARGET}/${MAIN_REPO}")
        fi

        if [ -n "$CUSTOM_TARGET" ]; then
            candidates+=("${CUSTOM_TARGET}/${MAIN_REPO}.github.io")
        fi

        if [ -n "$CUSTOM_TARGET" ]; then
            candidates+=("${CUSTOM_TARGET}/packers")
        fi


        # 3. current organization/user + main_repository
        if [ -n "$OWNER" ] && [ -n "$MAIN_REPO" ]; then
            candidates+=("${OWNER}/${MAIN_REPO}")
        fi

        if [ -n "$OWNER" ]; then
            candidates+=("${OWNER}/${OWNER}.github.io")
        fi

        if [ -n "$OWNER" ]; then
            candidates+=("${OWNER}/packers")
        fi

        SELECTED=""
        for target in "${candidates[@]}"; do

            FILE_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
                -H "Accept: application/vnd.github+json" \
                -H "Authorization: Bearer $GITHUB_TOKEN" \
                "https://api.github.com/repos/${target}/contents/source/distro.txt")

            if [ "$FILE_CODE" -eq 200 ]; then
                SELECTED="$target"
                break
            fi
        done

        if [ -z "$SELECTED" ]; then
            echo "::error::Tidak ada repository kandidat yang memiliki file source/distro.txt."
            exit 1
        fi

        echo "PARENT_PAGES=$SELECTED" >> "$GITHUB_ENV"
        echo "PARENT_PAGES terpilih (memiliki source/distro.txt): $SELECTED"
}




### REPOSITORY POOL

PACK_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENGINE_DIR="${ENGINE_DIR:-$(cd -- "${PACK_SCRIPT_DIR}/.." && pwd)}"

_pack_pool_repo_root() {
    local root
    root="$(git -C "$PACK_SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
    if [[ -n "$root" ]]; then
        printf '%s' "$root"
        return 0
    fi
    (cd -- "${ENGINE_DIR}/.." && pwd)
}

REPO_ROOT="$(_pack_pool_repo_root)"
PACK_DIR="${PACK_DIR:-${REPO_ROOT}/staged/arch}"

_pack_pool_require_pacman() {
    if ! command -v pacman >/dev/null 2>&1; then
        echo "Error: pacman tidak ditemukan di sistem ini." >&2
        return 1
    fi
}

_pack_pool_sync_if_needed() {
    local sync_mode="${1:-no}"
    if [[ "$sync_mode" == "--sync" || "$sync_mode" == "yes" ]]; then
        if command -v sudo >/dev/null 2>&1; then
            sudo pacman -Sy --noconfirm
        else
            pacman -Sy --noconfirm
        fi
    fi
}

_pack_pool_dump_repo() {
    local repo="$1"
    local output_file="$2"

    mkdir -p "$(dirname "$output_file")"
    pacman -Sl "$repo" | awk '{print $2}' | LC_ALL=C sort -u > "$output_file"
    echo "Selesai. Total package ($repo) tersimpan di '$output_file': $(wc -l < "$output_file")"
}

pack_pool_allpac() {
    local output_file="${1:-${PACK_DIR}/core.txt}"
    local synchronizer="${2:-no}"

    _pack_pool_require_pacman
    _pack_pool_sync_if_needed "$synchronizer"
    _pack_pool_dump_repo "core" "$output_file"
}

pack_pool_extras() {
    local output_file="${1:-${PACK_DIR}/extra.txt}"
    local synchronizer="${2:-no}"

    _pack_pool_require_pacman
    _pack_pool_sync_if_needed "$synchronizer"
    _pack_pool_dump_repo "extra" "$output_file"
}

pack_pool_getall() {
    local core_file="${1:-${PACK_DIR}/core.txt}"
    local extra_file="${2:-${PACK_DIR}/extra.txt}"
    local cover_file="${3:-${PACK_DIR}/cover.txt}"
    local synchronizer="${4:-no}"

    _pack_pool_require_pacman
    _pack_pool_sync_if_needed "$synchronizer"

    _pack_pool_dump_repo "core" "$core_file"
    _pack_pool_dump_repo "extra" "$extra_file"

    mkdir -p "$(dirname "$cover_file")"
    LC_ALL=C sort -u "$core_file" "$extra_file" > "$cover_file"
    echo "Done. Total combined packages (core + extra) written to '$cover_file': $(wc -l < "$cover_file")"
}


verapol_repository_source_create() {
    if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
        pack_pool_getall "${PACK_DIR}/core.txt" "${PACK_DIR}/extra.txt" "${PACK_DIR}/cover.txt" "${1:-no}"
    fi
}