#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || cd "$SCRIPT_DIR/../.." && pwd)"

GH_ORG="${GH_ORG:-${github_orgs_names:-${github_repo_owner:-${GITHUB_REPOSITORY_OWNER:-}}}}"
GH_TOKEN="${GH_TOKEN:-${github_repo_token:-${GITHUB_TOKEN:-}}}"
PACK_NAME="${PACK_NAME:-extra}"
ARCH="${ARCH:-x86_64}"
START_LINE="${START_LINE:-1}"
MAX_REPOS="${MAX_REPOS:-0}"
REPO_PREFIX="${REPO_PREFIX:-${repo_name_prefixs:-}}"
RELEASE_TAG_PREFIX="${RELEASE_TAG_PREFIX:-}"
SLEEP_SEC="${SLEEP_SEC:-1}"

WORK_ROOT="${TMPDIR:-/tmp}/radova-release-work"
mkdir -p "$WORK_ROOT"

if [[ -z "$GH_ORG" ]]; then
  echo "Error: target organization (GH_ORG) is not set." >&2
  exit 1
fi

if [[ -z "$GH_TOKEN" ]]; then
  echo "Error: token (GH_TOKEN / github_repo_token) is not set." >&2
  exit 1
fi

export GH_TOKEN
export GITHUB_TOKEN="$GH_TOKEN"

clean_pkg_name() {
  local raw="$1"
  raw="${raw//$'\r'/}"
  echo "$raw" | xargs
}

sanitize_repo_name() {
  local name
  name="$(clean_pkg_name "$1")"
  name="${name//++/ -plus- }"
  name="$(echo "$name" | sed -E 's/[^A-Za-z0-9._-]+/-/g')"
  name="$(echo "$name" | xargs | tr ' ' '-')"
  name="$(echo "$name" | sed -E 's/-{2,}/-/g; s/^-+//; s/-+$//')"
  echo "$name"
}

build_target_repo() {
  local pkg_name="$1"
  local sanitized
  sanitized="$(sanitize_repo_name "$pkg_name")"
  if [[ -n "$REPO_PREFIX" && "$sanitized" != "$REPO_PREFIX"* ]]; then
    echo "${REPO_PREFIX}${sanitized}"
  else
    echo "$sanitized"
  fi
}

