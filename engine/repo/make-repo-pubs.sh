#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
set -euo pipefail

base_dir="/home/runner/work/verapol/verapol"
if [[ ! -d "$base_dir" ]]; then
  base_dir="$(git -C "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" rev-parse --show-toplevel 2>/dev/null || pwd)"
fi

if [[ ! -d "$base_dir" ]]; then
  echo "Error: target directory '$base_dir' does not exist." >&2
  exit 1
fi

gh_org="${gh_org:-${GH_ORG:-${GITHUB_REPOSITORY_OWNER:-}}}"
gh_tok="${gh_tok:-${GH_TOKEN:-${GITHUB_TOKEN:-}}}"
pack_id="${pack_id:-${PACK_NAME:-extra}}"
arch_id="${arch_id:-${ARCH:-x86_64}}"
line_idx="${line_idx:-${START_LINE:-1}}"
max_cnt="${max_cnt:-${MAX_REPOS:-0}}"
pre_rep="${pre_rep:-${REPO_PREFIX:-}}"
pre_tag="${pre_tag:-${RELEASE_TAG_PREFIX:-}}"
gap_sec="${gap_sec:-${SLEEP_SEC:-1}}"
list_fp="${list_fp:-${LIST_FILE:-}}"
frc_bld="${frc_bld:-${FORCE_REBUILD:-0}}"

bots_token="${bots_token:-${BOTS_TOKEN:-${TELEGRAM_BOT_TOKEN:-}}}"
team_chats="${team_chats:-${TEAM_CHATS:-${TELEGRAM_CHAT_ID:-}}}"

trim_val() {
  local raw_in="${1:-}"
  raw_in="${raw_in//$'\r'/}"
  raw_in="${raw_in//$'\n'/}"
  printf '%s' "$raw_in" | xargs
}

gh_org="$(trim_val "$gh_org")"
gh_tok="$(trim_val "$gh_tok")"
pack_id="$(trim_val "$pack_id")"
arch_id="$(trim_val "$arch_id")"
line_idx="$(trim_val "$line_idx")"
max_cnt="$(trim_val "$max_cnt")"
pre_rep="$(trim_val "$pre_rep")"
pre_tag="$(trim_val "$pre_tag")"
gap_sec="$(trim_val "$gap_sec")"
list_fp="$(trim_val "$list_fp")"
frc_bld="$(trim_val "$frc_bld")"
bots_token="$(trim_val "$bots_token")"
team_chats="$(trim_val "$team_chats")"

[[ "$line_idx" =~ ^[0-9]+$ ]] && [[ "$line_idx" -ge 1 ]] || line_idx="1"
[[ "$max_cnt" =~ ^[0-9]+$ ]] || max_cnt="0"
[[ "$gap_sec" =~ ^[0-9]+([.][0-9]+)?$ ]] || gap_sec="1"

resolve_arch_dir() {
  case "$1" in
    lib-32|multilib|i686)
      echo "x86_64"
      ;;
    aarch64|arm64)
      echo "aarch64"
      ;;
    any)
      echo "any"
      ;;
    *)
      echo "x86_64"
      ;;
  esac
}

arch_dir="$(resolve_arch_dir "$arch_id")"

tmp_dir="${TMPDIR:-/tmp}/radova-release-work"
mkdir -p "$tmp_dir"
success_log="${tmp_dir}/success_packages.log"
duplicate_log="${tmp_dir}/duplicate_packages.log"
error_log="${tmp_dir}/error_packages.log"
: > "$success_log"
: > "$duplicate_log"
: > "$error_log"
trap 'rm -rf "$tmp_dir"' EXIT

send_telegram() {
  local msg_text="${1:-}"
  if [[ -z "$bots_token" || -z "$team_chats" || -z "$msg_text" ]]; then
    return 0
  fi

  local trimmed_msg
  trimmed_msg="$(printf '%s' "$msg_text" | cut -c 1-4000)"

  curl -fsS --max-time 15 \
    -X POST "https://api.telegram.org/bot${bots_token}/sendMessage" \
    --data-urlencode "chat_id=${team_chats}" \
    --data-urlencode "text=${trimmed_msg}" \
    --data-urlencode "disable_web_page_preview=true" >/dev/null 2>&1 || {
    echo "Warning: failed to send Telegram notification." >&2
  }
}

record_success() {
  local pkg_nm="$1"
  printf '%s\n' "$pkg_nm" >> "$success_log"
}

record_duplicate() {
  local pkg_nm="$1"
  printf '%s\n' "$pkg_nm" >> "$duplicate_log"
  echo "Info: duplicate release/asset for package '${pkg_nm}'."
}

