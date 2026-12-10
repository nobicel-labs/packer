#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Create Readme Page


_verapol_repository_readme_lead() {

    local package_names="${PACKAG_NAMES:-}"
    local archie_models="${ARCHIE_MODEL:-x86_64}"
    local parser_script="${PARSER_SCRIPT-engine/help}/parsing-pkginfos.py"
    local readme_stages="${readme_stages:-}"

    # Validate required staging file and package identifier before editing
    echo "[STEP] Validating staging README file and package name..."
    if [[ -z "$readme_stages" || ! -f "$readme_stages" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages}" >&2
        return 1
    fi

    if [[ -z "$package_names" ]]; then
        echo "[ERROR] Missing required environment variable: PACKAG_NAMES." >&2
        return 1
    fi

    # Format package title: replace hyphens with spaces and convert to uppercase
    echo "[STEP] Formatting package title from '${package_names}' to uppercase with spaces..."
    local lead_titles
    lead_titles="$(printf '%s' "$package_names" | tr '-' ' ' | tr '[:lower:]' '[:upper:]')"

    # Fetch Arch Linux package page as optional context for parsing-pkginfos.py
    echo "[STEP] Fetching package info page for '${package_names}' (${archie_models})..."
    local pkg_html_data=""
    local pkg_page_urls="https://archlinux.org/packages/extra/${archie_models}/${package_names}/"
    pkg_html_data="$(curl -fsSL "$pkg_page_urls" 2>/dev/null || true)"

    if [[ -n "$pkg_html_data" && -f "$parser_script" ]]; then
        echo "[STEP] Running parsing-pkginfos.py to verify package metadata..."
        printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --repo >/dev/null 2>&1 || true
    else
        echo "[STEP] Skipping parser lookup (page or parser script not found); using formatted package name..."
    fi

    # Replace [PACKAGE_NAME] placeholder if present, otherwise prepend or update top heading
    echo "[STEP] Updating README title in ${readme_stages}..."
    local updated_tmp_s="${readme_stages}.tmp"
    if grep -q '\[PACKAGE_NAME\]' "$readme_stages"; then
        sed "s/\[PACKAGE_NAME\]/${lead_titles}/g" "$readme_stages" > "$updated_tmp_s"
    elif [[ ! -s "$readme_stages" ]]; then
        printf '# %s\n' "$lead_titles" > "$updated_tmp_s"
    else
        {
            printf '# %s\n\n' "$lead_titles"
            cat "$readme_stages"
        } > "$updated_tmp_s"
    fi
    mv "$updated_tmp_s" "$readme_stages"

    export lead_titles
    return 0
}


_verapol_repository_readme_desc() {

    local package_names="${PACKAG_NAMES:-}"
    local parser_script="${PARSER_SCRIPT:-engine/help}/parsing-pkginfos.py"
    local raw_page_html="${page_data:-}"

    # Validate required staging file, package identifier, and HTML source
    echo "[STEP] Validating staging README file, PACKAG_NAMES, and page_data..."
    if [[ -z "${readme_stages:-}" || ! -f "${readme_stages:-}" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages:-}" >&2
        return 1
    fi

    if [[ -z "$package_names" ]]; then
        echo "[ERROR] Missing required environment variable: PACKAG_NAMES." >&2
        return 1
    fi

    if [[ -z "$raw_page_html" ]]; then
        echo "[WARN] page_data is empty. Skipping [PACKAGE_DESCRIPTOR] update."
        return 0
    fi

    # Step 3: Extract description from HTML using external Python parser
    echo "[STEP 3] Extracting description via ${parser_script} --desc..."
    lead_titles="$(printf '%s\n' "$raw_page_html" | python3 "$parser_script" --desc || true)"
    if [[ -z "$lead_titles" ]]; then
        echo "[WARN] Description not found in page_data. Skipping description update."
        return 0
    fi
    echo "[INFO] lead_titles=${lead_titles}"

    # Replace [PACKAGE_DESCRIPTOR] placeholder if present, otherwise prepend or update top heading
    echo "[STEP] Updating README title in ${readme_stages}..."
    local updated_tmp_s="${readme_stages}.tmp"

    if grep -q '\[PACKAGE_DESCRIPTOR\]' "$readme_stages"; then
        sed "s/\[PACKAGE_DESCRIPTOR\]/${lead_titles}/g" "$readme_stages" > "$updated_tmp_s"
    elif [[ ! -s "$readme_stages" ]]; then
        printf '# %s\n' "$lead_titles" > "$updated_tmp_s"
    else
        {
            printf '# %s\n\n' "$lead_titles"
            cat "$readme_stages"
        } > "$updated_tmp_s"
    fi
    mv "$updated_tmp_s" "$readme_stages"

    export lead_titles
    return 0
}


_verapol_repository_readme_docs() {

    local organ_targets="${TARGET_ORGAN:-}"
    local package_names="${PACKAG_NAMES:-}"
    local github_tokens="${GITHUB_TOKEN:-}"

    # Validate required staging file and target identifiers before editing
    echo "[STEP] Validating staging README file, TARGET_ORGAN, and PACKAG_NAMES..."
    if [[ -z "${readme_stages:-}" || ! -f "${readme_stages:-}" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages:-}" >&2
        return 1
    fi

    if [[ -z "$organ_targets" || -z "$package_names" ]]; then
        echo "[ERROR] Missing required environment variables: TARGET_ORGAN or PACKAG_NAMES." >&2
        return 1
    fi

    # Fetch organization metadata from GitHub API to resolve the organization's domain
    echo "[STEP] Fetching organization metadata from GitHub API for '${organ_targets}'..."
    local api_url_addr="https://api.github.com/orgs/${organ_targets}"
    local org_json_data=""
    if [[ -n "$github_tokens" ]]; then
        org_json_data="$(curl -fsSL -H "Authorization: Bearer ${github_tokens}" -H "Accept: application/vnd.github+json" "$api_url_addr" 2>/dev/null || true)"
    else
        org_json_data="$(curl -fsSL -H "Accept: application/vnd.github+json" "$api_url_addr" 2>/dev/null || true)"
    fi

    # Extract organization domain from blog/homepage field and strip protocol or trailing slashes
    echo "[STEP] Resolving organization documentation domain..."
    local raw_org_blogs=""
    if [[ -n "$org_json_data" ]]; then
        raw_org_blogs="$(printf '%s' "$org_json_data" | sed -nE 's/.*"blog"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/p' | head -n 1 || true)"
    fi

    local docs_domain_s=""
    if [[ -n "$raw_org_blogs" ]]; then
        docs_domain_s="$(printf '%s' "$raw_org_blogs" | sed -E 's#^https?://##; s#/+$##')"
    fi

    # Fallback to <organization>.github.io if no custom domain is configured
    if [[ -z "$docs_domain_s" ]]; then
        echo "[STEP] Organization domain not found; falling back to ${organ_targets}.github.io..."
        docs_domain_s="${organ_targets}.github.io"
    fi

    # Build target documentation URL: https://<organization_domain>/<package-name>
    local docs_page_url="https://${docs_domain_s}/${package_names}"
    echo "[STEP] Resolved documentation URL: ${docs_page_url}"

    # Replace URL inside [![Documentation](...)](https://[organization_domain]/[package-name]) while keeping badge label/image intact
    echo "[STEP] Updating [![Documentation](...)] link target in ${readme_stages}..."
    local updated_tmp_s="${readme_stages}.tmp"
    if grep -qE '\[\!\[Documentation\]\([^)]*\)\]\([^)]*\)' "$readme_stages"; then
        sed -E "s|(\[\!\[Documentation\]\([^)]*\)\]\()[^)]*(\))|\1${docs_page_url}\2|g" "$readme_stages" > "$updated_tmp_s"
    elif grep -q '\[Documentation\]' "$readme_stages"; then
        sed -E "s|(\[\!\[Documentation\]\([^)]*\)\]\()\[Documentation\](\))|\1${docs_page_url}\2|g; s|\[Documentation\]|${docs_page_url}|g" "$readme_stages" > "$updated_tmp_s"
    else
        {
            cat "$readme_stages"
            printf '\n[![Documentation](https://img.shields.io/badge/Documentation-blue)](%s)\n' "$docs_page_url"
        } > "$updated_tmp_s"
    fi
    mv "$updated_tmp_s" "$readme_stages"

    export docs_page_url
    return 0
}


_verapol_repository_readme_isue() {
    local organ_targets="${TARGET_ORGAN:-}"

    # Validate required staging file and target organization identifier before editing
    echo "[STEP] Validating staging README file and TARGET_ORGAN..."
    if [[ -z "${readme_stages:-}" || ! -f "${readme_stages:-}" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages:-}" >&2
        return 1
    fi

    if [[ -z "$organ_targets" ]]; then
        echo "[ERROR] Missing required environment variable: TARGET_ORGAN." >&2
        return 1
    fi

    # Build target issue tracker URL using the organization name
    echo "[STEP] Building issue tracker URL for organization '${organ_targets}'..."
    local issue_trk_url="https://github.com/${organ_targets}/tracker/issues"
    echo "[STEP] Resolved issue tracker URL: ${issue_trk_url}"

    # Replace URL inside [![Report](...)](https://github.com/[organization_name]/tracker/issues) while preserving badge content
    echo "[STEP] Updating [![Report](...)] link target in ${readme_stages}..."
    local updated_tmp_s="${readme_stages}.tmp"
    if grep -qE '\[\!\[Report\]\([^)]*\)\]\([^)]*\)' "$readme_stages"; then
        sed -E "s|(\[\!\[Report\]\([^)]*\)\]\()[^)]*(\))|\1${issue_trk_url}\2|g" "$readme_stages" > "$updated_tmp_s"
    elif grep -q '\[Report\]' "$readme_stages"; then
        sed -E "s|(\[\!\[Report\]\([^)]*\)\]\()\[Report\](\))|\1${issue_trk_url}\2|g; s|\[Report\]|${issue_trk_url}|g" "$readme_stages" > "$updated_tmp_s"
    else
        {
            cat "$readme_stages"
            printf '\n[![Report](https://img.shields.io/badge/Report-Issue-orange)](%s)\n' "$issue_trk_url"
        } > "$updated_tmp_s"
    fi
    mv "$updated_tmp_s" "$readme_stages"

    export issue_trk_url
    return 0
}


_verapol_repository_readme_talk() {
    local organ_targets="${TARGET_ORGAN:-}"

    # Validate required staging file and target organization identifier before editing
    echo "[STEP] Validating staging README file and TARGET_ORGAN..."
    if [[ -z "${readme_stages:-}" || ! -f "${readme_stages:-}" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages:-}" >&2
        return 1
    fi

    if [[ -z "$organ_targets" ]]; then
        echo "[ERROR] Missing required environment variable: TARGET_ORGAN." >&2
        return 1
    fi

    # Build target discussion forum URL using the organization name
    echo "[STEP] Building discussion forum URL for organization '${organ_targets}'..."
    local forum_trk_url="https://github.com/${organ_targets}/tracker/discussion"
    echo "[STEP] Resolved discussion forum URL: ${forum_trk_url}"

    # Replace URL inside [![Forum](...)](https://github.com/[organization_name]/tracker/discussion) while keeping badge content intact
    echo "[STEP] Updating [![Forum](...)] link target in ${readme_stages}..."
    local updated_tmp_s="${readme_stages}.tmp"
    if grep -qE '\[\!\[Forum\]\([^)]*\)\]\([^)]*\)' "$readme_stages"; then
        sed -E "s|(\[\!\[Forum\]\([^)]*\)\]\()[^)]*(\))|\1${forum_trk_url}\2|g" "$readme_stages" > "$updated_tmp_s"
    elif grep -q '\[Forum\]' "$readme_stages"; then
        sed -E "s|(\[\!\[Forum\]\([^)]*\)\]\()\[Forum\](\))|\1${forum_trk_url}\2|g; s|\[Forum\]|${forum_trk_url}|g" "$readme_stages" > "$updated_tmp_s"
    else
        {
            cat "$readme_stages"
            printf '\n[![Forum](https://img.shields.io/badge/Forum-Discussion-purple)](%s)\n' "$forum_trk_url"
        } > "$updated_tmp_s"
    fi
    mv "$updated_tmp_s" "$readme_stages"

    export forum_trk_url
    return 0
}


_verapol_repository_readme_feat() {
     # gunakan help/homes-findimage.py
    # cari image untuk feature image
    # ganti link [PACKAGE_SCREENSHOTS] dengan image yang cocok
    return 0
}


_verapol_repository_readme_pack() {

    local pkg_html_data="${page_data:-}"
    local package_names="${PACKAG_NAMES:-}"
    local archie_models="${ARCHIE_MODEL:-x86_64}"
    local parser_script="${PARSER_SCRIPT:-engine/help}/parsing-pkginfos.py"

    # Validate required staging file and package identifier before parsing metadata
    echo "[STEP] Validating staging README file and PACKAG_NAMES..."
    if [[ -z "${readme_stages:-}" || ! -f "${readme_stages:-}" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages:-}" >&2
        return 1
    fi

    if [[ -z "$package_names" ]]; then
        echo "[ERROR] Missing required environment variable: PACKAG_NAMES." >&2
        return 1
    fi

    if [[ -z "$pkg_html_data" ]]; then
        echo "[WARN] Failed to download HTML page for '${package_names}' across repositories."
    fi

    if [[ ! -f "$parser_script" ]]; then
        echo "[WARN] Parser script not found at '${parser_script}'."
    fi

    # Parse package metadata fields via help/parsing-pkginfos.py using exact CLI flags
    echo "[STEP] Parsing package metadata fields with ${parser_script}..."
    local arch_info_v=""
    local repo_info_v=""
    local upst_info_v=""
    local lice_info_v=""
    local main_info_v=""
    local size_info_v=""
    local inst_info_v=""
    local last_info_v=""
    local updt_info_v=""
    local sign_info_v=""

    if [[ -n "$pkg_html_data" && -f "$parser_script" ]]; then
        arch_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --arch || true)"
        repo_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --repo || true)"
        upst_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --link || true)"
        lice_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --licenses || true)"
        main_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --maintainers || true)"
        size_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --pkg-size || true)"
        inst_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --inst-size || true)"
        last_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --build-date || true)"
        updt_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --last-updated || true)"
        sign_info_v="$(printf '%s\n' "$pkg_html_data" | python3 "$parser_script" --sig-date || true)"
    fi

    ## get owner contributor
    main_info_v="$({
        declare -A seen_logins=()
        declare -A name_cache=()

        resolve_display_name() {
            local login_val="$1"
            if [[ -n "${name_cache[$login_val]+x}" ]]; then
                printf '%s\n' "${name_cache[$login_val]}"
                return 0
            fi

            local full_name=""
            full_name="$(gh api "/users/${login_val}" --jq '.name // empty' 2>/dev/null || true)"
            full_name="$(printf '%s' "$full_name" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"

            if [[ -z "$full_name" ]]; then
                full_name="$login_val"
            fi

            name_cache["$login_val"]="$full_name"
            printf '%s\n' "$full_name"
        }

        # 1. Owner (organization admins) di depan
        while IFS= read -r owner_login; do
            [[ -z "$owner_login" ]] && continue
            if [[ -z "${seen_logins[$owner_login]+x}" ]]; then
                seen_logins["$owner_login"]=1
                resolve_display_name "$owner_login"
            fi
        done < <(gh api "/orgs/${TARGET_ORGAN}/members?role=admin" --paginate --jq '.[].login' 2>/dev/null || true)

        # 2. Contributor repository setelah owner
        while IFS= read -r contrib_login; do
            [[ -z "$contrib_login" ]] && continue
            if [[ -z "${seen_logins[$contrib_login]+x}" ]]; then
                seen_logins["$contrib_login"]=1
                resolve_display_name "$contrib_login"
            fi
        done < <(gh api "/repos/${TARGET_ORGAN}/${PACKAG_NAMES}/contributors" --paginate --jq '.[].login' 2>/dev/null || true)
    } | awk 'NF' | paste -sd ', ' -)"

    # Log extracted values for debugging
    echo "[STEP] Parsed values -> ARCH='${arch_info_v}', REPO='${repo_info_v}', UPST='${upst_info_v}', LICE='${lice_info_v}', MAIN='${main_info_v}'"
    echo "[STEP] Parsed values -> SIZE='${size_info_v}', INST='${inst_info_v}', LAST='${last_info_v}', UPDT='${updt_info_v}', SIGN='${sign_info_v}'"

    # Apply safe fallbacks when fields are empty
    echo "[STEP] Applying fallback defaults for empty package fields..."
    arch_info_v="${arch_info_v:-${archie_models}}"
    repo_info_v="${repo_info_v:-Extra}"
    upst_info_v="${upst_info_v:-N/A}"
    lice_info_v="${lice_info_v:-N/A}"
    main_info_v="${main_info_v:-N/A}"
    size_info_v="${size_info_v:-N/A}"
    inst_info_v="${inst_info_v:-N/A}"
    last_info_v="${last_info_v:-N/A}"
    updt_info_v="${updt_info_v:-N/A}"
    sign_info_v="${sign_info_v:-N/A}"

    # Replace placeholders in staging README
    echo "[STEP] Writing package metadata fields into ${readme_stages}..."
    local updated_tmp_s="${readme_stages}.tmp"
    cp "$readme_stages" "$updated_tmp_s"

    sed -i \
        -e "s|\[ARCH_DATA\]|${arch_info_v}|g" \
        -e "s|\[REPO_DATA\]|${repo_info_v}|g" \
        -e "s|\[UPST_DATA\]|${upst_info_v}|g" \
        -e "s|\[LICE_DATA\]|${lice_info_v}|g" \
        -e "s|\[MAIN_DATA\]|${main_info_v}|g" \
        -e "s|\[SIZE_DATA\]|${size_info_v}|g" \
        -e "s|\[INST_DATA\]|${inst_info_v}|g" \
        -e "s|\[LAST_DATA\]|${last_info_v}|g" \
        -e "s|\[UPDT_DATA\]|${updt_info_v}|g" \
        -e "s|\[SIGN_DATA\]|${sign_info_v}|g" \
        "$updated_tmp_s"

    mv "$updated_tmp_s" "$readme_stages"

    # Export parsed package variables for downstream steps
    echo "[STEP] Exporting parsed package metadata variables..."
    export arch_info_v repo_info_v upst_info_v lice_info_v main_info_v size_info_v inst_info_v last_info_v updt_info_v sign_info_v
    return 0
}


