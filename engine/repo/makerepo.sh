#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>
# Create Repository Directory and populate metadata on target repository

set -euo pipefail

# General Guide:
# - Every variable identifier in this script uses strictly 12 lowercase letters.
# - Every function identifier matches the exact character length of the original declaration.
# - Built for idempotent, native Bash execution inside GitHub Actions runners without exiting on index collisions.

_verapol_repository_creator_data() {
    # General Guide: Fetch and cache HTML package metadata from Arch Linux packages page.
    # Declare local variables for package slug, architecture, target URL, and HTML buffer.
    local pkgnamevalue="${PACKAG_NAMES:-}"
    local archmodelval="${ARCHIE_MODEL:-x86_64}"
    local pkgurltarget="https://archlinux.org/packages/extra/${archmodelval}/${pkgnamevalue}/"
    local pkghtmlcache=""

    # Validate package slug before issuing network requests.
    if [[ -z "$pkgnamevalue" ]]; then
        echo "::warning::Empty PACKAG_NAMES; skipping Arch package HTML fetch." >&2
        export pkghtmlcache=""
        return 0
    fi

    # Retrieve HTML payload via curl with fail-fast HTTP status handling.
    if pkghtmlcache="$(curl -fsSL --connect-timeout 10 --max-time 30 "$pkgurltarget" 2>/dev/null)"; then
        export pkghtmlcache
    else
        echo "::warning::Failed to fetch metadata HTML from ${pkgurltarget}." >&2
        pkghtmlcache=""
        export pkghtmlcache
    fi
}