resolve_list_file() {
  if [[ -n "${LIST_FILE:-}" ]]; then
    if [[ "$LIST_FILE" = /* ]]; then
      echo "$LIST_FILE"
    else
      echo "$REPO_ROOT/$LIST_FILE"
    fi
    return 0
  fi

  local staged_path="$REPO_ROOT/staged/arch/${PACK_NAME}.txt"
  local legacy_path="$REPO_ROOT/.git/pack/${PACK_NAME}.txt"

  if [[ -f "$staged_path" ]]; then
    echo "$staged_path"
  elif [[ -f "$legacy_path" ]]; then
    echo "$legacy_path"
  else
    echo "$staged_path"
  fi
}

# Mencari URL unduhan paket (.pkg.tar.*) dari mirror/API Arch Linux
resolve_pkg_download_info() {
  local pkg_name="$1"
  local preferred_repo="$2"
  local target_arch="$3"

  local repo_candidates=()
  for r in "$preferred_repo" extra core multilib; do
    if [[ -n "$r" ]]; then
      local seen=0
      for existing in "${repo_candidates[@]:-}"; do
        [[ "$existing" == "$r" ]] && seen=1 && break
      done
      [[ "$seen" -eq 0 ]] && repo_candidates+=("$r")
    fi
  done

  local mirrors=(
    "https://geo.mirror.pkgbuild.com"
    "https://mirror.rackspace.com/archlinux"
    "https://mirrors.kernel.org/archlinux"
  )

  for repo_name in "${repo_candidates[@]}"; do
    # 1. Coba lewat Arch Linux Package JSON API
    local api_url="https://archlinux.org/packages/${repo_name}/${target_arch}/${pkg_name}/json/"
    local api_json
    if api_json="$(curl -fsSL --max-time 15 -A "release-arch-pkg/1.0" "$api_url" 2>/dev/null)"; then
      local pkg_ver pkg_rel filename
      pkg_ver="$(echo "$api_json" | jq -r '.pkgver // empty')"
      pkg_rel="$(echo "$api_json" | jq -r '.pkgrel // empty')"
      if [[ -n "$pkg_ver" && -n "$pkg_rel" ]]; then
        filename="${pkg_name}-${pkg_ver}-${pkg_rel}-${target_arch}.pkg.tar.zst"
        for m in "${mirrors[@]}"; do
          local candidate_url="${m}/${repo_name}/os/${target_arch}/${filename}"
          if curl -fsSIL --max-time 10 "$candidate_url" >/dev/null 2>&1; then
            echo "${repo_name}|${pkg_ver}-${pkg_rel}|${filename}|${candidate_url}"
            return 0
          fi
        done
      fi
    fi

    # 2. Fallback: scraping direktori index mirror untuk mencocokkan nama file paket
    for m in "${mirrors[@]}"; do
      local dir_url="${m}/${repo_name}/os/${target_arch}/"
      local matched_file
      matched_file="$(curl -fsSL --max-time 15 "$dir_url" 2>/dev/null \
        | grep -oE "${pkg_name}-[^\"'<>[:space:]]+\\.(pkg\\.tar\\.(zst|xz|gz|bz2|lz4))" \
        | sort -V \
        | tail -n 1 || true)"
      if [[ -n "$matched_file" ]]; then
        local ver_extract
        ver_extract="$(echo "$matched_file" | sed -E "s/^${pkg_name}-//; s/-(x86_64|any|aarch64)\\.pkg\\.tar\\..*$//")"
        echo "${repo_name}|${ver_extract}|${matched_file}|${dir_url}${matched_file}"
        return 0
      fi
    done
  done

  return 1
}

ensure_org_repo_exists() {
  local full_repo="$1"
  local pkg_name="$2"
  local repo_label="$3"

  if gh repo view "$full_repo" >/dev/null 2>&1; then
    return 0
  fi

  echo "Repository '$full_repo' not found, creating in organization '$GH_ORG'..."
  gh repo create "$full_repo" \
    --public \
    --description "Arch Linux package ${pkg_name} (${repo_label})" >/dev/null
}

publish_package_release() {
  local pkg_name="$1"
  local repo_label="$2"

  local info
  if ! info="$(resolve_pkg_download_info "$pkg_name" "$repo_label" "$ARCH")"; then
    echo "Warning: could not resolve downloadable package archive for '$pkg_name', skipping." >&2
    return 0
  fi

  IFS='|' read -r resolved_repo full_ver archive_name download_url <<< "$info"
  local target_repo_name
  target_repo_name="$(build_target_repo "$pkg_name")"
  local full_repo="${GH_ORG}/${target_repo_name}"

  ensure_org_repo_exists "$full_repo" "$pkg_name" "$resolved_repo"

  local pkg_tmp_dir="${WORK_ROOT}/${target_repo_name}"
  rm -rf "$pkg_tmp_dir"
  mkdir -p "$pkg_tmp_dir"

  local archive_path="${pkg_tmp_dir}/${archive_name}"
  echo "Downloading '$pkg_name' ($full_ver) from $download_url ..."
  curl -fL --retry 3 --retry-delay 2 --max-time 120 -o "$archive_path" "$download_url"

  local sha256_file="${archive_path}.sha256"
  sha256sum "$archive_path" > "$sha256_file"

  local tag_name="${RELEASE_TAG_PREFIX}${full_ver}"
  local release_title="${pkg_name} ${full_ver} (${resolved_repo}/${ARCH})"
  local release_notes
  release_notes=$(cat <<EOF
Automated Arch Linux package release for **${pkg_name}**.

- **Package**: \`${pkg_name}\`
- **Version**: \`${full_ver}\`
- **Repository**: \`${resolved_repo}\`
- **Architecture**: \`${ARCH}\`
- **Archive**: \`${archive_name}\`
EOF
)

  if gh release view "$tag_name" -R "$full_repo" >/dev/null 2>&1; then
    echo "Release '$tag_name' already exists on '$full_repo', uploading/clobbering assets..."
    gh release upload "$tag_name" "$archive_path" "$sha256_file" -R "$full_repo" --clobber
  else
    echo "Creating release '$tag_name' on '$full_repo'..."
    gh release create "$tag_name" "$archive_path" "$sha256_file" \
      -R "$full_repo" \
      --title "$release_title" \
      --notes "$release_notes"
  fi

  rm -rf "$pkg_tmp_dir"
  echo "Successfully published release '$tag_name' to '$full_repo'."
}

main() {
  if [[ "$#" -ge 1 && -n "${1:-}" ]]; then
    local single_pkg
    single_pkg="$(clean_pkg_name "$1")"
    local single_repo="${2:-$PACK_NAME}"
    publish_package_release "$single_pkg" "$single_repo"
    return 0
  fi

  local list_file
  list_file="$(resolve_list_file)"
  local repo_label="${REPO_LABEL:-$(basename "$list_file" .txt)}"

  if [[ ! -f "$list_file" ]]; then
    echo "Error: pack list file not found: '$list_file'" >&2
    exit 1
  fi

  local line_num=0
  local processed=0

  while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
    line_num=$((line_num + 1))
    if [[ "$line_num" -lt "$START_LINE" ]]; then
      continue
    fi

    local pkg_name
    pkg_name="$(clean_pkg_name "$raw_line")"
    if [[ -z "$pkg_name" || "$pkg_name" == \#* ]]; then
      continue
    fi

    if [[ "$MAX_REPOS" -gt 0 && "$processed" -ge "$MAX_REPOS" ]]; then
      echo "Reached MAX_REPOS ($MAX_REPOS)."
      break
    fi

    publish_package_release "$pkg_name" "$repo_label"
    processed=$((processed + 1))

    if [[ "${SLEEP_SEC}" != "0" ]]; then
      sleep "$SLEEP_SEC"
    fi
  done < "$list_file"

  echo "Completed release batch: processed $processed packages from $list_file."
}

main "$@"