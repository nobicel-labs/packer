#!/usr/bin/env python3
# Al Muhdil Karim <null@yuros.org>

from __future__ import annotations

import html
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from pathlib import Path

BASE_PACKER_URL = "https://packers.radova.org"


def log(msg: str, *, err: bool = False) -> None:
    stream = sys.stderr if err else sys.stdout
    print(msg, file=stream, flush=True)


def clean_pkg_name(name: str) -> str:
    return " ".join(name.replace("\r", "").strip().split())


def sanitize_repo_name(name: str) -> str:
    name = clean_pkg_name(name)
    name = re.sub(r"\++", " -plus- ", name)
    name = re.sub(r"[^A-Za-z0-9._-]+", "-", name)
    name = "-".join(name.split())
    name = re.sub(r"-{2,}", "-", name).strip("-")
    return name


def build_org_repo_name(pkg_name: str, repo_prefix: str) -> str:
    sanitized = sanitize_repo_name(pkg_name)
    prefix = (repo_prefix or "").strip()
    if prefix and not sanitized.startswith(prefix):
        return f"{prefix}{sanitized}"
    return sanitized


def build_packer_pkg_url(pkg_name: str, repo_name: str = "extra", arch_name: str = "x86_64") -> str:
    clean_name = clean_pkg_name(pkg_name)
    repo_part = (repo_name or "extra").strip().strip("/")
    arch_part = (arch_name or "x86_64").strip().strip("/")
    return f"{BASE_PACKER_URL}/{repo_part}/{arch_part}/{clean_name}"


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
    m = re.match(r"^/?packages/([^/]+)/([^/]+)/([^/?#]+)/?$", href)
    if m:
        repo_name, arch_name, target_pkg = m.groups()
        return build_packer_pkg_url(target_pkg, repo_name, arch_name)
    m_full = re.match(r"^https?://(?:www\.)?archlinux\.org/packages/([^/]+)/([^/]+)/([^/?#]+)/?$", href)
    if m_full:
        repo_name, arch_name, target_pkg = m_full.groups()
        return build_packer_pkg_url(target_pkg, repo_name, arch_name)
    if href.startswith("/"):
        return f"{BASE_PACKER_URL}{href}"
    return href


def linkify_dep_cell(cell_text: str, default_repo: str = "extra", default_arch: str = "x86_64") -> str:
    val = (cell_text or "").strip()
    if not val or val in ("-", "[FILL_DATA]"):
        return val or "-"

    if "](" in val:
        return re.sub(
            r"\[([^\]]+)\]\(https?://(?:www\.)?(?:archlinux\.org/packages|packers\.radova\.org)/([^/\s\)]+)/([^/\s\)]+)/([^/\s\)\]]+)/?\)",
            lambda m: f"[{m.group(1)}]({build_packer_pkg_url(m.group(4), m.group(2), m.group(3))})",
            val,
        )

    m = re.match(r"^([a-z0-9@._+-]+)((?:(?:=|>=|<=|>|<)[^\s|\\]+)?)(.*)$", val, flags=re.IGNORECASE)
    if not m:
        return val

    pkg_token, version_op, rest = m.groups()
    url = build_packer_pkg_url(pkg_token, default_repo, default_arch)
    return f"[{pkg_token}]({url}){version_op or ''}{rest or ''}"


def rewrite_dependencies_table_in_markdown(
    markdown_text: str,
    default_repo: str = "extra",
    default_arch: str = "x86_64",
) -> str:
    lines = markdown_text.splitlines()
    out: list[str] = []
    in_dep_table = False

    for line in lines:
        stripped = line.strip()
        if re.match(r"^\|\s*Dependencies\s*\|\s*Make Dependencies\s*\|", stripped, flags=re.IGNORECASE):
            in_dep_table = True
            out.append(line)
            continue

        if in_dep_table:
            if not stripped.startswith("|"):
                in_dep_table = False
                out.append(line)
                continue

            if re.match(r"^\|\s*[-:\s|]+\|\s*$", stripped):
                out.append(line)
                continue

            parts = line.split("|")
            for idx in range(1, len(parts) - 1):
                leading_ws = re.match(r"^\s*", parts[idx]).group(0)
                trailing_ws = re.search(r"\s*$", parts[idx]).group(0)
                inner = parts[idx].strip()
                linked = linkify_dep_cell(inner, default_repo=default_repo, default_arch=default_arch)
                parts[idx] = f"{leading_ws}{linked}{trailing_ws}"
            out.append("|".join(parts))
            continue

        out.append(line)

    result = "\n".join(out)
    if markdown_text.endswith("\n"):
        result += "\n"
    return result