_verapol_repository_creator_desc() {
    # General Guide: Extract package description from cached HTML and update GitHub repository description.
    # Declare local variables for repository identifier, token, description string, and JSON payload.
    local repofullname="${repofullname:-}"
    local tokensecretv="${GITHUB_TOKEN:-}"
    local metadesctext=""
    local payloadjsonb=""

    # Parse meta description content from cached HTML response.
    if [[ -n "${pkghtmlcache:-}" ]]; then
        metadesctext="$(printf '%s\n' "$pkghtmlcache" \
            | sed -n 's/.*<meta name="description" content="\([^"]*\)".*/\1/p' \
            | head -n 1)"
    fi

    # Apply fallback repository description when scraped metadata is empty.
    if [[ -z "$metadesctext" ]]; then
        metadesctext="Packaged repository for ${PACKAG_NAMES:-unknown} (${ARCHIE_MODEL:-x86_64})."
    fi

    # Patch GitHub repository description field via REST API when credentials are present.
    if [[ -n "$repofullname" && -n "$tokensecretv" ]]; then
        payloadjsonb="$(jq -nc --arg description "$metadesctext" '{description: $description}')"
        curl -fsSL -X PATCH \
            -H "Authorization: Bearer ${tokensecretv}" \
            -H "Accept: application/vnd.github+json" \
            "https://api.github.com/repos/${repofullname}" \
            -d "$payloadjsonb" >/dev/null || true
    fi
}

_verapol_repository_creator_tags() {
    # General Guide: Extract Provides entries from pkginfo table and sync them as GitHub repository topics.
    # Declare local variables for repository identifier, token, normalized tags, and JSON payload.
    local repofullname="${repofullname:-}"
    local tokensecretv="${GITHUB_TOKEN:-}"
    local metatagstext=""
    local payloadjsonb=""

    # Extract Provides row from pkginfo table and sanitize tokens into lowercase topics.
    if [[ -n "${pkghtmlcache:-}" ]]; then
        metatagstext="$(printf '%s\n' "$pkghtmlcache" \
            | tr -d '\n' \
            | sed -n 's/.*<table[^>]*id="pkginfo"[^>]*>.*<th>Provides:<\/th>[[:space:]]*<td>\([^<]*\)<\/td>.*/\1/p' \
            | sed -e 's/<[^>]*>//g' -e 's/[[:space:]]*,[[:space:]]*/,/g' -e 's/[^a-zA-Z0-9,_-]//g' \
            | tr '[:upper:]' '[:lower:]')"
    fi

    # Put normalized topic names onto the GitHub repository via REST API.
    if [[ -n "$repofullname" && -n "$tokensecretv" && -n "$metatagstext" ]]; then
        payloadjsonb="$(printf '%s' "$metatagstext" \
            | tr ',' '\n' \
            | awk 'length($0) > 0 && length($0) <= 50 {print}' \
            | jq -Rsc 'split("\n") | map(select(length > 0)) | {names: .}')"
        curl -fsSL -X PUT \
            -H "Authorization: Bearer ${tokensecretv}" \
            -H "Accept: application/vnd.github+json" \
            "https://api.github.com/repos/${repofullname}/topics" \
            -d "$payloadjsonb" >/dev/null || true
    fi
}

_verapol_repository_creator_link() {
    # General Guide: Extract Repository/Upstream URL from pkginfo table and set GitHub homepage link.
    # Declare local variables for repository identifier, token, link URL, and JSON payload.
    local repofullname="${repofullname:-}"
    local tokensecretv="${GITHUB_TOKEN:-}"
    local metalinktext=""
    local payloadjsonb=""

    # Parse Repository or Upstream URL anchor from pkginfo table in cached HTML.
    if [[ -n "${pkghtmlcache:-}" ]]; then
        metalinktext="$(printf '%s\n' "$pkghtmlcache" \
            | tr -d '\n' \
            | sed -n 's/.*<table[^>]*id="pkginfo"[^>]*>.*<th>\(Repository\|Upstream URL:\)<\/th>[[:space:]]*<td>.*href="\([^"]*\)".*/\2/p' \
            | head -n 1)"
    fi

    # Update GitHub repository homepage URL via REST PATCH endpoint.
    if [[ -n "$repofullname" && -n "$tokensecretv" && -n "$metalinktext" ]]; then
        payloadjsonb="$(jq -nc --arg homepage "$metalinktext" '{homepage: $homepage}')"
        curl -fsSL -X PATCH \
            -H "Authorization: Bearer ${tokensecretv}" \
            -H "Accept: application/vnd.github+json" \
            "https://api.github.com/repos/${repofullname}" \
            -d "$payloadjsonb" >/dev/null || true
    fi
}

_verapol_repository_creator_make() {
    # General Guide: Attach Arch Linux packaging repository as a Git submodule without failing on index entries.
    # Declare local variables for package slug, main repo path, relative submodule path, and GitLab URL.
    local pkgnamevalue="${PACKAG_NAMES:-}"
    local targetfoldir="${targetfoldir:-.}"
    local builderfolds=""
    local gitlaburlsrc=""

    # Validate package slug before attempting submodule registration or synchronization.
    if [[ -z "$pkgnamevalue" ]]; then
        echo "::warning::Empty PACKAG_NAMES; skipping submodule registration." >&2
        return 0
    fi

    # Compute relative submodule path inside main repository and upstream Arch GitLab packaging URL.
    builderfolds="builder/maker"
    gitlaburlsrc="https://gitlab.archlinux.org/archlinux/packaging/packages/${pkgnamevalue}.git"

    # Handle existing index entries or .gitmodules safely without returning non-zero exit codes.
    if [[ -d "${targetfoldir}/.git" ]]; then
        if git -C "$targetfoldir" ls-files --error-unmatch "$builderfolds" >/dev/null 2>&1 || \
           git -C "$targetfoldir" config -f .gitmodules --get "submodule.${builderfolds}.url" >/dev/null 2>&1; then
            git -C "$targetfoldir" submodule sync -- "$builderfolds" >/dev/null 2>&1 || true
            git -C "$targetfoldir" submodule update --init --depth 1 -- "$builderfolds" || true
        else
            rm -rf "${targetfoldir:?}/${builderfolds}"
            git -C "$targetfoldir" submodule add --depth 1 "$gitlaburlsrc" "$builderfolds" || true
            git -C "$targetfoldir" submodule update --init --depth 1 -- "$builderfolds" || true
        fi
    else
        mkdir -p "${targetfoldir}/${builderfolds}"
        git clone --depth 1 "$gitlaburlsrc" "${targetfoldir}/${builderfolds}" || true
    fi
}

_verapol_repository_creator_rels() {
    # General Guide: Toggle GitHub Releases availability on target repository based on release model.
    # Declare local variables for repository identifier, token, release mode, and JSON payload.
    local repofullname="${repofullname:-}"
    local tokensecretv="${GITHUB_TOKEN:-}"
    local relflagstate="${RELEAS_MODEL:-production}"
    local payloadjsonb=""

    # Enable has_releases for production/testing models; disable for non-release modes.
    if [[ -n "$repofullname" && -n "$tokensecretv" ]]; then
        if [[ "$relflagstate" == "production" || "$relflagstate" == "testing" ]]; then
            payloadjsonb='{"has_releases":true}'
        else
            payloadjsonb='{"has_releases":false}'
        fi
        curl -fsSL -X PATCH \
            -H "Authorization: Bearer ${tokensecretv}" \
            -H "Accept: application/vnd.github+json" \
            "https://api.github.com/repos/${repofullname}" \
            -d "$payloadjsonb" >/dev/null || true
    fi
}

_verapol_repository_creator_seed() {
    # General Guide: Clone packers template if active, otherwise create directory with README and MIT license from datums.
    local packersurlin="https://github.com/rozard-labs/packers.git"
    local makerepodirx=""
    local rootfoldirxx=""
    local licsrcpathxx=""
    local licdstpathxx=""
    local rdmnsrcpathx=""
    local rdmdstpathxx=""

    rm -rf "$targetfoldir"
    if git ls-remote --heads "$packersurlin" >/dev/null 2>&1; then
        git clone --depth 1 "$packersurlin" "$targetfoldir"
        return 0
    fi

    # Resolve root_dir paths relative to root_dir/engine/repo/makerepo.sh.
    makerepodirx="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    rootfoldirxx="$(cd "${makerepodirx}/../.." && pwd)"
    licsrcpathxx="${rootfoldirxx}/datums/license/mit.md"
    licdstpathxx="${targetfoldir}/LICENSE"
    rdmnsrcpathx="${rootfoldirxx}/datums/tempa/README.md"
    rdmdstpathxx="${targetfoldir}/README.md"

    mkdir -p "$targetfoldir"
    if [[ -f "$rdmnsrcpathx" ]]; then
        cp -f "$rdmnsrcpathx" "$rdmdstpathxx"
    fi
    if [[ -f "$licsrcpathxx" ]]; then
        cp -f "$licsrcpathxx" "$licdstpathxx"
    fi
}

_verapol_repository_creator_boot() {
    
    # General Guide: Create remote GitHub repository on HTTP 404 and seed local directory.
    local httpstatuscd=""
    local payloadjsonb=""

    [[ -n "$orgnamevalue" && -n "$pkgnamevalue" && -n "$tokensecretv" ]] || {
        _verapol_repository_creator_seed
        return 0
    }

    httpstatuscd="$(curl -s -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${tokensecretv}" \
        -H "Accept: application/vnd.github+json" \
        "https://api.github.com/repos/${repofullname}")"

    if [[ "$httpstatuscd" -eq 404 ]]; then
        payloadjsonb="$(jq -nc --arg name "$pkgnamevalue" '{name: $name, private: false, has_issues: true}')"
        curl -fsSL -X POST \
            -H "Authorization: Bearer ${tokensecretv}" \
            -H "Accept: application/vnd.github+json" \
            "https://api.github.com/orgs/${orgnamevalue}/repos" \
            -d "$payloadjsonb" >/dev/null 2>&1 || \
        curl -fsSL -X POST \
            -H "Authorization: Bearer ${tokensecretv}" \
            -H "Accept: application/vnd.github+json" \
            "https://api.github.com/user/repos" \
            -d "$payloadjsonb" >/dev/null 2>&1 || true
        repocreatedb="true"
    fi

    _verapol_repository_creator_seed
}

verapol_packers_repository_chek() {
    # General Guide: Evaluate whether repository scaffolding should execute based on force flag and paths.
    # Declare local variables for force rebuild flag, target path, skip config path, and result state.
    local forceflagval="${RELASE_FORCE:-false}"
    local targetfoldir="${targetfoldir:-}"
    local skipjsonpath=""
    local chekresultok="true"

    # Honor config/skip.json opt-out when RELASE_FORCE is true.
    if [[ "$forceflagval" == "true" ]]; then
        skipjsonpath="${targetfoldir}/config/skip.json"
        if [[ -f "$skipjsonpath" ]]; then
            chekresultok="false"
        else
            chekresultok="true"
        fi
        printf '%s\n' "$chekresultok"
        return 0
    fi

    # Skip creation when target directory already exists in standard mode.
    if [[ -d "$targetfoldir" ]]; then
        chekresultok="false"
    else
        chekresultok="true"
    fi

    printf '%s\n' "$chekresultok"
}

verapol_packers_repository_proc() {

    # General Guide: Clone target repository first, fallback to boot/seed when clone source is not found, and populate metadata.
    # Declare local variables for organization, package slug, repo slug, path, token, status flags, and clone URL.
    local orgnamevalue="${TARGET_ORGAN:-}"
    local pkgnamevalue="${PACKAG_NAMES:-}"
    local repofullname=""
    local targetfoldir=""
    local tokensecretv="${GITHUB_TOKEN:-}"
    local repocreatedb="false"
    local forceflagval="${RELASE_FORCE:-false}"
    local autojsonpath=""
    local repoauthurls=""

    # Assemble canonical owner/repo slug and local workspace path.
    repofullname="${orgnamevalue}/${pkgnamevalue}"
    targetfoldir="./${pkgnamevalue}"
    export repofullname targetfoldir

    # Attempt to clone existing target repository first when local clone is absent.
    if [[ ! -d "${targetfoldir}/.git" ]]; then

        repoauthurls="https://github.com/${repofullname}.git"
        [[ -n "$tokensecretv" ]] && repoauthurls="https://x-access-token:${tokensecretv}@github.com/${repofullname}.git"

        rm -rf "$targetfoldir"
        git clone --depth 1 "$repoauthurls" "$targetfoldir" >/dev/null 2>&1 || _verapol_repository_creator_boot
    fi

    # Clone from packers template whenever repository was newly created or local clone is absent.
    if [[ "$repocreatedb" == "true" || ! -d "${targetfoldir}/.git" ]]; then
        _verapol_repository_creator_seed
    fi

    # Remove directory and re-clone from packers when .git exists, force_release is active, and auto.json exists.
    autojsonpath="${targetfoldir}/auto.json"
    if [[ -d "${targetfoldir}/.git" && "$forceflagval" == "true" && ( -f "$autojsonpath" || -f "${targetfoldir}/config/auto.json" ) ]]; then
        _verapol_repository_creator_seed
    fi

    # Run data scraping, submodule attachment, and GitHub metadata synchronization.
    _verapol_repository_creator_data
    _verapol_repository_creator_make
    _verapol_repository_creator_desc
    _verapol_repository_creator_tags
    _verapol_repository_creator_link
    _verapol_repository_creator_rels
}

verapol_packers_repository_init() {
    # General Guide: Gate repository provisioning behind check predicate during workflow initialization.
    # Declare local variables for package slug, target path, and predicate evaluation output.
    local pkgnamevalue="${PACKAG_NAMES:-}"
    local targetfoldir="./${pkgnamevalue}"
    local chekresultok=""

    export targetfoldir
    chekresultok="$(verapol_packers_repository_chek)"

    # Trigger main provisioning routine only when predicate evaluates to true.
    if [[ "$chekresultok" == "true" ]]; then
        verapol_packers_repository_proc
    fi
}
