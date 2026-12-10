#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Matrix slice builder for repository packages

set -euo pipefail

_verapol_emit_matrix_out_data_() {
    local out_key_name="$1"
    local out_val_data="${2:-}"
    out_val_data="${out_val_data//$'\r'/}"
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        printf '%s=%s\n' "$out_key_name" "$out_val_data" >> "$GITHUB_OUTPUT"
    fi
}

verapol_matrix_repo_slice_run1() {
    local STATE_FOLDER="${STATE_FOLDER:-/tmp/verapol-repobulker}"
    local BASED_TARGET="${BASED_TARGET:-${STATE_FOLDER}/based.list}"
    local BUILDS_FROMS="${BUILDS_FROMS:-1}"
    local MATRIX_RUNER="${MATRIX_RUNER:-5}"
    local src_file_pth="${BASED_TARGET:-/tmp/verapol-repobulker/based.list}"
    local start_idx_nv="${BUILDS_FROMS:-1}"
    local max_runs_nv1="${MATRIX_RUNER:-5}"
    local slice_end_nv=0
    local line_pos_num=0
    local item_idx_num=0
    local cur_line_txt=""
    local part_item_nm=""
    local json_list_v1="["
    local -a slice_arr_ls=()

    if [[ ! "$start_idx_nv" =~ ^[0-9]+$ || "$start_idx_nv" -lt 1 ]]; then
        start_idx_nv=1
    fi
    if [[ ! "$max_runs_nv1" =~ ^[0-9]+$ || "$max_runs_nv1" -lt 1 ]]; then
        max_runs_nv1=1
    fi

    slice_end_nv=$((start_idx_nv + max_runs_nv1 - 1))

    if [[ -f "$src_file_pth" ]]; then
        while IFS= read -r cur_line_txt || [[ -n "$cur_line_txt" ]]; do
            line_pos_num=$((line_pos_num + 1))
            if [[ "$line_pos_num" -lt "$start_idx_nv" ]]; then
                continue
            fi
            if [[ "$line_pos_num" -gt "$slice_end_nv" ]]; then
                break
            fi
            part_item_nm="${cur_line_txt#"${cur_line_txt%%[![:space:]]*}"}"
            part_item_nm="${part_item_nm%"${part_item_nm##*[![:space:]]}"}"
            if [[ -n "$part_item_nm" ]]; then
                slice_arr_ls+=("$part_item_nm")
            fi
        done < "$src_file_pth"
    fi

    for (( item_idx_num = 0; item_idx_num < ${#slice_arr_ls[@]}; item_idx_num++ )); do
        part_item_nm="${slice_arr_ls[$item_idx_num]//\"/\\\"}"
        if [[ "$item_idx_num" -gt 0 ]]; then
            json_list_v1+=","
        fi
        json_list_v1+="\"${part_item_nm}\""
    done
    json_list_v1+="]"

    _verapol_emit_matrix_out_data_ "matrix_items" "$json_list_v1"
    _verapol_emit_matrix_out_data_ "matrix_limit" "$max_runs_nv1"
    printf '%s\n' "$json_list_v1"
}

verapol_matrix_repo_build_run1() {
    verapol_matrix_repo_slice_run1 >/dev/null
}
```[file-tag: code-generated-file-56b2f56c-973f-48d3-b953-a09d5442a64e]

### `taskrun-repobulker.yml`

```yaml
name: Create Packages Repostory

on:
  workflow_dispatch:
    inputs:
      distro_target:
        description: "Distro List"
        required: false
        default: "radova-packs"
        type: choice
        options:
          - "radova-packs"
          - "ravens-packs"
      release_model:
        description: "Release Tags"
        required: false
        default: "production"
        type: choice
        options:
          - "production"
          - "testing"
          - "dry-run"
      archie_models:
        description: "Architecture"
        required: false
        default: "x86_64"
        type: choice
        options:
          - "x86_64"
          - "aarch64"
      package_group:
        description: "Package Group"
        required: false
        default: "based"
        type: choice
        options:
          - "based"
          - "corest"
          - "auxile"
          - "libs32"
      building_from:
        description: "Starting From"
        required: false
        default: "1"
        type: string
      matrix_runers:
        description: "Matrix Runner"
        required: false
        default: "5"
        type: string
      force_release:
        description: "Release Rebuild"
        required: false
        default: false
        type: boolean
      limit_testing:
        description: "Testing Limit"
        required: false
        default: '20'
        type: string
      readme_source:
        description: "Repo Path"
        required: false
        default: ""
        type: string
      cooler_timer:
        description: "Cooldown"
        required: false
        default: ""
        type: string
      custom_users:
        description: "Author Name"
        required: false
        default: ""
        type: string
      custom_email:
        description: "Author Email"
        required: false
        default: ""
        type: string
      custom_target:
        description: "Organization"
        required: false
        default: ""
        type: string
      custom_source:
        description: "Source Directory"
        required: false
        default: "source"
        type: string
      custom_postur:
        description: "Custom Posture"
        required: false
        default: ""
        type: string

permissions:
  contents: read
  actions: write

jobs:
  prepare-matrix:
    runs-on: ubuntu-latest
    env:
      GITHUB_TOKEN: ${{ secrets.REPO_TOKEN   || secrets.ORGZ_TOKEN || secrets.USER_TOKEN || secrets.GITHUB_TOKEN }}
      TARGET_ORGAN: ${{ inputs.custom_target || inputs.distro_target || github.repository_owner }}
      POSTUR_REPOS: ${{ inputs.custom_postur || 'https://github.com/rozard-labs/posture' }}
      CUSTOM_EMAIL: ${{ inputs.custom_email  || 'null@yuros.org' }}
      CUSTOM_USERS: ${{ inputs.custom_users  || 'almuhdilkarim' }}
      README_PATHS: ${{ inputs.readme_source || 'README.md' }}
      ARCHIE_MODEL: ${{ inputs.archie_models || 'x86_64' }}
      RELASE_FORCE: ${{ inputs.force_release || 'false' }}
      PACKAG_GROUP: ${{ inputs.package_group || 'based' }}
      MATRIX_RUNER: ${{ inputs.matrix_runers || '5' }}
      CUSTOM_REPOS: ${{ inputs.custom_source || 'source' }}
      LIMITS_TESTS: ${{ inputs.limit_testing || '20' }}
      BUILDS_FROMS: ${{ inputs.building_from || '1' }}
      RELEAS_MODEL: ${{ inputs.release_model || 'production' }}
      COOLER_TIMER: ${{ inputs.cooler_timer  || '2' }}
      TELE_BOTKEYS: ${{ secrets.BOTS_TOKEN }}
      TELE_BOTCHAT: ${{ secrets.TEAM_CHATS }}
      TELE_BOTPOOL: ${{ secrets.TEAM_TOPIC }}
    outputs:
      repo_build: ${{ steps.prebuild_pool.outputs.repo_build }}
      pack_build: ${{ steps.prebuild_pool.outputs.pack_build }}
      repo_count: ${{ steps.prebuild_pool.outputs.repo_count }}
      skip_build: ${{ steps.prebuild_pool.outputs.skip_build }}
      matrix_items: ${{ steps.matrix_slice.outputs.matrix_items }}
      matrix_limit: ${{ steps.matrix_slice.outputs.matrix_limit }}
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Prepare Conditional
        id: prebuild_pool
        run: |
          set -euo pipefail
          trap 'echo "::error::Failed at line ${BASH_LINENO[0]}: ${BASH_COMMAND}"' ERR
          source engine/main/taskrun-repobulker.sh
          verapol_source_repo_exec_run

      - name: Build Matrix Slice
        id: matrix_slice
        run: |
          set -euo pipefail
          source engine/repo/repostory-matrixer.sh
          verapol_matrix_repo_slice_run1

  matrix-runners:
    needs: prepare-matrix
    if: ${{ needs.prepare-matrix.outputs.skip_build != 'true' && needs.prepare-matrix.outputs.matrix_items != '[]' }}
    runs-on: ubuntu-latest
    env:
      GITHUB_TOKEN: ${{ secrets.REPO_TOKEN   || secrets.ORGZ_TOKEN || secrets.USER_TOKEN || secrets.GITHUB_TOKEN }}
      TARGET_ORGAN: ${{ inputs.custom_target || inputs.distro_target || github.repository_owner }}
      POSTUR_REPOS: ${{ inputs.custom_postur || 'https://github.com/rozard-labs/posture' }}
      CUSTOM_EMAIL: ${{ inputs.custom_email  || 'null@yuros.org' }}
      CUSTOM_USERS: ${{ inputs.custom_users  || 'almuhdilkarim' }}
      README_PATHS: ${{ inputs.readme_source || 'README.md' }}
      ARCHIE_MODEL: ${{ inputs.archie_models || 'x86_64' }}
      RELASE_FORCE: ${{ inputs.force_release || 'false' }}
      PACKAG_GROUP: ${{ inputs.package_group || 'based' }}
      MATRIX_RUNER: ${{ inputs.matrix_runers || '5' }}
      CUSTOM_REPOS: ${{ inputs.custom_source || 'source' }}
      BUILDS_FROMS: ${{ inputs.building_from || '1' }}
      RELEAS_MODEL: ${{ inputs.release_model || 'production' }}
      PACKAG_NAMES: ${{ matrix.package }}
      TELE_BOTKEYS: ${{ secrets.BOTS_TOKEN }}
      TELE_BOTCHAT: ${{ secrets.TEAM_CHATS }}
      TELE_BOTPOOL: ${{ secrets.TEAM_TOPIC }}
    strategy:
      fail-fast: false
      max-parallel: ${{ fromJson(needs.prepare-matrix.outputs.matrix_limit) }}
      matrix:
        package: ${{ fromJson(needs.prepare-matrix.outputs.matrix_items) }}
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: 1. Cloning repository
        id: step_clone
        run: |
          set -euo pipefail
          echo "create repository"

      - name: 2. Create readme
        id: step_readme
        run: |
          set -euo pipefail
          echo "create readme"

      - name: 3. Compile packe
        id: step_compile
        run: |
          set -euo pipefail
          echo "Compiling package: ${PACKAG_NAMES} (${ARCHIE_MODEL}, ${RELEAS_MODEL}, force=${RELASE_FORCE})"

  dispatch-cooldown:
    needs:
      - prepare-matrix
      - matrix-runners
    if: ${{ always() && needs.prepare-matrix.result == 'success' && needs.prepare-matrix.outputs.skip_build != 'true' && needs.matrix-runners.result == 'success' }}
    runs-on: ubuntu-latest
    env:
      GITHUB_TOKEN: ${{ secrets.CORE_TOKEN   || secrets.REPO_TOKEN || secrets.ORGZ_TOKEN || secrets.USER_TOKEN || secrets.GITHUB_TOKEN }}
      TARGET_ORGAN: ${{ inputs.custom_target || inputs.distro_target || github.repository_owner }}
      POSTUR_REPOS: ${{ inputs.custom_postur || 'https://github.com/rozard-labs/posture' }}
      CUSTOM_EMAIL: ${{ inputs.custom_email  || 'null@yuros.org' }}
      CUSTOM_USERS: ${{ inputs.custom_users  || 'almuhdilkarim' }}
      README_PATHS: ${{ inputs.readme_source || 'README.md' }}
      ARCHIE_MODEL: ${{ inputs.archie_models || 'x86_64' }}
      COOLER_TIMER: ${{ inputs.cooler_timer  || '2' }}
      RELASE_FORCE: ${{ inputs.force_release || 'false' }}
      PACKAG_GROUP: ${{ inputs.package_group || 'based' }}
      MATRIX_RUNER: ${{ inputs.matrix_runers || '5' }}
      CUSTOM_REPOS: ${{ inputs.custom_source || 'source' }}
      BUILDS_FROMS: ${{ inputs.building_from || '1' }}
      RELEAS_MODEL: ${{ inputs.release_model || 'production' }}
      REPO_COUNTS: ${{ needs.prepare-matrix.outputs.repo_count }}
      TELE_BOTKEYS: ${{ secrets.BOTS_TOKEN }}
      TELE_BOTCHAT: ${{ secrets.TEAM_CHATS }}
      TELE_BOTPOOL: ${{ secrets.TEAM_TOPIC }}
    steps:
      - name: Dispatch taskrun-repocooler.yml
        run: |
          set -euo pipefail

          total_repos="${REPO_COUNTS:-0}"
          next_counts=$((BUILDS_FROMS + MATRIX_RUNER))

          echo "[INFO]: BUILDS_FROMS=${BUILDS_FROMS}, MATRIX_RUNER=${MATRIX_RUNER}, next_counts=${next_counts}, total_repos=${total_repos}"

          if [[ ! "$total_repos" =~ ^[0-9]+$ || "$next_counts" -gt "$total_repos" ]]; then
            echo "No remaining repositories to build (next offset: ${next_counts}, total repositories: ${total_repos})."
            exit 0
          fi

          PAYLOAD_JSON=$(printf '{"distro_target":"%s","release_model":"%s","archie_models":"%s","package_group":"%s","building_from":"%s","matrix_runers":"%s","custom_source":"%s","custom_postur":"%s"}' \
            "$TARGET_ORGAN" \
            "$RELEAS_MODEL" \
            "$ARCHIE_MODEL" \
            "$PACKAG_GROUP" \
            "$next_counts" \
            "$MATRIX_RUNER" \
            "$CUSTOM_REPOS" \
            "$POSTUR_REPOS")

          gh workflow run taskrun-repocooler.yml \
            --repo "${GITHUB_REPOSITORY}" \
            -f ref="${GITHUB_REF_NAME}" \
            -f inputs_json="$PAYLOAD_JSON" \
            -f wait_minutes="${COOLER_TIMER}" \
            -f workflow_file="taskrun-repomaker.yml" \
            -f queue_group="${TARGET_ORGAN}-${PACKAG_GROUP}"