record_error() {
  local pkg_nm="$1"
  local reason="$2"
  printf '%s (%s)\n' "$pkg_nm" "$reason" >> "$error_log"
  echo "Warning: - ${pkg_nm}: ${reason}" >&2
}

format_numbered_list() {
  local log_fp="$1"
  if [[ ! -s "$log_fp" ]]; then
    printf '(none)'
    return 0
  fi
  nl -w1 -s'. ' "$log_fp"
}

build_release_report() {
  local event_label="${1:-Upload Release}"
  local ok_cnt dup_cnt err_cnt dup_list err_list

  ok_cnt="$(wc -l < "$success_log" | xargs)"
  dup_cnt="$(wc -l < "$duplicate_log" | xargs)"
  err_cnt="$(wc -l < "$error_log" | xargs)"

  dup_list="$(format_numbered_list "$duplicate_log")"
  err_list="$(format_numbered_list "$error_log")"

  cat <<EOF
PACKAGE MANINTENER REPORT
event: ${event_label}
success : ${ok_cnt}
duplicate : ${dup_cnt}
error: ${err_cnt}

List Of Duplicate Package:
${dup_list}

List Of Error Package
${err_list}
EOF
}

notify_release_batch() {
  local event_label="${1:-Upload Release}"
  local ok_cnt dup_cnt err_cnt

  ok_cnt="$(wc -l < "$success_log" | xargs)"
  dup_cnt="$(wc -l < "$duplicate_log" | xargs)"
  err_cnt="$(wc -l < "$error_log" | xargs)"

  if (( ok_cnt == 0 && dup_cnt == 0 && err_cnt == 0 )); then
    return 0
  fi

  local report_msg
  report_msg="$(build_release_report "$event_label")"
  printf '%s\n' "$report_msg"
  send_telegram "$report_msg"
}

if [[ -z "$gh_org" ]]; then
  err_msg="Error: target organization (gh_org) is not set."
  echo "$err_msg" >&2
  record_error "${pack_id:-unknown}" "$err_msg"
  notify_release_batch "Upload Release"
  exit 1
fi

if [[ -z "$gh_tok" ]]; then
  err_msg="Error: token (gh_tok) is not set."
  echo "$err_msg" >&2
  record_error "${pack_id:-unknown}" "$err_msg"
  notify_release_batch "Upload Release"
  exit 1
fi

export GH_TOKEN="$gh_tok"
export GITHUB_TOKEN="$gh_tok"

is_yes() {
  local val_in
  val_in="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  [[ "$val_in" == "1" || "$val_in" == "true" || "$val_in" == "yes" ]]
}

slug_rep() {
  local out_nm
  out_nm="$(trim_val "$1")"
  out_nm="${out_nm//++/ -plus- }"
  out_nm="$(printf '%s' "$out_nm" | sed -E 's/[^A-Za-z0-9._-]+/-/g')"
  out_nm="$(printf '%s' "$out_nm" | xargs | tr ' ' '-')"
  out_nm="$(printf '%s' "$out_nm" | sed -E 's/-{2,}/-/g; s/^-+//; s/-+$//')"
  printf '%s' "$out_nm"
}

make_rep() {
  local pkg_nm="$1"
  local rep_nm
  rep_nm="$(slug_rep "$pkg_nm")"
  if [[ -n "$pre_rep" && "$rep_nm" != "$pre_rep"* ]]; then
    printf '%s%s' "$pre_rep" "$rep_nm"
  else
    printf '%s' "$rep_nm"
  fi
}

sanitize_git_tag() {
  local raw_tag="$1"
  raw_tag="$(printf '%s' "$raw_tag" | tr ':' '-' | sed -E 's/[[:space:]~^?*\[\\]+/-/g; s/\.{2,}/-/g; s/^-+//; s/-+$//')"
  printf '%s' "$raw_tag"
}