def send_telegram_notify(message: str) -> None:
    token = (
        os.environ.get("BOTS_TOKEN", "").strip()
        or os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
    )
    chat_id = (
        os.environ.get("TEAM_CHATS", "").strip()
        or os.environ.get("TELEGRAM_CHAT_ID", "").strip()
    )
    if not token or not chat_id or not message.strip():
        return

    api_url = f"https://api.telegram.org/bot{token}/sendMessage"
    payload = urllib.parse.urlencode({
        "chat_id": chat_id,
        "text": message[:4000],
        "disable_web_page_preview": "true",
    }).encode("utf-8")

    req = urllib.request.Request(
        api_url,
        data=payload,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            resp.read()
    except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError) as exc:
        log(f"Warning: failed sending Telegram notification: {exc}", err=True)


def format_numbered_list(items: list[str]) -> str:
    if not items:
        return "(none)"
    return "\n".join(f"{idx}. {item}" for idx, item in enumerate(items, start=1))


def build_readme_maintainer_report(
    success_items: list[str],
    duplicate_items: list[str],
    error_items: list[str],
    event_name: str = "Create README.md",
) -> str:
    dup_list = format_numbered_list(duplicate_items)
    err_list = format_numbered_list(error_items)
    report = (
        "PACKAGE MANINTENER REPORT\n"
        f"event: {event_name}\n"
        f"success : {len(success_items)}\n"
        f"duplicate : {len(duplicate_items)}\n"
        f"error: {len(error_items)}\n\n"
        "List Of Duplicate Package:\n"
        f"{dup_list}\n\n"
        "List Of Error Package\n"
        f"{err_list}"
    )
    return report[:4000]


def record_duplicate(
    duplicate_items: list[str],
    pkg_name: str,
) -> None:
    clean = clean_pkg_name(pkg_name) or "unknown"
    duplicate_items.append(clean)
    log(f"Duplicate '{clean}': already configured/exists.")


def record_error(
    error_items: list[str],
    pkg_name: str,
    reason: str,
) -> None:
    clean = clean_pkg_name(pkg_name) or "unknown"
    error_items.append(f"{clean} ({reason})")
    log(f"Failed '{clean}': {reason}", err=True)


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


def has_make_json_local_or_remote(
    pkg_name: str,
    repo_dir: Path | None,
    repo_root: Path,
    target_org: str,
    github_token: str,
    org_repo_name: str,
) -> bool:
    if repo_dir is not None and (repo_dir / "configs" / "make.json").is_file():
        log(f"Skipping '{pkg_name}': found '{repo_dir / 'configs' / 'make.json'}'.")
        return True

    fallback_local = repo_root / org_repo_name / "configs" / "make.json"
    if fallback_local.is_file():
        log(f"Skipping '{pkg_name}': found '{fallback_local}'.")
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
                    log(f"Skipping '{pkg_name}': found 'configs/make.json' in {target_org}/{org_repo_name}.")
                    return True
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError):
            pass

    return False


def ensure_org_pkg_repo(
    pkg_name: str,
    repo_label: str,
    target_org: str,
    github_token: str,
    repo_prefix: str,
    rep_base_dir: Path,
    repo_root: Path,
) -> tuple[Path | None, str, str]:
    org_repo_name = build_org_repo_name(pkg_name, repo_prefix)
    local_dir = (rep_base_dir / repo_label / org_repo_name).resolve()

    if (local_dir / ".git").is_dir():
        return local_dir, org_repo_name, ""

    if not target_org:
        return None, org_repo_name, "target organization is not set"

    clone_url = (
        f"https://x-access-token:{github_token}@github.com/{target_org}/{org_repo_name}.git"
        if github_token
        else f"https://github.com/{target_org}/{org_repo_name}.git"
    )

    local_dir.parent.mkdir(parents=True, exist_ok=True)
    res = run_git(["clone", "--depth", "1", clone_url, str(local_dir)], cwd=repo_root)
    if res.returncode == 0 and (local_dir / ".git").is_dir():
        return local_dir, org_repo_name, ""

    err_detail = (res.stderr or res.stdout or "").strip().splitlines()
    reason = err_detail[-1] if err_detail else f"git clone failed (exit {res.returncode})"
    log(f"Warning: failed cloning '{target_org}/{org_repo_name}' for '{pkg_name}': {reason}", err=True)
    return None, org_repo_name, reason


