#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
set -euo pipefail

base_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(git -C "$base_dir" rev-parse --show-toplevel 2>/dev/null || cd "$base_dir/../.." && pwd)"
repo_dir="$(printf '%s' "$repo_dir" | tr -d '\r\n' | xargs)"

gh_org="${gh_org:-${GH_ORG:-${github_orgs_names:-${github_repo_owner:-${GITHUB_REPOSITORY_OWNER:-}}}}}"
gh_tok="${gh_tok:-${GH_TOKEN:-${github_repo_token:-${GITHUB_TOKEN:-}}}}"
pack_id="${pack_id:-${PACK_NAME:-extra}}"
arch_id="${arch_id:-${ARCH:-x86_64}}"
line_idx="${line_idx:-${START_LINE:-1}}"
max_cnt="${max_cnt:-${MAX_REPOS:-0}}"
pre_rep="${pre_rep:-${REPO_PREFIX:-${repo_name_prefixs:-}}}"
pre_tag="${pre_tag:-${RELEASE_TAG_PREFIX:-}}"
gap_sec="${gap_sec:-${SLEEP_SEC:-1}}"
list_fp="${list_fp:-${LIST_FILE:-}}"

gh_org="$(printf '%s' "$gh_org" | tr -d '\r\n' | xargs)"
gh_tok="$(printf '%s' "$gh_tok" | tr -d '\r\n' | xargs)"
pack_id="$(printf '%s' "$pack_id" | tr -d '\r\n' | xargs)"
arch_id="$(printf '%s' "$arch_id" | tr -d '\r\n' | xargs)"
line_idx="$(printf '%s' "$line_idx" | tr -d '\r\n' | xargs)"
max_cnt="$(printf '%s' "$max_cnt" | tr -d '\r\n' | xargs)"
pre_rep="$(printf '%s' "$pre_rep" | tr -d '\r\n' | xargs)"
pre_tag="$(printf '%s' "$pre_tag" | tr -d '\r\n' | xargs)"
gap_sec="$(printf '%s' "$gap_sec" | tr -d '\r\n' | xargs)"
list_fp="$(printf '%s' "$list_fp" | tr -d '\r\n' | xargs)"

tmp_dir="${TMPDIR:-/tmp}/radova-release-work"
mkdir -p "$tmp_dir"

if [[ -z "$gh_org" ]]; then
  echo "Error: target organization (gh_org) is not set." >&2
  exit 1
fi

if [[ -z "$gh_tok" ]]; then
  echo "Error: token (gh_tok) is not set." >&2
  exit 1
fi

export GH_TOKEN="$gh_tok"
export GITHUB_TOKEN="$gh_tok"

trim_val() {
  local raw_in="$1"
  raw_in="${raw_in//$''/}"
  raw_in="${raw_in//$'
'/}"
  echo "$raw_in" | xargs
}

slug_rep() {
  local out_nm
  out_nm="$(trim_val "$1")"
  out_nm="${out_nm//++/ -plus- }"
  out_nm="$(echo "$out_nm" | sed -E 's/[^A-Za-z0-9._-]+/-/g')"
  out_nm="$(echo "$out_nm" | xargs | tr ' ' '-')"
  out_nm="$(echo "$out_nm" | sed -E 's/-{2,}/-/g; s/^-+//; s/-+$//')"
  echo "$out_nm"
}

make_rep() {
  local pkg_nm="$1"
  local rep_nm
  rep_nm="$(slug_rep "$pkg_nm")"
  if [[ -n "$pre_rep" && "$rep_nm" != "$pre_rep"* ]]; then
    echo "${pre_rep}${rep_nm}"
  else
    echo "$rep_nm"
  fi
}

strip_dup_root() {
  local raw_p="$1"
  local clean_r="${repo_dir#/}"
  raw_p="$(printf '%s' "$raw_p" | tr -d '\r\n' | xargs)"

  while [[ "$raw_p" == "${repo_dir}${repo_dir}"* || "$raw_p" == "${repo_dir}/${clean_r}"* ]]; do
    if [[ "$raw_p" == "${repo_dir}/${clean_r}"* ]]; then
      raw_p="${repo_dir}${raw_p#"${repo_dir}/${clean_r}"}"
    else
      raw_p="${raw_p#"$repo_dir"}"
    fi
  done

  if [[ "$raw_p" == "${repo_dir}/${repo_dir}"* ]]; then
    raw_p="${raw_p#"$repo_dir"}"
  fi

  printf '%s' "$raw_p"
}

