#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Create Repository Directory on target repositories


_verapol_repository_creator_desc() {

    # Step 1: Load environment variables with uniform 13-character names
    echo "[STEP 1] Loading variables for repository description..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local full_repo_str="${repo_name:-${target_organs}/${pkg_name_vals}}"
    local github_tkn_id="${GITHUB_TOKEN:-}"
    local raw_page_html="${page_data:-}"
    local py_script_loc="${PY_PARSER_DIR:-engine/help}/parsing-pkginfos.py"
    local pkg_desc_text=""

    # Step 2: Validate page_data, target repository, and parser script
    echo "[STEP 2] Validating page_data, target repository, and parser..."
    if [[ -z "$raw_page_html" ]]; then
        echo "[WARN] page_data is empty. Skipping description update."
        return 0
    fi

    if [[ -z "$full_repo_str" || "$full_repo_str" == "/" ]]; then
        echo "[ERROR] Missing target repository (repo_name or TARGET_ORGAN/PACKAG_NAMES)."
        return 1
    fi

    if [[ ! -f "$py_script_loc" ]]; then
        echo "[WARN] Python parser not found at ${py_script_loc}. Skipping description update."
        return 0
    fi

    # Step 3: Extract description from HTML using external Python parser
    echo "[STEP 3] Extracting description via ${py_script_loc} --desc..."
    pkg_desc_text="$(printf '%s\n' "$raw_page_html" | python3 "$py_script_loc" --desc || true)"
    if [[ -z "$pkg_desc_text" ]]; then
        echo "[WARN] Description not found in page_data. Skipping description update."
        return 0
    fi
    echo "[INFO] pkg_desc_text=${pkg_desc_text}"

    # Step 4: Update repository description (About section) via gh CLI
    echo "[STEP 4] Updating description on ${full_repo_str}..."
    if ! command -v gh >/dev/null 2>&1; then
        echo "[WARN] gh CLI not available. Skipping description update."
        return 0
    fi

    if [[ -n "$github_tkn_id" ]]; then
        GH_TOKEN="$github_tkn_id" gh repo edit "$full_repo_str" --description "$pkg_desc_text"
    else
        gh repo edit "$full_repo_str" --description "$pkg_desc_text"
    fi
    echo "[INFO] Description updated for ${full_repo_str}."

    return 0
}