def search_upstream_image_urls(upstream_url: str, pkg_name: str = "") -> list[str]:
    urls: list[str] = []
    raw_url = (upstream_url or "").strip()
    if not raw_url or raw_url == "-":
        return urls

    if not raw_url.startswith(("http://", "https://")):
        raw_url = f"https://{raw_url}"

    parsed = urllib.parse.urlparse(raw_url)
    host = parsed.netloc.lower().removeprefix("www.")
    path_parts = [p for p in parsed.path.split("/") if p]

    if host in ("github.com", "raw.githubusercontent.com") and path_parts:
        owner = path_parts[0]
        gh_avatar = f"https://github.com/{urllib.parse.quote(owner)}.png?size=512"
        urls.append(gh_avatar)

    elif host == "gitlab.com" and path_parts:
        namespace = path_parts[0]
        gl_avatar = f"https://gitlab.com/{urllib.parse.quote(namespace)}.png?width=512"
        urls.append(gl_avatar)

    req = urllib.request.Request(
        raw_url,
        headers={
            "User-Agent": "make-repo-mark/1.0 (+https://packers.radova.org)",
            "Accept": "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8",
        },
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=12) as resp:
            ctype = (resp.headers.get("Content-Type") or "").lower()
            if "text/html" in ctype or "application/xhtml+xml" in ctype or not ctype:
                page_html = resp.read(250_000).decode("utf-8", errors="replace")
                patterns = [
                    r'<meta[^>]+(?:property|name)=["\']og:image["\'][^>]+content=["\']([^"\']+)["\']',
                    r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+(?:property|name)=["\']og:image["\']',
                    r'<meta[^>]+(?:property|name)=["\']twitter:image["\'][^>]+content=["\']([^"\']+)["\']',
                ]
                for pat in patterns:
                    for m in re.finditer(pat, page_html, flags=re.IGNORECASE):
                        img_candidate = html.unescape(m.group(1)).strip()
                        if not img_candidate or img_candidate.startswith("data:"):
                            continue
                        abs_url = urllib.parse.urljoin(raw_url, img_candidate)
                        if abs_url not in urls:
                            urls.append(abs_url)
    except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError, ValueError):
        pass

    return urls


def search_wikipedia_image_urls(pkg_name: str, description: str = "", limit: int = 3) -> list[str]:
    urls: list[str] = []
    clean_pkg = clean_pkg_name(pkg_name)
    if not clean_pkg:
        return urls

    search_queries = [
        f"{clean_pkg} software",
        f"{clean_pkg} linux",
        clean_pkg,
    ]
    headers = {"User-Agent": "make-repo-mark/1.0 (https://packers.radova.org)"}

    candidate_titles: list[str] = []
    for sq in search_queries:
        params = urllib.parse.urlencode({
            "action": "query",
            "list": "search",
            "srsearch": sq,
            "srlimit": "3",
            "format": "json",
        })
        api_url = f"https://en.wikipedia.org/w/api.php?{params}"
        req = urllib.request.Request(api_url, headers=headers, method="GET")
        try:
            with urllib.request.urlopen(req, timeout=12) as resp:
                data = json.loads(resp.read().decode("utf-8", errors="replace"))
                for item in data.get("query", {}).get("search") or []:
                    title = (item.get("title") or "").strip()
                    if title and title not in candidate_titles:
                        candidate_titles.append(title)
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError, json.JSONDecodeError):
            continue

        if candidate_titles:
            break

    for title in candidate_titles[:3]:
        params = urllib.parse.urlencode({
            "action": "query",
            "titles": title,
            "prop": "pageimages",
            "piprop": "original|thumbnail",
            "pithumbsize": "800",
            "format": "json",
        })
        api_url = f"https://en.wikipedia.org/w/api.php?{params}"
        req = urllib.request.Request(api_url, headers=headers, method="GET")
        try:
            with urllib.request.urlopen(req, timeout=12) as resp:
                data = json.loads(resp.read().decode("utf-8", errors="replace"))
                pages = data.get("query", {}).get("pages", {})
                for pdata in pages.values():
                    orig_url = ((pdata.get("original") or {}).get("source") or "").strip()
                    thumb_url = ((pdata.get("thumbnail") or {}).get("source") or "").strip()
                    for chosen in (orig_url, thumb_url):
                        if chosen and not chosen.lower().endswith(".svg") and chosen not in urls:
                            urls.append(chosen)
                            if len(urls) >= limit:
                                return urls
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError, json.JSONDecodeError):
            continue

    return urls