_verapol_repository_readme_deps() {
    local package_names="${PACKAG_NAMES:-}"
    local raw_page_html="${page_data:-}"

    # Validate required staging file and package identifier
    echo "[STEP] Validating staging README file and PACKAG_NAMES..."
    if [[ -z "${readme_stages:-}" || ! -f "${readme_stages:-}" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages:-}" >&2
        return 1
    fi

    if [[ -z "$package_names" ]]; then
        echo "[ERROR] Missing required environment variable: PACKAG_NAMES." >&2
        return 1
    fi

    if [[ -z "$raw_page_html" ]]; then
        echo "[WARN] page_data is empty; applying 'None' defaults to dependency placeholders."
    fi

    # Helper to extract items under a section heading inside a target HTML block (#pkgdepslist or #pkgreqs)
    _extract_deps_b() {
        local block_id_s="$1"
        local label_rx_s="$2"
        printf '%s\n' "$raw_page_html" | awk -v bid="$block_id_s" -v lbl="$label_rx_s" '
            BEGIN {
                in_block = 0
                in_sec = 0
                out = ""
            }
            {
                line = $0
                if (index(line, "id=\"" bid "\"") > 0 || index(line, "id=\x27" bid "\x27") > 0) {
                    in_block = 1
                    next
                }
                if (in_block && match(line, /<div[^>]*id=/)) {
                    in_block = 0
                    in_sec = 0
                }
                if (!in_block) next

                low = tolower(line)
                gsub(/<[^>]*>/, " ", low)
                gsub(/[[:space:]]+/, " ", low)
                gsub(/^ +| +$/, "", low)

                if (low ~ /^dependencies \(/ || low ~ /^dependencies:/ || low == "dependencies" ||
                    low ~ /^make dependencies/ || low ~ /^optional dependencies/ ||
                    low ~ /^check dependencies/ || low ~ /^required by/) {
                    if (low ~ lbl) {
                        in_sec = 1
                    } else if (in_sec) {
                        in_sec = 0
                    }
                    next
                }

                if (in_sec && match(line, /<a[^>]*>[^<]+<\/a>/)) {
                    s = line
                    while (match(s, /<a[^>]*>[^<]+<\/a>/)) {
                        item = substr(s, RSTART, RLENGTH)
                        gsub(/<[^>]*>/, "", item)
                        gsub(/^[[:space:]]+|[[:space:]]+$/, "", item)
                        if (length(item) > 0 && item !~ /\(.*\)/) {
                            if (out == "") out = item
                            else out = out ", " item
                        }
                        s = substr(s, RSTART + RLENGTH)
                    }
                }
            }
            END {
                print out
            }
        '
    }

    echo "[STEP] Extracting dependency lists from page_data..."
    local deps_list_v=""
    local make_list_v=""
    local opts_list_v=""
    local chck_list_v=""
    local reqs_list_v=""

    if [[ -n "$raw_page_html" ]]; then
        deps_list_v="$(_extract_deps_b "pkgdepslist" "^dependencies")"
        make_list_v="$(_extract_deps_b "pkgdepslist" "^make dependencies")"
        opts_list_v="$(_extract_deps_b "pkgdepslist" "^optional dependencies")"
        chck_list_v="$(_extract_deps_b "pkgdepslist" "^check dependencies")"
        reqs_list_v="$(_extract_deps_b "pkgreqs" "^required by")"
    fi

    # Fallback when empty
    deps_list_v="${deps_list_v:-None}"
    make_list_v="${make_list_v:-None}"
    opts_list_v="${opts_list_v:-None}"
    chck_list_v="${chck_list_v:-None}"
    reqs_list_v="${reqs_list_v:-None}"

    # Replace table placeholders natively in Bash
    echo "[STEP] Updating dependency placeholders in ${readme_stages}..."
    local readme_raw_s
    readme_raw_s="$(<"$readme_stages")"

    readme_raw_s="${readme_raw_s//"[DEPS_DATA]"/"$deps_list_v"}"
    readme_raw_s="${readme_raw_s//"[MAKE_DATA]"/"$make_list_v"}"
    readme_raw_s="${readme_raw_s//"[OPTS_DATA]"/"$opts_list_v"}"
    readme_raw_s="${readme_raw_s//"[CHECK_DATA]"/"$chck_list_v"}"
    readme_raw_s="${readme_raw_s//"[REQS_DATA]"/"$reqs_list_v"}"

    printf '%s\n' "$readme_raw_s" > "$readme_stages"

    export deps_list_v make_list_v opts_list_v chck_list_v reqs_list_v
    return 0
}


_verapol_repository_readme_pull() {
    local organ_targets="${TARGET_ORGAN:-}"
    local package_names="${PACKAG_NAMES:-}"
    local github_tokens="${GITHUB_TOKEN:-}"
    local work_dir_root="${WORKDIR_REPOS:-/tmp/verapol-readme}"

    readme_pathss="${README_PATHS:-README.md}"
    readme_stages=""
    repo_auth_url=""

    # Validate required target identifiers before touching the filesystem
    echo "[STEP] Validating required target variables (TARGET_ORGAN, PACKAG_NAMES)..."
    if [[ -z "$organ_targets" || -z "$package_names" ]]; then
        echo "[ERROR] Missing required environment variables: TARGET_ORGAN or PACKAG_NAMES." >&2
        return 1
    fi

    readme_stages="${work_dir_root}/${organ_targets}/${package_names}/README.md"
    local repo_base_url="https://github.com/${organ_targets}/${package_names}.git"
    repo_auth_url="$repo_base_url"

    # Inject token credentials only in memory for authenticated clone access
    if [[ -n "$github_tokens" ]]; then
        echo "[STEP] Configuring authenticated repository URL for ${organ_targets}/${package_names}..."
        repo_auth_url="https://x-access-token:${github_tokens}@github.com/${organ_targets}/${package_names}.git"
    else
        echo "[STEP] Using unauthenticated repository URL for ${organ_targets}/${package_names}..."
    fi

    # Reset workspace directory to ensure a clean staging state
    echo "[STEP] Resetting staging workspace at ${work_dir_root}/${organ_targets}/${package_names}..."
    rm -rf "${work_dir_root}/${organ_targets}/${package_names}"
    mkdir -p "${work_dir_root}/${organ_targets}/${package_names}"

    # Attempt a shallow clone of the target repository first
    echo "[STEP] Cloning target repository (${organ_targets}/${package_names})..."
    if git clone --depth 1 "$repo_auth_url" "${work_dir_root}/${organ_targets}/${package_names}/repo" >/dev/null 2>&1; then
        # Copy the existing README into the staging file, or initialize an empty buffer
        if [[ -f "${work_dir_root}/${organ_targets}/${package_names}/repo/${readme_pathss}" ]]; then
            echo "[STEP] Found ${readme_pathss} in cloned repository; copying to staging buffer..."
            cp "${work_dir_root}/${organ_targets}/${package_names}/repo/${readme_pathss}" "$readme_stages"
        else
            echo "[STEP] Target ${readme_pathss} not found in repository; initializing empty staging buffer..."
            : > "$readme_stages"
        fi
    else
        # Fall back to raw GitHub content if cloning fails, then to an empty buffer if missing
        echo "[STEP] Repository clone unavailable; falling back to raw GitHub fetch for ${readme_pathss}..."
        local raw_fetch_url="https://raw.githubusercontent.com/${organ_targets}/${package_names}/HEAD/${readme_pathss}"
        if curl -fsSL "$raw_fetch_url" -o "$readme_stages" 2>/dev/null; then
            echo "[STEP] Downloaded ${readme_pathss} from raw GitHub into staging buffer..."
        else
            echo "[STEP] Raw ${readme_pathss} unavailable; initializing empty staging buffer..."
            : > "$readme_stages"
        fi
    fi

    # Export staging paths and metadata for downstream README transformation steps
    echo "[STEP] Exporting staging environment variables for downstream README functions..."
    export readme_stages
    export repo_auth_url
    export readme_pathss

    return 0
}


_verapol_repository_readme_data() {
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


_verapol_repository_readme_push() {

    local organ_targets="${TARGET_ORGAN:-}"
    local package_names="${PACKAG_NAMES:-}"
    local author_name_s="${CUSTOM_USERS:-almuhdilkarim}"
    local author_mail_s="${CUSTOM_EMAIL:-null@yuros.org}"
    local readme_stages="${readme_stages:-}"
    local repo_auth_url="${repo_auth_url:-}"
    local readme_pathss="${readme_pathss:-README.md}"
    local work_dir_root="${WORKDIR_REPOS:-/tmp/verapol-readme}"

    # Validate required staging file and target repository coordinates before pushing
    echo "[STEP] Validating staging README file and target repository variables..."
    if [[ -z "$readme_stages" || ! -f "$readme_stages" ]]; then
        echo "[ERROR] Staging README file is not available: ${readme_stages}" >&2
        return 1
    fi

    if [[ -z "$organ_targets" || -z "$package_names" ]]; then
        echo "[ERROR] Missing required environment variables: TARGET_ORGAN or PACKAG_NAMES." >&2
        return 1
    fi

    local cloned_repo_d="${work_dir_root}/${organ_targets}/${package_names}/repo"
    local target_file_p="${cloned_repo_d}/${readme_pathss}"

    # Clone target repository if it was not already prepared during pull stage
    if [[ ! -d "${cloned_repo_d}/.git" ]]; then
        echo "[STEP] Cloned repository not found locally; cloning ${organ_targets}/${package_names}..."
        local repo_push_url="$repo_auth_url"
        if [[ -z "$repo_push_url" ]]; then
            repo_push_url="https://github.com/${organ_targets}/${package_names}.git"
            if [[ -n "${GITHUB_TOKEN:-}" ]]; then
                repo_push_url="https://x-access-token:${GITHUB_TOKEN}@github.com/${organ_targets}/${package_names}.git"
            fi
        fi
        rm -rf "$cloned_repo_d"
        mkdir -p "$cloned_repo_d"
        git clone --depth 1 "$repo_push_url" "$cloned_repo_d" >/dev/null 2>&1
    fi

    # Copy staged README content into target repository working tree
    echo "[STEP] Copying staged README into ${target_file_p}..."
    mkdir -p "$(dirname "$target_file_p")"
    cp "$readme_stages" "$target_file_p"

    # Configure local Git author identity and stage README changes
    echo "[STEP] Configuring Git author (${author_name_s} <${author_mail_s}>) and staging changes..."
    git -C "$cloned_repo_d" config user.name "$author_name_s"
    git -C "$cloned_repo_d" config user.email "$author_mail_s"
    git -C "$cloned_repo_d" add "$readme_pathss"

    # Commit and push only when there are actual file changes
    echo "[STEP] Checking repository diff before committing and pushing..."
    if git -C "$cloned_repo_d" diff --cached --quiet; then
        echo "[STEP] No README changes detected for ${organ_targets}/${package_names}; skipping commit and push."
        return 0
    fi

    echo "[STEP] Committing and pushing ${readme_pathss} to ${organ_targets}/${package_names}..."
    git -C "$cloned_repo_d" commit -m "docs(${package_names}): update ${readme_pathss}" >/dev/null 2>&1
    git -C "$cloned_repo_d" push origin HEAD >/dev/null 2>&1

    return 0
}


verapol_repository_readme_proc() {

    _verapol_repository_readme_pull
    _verapol_repository_readme_data
    _verapol_repository_readme_lead
    _verapol_repository_readme_desc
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

    if [[ ! -f "$auto_file_cfg" || "$force_release" == "true" ]]; then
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