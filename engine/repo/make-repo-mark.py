#!/usr/bin/env python3
# Al Muhdil Karim <null@yuros.org>

from __future__ import annotations

import html
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from html.parser import HTMLParser
from pathlib import Path


def clean_pkg_name(name: str) -> str:
    return " ".join(name.replace("\r", "").strip().split())


def sanitize_repo_name(name: str) -> str:
    name = clean_pkg_name(name)
    name = re.sub(r"\++", " -plus- ", name)
    name = re.sub(r"[^A-Za-z0-9._-]+", "-", name)
    name = "-".join(name.split())
    name = re.sub(r"-{2,}", "-", name).strip("-")
    return name


def clean_text(val: str) -> str:
    val = html.unescape(val or "")
    val = re.sub(r"\s+", " ", val).strip()
    val = re.sub(r"\(\s+", "(", val)
    val = re.sub(r"\s+\)", ")", val)
    val = re.sub(r"\s+-\s+", " - ", val)
    val = re.sub(r"\s+,", ",", val)
    return val.strip()


def escape_markdown_cell(val: str) -> str:
    return val.replace("|", "\\|").strip()


def normalize_href(href: str) -> str:
    href = (href or "").strip()
    if not href:
        return ""
    if href.startswith("/"):
        return f"https://archlinux.org{href}"
    return href


def run_git(args: list[str], cwd: Path | None = None, check: bool = False) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=str(cwd) if cwd else None,
        text=True,
        capture_output=True,
        check=check,
    )


def detect_repo_root(script_dir: Path) -> Path:
    res = run_git(["rev-parse", "--show-toplevel"], cwd=script_dir)
    if res.returncode == 0 and res.stdout.strip():
        return Path(res.stdout.strip()).resolve()
    return script_dir.parent.parent.resolve()


def resolve_readme_path(raw_path: str, repo_root: Path) -> Path:
    p = Path(raw_path)
    if p.is_absolute():
        return p.resolve()
    return (repo_root / p).resolve()


def detect_default_org(repo_root: Path) -> str:
    env_owner = os.environ.get("GITHUB_REPOSITORY_OWNER", "").strip()
    if env_owner:
        return env_owner

    res = run_git(["remote", "get-url", "origin"], cwd=repo_root)
    if res.returncode == 0:
        remote_url = res.stdout.strip()
        m = re.search(r"github\.com[:/]([^/]+)/[^/]+(?:\.git)?$", remote_url)
        if m:
            return m.group(1)
    return ""


def resolve_pack_list_file(repo_root: Path, pack_name: str) -> Path:
    env_list = os.environ.get("LIST_FILE", "").strip()
    if env_list:
        p = Path(env_list)
        return p if p.is_absolute() else (repo_root / p).resolve()

    staged_file = (repo_root / "staged" / "arch" / f"{pack_name}.txt").resolve()
    legacy_file = (repo_root / ".git" / "pack" / f"{pack_name}.txt").resolve()

    if staged_file.is_file():
        return staged_file
    if legacy_file.is_file():
        return legacy_file
    return staged_file


def has_make_json(
    pkg_name: str,
    repo_label: str,
    readme_path: Path,
    repo_root: Path,
    rep_base_dir: Path,
    target_org: str,
    github_token: str,
    repo_prefix: str,
) -> bool:
    sanitized_name = sanitize_repo_name(pkg_name)
    org_repo_name = f"{repo_prefix}{sanitized_name}"

    local_candidates = [
        readme_path.parent / "configs" / "make.json",
        rep_base_dir / repo_label / sanitized_name / "configs" / "make.json",
        repo_root / org_repo_name / "configs" / "make.json",
    ]

    for candidate in local_candidates:
        if candidate.is_file():
            print(f"Skipping '{pkg_name}': found local '{candidate}'.")
            return True

    if target_org and github_token:
        api_url = f"https://api.github.com/repos/{target_org}/{org_repo_name}/contents/configs/make.json"
        req = urllib.request.Request(
            api_url,
            headers={
                "Authorization": f"Bearer {github_token}",
                "Accept": "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28",
                "User-Agent": "make-repo-mark/1.0",
            },
            method="GET",
        )
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                if resp.status == 200:
                    print(f"Skipping '{pkg_name}': found 'configs/make.json' in {target_org}/{org_repo_name}.")
                    return True
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError):
            pass

    return False


