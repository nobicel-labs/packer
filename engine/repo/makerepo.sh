#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Create Repository Directory on target repository


_verapol_repository_creator_desc() {
    
    # Setup Repository Topic
    # extract data from page_data, find data at <table id="pkginfo"><tr><th>Provides:</th><td>[VALUE]</td></tr>
    # save as data_tags
    # add data_gats to repository topics. Edit repository details > Topics
    echo "create topic"
}

_verapol_repository_creator_rels() {
    
    # check package is build or compile
    # if true
    # checked Edit repository details > Include in the home page > Release
    echo "check release"
}

_verapol_repository_creator_tags() {
    # Setup Repository Topic
    # extract data from page_data, find data at <table id="pkginfo"><tr><th>Provides:</th><td>[VALUE]</td></tr>
    # save as data_tags
    # add data_gats to repository topics. Edit repository details > Topics
    echo "Topics"
}

_verapol_repository_creator_link() {
    # Setup Repository Link
    # extract data from page_data, find data at <table id="pkginfo"><tr><th>Repository</th><td>[VALUE]</td></tr>
    # save as data_link
    # add data_link to repository link. Edit repository details > Website
    echo "Add Link"
}

_verapol_repository_creator_subs() {
    # register git submodule
    # get pkg build file https://gitlab.archlinux.org/archlinux/packaging/packages/[package_name]
    # clone to targetdir/builder/maker
    return 0
}

_verapol_repository_creator_data() {
    # parse html
    # get data from https://archlinux.org/packages/extra/x86_64/[package_name]
    # scraping html
    # save on varible page_data
    # export page_data
    return 0
}


verapol_repository_creator_make() {
    # Step 1: Load target environment variables and repository paths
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

    # Step 2: Validate required package and organization inputs
    echo "[STEP 2] Validating package name and target organization..."
    if [[ -z "$pkg_name_vals" || -z "$target_organs" ]]; then
        echo "[ERROR] Missing PACKAG_NAMES or TARGET_ORGAN."
        return 1
    fi

    # Step 3: Check existing local directory and auto.json configuration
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

    # Step 4: Clone template repository and prepare a clean single initial commit on main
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

        echo "[STEP 5.1] Configuring remote origin and pushing to ${full_repo_str}..."
        git -C "$repo_dir_path" remote add origin "https://x-access-token:${github_tkn_id}@github.com/${full_repo_str}.git"
        git -C "$repo_dir_path" push -u origin main
    else
        echo "[WARN] GITHUB_TOKEN or gh CLI not available. Skipping remote creation and push."
    fi

    # Step 6: Export target repository name for downstream steps
    echo "[STEP 6] Exporting repo_name=${full_repo_str}..."
    export repo_name="$full_repo_str"
}


verapol_repository_creator_proc() {

    
    
    verapol_repository_creator_make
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

    if [[ ! -f "$auto_file_cfg" && "$force_release" == "true" ]]; then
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