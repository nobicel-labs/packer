#!/usr/bin/env bash
# Al Muhdil Karim <null@yuros.org>

set -euo pipefail

FILL_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENGINE_DIR="${ENGINE_DIR:-$(cd -- "${FILL_SCRIPT_DIR}/.." && pwd)}"

ws_root="${TMPDIR:-/tmp}/pool-repo-workspace"
rep_base_dir="${rep_base_dir:-${ws_root}/repos}"

PACK_NAME="${PACK_NAME:-extra}"
START_LINE="${START_LINE:-1}"
MAX_REPOS="${MAX_REPOS:-0}"
README_FILE="${README_FILE:-README.md}"
COMMIT_CHANGES="${COMMIT_CHANGES:-false}"
SLEEP_SEC="${SLEEP_SEC:-1}"

github_orgs_names="${github_orgs_names:-${github_repo_owner:-}}"
github_repo_token="${github_repo_token:-${GH_TOKEN:-}}"
repo_name_prefixs="${repo_name_prefixs:-${REPO_PREFIX:-}}"

GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-Al Muhdil Karim}"
GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-null@yuros.org}"

if ! command -v curl >/dev/null 2>&1; then
    echo "Error: curl is required." >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "Error: python3 is required." >&2
    exit 1
fi

_fill_clean_pkg_name() {
    local name="$1"
    printf '%s' "$name" | tr -d '\r' | xargs
}

_fill_sanitize_repo_name() {
    local name="$1"
    name="$(_fill_clean_pkg_name "$name")"

    name="$(printf '%s' "$name" | sed -E 's/\++/ -plus- /g; s/[^A-Za-z0-9._-]+/-/g')"
    name="$(printf '%s' "$name" | xargs | tr ' ' '-')"
    name="$(printf '%s' "$name" | sed -E 's/-{2,}/-/g; s/^-+|-+$//g')"

    printf '%s' "$name"
}

_fill_detect_repo_root() {
    local repo_root
    repo_root="$(git -C "$FILL_SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
    if [[ -n "$repo_root" ]]; then
        printf '%s' "$repo_root"
        return 0
    fi
    (cd -- "${ENGINE_DIR}/.." && pwd)
}

