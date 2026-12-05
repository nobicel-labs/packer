#!/usr/bin/env bash
set -euo pipefail

MAKE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=auxilery/core.sh
source "${MAKE_SCRIPT_DIR}/core.sh"

step_meta() {
  set_step "Read metadata"
  require_bins jq curl gh
  validate_meta

  local kind src_mode src_type pub_enabled pub_dest
  kind=$(meta_get '.kind')
  src_mode=$(meta_get '.source.mode')
  src_type=$(meta_get '.source.type')
  pub_enabled=$(meta_get '.publish.enabled')
  pub_dest=$(meta_get '.publish.destination')

  echo "Metadata valid: name=$(meta_get '.name') kind=${kind} mode=${src_mode} type=${src_type}"

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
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
  local mode type name repo repo_ver up_ver should_build="false"

  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')

  repo_ver=$(get_repo_release_version)
  up_ver=$(get_upstream_version "$mode" "$type" "$name" "$repo")

  if should_run_build "$repo_ver" "$up_ver"; then
    should_build="true"
  fi

  echo "repo_ver=${repo_ver:-none} up_ver=${up_ver:-unknown} should_build=${should_build}"

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "should_build=${should_build}" >> "${GITHUB_OUTPUT}"
  fi
}

step_make() {
  set_step "Run make pipeline"
  local mode type name repo
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')

  echo "[MAKE] name=${name} mode=${mode} type=${type} repo=${repo} work=${WORK_DIR} out=${OUT_DIR}"
}

step_pack() {
  set_step "Run pack pipeline"
  local mode type name repo file
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')
  file=$(meta_get '.source.file')

  echo "[PACK] name=${name} mode=${mode} type=${type} repo=${repo} file=${file} out=${OUT_DIR}"
}

step_sync() {
  set_step "Run sync pipeline"
  local mode type name repo file sign
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')
  file=$(meta_get '.source.file')
  sign=$(meta_get '.source.sign')

  echo "[SYNC] name=${name} mode=${mode} type=${type} repo=${repo} file=${file} sign=${sign} out=${OUT_DIR}"
}

step_appimage() {
  set_step "Run appimage pipeline"
  local mode type name repo file
  mode=$(meta_get '.source.mode')
  type=$(meta_get '.source.type')
  name=$(meta_get '.source.name')
  repo=$(meta_get '.source.repo')
  file=$(meta_get '.source.file')

  echo "[APPIMAGE] name=${name} mode=${mode} type=${type} repo=${repo} file=${file} out=${OUT_DIR}"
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
  local enabled dest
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