class ArchPackageParser(HTMLParser):
    VOID_TAGS = {
        "area", "base", "br", "col", "embed", "hr", "img",
        "input", "link", "meta", "param", "source", "track", "wbr",
    }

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

        self._active_section: str | None = None  # "depslist" or "reqslist"
        self._section_depth = 0
        self._in_li = False
        self._li_parts: list[str] = []

        self._in_a = False
        self._a_href = ""
        self._a_text: list[str] = []

    def _finalize_li(self) -> None:
        raw = "".join(self._li_parts)
        self._in_li = False
        self._li_parts = []
        self._in_a = False
        self._a_href = ""
        self._a_text = []

        text = clean_text(raw)
        if not text:
            return

        if self._active_section == "reqslist":
            item = escape_markdown_cell(text)
            if item and item not in self.dep_lists["required_by"]:
                self.dep_lists["required_by"].append(item)
            return

        if self._active_section == "depslist":
            tag_rules = [
                ("makedeps", r"\(\s*make\s*\)"),
                ("checkdeps", r"\(\s*check\s*\)"),
                ("optdeps", r"\(\s*optional\s*\)"),
                ("deps", r"\(\s*need\s*\)"),
            ]
            target_key = "deps"
            cleaned = text

            for key, pat in tag_rules:
                if re.search(pat, cleaned, flags=re.IGNORECASE):
                    target_key = key
                    cleaned = re.sub(pat, "", cleaned, flags=re.IGNORECASE)

            cleaned = clean_text(cleaned)
            cleaned = escape_markdown_cell(cleaned)
            if cleaned and cleaned not in self.dep_lists[target_key]:
                self.dep_lists[target_key].append(cleaned)

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        attr_map = {k.lower(): (v or "") for k, v in attrs}
        elem_id = attr_map.get("id", "").strip().lower()

        if t == "tr":
            self._in_tr = True
            self._th_buf = []
            self._td_buf = []
        elif self._in_tr and t == "th":
            self._in_th = True
        elif self._in_tr and t == "td":
            self._in_td = True

        if self._active_section is None and elem_id in ("pkgdepslist", "pkgreqslist"):
            self._active_section = "depslist" if elem_id == "pkgdepslist" else "reqslist"
            self._section_depth = 1 if t not in self.VOID_TAGS else 0
            return

        if self._active_section is not None:
            if t not in self.VOID_TAGS:
                self._section_depth += 1

            if t == "li":
                self._in_li = True
                self._li_parts = []
                self._in_a = False
                self._a_href = ""
                self._a_text = []
            elif self._in_li and t == "a":
                self._in_a = True
                self._a_href = normalize_href(attr_map.get("href", ""))
                self._a_text = []

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if self._in_th and t == "th":
            self._in_th = False
        elif self._in_td and t == "td":
            self._in_td = False
        elif self._in_tr and t == "tr":
            key = clean_text("".join(self._th_buf)).rstrip(":").lower()
            val = escape_markdown_cell(clean_text("".join(self._td_buf)))
            if key and key not in self.meta_map:
                self.meta_map[key] = val
            self._in_tr = False

        if self._active_section is not None:
            if self._in_li and self._in_a and t == "a":
                label = clean_text("".join(self._a_text))
                if label and self._a_href:
                    self._li_parts.append(f" [{label}]({self._a_href}) ")
                elif label:
                    self._li_parts.append(f" {label} ")
                self._in_a = False
                self._a_href = ""
                self._a_text = []

            if self._in_li and t == "li":
                self._finalize_li()

            if t not in self.VOID_TAGS:
                self._section_depth -= 1
                if self._section_depth <= 0:
                    if self._in_li:
                        self._finalize_li()
                    self._active_section = None
                    self._section_depth = 0

    def handle_data(self, data: str) -> None:
        if self._in_th:
            self._th_buf.append(data)
        elif self._in_td:
            self._td_buf.append(data)

        if self._active_section is not None and self._in_li:
            if self._in_a:
                self._a_text.append(data)
            else:
                self._li_parts.append(data)


def fetch_arch_package_html(pkg_name: str, repo_label: str) -> tuple[str, str]:
    candidates: list[str] = []
    for r in (repo_label, "extra", "core", "multilib"):
        if r and r not in candidates:
            candidates.append(r)

    for candidate_repo in candidates:
        url = f"https://archlinux.org/packages/{candidate_repo}/x86_64/{pkg_name}/"
        req = urllib.request.Request(
            url,
            headers={"User-Agent": "make-repo-mark/1.0"},
            method="GET",
        )
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                raw_html = resp.read().decode("utf-8", errors="replace")
                if "Description:" in raw_html:
                    return candidate_repo, raw_html
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError):
            continue

    return "", ""


def replace_markdown_table(
    lines: list[str],
    header_pattern: re.Pattern[str],
    new_rows: list[str],
    skip_blank_inside: bool = False,
) -> list[str]:
    result: list[str] = []
    i = 0
    n = len(lines)
    replaced = False

    while i < n:
        line = lines[i]
        if not replaced and header_pattern.match(line.strip()):
            result.extend(new_rows)
            replaced = True
            i += 1
            while i < n:
                stripped = lines[i].strip()
                if stripped.startswith("|"):
                    i += 1
                    continue
                if skip_blank_inside and stripped == "":
                    # Cek apakah masih ada baris tabel (|) setelah baris kosong ini
                    j = i + 1
                    while j < n and lines[j].strip() == "":
                        j += 1
                    if j < n and lines[j].strip().startswith("|"):
                        i += 1
                        continue
                break
            continue
        result.append(line)
        i += 1

    return result