_verapol_repository_creator_rels() {
    # Step 1: Load environment variables with uniform 13-character names
    echo "[STEP 1] Loading variables for repository releases..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local full_repo_str="${repo_name:-${target_organs}/${pkg_name_vals}}"
    local github_tkn_id="${GITHUB_TOKEN:-}"
    local raw_list_data="${COMPILE_LIST:-}"
    local chk_item_name=""
    local is_pkg_listed=0

    # Step 2: Validate required repository and package variables
    echo "[STEP 2] Validating target repository and package name..."
    if [[ -z "$full_repo_str" || "$full_repo_str" == "/" || -z "$pkg_name_vals" ]]; then
        echo "[WARN] Missing target repository or PACKAG_NAMES. Skipping release setup."
        return 0
    fi

    # Step 3: Check whether PACKAG_NAMES exists in COMPILE_LIST
    echo "[STEP 3] Checking if '${pkg_name_vals}' exists in COMPILE_LIST..."
    if [[ -n "$raw_list_data" ]]; then
        while IFS= read -r chk_item_name; do
            chk_item_name="${chk_item_name#"${chk_item_name%%[![:space:]]*}"}"
            chk_item_name="${chk_item_name%"${chk_item_name##*[![:space:]]}"}"
            if [[ -n "$chk_item_name" && "$chk_item_name" == "$pkg_name_vals" ]]; then
                is_pkg_listed=1
                break
            fi
        done < <(printf '%s\n' "$raw_list_data" | tr ',;' '\n' | tr -s '[:space:]' '\n')
    fi

    if ! command -v gh >/dev/null 2>&1; then
        echo "[WARN] gh CLI not available. Skipping release update."
        return 0
    fi

   # Step 4: Toggle releases via GitHub REST API based on COMPILE_LIST
    if [[ "$is_pkg_listed" -eq 1 ]]; then
        echo "[STEP 4] '${pkg_name_vals}' found in COMPILE_LIST. Enabling releases on ${full_repo_str}..."
        if [[ -n "$github_tkn_id" ]]; then
            GH_TOKEN="$github_tkn_id" gh api -X PATCH "repos/${full_repo_str}" -F has_releases=true >/dev/null
        else
            gh api -X PATCH "repos/${full_repo_str}" -F has_releases=true >/dev/null
        fi
        echo "[INFO] Releases enabled for ${full_repo_str}."
    else
        echo "[STEP 4] '${pkg_name_vals}' not in COMPILE_LIST. Disabling releases on ${full_repo_str}..."
        if [[ -n "$github_tkn_id" ]]; then
            GH_TOKEN="$github_tkn_id" gh api -X PATCH "repos/${full_repo_str}" -F has_releases=false >/dev/null
        else
            gh api -X PATCH "repos/${full_repo_str}" -F has_releases=false >/dev/null
        fi
        echo "[INFO] Releases disabled for ${full_repo_str}."
    fi

    return 0
}


_verapol_repository_creator_tags() {

    # Step 1: Load environment variables with uniform 13-character names
    echo "[STEP 1] Loading variables for repository topics..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local full_repo_str="${repo_name:-${target_organs}/${pkg_name_vals}}"
    local raw_page_html="${page_data:-}"
    local py_parse_path="${SCRIPT_DIR:-engine/help}/parsing-pkginfos.py"
    local data_tags_val=""
    local raw_tag_items=""
    local clean_tag_str=""
    local topic_args_ar=()

    # Step 2: Validate page_data, target repository, and parser script
    echo "[STEP 2] Validating page_data, target repository, and parser..."
    if [[ -z "$raw_page_html" || -z "$full_repo_str" ]]; then
        echo "[WARN] Missing page_data or target repository. Skipping topics."
        return 0
    fi

    if [[ ! -f "$py_parse_path" ]]; then
        echo "[WARN] Parser script not found at ${py_parse_path}. Skipping topics."
        return 0
    fi

    # Step 3: Extract Provides value via external Python parser
    echo "[STEP 3] Extracting Provides via ${py_parse_path} --tags..."
    data_tags_val="$(printf '%s\n' "$raw_page_html" | python3 "$py_parse_path" --tags || true)"
    if [[ -z "$data_tags_val" ]]; then
        echo "[WARN] Provides not found in page_data. Skipping topics update."
        return 0
    fi
    echo "[INFO] data_tags=${data_tags_val}"

    # Step 4: Normalize items into valid GitHub topics and apply via gh CLI
    echo "[STEP 4] Applying topics to ${full_repo_str}..."
    while IFS= read -r raw_tag_items; do
        clean_tag_str="$(printf '%s' "$raw_tag_items" \
            | tr '[:upper:]' '[:lower:]' \
            | sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//; s/-+/-/g' \
            | cut -c1-50)"
        if [[ -n "$clean_tag_str" ]]; then
            topic_args_ar+=(--add-topic "$clean_tag_str")
        fi
    done < <(printf '%s\n' "$data_tags_val" | tr ',' '\n')

    if [[ ${#topic_args_ar[@]} -gt 0 ]] && command -v gh >/dev/null 2>&1; then
        gh repo edit "$full_repo_str" "${topic_args_ar[@]}"
        echo "[INFO] Topics updated for ${full_repo_str}."
    else
        echo "[WARN] No valid topics or gh CLI unavailable."
    fi

    return 0
}


_verapol_repository_creator_link() {
    # Step 1: Load environment variables with uniform 13-character names
    echo "[STEP 1] Loading variables for repository homepage link..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local full_repo_str="${repo_name:-${target_organs}/${pkg_name_vals}}"
    local raw_page_html="${page_data:-}"
    local py_parse_path="${SCRIPT_DIR:-engine/help}/parsing-pkginfos.py"
    local clean_link_st=""

    # Step 2: Validate page_data, target repository, and Python parser
    echo "[STEP 2] Validating page_data, target repository, and parser..."
    if [[ -z "$raw_page_html" || -z "$full_repo_str" ]]; then
        echo "[WARN] Missing page_data or target repository. Skipping link."
        return 0
    fi

    if [[ ! -f "$py_parse_path" ]]; then
        echo "[WARN] Parser script not found at ${py_parse_path}. Skipping link."
        return 0
    fi

    # Step 3: Extract Upstream URL via external Python script
    echo "[STEP 3] Extracting Upstream URL via ${py_parse_path} --link..."
    clean_link_st="$(printf '%s\n' "$raw_page_html" | python3 "$py_parse_path" --link || true)"
    if [[ -z "$clean_link_st" ]]; then
        echo "[WARN] Upstream URL not found in page_data. Skipping homepage update."
        return 0
    fi
    echo "[INFO] Upstream URL=${clean_link_st}"

    # Step 4: Set repository website/homepage via gh CLI
    echo "[STEP 4] Setting homepage link on ${full_repo_str}..."
    if command -v gh >/dev/null 2>&1; then
        gh repo edit "$full_repo_str" --homepage "$clean_link_st"
        echo "[INFO] Homepage updated to ${clean_link_st}."
    else
        echo "[WARN] gh CLI not available. Skipping homepage update."
    fi

    return 0
}


_verapol_repository_creator_subs() {
    # Step 1: Load environment variables with uniform 13-character names
    echo "[STEP 1] Loading variables for git submodule registration..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local repo_dir_path="${WORKDIR_REPOS:-/tmp/verapol-repos}/${pkg_name_vals}"
    local sub_base_urls="https://gitlab.archlinux.org/archlinux/packaging/packages"
    local sub_repo_urls="${sub_base_urls}/${pkg_name_vals}.git"
    local sub_target_dr="builder/maker"
    local full_sub_path="${repo_dir_path}/${sub_target_dr}"
    local git_mod_dir_p="${repo_dir_path}/.git/modules/${sub_target_dr}"
    local author_name_s="${CUSTOM_USERS:-almuhdilkarim}"
    local author_mail_s="${CUSTOM_EMAIL:-null@yuros.org}"

    # Step 2: Validate required inputs and local repository directory
    echo "[STEP 2] Validating PACKAG_NAMES and repository directory..."
    if [[ -z "$pkg_name_vals" || ! -d "${repo_dir_path}/.git" ]]; then
        echo "[WARN] Missing PACKAG_NAMES (${pkg_name_vals}) or .git at ${repo_dir_path}. Skipping submodule."
        return 0
    fi

    # Step 3: Check if package exists on Arch Linux GitLab packaging remote
    echo "[STEP 3] Checking remote existence at ${sub_repo_urls}..."
    if ! git ls-remote --exit-code "$sub_repo_urls" HEAD; then
        echo "[WARN] Package '${pkg_name_vals}' unreachable or not found at ${sub_repo_urls}. Skipping submodule."
        return 0
    fi

    # Step 4: Remove existing index entry, module cache, and directory before adding submodule
    echo "[STEP 4] Cleaning existing index, module cache, and path at ${sub_target_dr}..."
    git -C "$repo_dir_path" rm -r -f --cached --ignore-unmatch "$sub_target_dr" >/dev/null 2>&1 || true
    rm -rf "$full_sub_path" "$git_mod_dir_p"
    mkdir -p "$(dirname "$full_sub_path")"

    # Step 5: Register git submodule at builder/maker
    echo "[STEP 5] Registering submodule ${sub_repo_urls} at ${sub_target_dr}..."
    if ! git -C "$repo_dir_path" submodule add --force "$sub_repo_urls" "$sub_target_dr"; then
        echo "[ERROR] Failed to register submodule ${sub_repo_urls} at ${sub_target_dr}."
        return 1
    fi

    # Step 6: Stage, commit, and push submodule changes to remote main branch
    echo "[STEP 6] Committing and pushing submodule changes to origin main..."
    git -C "$repo_dir_path" add .gitmodules "$sub_target_dr"
    if ! git -C "$repo_dir_path" diff --cached --quiet; then
        git -C "$repo_dir_path" \
            -c "user.name=${author_name_s}" \
            -c "user.email=${author_mail_s}" \
            commit -m "chore(${pkg_name_vals}): add builder/maker submodule"
        git -C "$repo_dir_path" push -u origin main
        echo "[INFO] Submodule committed and pushed to ${target_organs}/${pkg_name_vals}."
    else
        echo "[WARN] No staged submodule changes to commit."
    fi

    return 0
}


_verapol_repository_creator_page() {
    # Step 1: Load environment variables with uniform 13-character names
    echo "[STEP 1] Loading variables for GitHub Pages Action source..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local full_repo_str="${repo_name:-${target_organs}/${pkg_name_vals}}"
    local github_tkn_id="${GITHUB_TOKEN:-}"
    local page_bld_type="workflow"
    local chk_page_urls=""
    local put_err_msgs=""

    # Step 2: Validate required target repository variable and gh CLI
    echo "[STEP 2] Validating target repository and gh CLI..."
    if [[ -z "$full_repo_str" || "$full_repo_str" == "/" ]]; then
        echo "[WARN] Missing target repository. Skipping GitHub Pages Action setup."
        return 0
    fi

    if ! command -v gh >/dev/null 2>&1; then
        echo "[WARN] gh CLI not available. Skipping GitHub Pages Action setup."
        return 0
    fi

    # Step 3: Check if GitHub Pages already exists on target repository
    echo "[STEP 3] Checking existing GitHub Pages status on ${full_repo_str}..."
    chk_page_urls=""
    if [[ -n "$github_tkn_id" ]]; then
        chk_page_urls="$(GH_TOKEN="$github_tkn_id" gh api "repos/${full_repo_str}/pages" --jq '.html_url // empty' 2>/dev/null || true)"
    else
        chk_page_urls="$(gh api "repos/${full_repo_str}/pages" --jq '.html_url // empty' 2>/dev/null || true)"
    fi

    # Step 4: Set source to GitHub Actions (workflow) via PUT if active, or POST if new/404
    if [[ -n "$chk_page_urls" ]]; then
        echo "[STEP 4] Updating existing GitHub Pages source to '${page_bld_type}' via PUT on ${full_repo_str}..."
        put_err_msgs=""
        if [[ -n "$github_tkn_id" ]]; then
            put_err_msgs="$(printf '{"build_type":"%s"}' "$page_bld_type" | GH_TOKEN="$github_tkn_id" gh api -X PUT "repos/${full_repo_str}/pages" --input - >/dev/null 2>&1 && echo "OK" || true)"
        else
            put_err_msgs="$(printf '{"build_type":"%s"}' "$page_bld_type" | gh api -X PUT "repos/${full_repo_str}/pages" --input - >/dev/null 2>&1 && echo "OK" || true)"
        fi

        if [[ "$put_err_msgs" == "OK" ]]; then
            echo "[INFO] GitHub Pages source set to GitHub Actions (${page_bld_type}) for ${full_repo_str}."
            return 0
        fi

        echo "[WARN] PUT on /pages failed for ${full_repo_str}. Trying POST fallback with build_type=${page_bld_type}..."
    else
        echo "[STEP 4] Enabling GitHub Pages with '${page_bld_type}' source via POST on ${full_repo_str}..."
    fi

    if [[ -n "$github_tkn_id" ]]; then
        printf '{"build_type":"%s"}' "$page_bld_type" | GH_TOKEN="$github_tkn_id" gh api -X POST "repos/${full_repo_str}/pages" --input - >/dev/null || return 1
    else
        printf '{"build_type":"%s"}' "$page_bld_type" | gh api -X POST "repos/${full_repo_str}/pages" --input - >/dev/null || return 1
    fi

    echo "[INFO] GitHub Pages source set to GitHub Actions (${page_bld_type}) for ${full_repo_str}."
    return 0
}


_verapol_repository_creator_team() {
    # Step 1: Load environment variables with uniform 13-character names
    echo "[STEP 1] Loading variables to add 'devpack' team to repository..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local full_repo_str="${repo_name:-${GITHUB_REPOSITORY:-}}"
    local github_tkn_id="${GITHUB_TOKEN:-}"
    local team_slug_val="${TEAM_SLUG_NAME:-devpack}"
    local team_perm_lvl="${TEAM_PERM_LEVEL:-push}"
    local chk_team_slug=""

    # Step 2: Resolve organization and target repository cleanly
    echo "[STEP 2] Validating and resolving organization and target repository..."
    if [[ -z "$full_repo_str" && -n "$target_organs" && -n "$pkg_name_vals" ]]; then
        full_repo_str="${target_organs}/${pkg_name_vals}"
    fi

    if [[ -z "$target_organs" && "$full_repo_str" == */* ]]; then
        target_organs="${full_repo_str%%/*}"
    fi

    if [[ -z "$target_organs" || -z "$full_repo_str" || "$full_repo_str" != */* ]]; then
        echo "[WARN] Missing organization or target repository. Skipping team assignment."
        return 0
    fi

    if ! command -v gh >/dev/null 2>&1; then
        echo "[WARN] gh CLI not available. Skipping team assignment."
        return 0
    fi

    # Step 3: Verify team exists in organization before assigning to repository
    echo "[STEP 3] Checking if team '${team_slug_val}' exists in ${target_organs}..."
    chk_team_slug=""
    if [[ -n "$github_tkn_id" ]]; then
        chk_team_slug="$(GH_TOKEN="$github_tkn_id" gh api "orgs/${target_organs}/teams/${team_slug_val}" --jq '.slug // empty' 2>/dev/null || true)"
    else
        chk_team_slug="$(gh api "orgs/${target_organs}/teams/${team_slug_val}" --jq '.slug // empty' 2>/dev/null || true)"
    fi

    if [[ -z "$chk_team_slug" ]]; then
        echo "[WARN] Team '${team_slug_val}' not found in ${target_organs}. Skipping team assignment."
        return 0
    fi
    echo "[INFO] Team '${chk_team_slug}' found in ${target_organs}."

    # Step 4: Add or ensure team access on target repository via PUT
    echo "[STEP 4] Adding team '${chk_team_slug}' (${team_perm_lvl}) to ${full_repo_str}..."
    if [[ -n "$github_tkn_id" ]]; then
        GH_TOKEN="$github_tkn_id" gh api -X PUT "orgs/${target_organs}/teams/${chk_team_slug}/repos/${full_repo_str}" \
            -f "permission=${team_perm_lvl}" >/dev/null || return 1
    else
        gh api -X PUT "orgs/${target_organs}/teams/${chk_team_slug}/repos/${full_repo_str}" \
            -f "permission=${team_perm_lvl}" >/dev/null || return 1
    fi

    echo "[INFO] Team '${chk_team_slug}' assigned to ${full_repo_str} (permission=${team_perm_lvl})."
    return 0
}


_verapol_repository_creator_data() {
    # Step 1: Load target environment variables with uniform 13-character variable names
    echo "[STEP 1] Loading package name, architecture, and target URL..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local arch_typs_val="${ARCHIE_MODEL:-x86_64}"
    local target_organs="${TARGET_ORGAN:-}"
    local repo_dir_path="${WORKDIR_REPOS:-/tmp/verapol-repos}/${pkg_name_vals}"
    local pkg_page_urls="https://archlinux.org/packages/extra/${arch_typs_val}/${pkg_name_vals}/"
    local raw_html_data=""
    local pkg_desc_text=""

    # Step 2: Validate required package name input
    echo "[STEP 2] Validating PACKAG_NAMES..."
    if [[ -z "$pkg_name_vals" ]]; then
        echo "[ERROR] Missing PACKAG_NAMES."
        return 1
    fi

    # Step 3: Fetch HTML page from Arch Linux packages site using curl
    echo "[STEP 3] Fetching HTML from ${pkg_page_urls}..."
    if command -v curl >/dev/null 2>&1; then
        raw_html_data="$(curl -fsSL "$pkg_page_urls" || true)"
    fi

    # Step 4: Save HTML safely into page_data without spaces around '='
    echo "[STEP 4] Exporting page_data..."
    page_data="$raw_html_data"
    export page_data

    return 0
}


_verapol_repository_creator_make() {
    # step 1: load target environment variables and repository paths
    echo "[STEP 1] Loading environment variables and repository paths..."
    local pkg_name_vals="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local repo_dir_path="${WORKDIR_REPOS:-/tmp/verapol-repos}/${pkg_name_vals}"
    local auto_file_cfg="${repo_dir_path}/config/auto.json"
    local tmpl_repo_url="https://github.com/rozard-labs/packers.git"
    local full_repo_str="${target_organs}/${pkg_name_vals}"
    local author_name_s="${CUSTOM_USERS:-almuhdilkarim}"
    local author_mail_s="${CUSTOM_EMAIL:-null@yuros.org}"
    local github_tkn_id="${GITHUB_TOKEN:-}"

    # step 2: validate required package and organization inputs
    echo "[STEP 2] Validating package name and target organization..."
    if [[ -z "$pkg_name_vals" || -z "$target_organs" ]]; then
        echo "[ERROR] Missing PACKAG_NAMES or TARGET_ORGAN."
        return 1
    fi

    # step 3: check existing local directory and auto.json configuration
    echo "[STEP 3] Checking local directory (${repo_dir_path}) and auto.json..."
    if [[ -d "$repo_dir_path" ]]; then
        if [[ -f "$auto_file_cfg" ]]; then
            echo "[INFO] Directory and auto.json exist. Skipping repository creation."
            return 0
        fi

        echo "[WARN] auto.json not found. Removing existing local directory and remote repository..."
        rm -rf "$repo_dir_path"
        if [[ -n "$github_tkn_id" ]] && command -v gh >/dev/null 2>&1; then
            gh repo delete "$full_repo_str" --yes >/dev/null 2>&1 || true
        fi
    fi

    # step 4: Clone template repository and prepare a clean single initial commit on main
    echo "[STEP 4] Cloning template from ${tmpl_repo_url} to ${repo_dir_path}..."
    mkdir -p "$(dirname "$repo_dir_path")"
    git clone --depth=1 "$tmpl_repo_url" "$repo_dir_path"

    echo "[STEP 4.1] Re-initializing clean initial commit on branch main..."
    rm -rf "${repo_dir_path}/.git"
    git -C "$repo_dir_path" init -b main
    git -C "$repo_dir_path" config http.postBuffer 524288000
    git -C "$repo_dir_path" config user.name "$author_name_s"
    git -C "$repo_dir_path" config user.email "$author_mail_s"
    git -C "$repo_dir_path" add -A
    git -C "$repo_dir_path" commit -m "chore(${pkg_name_vals}): initialize packer repository"
    git -C "$repo_dir_path" fsck --no-dangling

    # Step 5: Create remote repository on target organization and push branch main
    echo "[STEP 5] Ensuring remote repository ${full_repo_str} exists and pushing main..."
    if [[ -n "$github_tkn_id" ]] && command -v gh >/dev/null 2>&1; then
        if ! gh repo view "$full_repo_str" >/dev/null 2>&1; then
            echo "[INFO] Creating repository ${full_repo_str}..."
            gh repo create "$full_repo_str" --public
        fi

        echo "[STEP 5.1] Configuring remote origin and force-pushing main to ${full_repo_str}..."
        git -C "$repo_dir_path" remote remove origin >/dev/null 2>&1 || true
        git -C "$repo_dir_path" remote add origin "https://x-access-token:${github_tkn_id}@github.com/${full_repo_str}.git"
        git -C "$repo_dir_path" push --force -u origin main
    else
        echo "[WARN] GITHUB_TOKEN or gh CLI not available. Skipping remote creation and push."
    fi

    # Step 6: Export target repository name for downstream steps
    echo "[STEP 6] Exporting repo_name=${full_repo_str}..."
    export repo_name="$full_repo_str"
}


verapol_repository_creator_proc() {
    _verapol_repository_creator_make
    _verapol_repository_creator_data
    _verapol_repository_creator_desc
    _verapol_repository_creator_rels
    _verapol_repository_creator_tags
    _verapol_repository_creator_link
    _verapol_repository_creator_subs
    _verapol_repository_creator_page
    _verapol_repository_creator_team
}


verapol_repository_creator_stat() {
    local checkstatuse=""
    local pkg_name_val="${PACKAG_NAMES:-}"
    local target_organs="${TARGET_ORGAN:-}"
    local force_release="${RELASE_FORCE:-false}"
    local repo_dir_path="${WORKDIR_REPOS:-/tmp/verapol-repos}/${pkg_name_val}"
    local auto_file_cfg="${repo_dir_path}/config/auto.json"

    if [[ -z "$pkg_name_val" || -z "$target_organs" ]]; then
        checkstatuse="false"
        echo "$checkstatuse"
        return 0
    fi

    if [[ ! -d "$repo_dir_path" ]]; then
        checkstatuse="true"
        echo "$checkstatuse"
        return 0
    fi

    if [[ ! -f "$auto_file_cfg" || "$force_release" == "true" ]]; then
        checkstatuse="true"
        export auto_file_cfg
    else
        checkstatuse="false"
    fi

    echo "$checkstatuse"
}


verapol_repository_creator_init() {
    local status
    status="$(verapol_repository_creator_stat)"

    if [[ "$status" == "true" ]]; then
        verapol_repository_creator_proc
    fi
}