_fill_detect_default_org() {
    if [[ -n "${GITHUB_REPOSITORY_OWNER:-}" ]]; then
        printf '%s' "$GITHUB_REPOSITORY_OWNER"
        return 0
    fi

    local repo_root remote_url
    repo_root="$(_fill_detect_repo_root)"
    remote_url="$(git -C "$repo_root" remote get-url origin 2>/dev/null || true)"
    if [[ "$remote_url" =~ github\.com[:/]([^/]+)/[^/]+(\.git)?$ ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    fi
}

_fill_resolve_pack_list_file() {
    local repo_root="$1"
    local pack_name="$2"

    if [[ -n "${LIST_FILE:-}" ]]; then
        printf '%s' "$LIST_FILE"
        return 0
    fi

    local staged_file="${repo_root}/staged/arch/${pack_name}.txt"
    local legacy_file="${repo_root}/.git/pack/${pack_name}.txt"

    if [[ -f "$staged_file" ]]; then
        printf '%s' "$staged_file"
        return 0
    fi

    if [[ -f "$legacy_file" ]]; then
        printf '%s' "$legacy_file"
        return 0
    fi

    printf '%s' "$staged_file"
}

_fill_has_make_json() {
    local pkg_name="$1"
    local repo_label="$2"
    local sanitized_name org_repo_name target_org readme_dir

    sanitized_name="$(_fill_sanitize_repo_name "$pkg_name")"
    org_repo_name="${repo_name_prefixs}${sanitized_name}"
    readme_dir="$(dirname -- "$README_FILE")"

    local local_candidates=(
        "${readme_dir}/configs/make.json"
        "${rep_base_dir}/${repo_label}/${sanitized_name}/configs/make.json"
        "$(_fill_detect_repo_root)/${org_repo_name}/configs/make.json"
    )

    local candidate
    for candidate in "${local_candidates[@]}"; do
        if [[ -f "$candidate" ]]; then
            echo "Skipping '${pkg_name}': found local '${candidate}'."
            return 0
        fi
    done

    target_org="${github_orgs_names:-${GH_ORG:-$(_fill_detect_default_org || true)}}"
    if [[ -n "$target_org" && -n "$github_repo_token" ]]; then
        local status_code
        status_code=$(curl -sS -o /dev/null -w "%{http_code}" \
            -H "Authorization: Bearer ${github_repo_token}" \
            -H "Accept: application/vnd.github+json" \
            -H "X-GitHub-Api-Version: 2022-11-28" \
            "https://api.github.com/repos/${target_org}/${org_repo_name}/contents/configs/make.json") || status_code="000"

        if [[ "$status_code" == "200" ]]; then
            echo "Skipping '${pkg_name}': found 'configs/make.json' in ${target_org}/${org_repo_name}."
            return 0
        fi
    fi

    return 1
}

_fill_readme_for_pkg() {
    local pkg_name="$1"
    local repo_label="$2"

    pkg_name="$(_fill_clean_pkg_name "$pkg_name")"
    [[ -z "$pkg_name" ]] && return 0

    if [[ ! -f "$README_FILE" ]]; then
        echo "Error: README file not found: '$README_FILE'" >&2
        return 1
    fi

    if _fill_has_make_json "$pkg_name" "$repo_label"; then
        return 0
    fi

    local tmp_html
    tmp_html="$(mktemp)"
    trap 'rm -f "$tmp_html"' RETURN

    local fetched_repo=""
    local candidate_repo url
    for candidate_repo in "$repo_label" "extra" "core" "multilib"; do
        [[ -z "$candidate_repo" ]] && continue
        url="https://archlinux.org/packages/${candidate_repo}/x86_64/${pkg_name}/"
        if curl -fsSL --max-time 15 "$url" -o "$tmp_html" 2>/dev/null; then
            if grep -q "Description:" "$tmp_html"; then
                fetched_repo="$candidate_repo"
                break
            fi
        fi
    done

    if [[ -z "$fetched_repo" ]]; then
        echo "Warning: failed fetching Arch Linux package page for '${pkg_name}', skipping." >&2
        return 0
    fi

    python3 - "$tmp_html" "$README_FILE" "$pkg_name" "$fetched_repo" <<'PY'
import html
import re
import sys
from html.parser import HTMLParser

html_path, readme_path, pkg_name, repo_label = sys.argv[1:5]

with open(html_path, "r", encoding="utf-8", errors="replace") as f:
    raw_html = f.read()


def clean_text(val: str) -> str:
    val = html.unescape(val or "")
    return re.sub(r"\s+", " ", val).strip()


class ArchPackageParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.meta_map: dict[str, str] = {}
        self.dep_lists: dict[str, list[str]] = {
            "deps": [],
            "makedeps": [],
            "optdeps": [],
            "checkdeps": [],
            "required_by": [],
        }

        self._in_tr = False
        self._in_th = False
        self._in_td = False
        self._th_buf: list[str] = []
        self._td_buf: list[str] = []

        self._in_heading = False
        self._heading_buf: list[str] = []
        self._active_dep_key: str | None = None
        self._dep_depth = 0
        self._in_li = False
        self._li_buf: list[str] = []

    @staticmethod
    def _match_dep_key(heading_text: str) -> str | None:
        h = clean_text(heading_text).lower()
        patterns = {
            "deps": r"^dependencies\s*\(",
            "makedeps": r"^make dependencies\s*\(",
            "optdeps": r"^optional dependencies\s*\(",
            "checkdeps": r"^check dependencies\s*\(",
            "required_by": r"^required by\s*\(",
        }
        for key, pat in patterns.items():
            if re.match(pat, h):
                return key
        return None

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        if t == "tr":
            self._in_tr = True
            self._th_buf = []
            self._td_buf = []
        elif self._in_tr and t == "th":
            self._in_th = True
        elif self._in_tr and t == "td":
            self._in_td = True

        if t in ("h2", "h3", "h4"):
            self._in_heading = True
            self._heading_buf = []

        if self._active_dep_key is not None:
            if t in ("ul", "div", "ol"):
                self._dep_depth += 1
            if t == "li" and self._dep_depth >= 1:
                self._in_li = True
                self._li_buf = []

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if self._in_th and t == "th":
            self._in_th = False
        elif self._in_td and t == "td":
            self._in_td = False
        elif self._in_tr and t == "tr":
            key = clean_text(" ".join(self._th_buf)).rstrip(":").lower()
            val = clean_text(" ".join(self._td_buf))
            if key and key not in self.meta_map:
                self.meta_map[key] = val
            self._in_tr = False

        if self._in_heading and t in ("h2", "h3", "h4"):
            self._in_heading = False
            matched = self._match_dep_key(" ".join(self._heading_buf))
            if matched:
                self._active_dep_key = matched
                self._dep_depth = 0
            elif self._active_dep_key is not None and self._dep_depth == 0:
                self._active_dep_key = None

        if self._active_dep_key is not None:
            if self._in_li and t == "li":
                item = clean_text(" ".join(self._li_buf))
                if item and item not in self.dep_lists[self._active_dep_key]:
                    self.dep_lists[self._active_dep_key].append(item)
                self._in_li = False
            elif t in ("ul", "div", "ol"):
                if self._dep_depth > 0:
                    self._dep_depth -= 1
                if self._dep_depth == 0 and t == "ul":
                    self._active_dep_key = None

    def handle_data(self, data: str) -> None:
        if self._in_th:
            self._th_buf.append(data)
        elif self._in_td:
            self._td_buf.append(data)

        if self._in_heading:
            self._heading_buf.append(data)

        if self._in_li:
            self._li_buf.append(data)


parser = ArchPackageParser()
parser.feed(raw_html)
parser.close()

meta_map = parser.meta_map
dep_lists = parser.dep_lists

description = meta_map.get("description") or f"{repo_label} package {pkg_name}"
package_lead = f"Arch Linux `x86_64` package from `{repo_label}`"
architecture = meta_map.get("architecture") or "x86_64"
repository = repo_label
upstream = meta_map.get("upstream url") or "-"
licenses = meta_map.get("licenses") or "-"
maintainers = meta_map.get("maintainers") or "-"
package_size = meta_map.get("package size") or "-"
installed_size = meta_map.get("installed size") or "-"
last_build = meta_map.get("build date") or "-"
signature_date = meta_map.get("signature date") or "-"
last_updated = meta_map.get("last updated") or "-"

with open(readme_path, "r", encoding="utf-8") as f:
    content = f.read()

content = content.replace("[PACKAGE_NAME]", pkg_name)
content = content.replace("[PACKAGE_LEAD]", package_lead)
content = content.replace("[PACKAGE_DESCRIPTION]", description)

meta_table = f"""| Meta              | Description   |
|-------------------|---------------|
| Architecture      | {architecture} |
| Repository        | {repository} |
| Upstream          | {upstream} |
| License(s)        | {licenses} |
| Maintainers       | {maintainers} |
| Package Size      | {package_size} |
| Installed Sise    | {installed_size} |
| Last Buid         | {last_build} |
| Signature Date    | {signature_date} |
| Last Updated      | {last_updated} |"""

content = re.sub(
    r"\| Meta\s*\| Description\s*\|[\s\S]*?(?=\n\s*\n|\n\| Dependencies|\Z)",
    meta_table,
    content,
    count=1,
)

cols = ["deps", "makedeps", "optdeps", "checkdeps", "required_by"]
max_rows = max((len(dep_lists[c]) for c in cols), default=0)

dep_lines = [
    "| Dependencies      | Make Dependencies   | Optional Dependencies | Check Dependencies  | Required By  |",
    "|-------------------|---------------------|-----------------------| --------------------| -------------|",
]

for idx in range(max_rows):
    row_vals = [
        dep_lists[c][idx] if idx < len(dep_lists[c]) else "-"
        for c in cols
    ]
    dep_lines.append(
        f"| {row_vals[0]} | {row_vals[1]} | {row_vals[2]} | {row_vals[3]} | {row_vals[4]} |"
    )

dep_table = "\n".join(dep_lines)

content = re.sub(
    r"\| Dependencies\s*\| Make Dependencies\s*\| Optional Dependencies\s*\| Check Dependencies\s*\| Required By\s*\|\n\|[-|\s]+\|\n(?:\|[^\n]*\n?)*",
    dep_table + "\n",
    content,
    count=1,
)

with open(readme_path, "w", encoding="utf-8") as f:
    f.write(content)

print(f"Updated {readme_path} for '{pkg_name}' ({max_rows} dep rows) from https://archlinux.org/packages/{repo_label}/x86_64/{pkg_name}/")
PY
}

_fill_run_staged_pack() {
    local pack_name="${1:-$PACK_NAME}"
    local start_idx="${2:-$START_LINE}"
    local max_count="${3:-$MAX_REPOS}"

    local repo_root list_file repo_label processed clean_pkg
    repo_root="$(_fill_detect_repo_root)"
    list_file="$(_fill_resolve_pack_list_file "$repo_root" "$pack_name")"
    repo_label="${REPO_LABEL:-$(basename "$list_file" .txt)}"

    if [[ ! -f "$list_file" ]]; then
        echo "Error: staged pack file not found: '$list_file' (checked staged/arch/*.txt)" >&2
        exit 1
    fi

    mapfile -t lines < <(sed -n "${start_idx},\$p" "$list_file")
    processed=0

    for raw_line in "${lines[@]:-}"; do
        clean_pkg="$(_fill_clean_pkg_name "$raw_line")"
        [[ -z "$clean_pkg" || "$clean_pkg" == \#* ]] && continue

        if (( max_count > 0 && processed >= max_count )); then
            echo "Reached MAX_REPOS (${max_count})."
            break
        fi

        _fill_readme_for_pkg "$clean_pkg" "$repo_label"
        processed=$((processed + 1))

        if (( SLEEP_SEC > 0 )); then
            sleep "$SLEEP_SEC"
        fi
    done

    echo "Completed README batch: processed ${processed} packages from ${list_file}."

    if [[ "$COMMIT_CHANGES" == "true" ]] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        if ! git diff --quiet -- "$README_FILE"; then
            git config user.name "$GIT_AUTHOR_NAME"
            git config user.email "$GIT_AUTHOR_EMAIL"
            git add "$README_FILE"
            git commit -q -m "docs: populate README from staged/${pack_name}.txt"
            git push -q
            echo "Committed and pushed changes to ${README_FILE}."
        else
            echo "No changes detected in ${README_FILE}."
        fi
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [[ -n "${1:-}" ]]; then
        _fill_readme_for_pkg "$1" "${2:-$PACK_NAME}"
    else
        _fill_run_staged_pack "$PACK_NAME" "$START_LINE" "$MAX_REPOS"
    fi
fi