find_lst() {
  if [[ -n "$list_fp" ]]; then
    if [[ "$list_fp" == /* ]]; then
      printf '%s' "$list_fp"
    else
      printf '%s/%s' "$base_dir" "$list_fp"
    fi
    return 0
  fi

  local stg_fp="${base_dir}/staged/arch/${pack_id}.txt"
  local leg_fp="${base_dir}/.git/pack/${pack_id}.txt"

  if [[ -f "$stg_fp" ]]; then
    printf '%s' "$stg_fp"
  elif [[ -f "$leg_fp" ]]; then
    printf '%s' "$leg_fp"
  else
    printf '%s' "$stg_fp"
  fi
}

url_reachable() {
  local target_url="$1"
  curl -fsSL --max-time 10 --range 0-0 -A "release-arch-pkg/1.0" "$target_url" >/dev/null 2>&1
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
    "https://arch.mirror.constant.com"
    "https://geo.mirror.pkgbuild.com"
    "https://mirror.rackspace.com/archlinux"
    "https://mirrors.kernel.org/archlinux"
    "https://archlinux.mirror.wearetriple.com"
    "https://mirror.pseudoform.org"
    "https://mirror.f4st.host/archlinux"
  )

  for rep_id in "${rep_arr[@]}"; do
    local api_ul="https://archlinux.org/packages/${rep_id}/${tgt_ar}/${pkg_nm}/json/"
    local api_js
    if api_js="$(curl -fsSL --max-time 15 -A "release-arch-pkg/1.0" "$api_ul" 2>/dev/null)"; then
      local p_ver p_rel pkg_arch_field
      p_ver="$(printf '%s' "$api_js" | jq -r '.pkgver // empty')"
      p_rel="$(printf '%s' "$api_js" | jq -r '.pkgrel // empty')"
      pkg_arch_field="$(printf '%s' "$api_js" | jq -r '.arch // empty')"
      if [[ -n "$p_ver" && -n "$p_rel" ]]; then
        local arch_candidates=("$tgt_ar")
        if [[ "$pkg_arch_field" == "any" && "$tgt_ar" != "any" ]]; then
          arch_candidates+=("any")
        fi
        for a_cand in "${arch_candidates[@]}"; do
          for ext_cmp in "pkg.tar.zst" "pkg.tar.xz"; do
            local f_name="${pkg_nm}-${p_ver}-${p_rel}-${a_cand}.${ext_cmp}"
            for m_url in "${mir_arr[@]}"; do
              local try_ul="${m_url}/${rep_id}/os/${tgt_ar}/${f_name}"
              if url_reachable "$try_ul"; then
                printf '%s|%s|%s|%s\n' "$rep_id" "${p_ver}-${p_rel}" "$f_name" "$try_ul"
                return 0
              fi
            done
          done
        done
      fi
    fi

    for m_url in "${mir_arr[@]}"; do
      local dir_ul="${m_url}/${rep_id}/os/${tgt_ar}/"
      local hit_fn
      hit_fn="$(curl -fsSL --max-time 15 -A "release-arch-pkg/1.0" "$dir_ul" 2>/dev/null \
        | grep -oE "${pkg_nm}-[^\"'<>[:space:]]+-(x86_64|any|aarch64)\.(pkg\.tar\.(zst|xz|gz|bz2|lz4))" \
        | sort -V \
        | tail -n 1 || true)"
      if [[ -n "$hit_fn" ]]; then
        local ext_vr
        ext_vr="$(printf '%s' "$hit_fn" | sed -E "s/^${pkg_nm}-//; s/-(x86_64|any|aarch64)\.pkg\.tar\..*$//")"
        printf '%s|%s|%s|%s\n' "$rep_id" "$ext_vr" "$hit_fn" "${dir_ul}${hit_fn}"
        return 0
      fi
    done
  done

  return 1
}

init_rep() {
  local ful_rp="$1"
  local pkg_nm="$2"

  if gh repo view "$ful_rp" >/dev/null 2>&1; then
    return 0
  fi

  echo "Repository '$ful_rp' not found, creating in organization '$gh_org'..."
  if ! gh repo create "$ful_rp" \
    --public \
    --description "Arch Linux package ${pkg_nm}" >/dev/null 2>&1; then
    echo "Warning: failed to create repository '$ful_rp' in '$gh_org' (check token permissions); skipping." >&2
    return 1
  fi
}

purge_release_and_tag() {
  local ful_rp="$1"
  local tag_id="$2"

  echo "Force rebuild enabled: purging release and tag '$tag_id' on '$ful_rp'..."
  gh release delete "$tag_id" -R "$ful_rp" --yes --cleanup-tag 2>/dev/null || true

  local rel_id
  rel_id="$(gh api "repos/${ful_rp}/releases/tags/${tag_id}" --jq '.id // empty' 2>/dev/null || true)"
  if [[ -n "$rel_id" ]]; then
    gh api -X DELETE "repos/${ful_rp}/releases/${rel_id}" >/dev/null 2>&1 || true
  fi

  gh api -X DELETE "repos/${ful_rp}/git/refs/tags/${tag_id}" >/dev/null 2>&1 || true
}

push_rel() {
  local raw_pkg_nm="$1"
  local rep_lb="$2"

  local pkg_nm
  pkg_nm="$(trim_val "$raw_pkg_nm")"

  local raw_mt
  if ! raw_mt="$(find_pkg "$pkg_nm" "$rep_lb" "$arch_dir")"; then
    record_error "$pkg_nm" "could not resolve downloadable package archive"
    return 0
  fi

  IFS='|' read -r r_repo f_ver f_name d_url <<< "$raw_mt"
  local tgt_rp
  tgt_rp="$(make_rep "$pkg_nm")"
  local ful_rp="${gh_org}/${tgt_rp}"

  if ! init_rep "$ful_rp" "$pkg_nm"; then
    record_error "$pkg_nm" "failed creating/accessing repository '${ful_rp}'"
    return 0
  fi

  local raw_tag="${pre_tag}${f_ver}"
  local tag_id
  tag_id="$(sanitize_git_tag "$raw_tag")"

  echo "frc_bld=${frc_bld} | tag_id=${tag_id} | ful_rp=${ful_rp}"
  local pkg_wd="${tmp_dir}/${tgt_rp}"
  rm -rf "$pkg_wd"
  mkdir -p "$pkg_wd"

  if is_yes "$frc_bld"; then
    purge_release_and_tag "$ful_rp" "$tag_id"
  fi

  local arc_fp="${pkg_wd}/${f_name}"
  echo "Downloading '$pkg_nm' ($f_ver) from $d_url ..."
  if ! curl -fL --retry 3 --retry-delay 2 --max-time 120 -A "release-arch-pkg/1.0" -o "$arc_fp" "$d_url"; then
    record_error "$pkg_nm" "failed downloading archive (${d_url})"
    rm -rf "$pkg_wd"
    return 0
  fi

  local sum_fp="${arc_fp}.sha256"
  sha256sum "$arc_fp" > "$sum_fp"

  local rel_tt="${pkg_nm} ${f_ver}"
  local rel_nt
  rel_nt=$(cat <<EOF
Automated Arch Linux package release for **${pkg_nm}**.

- **Package**: \`${pkg_nm}\`
- **Version**: \`${f_ver}\`
- **Archive**: \`${f_name}\`
- **Mirror**: \`${d_url}\`
EOF
)

  if gh release view "$tag_id" -R "$ful_rp" >/dev/null 2>&1; then
    if is_yes "$frc_bld"; then
      record_error "$pkg_nm" "release '${tag_id}' still exists on '${ful_rp}' (force rebuild purge failed)"
      rm -rf "$pkg_wd"
      return 0
    fi
    record_duplicate "$pkg_nm"
    rm -rf "$pkg_wd"
    return 0
  fi

  echo "Creating release '$tag_id' on '$ful_rp'..."
  if ! gh release create "$tag_id" "$arc_fp" "$sum_fp" \
    -R "$ful_rp" \
    --title "$rel_tt" \
    --notes "$rel_nt"; then
    record_error "$pkg_nm" "failed creating release '${tag_id}' on '${ful_rp}'"
    rm -rf "$pkg_wd"
    return 0
  fi

  rm -rf "$pkg_wd"
  record_success "$pkg_nm"
  echo "Successfully published release '$tag_id' to '$ful_rp'."
}

main() {
  while [[ "$#" -ge 1 ]]; do
    case "$1" in
      --force|-f)
        frc_bld="1"
        shift
        ;;
      *)
        break
        ;;
    esac
  done

  if [[ "$#" -ge 1 && -n "${1:-}" ]]; then
    local one_pk
    one_pk="$(trim_val "$1")"
    local one_rp="${2:-$pack_id}"
    push_rel "$one_pk" "$one_rp"
    notify_release_batch "Upload Release"
    return 0
  fi

  local lst_fp
  lst_fp="$(find_lst)"
  local lst_dir
  lst_dir="$(dirname "$lst_fp")"
  if [[ ! -d "$lst_dir" ]]; then
    err_msg="Error: target pack directory '$lst_dir' does not exist."
    echo "$err_msg" >&2
    record_error "${pack_id:-unknown}" "$err_msg"
    notify_release_batch "Upload Release"
    exit 1
  fi

  local rep_lb="${rep_lbl:-$(basename "$lst_fp" .txt)}"
  rep_lb="$(trim_val "$rep_lb")"

  if [[ ! -f "$lst_fp" ]]; then
    err_msg="Error: pack list file not found: '$lst_fp'"
    echo "$err_msg" >&2
    record_error "${pack_id:-unknown}" "$err_msg"
    notify_release_batch "Upload Release"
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

    if [[ "$gap_sec" != "0" && "$gap_sec" != "0.0" ]]; then
      sleep "$gap_sec"
    fi
  done < "$lst_fp"

  echo "Completed release batch: processed $run_cnt packages from $lst_fp."
  notify_release_batch "Upload Release"
}

main "$@"
