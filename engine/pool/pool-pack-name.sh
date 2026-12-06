#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>

set -euo pipefail

GIT_DIR_PATH="$(git rev-parse --git-dir 2>/dev/null || true)"
PACK_DIR="${GIT_DIR_PATH:-../../.git}/pack"

_pool_pack_require_pacman() {

    if ! command -v pacman >/dev/null 2>&1; then
        echo "Error: pacman tidak ditemukan di sistem ini." >&2
        return 1
    fi
}

_pool_pack_sync_if_needed() {

    local sync_mode="${1:-no}"
    if [[ "$sync_mode" == "--sync" || "$sync_mode" == "yes" ]]; then
        sudo pacman -Sy
    fi
}

_pool_pack_dump_repo() {

    local repo="$1"
    local output_file="$2"

    mkdir -p "$(dirname "$output_file")"
    pacman -Sl "$repo" | awk '{print $2}' | LC_ALL=C sort -u > "$output_file"
    echo "Selesai. Total package ($repo) tersimpan di '$output_file': $(wc -l < "$output_file")"
}


pool_pack_allpac() {

    local output_file="${1:-${PACK_DIR}/core.txt}"
    local synchronizer="${2:-no}"

    _pool_pack_require_pacman
    _pool_pack_sync_if_needed "$synchronizer"
    _pool_pack_dump_repo "core" "$output_file"
}


pool_pack_extras() {
    local output_file="${1:-${PACK_DIR}/extra.txt}"
    local synchronizer="${2:-no}"

    _pool_pack_require_pacman
    _pool_pack_sync_if_needed "$synchronizer"
    _pool_pack_dump_repo "extra" "$output_file"
}


pool_pack_getall() {
    local core_file="${1:-${PACK_DIR}/core.txt}"
    local extra_file="${2:-${PACK_DIR}/extra.txt}"
    local cover_file="${3:-${PACK_DIR}/cover.txt}"
    local synchronizer="${4:-no}"

    _pool_pack_require_pacman
    _pool_pack_sync_if_needed "$synchronizer"

    _pool_pack_dump_repo "core" "$core_file"
    _pool_pack_dump_repo "extra" "$extra_file"

    mkdir -p "$(dirname "$cover_file")"
    LC_ALL=C sort -u "$core_file" "$extra_file" > "$cover_file"
    echo "Done. Total combined packages (core + extra) written to '$cover_file': $(wc -l < "$cover_file")"
}

pool_pack_allpac &&
pool_pack_getall &&
pool_pack_extras