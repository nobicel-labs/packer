#!/usr/bin/env bash
set -euo pipefail

WORK_DIRS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIRS="$(cd "${WORK_DIRS}/.." && pwd)"
REPO_FILE="${REPO_FILE:-${ROOT_DIRS}/staged/active.json}"

# read current active file
read_active_file() {

    local field="$1"

    [[ -f "${REPO_FILE}" ]] || {
      echo "Active state file not found: ${REPO_FILE}" >&2
      return 1
    }
    jq -e 'type == "array" and length > 0' "${REPO_FILE}" >/dev/null
    jq -r ".[0].${field} // empty" "${REPO_FILE}"
}


local_repo=$(read_active_file "target")
local_vers=$(gh release view -R $local_repo --json tagName -q .tagName 2>/dev/null || echo "false" ) 
local_make=$(
	gh api "repos/${local_repo}/contents/configs/make.json" --jq '.content // empty' \
		| tr -d '\n' \
		| base64 -d \
		| jq -ec .
)


echo $local_repo;
echo $local_vers;


return;


step_meta() {
  set_step "Read active state & config"
  require_bins jq curl gh base64

  local active_org active_repo active_target
  active_org=$(read_active_entry "org")
  active_repo=$(read_active_entry "repo")
  active_target=$(read_active_entry "target")

  if [[ -z "$active_target" && -n "$active_org" && -n "$active_repo" ]]; then
    active_target="${active_org}/${active_repo}"
  fi

  [[ -n "$active_org" && -n "$active_repo" && -n "$active_target" ]] || {
    echo "Invalid active target in ${ACTIVE_FILE}" >&2
    return 1
  }

  fetch_remote_config "$active_org" "$active_repo" "$active_target"
  validate_meta

  local kind src_mode src_type pub_enabled pub_dest
  kind=$(meta_get '.kind')
  src_mode=$(meta_get '.source.mode')
  src_type=$(meta_get '.source.type')
  pub_enabled=$(meta_get '.publish.enabled')
  pub_dest=$(meta_get '.publish.destination')

  echo "Active target=${active_target} | kind=${kind} | mode=${src_mode} | type=${src_type}"

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
      echo "org=${active_org}"
      echo "repo=${active_repo}"
      echo "target=${active_target}"
      echo "kind=${kind}"
      echo "src_mode=${src_mode}"
      echo "src_type=${src_type}"
      echo "publish_enabled=${pub_enabled:-false}"
      echo "publish_dest=${pub_dest:-github-release}"
    } >> "${GITHUB_OUTPUT}"
  fi
}

step_version() {
  set_step "Compare repo release vs upstream version"
  local active_target mode type name repo repo_ver up_ver should_build="false"

  active_target=$(read_active_entry "target")
  [[ -n "$active_target" ]] && export TARGET_REPO="$active_target"

  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')

  repo_ver=$(get_repo_release_version)
  up_ver=$(get_upstream_version "$mode" "$type" "$name" "$repo")

  if should_run_build "$repo_ver" "$up_ver"; then
    should_build="true"
  fi

  echo "target=${active_target} repo_ver=${repo_ver:-none} up_ver=${up_ver:-unknown} should_build=${should_build}"

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "should_build=${should_build}" >> "${GITHUB_OUTPUT}"
  fi
}

step_make() {
  set_step "Run make pipeline"
  local target mode type name repo
  target=$(read_active_entry "target")
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')

  echo "[MAKE] target=${target} name=${name} mode=${mode} type=${type} repo=${repo} work=${WORK_DIR} out=${OUT_DIR}"
}

step_pack() {
  set_step "Run pack pipeline"
  local target mode type name repo file
  target=$(read_active_entry "target")
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')
  file=$(meta_get '.source.file')

  echo "[PACK] target=${target} name=${name} mode=${mode} type=${type} repo=${repo} file=${file} out=${OUT_DIR}"
}

step_sync() {
  set_step "Run sync pipeline"
  local target mode type name repo file sign
  target=$(read_active_entry "target")
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')
  file=$(meta_get '.source.file')
  sign=$(meta_get '.source.sign')

  echo "[SYNC] target=${target} name=${name} mode=${mode} type=${type} repo=${repo} file=${file} sign=${sign} out=${OUT_DIR}"
}

step_appimage() {
  set_step "Run appimage pipeline"
  local target mode type name repo file
  target=$(read_active_entry "target")
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')
  file=$(meta_get '.source.file')

  echo "[APPIMAGE] target=${target} name=${name} mode=${mode} type=${type} repo=${repo} file=${file} out=${OUT_DIR}"
}

step_run() {
  local kind
  kind=$(meta_get '.kind')
  case "$kind" in
    make)     step_make ;;
    pack)     step_pack ;;
    sync)     step_sync ;;
    appimage) step_appimage ;;
    *)
      set_step "Run pipeline"
      echo "Unsupported kind: ${kind}" >&2
      return 1
      ;;
  esac
}

step_publish() {
  set_step "Publish release"
  local active_target enabled dest
  active_target=$(read_active_entry "target")
  [[ -n "$active_target" ]] && export TARGET_REPO="$active_target"

  enabled=$(meta_get '.publish.enabled')
  dest=$(meta_get '.publish.destination')
  publish_artifact "${enabled:-false}" "${dest:-github-release}"
}

step_notify_error() {
  notify_error
}

cmd="${1:-all}"
case "$cmd" in
  meta)         step_meta ;;
  version)      step_version ;;
  run)          step_run ;;
  make)         step_make ;;
  pack)         step_pack ;;
  sync)         step_sync ;;
  appimage)     step_appimage ;;
  publish)      step_publish ;;
  notify-error) step_notify_error ;;
  all)
    step_meta
    step_version
    step_run
    step_publish
    ;;
  *)
    echo "Usage: $0 {meta|version|run|make|pack|sync|appimage|publish|notify-error|all}" >&2
    exit 1
    ;;
esac