def search_wikimedia_image_urls(query: str, limit: int = 5) -> list[str]:
    params = urllib.parse.urlencode({
        "action": "query",
        "format": "json",
        "generator": "search",
        "gsrnamespace": "6",
        "gsrsearch": query,
        "gsrlimit": str(limit),
        "prop": "imageinfo",
        "iiprop": "url|mime",
    })
    url = f"https://commons.wikimedia.org/w/api.php?{params}"
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "make-repo-mark/1.0 (https://github.com/radova-packs)"},
        method="GET",
    )
    urls: list[str] = []
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
            pages = data.get("query", {}).get("pages", {})
            for pdata in pages.values():
                info_list = pdata.get("imageinfo") or []
                for info in info_list:
                    img_url = (info.get("url") or "").strip()
                    mime = (info.get("mime") or "").lower()
                    if img_url and mime.startswith("image/") and "svg" not in mime:
                        if img_url not in urls:
                            urls.append(img_url)
    except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError, json.JSONDecodeError):
        pass
    return urls


def search_ddg_image_urls(query: str, limit: int = 5) -> list[str]:
    urls: list[str] = []
    headers = {
        "User-Agent": "Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0",
        "Accept": "application/json, text/javascript, */*; q=0.01",
    }
    try:
        q_enc = urllib.parse.quote(query)
        req_page = urllib.request.Request(f"https://duckduckgo.com/?q={q_enc}&iax=images&ia=images", headers=headers)
        with urllib.request.urlopen(req_page, timeout=12) as resp:
            page_html = resp.read().decode("utf-8", errors="replace")
        vqd_match = re.search(r"vqd=['\"]([^'\"]+)['\"]", page_html)
        if not vqd_match:
            return urls
        vqd = vqd_match.group(1)
        api_params = urllib.parse.urlencode({
            "l": "us-en",
            "o": "json",
            "q": query,
            "vqd": vqd,
            "f": ",,,",
            "p": "1",
        })
        req_api = urllib.request.Request(f"https://duckduckgo.com/i.js?{api_params}", headers=headers)
        with urllib.request.urlopen(req_api, timeout=12) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
            for item in data.get("results") or []:
                img_url = (item.get("image") or "").strip()
                if img_url.startswith("http") and img_url not in urls:
                    urls.append(img_url)
                    if len(urls) >= limit:
                        break
    except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError, json.JSONDecodeError):
        pass
    return urls


def download_and_save_image(candidate_urls: list[str], pkg_repo_dir: Path) -> str | None:
    for img_url in candidate_urls:
        req = urllib.request.Request(
            img_url,
            headers={"User-Agent": "make-repo-mark/1.0 (+https://packers.radova.org)"},
            method="GET",
        )
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                content_type = (resp.headers.get("Content-Type") or "").lower()
                data = resp.read()
                if not data or len(data) < 256:
                    continue

                clean_path = img_url.lower().split("?")[0]
                ext = ""
                if "png" in content_type or clean_path.endswith(".png"):
                    ext = ".png"
                elif "jpeg" in content_type or "jpg" in content_type or clean_path.endswith((".jpg", ".jpeg")):
                    ext = ".jpg"
                elif "webp" in content_type or clean_path.endswith(".webp"):
                    ext = ".webp"
                elif "gif" in content_type or clean_path.endswith(".gif"):
                    ext = ".gif"
                else:
                    continue

                rel_img = f"assets/image/readme{ext}"
                out_path = (pkg_repo_dir / rel_img).resolve()
                out_path.parent.mkdir(parents=True, exist_ok=True)
                out_path.write_bytes(data)
                return rel_img
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError):
            continue
    return None