find_lst() {
  local raw_p
  if [[ -n "$list_fp" ]]; then
    raw_p="$(strip_dup_root "$list_fp")"
    if [[ "$raw_p" == "$repo_dir"/* || "$raw_p" == /* ]]; then
      strip_dup_root "$raw_p"
    else
      strip_dup_root "${repo_dir}/${raw_p}"
    fi
    return 0
  fi

  local stg_fp
  local leg_fp
  stg_fp="$(strip_dup_root "${repo_dir}/staged/arch/${pack_id}.txt")"
  leg_fp="$(strip_dup_root "${repo_dir}/.git/pack/${pack_id}.txt")"

  if [[ -f "$stg_fp" ]]; then
    echo "$stg_fp"
  elif [[ -f "$leg_fp" ]]; then
    echo "$leg_fp"
  else
    echo "$stg_fp"
  fi
}

find_pkg() {
  local pkg_nm="$1"
  local pref_r="$2"
  local tgt_ar="$3"

  local rep_arr=()
  for r_item in "$pref_r" extra core multilib; do
    if [[ -n "$r_item" ]]; then
      local has_it=0
      for ex_item in "${rep_arr[@]:-}"; do
        [[ "$ex_item" == "$r_item" ]] && has_it=1 && break
      done
      [[ "$has_it" -eq 0 ]] && rep_arr+=("$r_item")
    fi
  done

  local mir_arr=(
    "https://geo.mirror.pkgbuild.com"
    "https://mirror.rackspace.com/archlinux"
    "https://mirrors.kernel.org/archlinux"
  )

  for rep_id in "${rep_arr[@]}"; do
    local api_ul="https://archlinux.org/packages/${rep_id}/${tgt_ar}/${pkg_nm}/json/"
    local api_js
    if api_js="$(curl -fsSL --max-time 15 -A "release-arch-pkg/1.0" "$api_ul" 2>/dev/null)"; then
      local p_ver p_rel f_name
      p_ver="$(echo "$api_js" | jq -r '.pkgver // empty')"
      p_rel="$(echo "$api_js" | jq -r '.pkgrel // empty')"
      if [[ -n "$p_ver" && -n "$p_rel" ]]; then
        f_name="${pkg_nm}-${p_ver}-${p_rel}-${tgt_ar}.pkg.tar.zst"
        for m_url in "${mir_arr[@]}"; do
          local try_ul="${m_url}/${rep_id}/os/${tgt_ar}/${f_name}"
          if curl -fsSIL --max-time 10 "$try_ul" >/dev/null 2>&1; then
            echo "${rep_id}|${p_ver}-${p_rel}|${f_name}|${try_ul}"
            return 0
          fi
        done
      fi
    fi

    for m_url in "${mir_arr[@]}"; do
      local dir_ul="${m_url}/${rep_id}/os/${tgt_ar}/"
      local hit_fn
      hit_fn="$(curl -fsSL --max-time 15 "$dir_ul" 2>/dev/null \
        | grep -oE "${pkg_nm}-[^\"\'<>[:space:]]+\.(pkg\.tar\.(zst|xz|gz|bz2|lz4))" \
        | sort -V \
        | tail -n 1 || true)"
      if [[ -n "$hit_fn" ]]; then
        local ext_vr
        ext_vr="$(echo "$hit_fn" | sed -E "s/^${pkg_nm}-//; s/-(x86_64|any|aarch64)\.pkg\.tar\..*$//")"
        echo "${rep_id}|${ext_vr}|${hit_fn}|${dir_ul}${hit_fn}"
        return 0
      fi
    done
  done

  return 1
}

init_rep() {
  local ful_rp="$1"
  local pkg_nm="$2"
  local rep_lb="$3"

  if gh repo view "$ful_rp" >/dev/null 2>&1; then
    return 0
  fi

  echo "Repository '$ful_rp' not found, creating in organization '$gh_org'..."
  gh repo create "$ful_rp" \
    --public \
    --description "Arch Linux package ${pkg_nm} (${rep_lb})" >/dev/null
}

push_rel() {
  local pkg_nm="$1"
  local rep_lb="$2"

  local raw_mt
  if ! raw_mt="$(find_pkg "$pkg_nm" "$rep_lb" "$arch_id")"; then
    echo "Warning: could not resolve downloadable package archive for '$pkg_nm', skipping." >&2
    return 0
  fi

  IFS='|' read -r r_repo f_ver f_name d_url <<< "$raw_mt"
  local tgt_rp
  tgt_rp="$(make_rep "$pkg_nm")"
  local ful_rp="${gh_org}/${tgt_rp}"

  init_rep "$ful_rp" "$pkg_nm" "$r_repo"

  local pkg_wd="${tmp_dir}/${tgt_rp}"
  rm -rf "$pkg_wd"
  mkdir -p "$pkg_wd"

  local arc_fp="${pkg_wd}/${f_name}"
  echo "Downloading '$pkg_nm' ($f_ver) from $d_url ..."
  curl -fL --retry 3 --retry-delay 2 --max-time 120 -o "$arc_fp" "$d_url"

  local sum_fp="${arc_fp}.sha256"
  sha256sum "$arc_fp" > "$sum_fp"

  local tag_id="${pre_tag}${f_ver}"
  local rel_tt="${pkg_nm} ${f_ver} (${r_repo}/${arch_id})"
  local rel_nt
  rel_nt=$(cat <<EOF
Automated Arch Linux package release for **${pkg_nm}**.

- **Package**: \`${pkg_nm}\`
- **Version**: \`${f_ver}\`
- **Repository**: \`${r_repo}\`
- **Architecture**: \`${arch_id}\`
- **Archive**: \`${f_name}\`
EOF
)

  if gh release view "$tag_id" -R "$ful_rp" >/dev/null 2>&1; then
    echo "Release '$tag_id' already exists on '$ful_rp', uploading/clobbering assets..."
    gh release upload "$tag_id" "$arc_fp" "$sum_fp" -R "$ful_rp" --clobber
  else
    echo "Creating release '$tag_id' on '$ful_rp'..."
    gh release create "$tag_id" "$arc_fp" "$sum_fp" \
      -R "$ful_rp" \
      --title "$rel_tt" \
      --notes "$rel_nt"
  fi

  rm -rf "$pkg_wd"
  echo "Successfully published release '$tag_id' to '$ful_rp'."
}

main() {
  if [[ "$#" -ge 1 && -n "${1:-}" ]]; then
    local one_pk
    one_pk="$(trim_val "$1")"
    local one_rp="${2:-$pack_id}"
    push_rel "$one_pk" "$one_rp"
    return 0
  fi

  local lst_fp
  lst_fp="$(find_lst)"
  local rep_lb="${REPO_LABEL:-$(basename "$lst_fp" .txt)}"
  rep_lb="$(printf '%s' "$rep_lb" | tr -d '\r\n' | xargs)"

  if [[ ! -f "$lst_fp" ]]; then
    echo "Error: pack list file not found: '$lst_fp'" >&2
    exit 1
  fi

  local row_no=0
  local run_cnt=0

  while IFS= read -r raw_ln || [[ -n "$raw_ln" ]]; do
    row_no=$((row_no + 1))
    if [[ "$row_no" -lt "$line_idx" ]]; then
      continue
    fi

    local pkg_nm
    pkg_nm="$(trim_val "$raw_ln")"
    if [[ -z "$pkg_nm" || "$pkg_nm" == \#* ]]; then
      continue
    fi

    if [[ "$max_cnt" -gt 0 && "$run_cnt" -ge "$max_cnt" ]]; then
      echo "Reached max_cnt ($max_cnt)."
      break
    fi

    push_rel "$pkg_nm" "$rep_lb"
    run_cnt=$((run_cnt + 1))

    if [[ "${gap_sec}" != "0" ]]; then
      sleep "$gap_sec"
    fi
  done < "$lst_fp"

  echo "Completed release batch: processed $run_cnt packages from $lst_fp."
}

main "$@"
