#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Create Readme Page


_verapol_repository_readme_lead() {
    # gunakan help/parsing-pkginfos.py
    # set PACKAGE_NAME Ganti Uppercase dan tanda hubung gunakan spasi
    return 0
}


_verapol_repository_readme_desc() {

    # gunakan help/parsing-pkginfos.py
    # set PACKAGE_DESCRIPTION Ganti Capitalize dan tanda hubung gunakan spasi

    return 0
}


_verapol_repository_readme_docs() {
    # get organization domain
    # ganti link [Documentation]  dengan https://[organization_domain]/[package-name]
    return 0
}


_verapol_repository_readme_isue() {
     # ganti link [Report] dengan https://github.com/[organization_name]/tracker/issues
    return 0
}


_verapol_repository_readme_talk() {
   
    # ganti link [Forum] dengan https://github.com/[organization_name]/tracker/discussion
    return 0
}


_verapol_repository_readme_feat() {
     # gunakan help/homes-findimage.py
    # cari image untuk feature image
    # ganti link [PACKAGE_SCREENSHOTS] dengan image yang cocok
    return 0
}


_verapol_repository_readme_pack() {
    # gunakan help/parsing-pkginfos.py
    # set ARCH_DATA
    # Set REPO_DATA
    # Set UPST_DATA
    # set LICE_DATA
    # set MAIN_DATA
    # set SIZE_DATA
    # set INST_DATA
    # set UPDT_DATA
    # set SIGN_DATA
    return 0
}


_verapol_repository_readme_deps() {

    #source https://archlinux.org/packages/extra/x86_64/[package_name] denan id pkgdepslist
    #
    # set list of Dependencies
    # Set list of Make Dependencies
    # Set list of Make Dependencies
    # set list of Optional Dependencies
    # set list of Check Dependencies

    #source https://archlinux.org/packages/extra/x86_64/[package_name] denan id pkgreqs
    # set list of Required By
    return 0
}


_verapol_repository_readme_pull() {
    
    # get readme from target repo end edit
    return 0
}


_verapol_repository_readme_push() {
    
    # push readme to target repo
    return 0
}


verapol_repository_readme_proc() {

    _verapol_repository_readme_pull
    _verapol_repository_readme_desc
    _verapol_repository_readme_lead
    _verapol_repository_readme_docs
    _verapol_repository_readme_isue
    _verapol_repository_readme_talk
    _verapol_repository_readme_feat
    _verapol_repository_readme_pack
    _verapol_repository_readme_deps
    _verapol_repository_readme_push
}


verapol_repository_readme_stat() {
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


verapol_repository_readme_init() {

    local status
    status="$(verapol_repository_readme_stat)"

    if [[ "$status" == "true" ]]; then
        verapol_repository_readme_proc
    fi
}