def fetch_package_image(
    pkg_name: str,
    description: str,
    pkg_repo_dir: Path,
    upstream_url: str = "",
) -> str:
    upstream_urls = search_upstream_image_urls(upstream_url, pkg_name=pkg_name)
    saved = download_and_save_image(upstream_urls, pkg_repo_dir)
    if saved:
        return saved

    wiki_urls = search_wikipedia_image_urls(pkg_name, description=description, limit=3)
    saved = download_and_save_image(wiki_urls, pkg_repo_dir)
    if saved:
        return saved

    queries = [
        f"{pkg_name} linux package logo",
        f"{pkg_name} linux package",
        f"{pkg_name} {description} software".strip(),
        f"{pkg_name} screenshot",
        f"{pkg_name} logo",
    ]

    candidate_urls: list[str] = []
    for q in queries:
        for u in search_wikimedia_image_urls(q, limit=4):
            if u not in candidate_urls:
                candidate_urls.append(u)
        if candidate_urls:
            break

    if not candidate_urls:
        for q in queries:
            for u in search_ddg_image_urls(q, limit=4):
                if u not in candidate_urls:
                    candidate_urls.append(u)
            if candidate_urls:
                break

    saved = download_and_save_image(candidate_urls, pkg_repo_dir)
    if saved:
        return saved

    return "assets/image/readme.webp"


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

        self._active_section: str | None = None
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


def prepare_target_readme(pkg_repo_dir: Path, readme_rel: str, template_readme: Path) -> Path:
    target = (pkg_repo_dir / readme_rel).resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    if not target.is_file() and template_readme.is_file():
        shutil.copyfile(template_readme, target)
    elif not target.is_file():
        target.write_text(
            "# [PACKAGE_NAME]\n\n"
            "**[PACKAGE_DESCRIPTION]**\n"
            "**[PACKAGE_SCREENSHOTS]**\n\n"
            "[![Documentation](https://img.shields.io/badge/Documentation-packer.radova-0969DA?style=for-the-badge)](https://packer.radova/[PACKAGE_NAME])\n"
            "[![Report](https://img.shields.io/badge/Report-Issue-CF222E?style=for-the-badge)](https://github.com/radova-packs/tracker/issues)\n"
            "[![Forum](https://img.shields.io/badge/Forum-Discussion-2DA44E?style=for-the-badge)](https://github.com/radova-packs/tracker/discussions/landing)\n\n"
            "# Metadata\n\n"
            "| Meta              | Description   |\n"
            "|-------------------|---------------|\n"
            "| Architecture      | [FILL_DATA]   |\n"
            "| Repository        | [FILL_DATA]   |\n"
            "| Upstream          | [FILL_DATA]   |\n"
            "| License(s)        | [FILL_DATA]   |\n"
            "| Maintainers       | [FILL_DATA]   |\n"
            "| Package Size      | [FILL_DATA]   |\n"
            "| Installed Sise    | [FILL_DATA]   |\n"
            "| Last Buid         | [FILL_DATA]   |\n"
            "| Signature Date    | [FILL_DATA]   |\n"
            "| Last Updated      | [FILL_DATA]   |\n\n"
            "| Dependencies      | Make Dependencies   | Optional Dependencies | Check Dependencies  | Required By  |\n"
            "|-------------------|---------------------|-----------------------| --------------------| -------------|\n"
            "| [FILL_DATA]       | [FILL_DATA]         | [FILL_DATA]           | [FILL_DATA]         | [FILL_DATA]  |\n",
            encoding="utf-8",
        )
    return target