def update_readme_for_pkg(
    pkg_name: str,
    repo_label: str,
    readme_path: Path,
    repo_root: Path,
    rep_base_dir: Path,
    target_org: str,
    github_token: str,
    repo_prefix: str,
) -> bool:
    pkg_name = clean_pkg_name(pkg_name)
    if not pkg_name:
        return False

    if not readme_path.is_file():
        print(f"Error: README file not found: '{readme_path}'", file=sys.stderr)
        sys.exit(1)

    if has_make_json(
        pkg_name=pkg_name,
        repo_label=repo_label,
        readme_path=readme_path,
        repo_root=repo_root,
        rep_base_dir=rep_base_dir,
        target_org=target_org,
        github_token=github_token,
        repo_prefix=repo_prefix,
    ):
        return False

    fetched_repo, raw_html = fetch_arch_package_html(pkg_name, repo_label)
    if not fetched_repo:
        print(f"Warning: failed fetching Arch Linux package page for '{pkg_name}', skipping.", file=sys.stderr)
        return False

    parser = ArchPackageParser()
    parser.feed(raw_html)
    parser.close()

    meta_map = parser.meta_map
    dep_lists = parser.dep_lists

    description = meta_map.get("description") or f"{fetched_repo} package {pkg_name}"
    package_lead = f"Arch Linux `x86_64` package from `{fetched_repo}`"
    architecture = meta_map.get("architecture") or "x86_64"
    repository = fetched_repo
    upstream = meta_map.get("upstream url") or "-"
    licenses = meta_map.get("licenses") or "-"
    maintainers = meta_map.get("maintainers") or "-"
    package_size = meta_map.get("package size") or "-"
    installed_size = meta_map.get("installed size") or "-"
    last_build = meta_map.get("build date") or "-"
    signature_date = meta_map.get("signature date") or "-"
    last_updated = meta_map.get("last updated") or "-"

    content = readme_path.read_text(encoding="utf-8")
    has_newline_end = content.endswith("\n")

    content = content.replace("[PACKAGE_NAME]", pkg_name)
    content = content.replace("[PACKAGE_LEAD]", package_lead)
    content = content.replace("[PACKAGE_DESCRIPTION]", description)

    meta_rows = [
        "| Meta              | Description   |",
        "|-------------------|---------------|",
        f"| Architecture      | {architecture} |",
        f"| Repository        | {repository} |",
        f"| Upstream          | {upstream} |",
        f"| License(s)        | {licenses} |",
        f"| Maintainers       | {maintainers} |",
        f"| Package Size      | {package_size} |",
        f"| Installed Sise    | {installed_size} |",
        f"| Last Buid         | {last_build} |",
        f"| Signature Date    | {signature_date} |",
        f"| Last Updated      | {last_updated} |",
    ]

    cols = ["deps", "makedeps", "optdeps", "checkdeps", "required_by"]
    max_rows = max((len(dep_lists[c]) for c in cols), default=0)

    dep_rows = [
        "| Dependencies      | Make Dependencies   | Optional Dependencies | Check Dependencies  | Required By  |",
        "|-------------------|---------------------|-----------------------| --------------------| -------------|",
    ]
    for idx in range(max_rows):
        row_vals = [dep_lists[c][idx] if idx < len(dep_lists[c]) else "-" for c in cols]
        dep_rows.append(
            f"| {row_vals[0]} | {row_vals[1]} | {row_vals[2]} | {row_vals[3]} | {row_vals[4]} |"
        )

    lines = content.splitlines()
    lines = replace_markdown_table(
        lines,
        re.compile(r"^\|\s*Meta\s*\|\s*Description\s*\|", re.IGNORECASE),
        meta_rows,
        skip_blank_inside=False,
    )
    lines = replace_markdown_table(
        lines,
        re.compile(r"^\|\s*Dependencies\s*\|\s*Make Dependencies\s*\|", re.IGNORECASE),
        dep_rows,
        skip_blank_inside=True,
    )

    updated_content = "\n".join(lines)
    if has_newline_end:
        updated_content += "\n"

    readme_path.write_text(updated_content, encoding="utf-8")
    print(
        f"Updated {readme_path} for '{pkg_name}' ({max_rows} dep rows) "
        f"from https://archlinux.org/packages/{fetched_repo}/x86_64/{pkg_name}/"
    )
    return True