def update_readme_for_pkg(
    pkg_name: str,
    repo_label: str,
    readme_rel: str,
    template_readme: Path,
    repo_root: Path,
    rep_base_dir: Path,
    target_org: str,
    github_token: str,
    repo_prefix: str,
    fetch_image: bool,
    duplicate_items: list[str],
    error_items: list[str],
) -> Path | None:
    pkg_name = clean_pkg_name(pkg_name)
    if not pkg_name:
        return None

    pkg_repo_dir, org_repo_name, clone_err = ensure_org_pkg_repo(
        pkg_name=pkg_name,
        repo_label=repo_label,
        target_org=target_org,
        github_token=github_token,
        repo_prefix=repo_prefix,
        rep_base_dir=rep_base_dir,
        repo_root=repo_root,
    )

    if has_make_json_local_or_remote(
        pkg_name=pkg_name,
        repo_dir=pkg_repo_dir,
        repo_root=repo_root,
        target_org=target_org,
        github_token=github_token,
        org_repo_name=org_repo_name,
    ):
        record_duplicate(duplicate_items, pkg_name)
        return None

    if pkg_repo_dir is None:
        record_error(
            error_items,
            pkg_name,
            clone_err or "target repo directory unavailable",
        )
        return None

    fetched_repo, raw_html = fetch_arch_package_html(pkg_name, repo_label)
    if not fetched_repo:
        record_error(
            error_items,
            pkg_name,
            "failed fetching Arch Linux package page",
        )
        return None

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
    package_size = meta_map.get("package size") or "-"
    installed_size = meta_map.get("installed size") or "-"
    last_build = meta_map.get("build date") or "-"
    signature_date = meta_map.get("signature date") or "-"
    last_updated = meta_map.get("last updated") or "-"

    readme_path = prepare_target_readme(pkg_repo_dir, readme_rel, template_readme)
    img_rel_path = (
        fetch_package_image(pkg_name, description, pkg_repo_dir, upstream_url=upstream)
        if fetch_image
        else "assets/image/readme.webp"
    )
    screenshots_md = f"![{pkg_name} screenshot]({img_rel_path})"

    content = readme_path.read_text(encoding="utf-8")
    has_newline_end = content.endswith("\n")

    content = content.replace("[PACKAGE_NAME]", pkg_name)
    content = content.replace("[PACKAGE_LEAD]", package_lead)
    content = content.replace("[PACKAGE_DESCRIPTION]", description)
    content = content.replace("[PACKAGE_SCREENSHOTS]", screenshots_md)
    content = content.replace("assets/image/readme.webp", img_rel_path)

    meta_rows = [
        "| Meta              | Description   |",
        "|-------------------|---------------|",
        f"| Architecture      | {architecture} |",
        f"| Repository        | {repository} |",
        f"| Upstream          | {upstream} |",
        f"| License(s)        | {licenses} |",
        "| Maintainers       | Al Muhdil Karim |",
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

    updated_content = rewrite_dependencies_table_in_markdown(
        updated_content,
        default_repo=fetched_repo,
        default_arch=architecture,
    )

    readme_path.write_text(updated_content, encoding="utf-8")
    log(
        f"Updated {readme_path} ({target_org}/{org_repo_name}) for '{pkg_name}' "
        f"({max_rows} dep rows, img={img_rel_path}) from {build_packer_pkg_url(pkg_name, fetched_repo, 'x86_64')}"
    )
    return pkg_repo_dir


def commit_and_push_org_repo(
    pkg_repo_dir: Path,
    readme_rel: str,
    pkg_name: str,
    author_name: str,
    author_email: str,
) -> bool:
    if not (pkg_repo_dir / ".git").is_dir():
        return False

    diff_res = run_git(["diff", "--quiet", "--", readme_rel], cwd=pkg_repo_dir)
    status_res = run_git(["status", "--porcelain"], cwd=pkg_repo_dir)
    if diff_res.returncode == 0 and not status_res.stdout.strip():
        log(f"No changes detected in {pkg_repo_dir / readme_rel}.")
        return True

    try:
        run_git(["config", "user.name", author_name], cwd=pkg_repo_dir, check=True)
        run_git(["config", "user.email", author_email], cwd=pkg_repo_dir, check=True)
        run_git(["add", "."], cwd=pkg_repo_dir, check=True)
        run_git(["commit", "-q", "-m", f"docs: update README and media for {pkg_name}"], cwd=pkg_repo_dir, check=True)
        run_git(["push", "-q"], cwd=pkg_repo_dir, check=True)
    except subprocess.CalledProcessError as exc:
        err_msg = (exc.stderr or exc.stdout or str(exc)).strip()
        log(f"Warning: git push failed in '{pkg_repo_dir.name}': {err_msg}", err=True)
        return False

    log(f"Committed and pushed changes in {pkg_repo_dir.name}.")
    return True


def main() -> None:
    script_dir = Path(__file__).resolve().parent
    repo_root = detect_repo_root(script_dir)

    ws_root = Path(os.environ.get("TMPDIR", "/tmp")) / "pool-repo-workspace"
    rep_base_dir = Path(os.environ.get("rep_base_dir", str(ws_root / "repos")))

    pack_name = os.environ.get("PACK_NAME", "extra").strip() or "extra"
    start_line = int(os.environ.get("START_LINE", "1") or "1")
    max_repos = int(os.environ.get("MAX_REPOS", "0") or "0")
    readme_rel = os.environ.get("README_FILE", "README.md").strip() or "README.md"
    template_readme = (repo_root / "README.md").resolve()

    commit_changes = os.environ.get("COMMIT_CHANGES", "false").strip().lower() in ("1", "true", "yes")
    fetch_image = os.environ.get("FETCH_IMAGE", "true").strip().lower() not in ("0", "false", "no")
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

    success_items: list[str] = []
    duplicate_items: list[str] = []
    error_items: list[str] = []
    updated_items: list[tuple[Path, str]] = []
    processed = 0

    log(f"Starting make-repo-mark | org={target_org or '-'} | pack={pack_name} | start_line={start_line}")

    if len(sys.argv) >= 2 and sys.argv[1].strip():
        single_pkg = sys.argv[1].strip()
        single_repo = sys.argv[2].strip() if len(sys.argv) >= 3 and sys.argv[2].strip() else pack_name
        processed = 1
        updated_dir = update_readme_for_pkg(
            pkg_name=single_pkg,
            repo_label=single_repo,
            readme_rel=readme_rel,
            template_readme=template_readme,
            repo_root=repo_root,
            rep_base_dir=rep_base_dir,
            target_org=target_org,
            github_token=github_token,
            repo_prefix=repo_prefix,
            fetch_image=fetch_image,
            duplicate_items=duplicate_items,
            error_items=error_items,
        )
        if updated_dir is not None:
            if commit_changes:
                pushed = commit_and_push_org_repo(updated_dir, readme_rel, single_pkg, author_name, author_email)
                if not pushed:
                    record_error(error_items, single_pkg, "git commit/push failed")
                else:
                    updated_items.append((updated_dir, single_pkg))
                    success_items.append(clean_pkg_name(single_pkg))
            else:
                updated_items.append((updated_dir, single_pkg))
                success_items.append(clean_pkg_name(single_pkg))
    else:
        list_file = resolve_pack_list_file(repo_root, pack_name)
        repo_label = os.environ.get("REPO_LABEL", list_file.stem).strip() or list_file.stem

        if not list_file.is_file():
            err_msg = f"Error: staged pack file not found: '{list_file}' (checked staged/arch/*.txt)"
            log(err_msg, err=True)
            record_error(error_items, pack_name, f"staged pack file not found: '{list_file}'")
            report = build_readme_maintainer_report(
                success_items=success_items,
                duplicate_items=duplicate_items,
                error_items=error_items,
                event_name="Create README.md",
            )
            log(report)
            send_telegram_notify(report)
            sys.exit(1)

        raw_lines = list_file.read_text(encoding="utf-8", errors="replace").splitlines()
        sliced_lines = raw_lines[max(start_line - 1, 0):]

        for raw_line in sliced_lines:
            clean_pkg = clean_pkg_name(raw_line)
            if not clean_pkg or clean_pkg.startswith("#"):
                continue

            if max_repos > 0 and processed >= max_repos:
                log(f"Reached MAX_REPOS ({max_repos}).")
                break

            updated_dir = update_readme_for_pkg(
                pkg_name=clean_pkg,
                repo_label=repo_label,
                readme_rel=readme_rel,
                template_readme=template_readme,
                repo_root=repo_root,
                rep_base_dir=rep_base_dir,
                target_org=target_org,
                github_token=github_token,
                repo_prefix=repo_prefix,
                fetch_image=fetch_image,
                duplicate_items=duplicate_items,
                error_items=error_items,
            )
            if updated_dir is not None:
                updated_items.append((updated_dir, clean_pkg))

            processed += 1

            if sleep_sec > 0:
                time.sleep(sleep_sec)

        log(f"Completed README batch: processed {processed} packages from {list_file}.")

        if commit_changes:
            for pkg_dir, pkg_label in updated_items:
                pushed = commit_and_push_org_repo(pkg_dir, readme_rel, pkg_label, author_name, author_email)
                if pushed:
                    success_items.append(clean_pkg_name(pkg_label))
                else:
                    record_error(error_items, pkg_label, "git commit/push failed")
        else:
            for _, pkg_label in updated_items:
                success_items.append(clean_pkg_name(pkg_label))

    report = build_readme_maintainer_report(
        success_items=success_items,
        duplicate_items=duplicate_items,
        error_items=error_items,
        event_name="Create README.md",
    )
    log(report)
    send_telegram_notify(report)


if __name__ == "__main__":
    main()