def commit_and_push_readme(readme_path: Path, repo_root: Path, pack_name: str, author_name: str, author_email: str) -> None:
    check_git = run_git(["rev-parse", "--is-inside-work-tree"], cwd=repo_root)
    if check_git.returncode != 0:
        return

    rel_target = str(readme_path.relative_to(repo_root)) if readme_path.is_relative_to(repo_root) else str(readme_path)
    diff_res = run_git(["diff", "--quiet", "--", rel_target], cwd=repo_root)
    if diff_res.returncode == 0:
        print(f"No changes detected in {rel_target}.")
        return

    run_git(["config", "user.name", author_name], cwd=repo_root, check=True)
    run_git(["config", "user.email", author_email], cwd=repo_root, check=True)
    run_git(["add", rel_target], cwd=repo_root, check=True)
    run_git(["commit", "-q", "-m", f"docs: populate README from staged/{pack_name}.txt"], cwd=repo_root, check=True)
    run_git(["push", "-q"], cwd=repo_root, check=True)
    print(f"Committed and pushed changes to {rel_target}.")


def main() -> None:
    script_dir = Path(__file__).resolve().parent
    repo_root = detect_repo_root(script_dir)

    ws_root = Path(os.environ.get("TMPDIR", "/tmp")) / "pool-repo-workspace"
    rep_base_dir = Path(os.environ.get("rep_base_dir", str(ws_root / "repos")))

    pack_name = os.environ.get("PACK_NAME", "extra").strip() or "extra"
    start_line = int(os.environ.get("START_LINE", "1") or "1")
    max_repos = int(os.environ.get("MAX_REPOS", "0") or "0")
    readme_path = resolve_readme_path(os.environ.get("README_FILE", "README.md"), repo_root)
    commit_changes = os.environ.get("COMMIT_CHANGES", "false").strip().lower() == "true"
    sleep_sec = float(os.environ.get("SLEEP_SEC", "1") or "1")

    target_org = (
        os.environ.get("github_orgs_names", "").strip()
        or os.environ.get("github_repo_owner", "").strip()
        or os.environ.get("GH_ORG", "").strip()
        or detect_default_org(repo_root)
    )
    github_token = (
        os.environ.get("github_repo_token", "").strip()
        or os.environ.get("GH_TOKEN", "").strip()
    )
    repo_prefix = (
        os.environ.get("repo_name_prefixs", "").strip()
        or os.environ.get("REPO_PREFIX", "").strip()
    )

    author_name = os.environ.get("GIT_AUTHOR_NAME", "Al Muhdil Karim").strip()
    author_email = os.environ.get("GIT_AUTHOR_EMAIL", "null@yuros.org").strip()

    if len(sys.argv) >= 2 and sys.argv[1].strip():
        single_pkg = sys.argv[1].strip()
        single_repo = sys.argv[2].strip() if len(sys.argv) >= 3 and sys.argv[2].strip() else pack_name
        update_readme_for_pkg(
            pkg_name=single_pkg,
            repo_label=single_repo,
            readme_path=readme_path,
            repo_root=repo_root,
            rep_base_dir=rep_base_dir,
            target_org=target_org,
            github_token=github_token,
            repo_prefix=repo_prefix,
        )
        if commit_changes:
            commit_and_push_readme(readme_path, repo_root, single_repo, author_name, author_email)
        return

    list_file = resolve_pack_list_file(repo_root, pack_name)
    repo_label = os.environ.get("REPO_LABEL", list_file.stem).strip() or list_file.stem

    if not list_file.is_file():
        print(f"Error: staged pack file not found: '{list_file}' (checked staged/arch/*.txt)", file=sys.stderr)
        sys.exit(1)

    raw_lines = list_file.read_text(encoding="utf-8", errors="replace").splitlines()
    sliced_lines = raw_lines[max(start_line - 1, 0):]

    processed = 0
    for raw_line in sliced_lines:
        clean_pkg = clean_pkg_name(raw_line)
        if not clean_pkg or clean_pkg.startswith("#"):
            continue

        if max_repos > 0 and processed >= max_repos:
            print(f"Reached MAX_REPOS ({max_repos}).")
            break

        update_readme_for_pkg(
            pkg_name=clean_pkg,
            repo_label=repo_label,
            readme_path=readme_path,
            repo_root=repo_root,
            rep_base_dir=rep_base_dir,
            target_org=target_org,
            github_token=github_token,
            repo_prefix=repo_prefix,
        )
        processed += 1

        if sleep_sec > 0:
            time.sleep(sleep_sec)

    print(f"Completed README batch: processed {processed} packages from {list_file}.")

    if commit_changes:
        commit_and_push_readme(readme_path, repo_root, pack_name, author_name, author_email)


if __name__ == "__main__":
    main()