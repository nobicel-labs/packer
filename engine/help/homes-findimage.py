#!/usr/bin/env python3
# Al Muhdil Karim <null@yuros.org>
# Context-aware online screenshot resolver for Arch Linux packages

import argparse
import html
import json
from pathlib import Path
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

_USER_AGENT = "verapol-findimage/1.0 (+https://repo.radova.org)"
_IMAGE_EXTS = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".avif")
_FALLBACK_LINK_RE = re.compile(r"!\[image\]\(/assets/image/readme\.webp\)")
_REJECT_WORDS = {
    "avatar",
    "icon",
    "favicon",
    "badge",
    "shields.io",
    "sponsor",
    "patreon",
    "opencollective",
    "logo-mark",
    "sprite",
    "1x1",
    "pixel",
    "tracker",
    "analytics",
}
_IMAGE_KEYWORDS = ("screenshot", "screen", "preview", "demo", "ui", "capture", "gallery")


def _parse_ratio(ratio_str: str) -> float:
    s = ratio_str.strip()
    if ":" in s:
        a, b = s.split(":", 1)
        val = float(a) / float(b)
    elif "/" in s:
        a, b = s.split("/", 1)
        val = float(a) / float(b)
    else:
        val = float(s)
    if val <= 0:
        raise ValueError("Aspect ratio must be positive")
    return val


def _get_image_dimensions(data: bytes) -> tuple[int, int] | None:
    if len(data) < 24:
        return None
    if data.startswith(b"\x89PNG\r\n\x1a\n") and len(data) >= 24:
        w = int.from_bytes(data[16:20], "big")
        h = int.from_bytes(data[20:24], "big")
        return (w, h) if w > 0 and h > 0 else None
    if data[:6] in (b"GIF87a", b"GIF89a") and len(data) >= 10:
        w = int.from_bytes(data[6:8], "little")
        h = int.from_bytes(data[8:10], "little")
        return (w, h) if w > 0 and h > 0 else None
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP" and len(data) >= 30:
        chunk = data[12:16]
        if chunk == b"VP8X" and len(data) >= 30:
            w = 1 + int.from_bytes(data[24:27], "little")
            h = 1 + int.from_bytes(data[27:30], "little")
            return (w, h) if w > 0 and h > 0 else None
        if chunk == b"VP8L" and len(data) >= 25 and data[20] == 0x2F:
            bits = int.from_bytes(data[21:25], "little")
            w = 1 + (bits & 0x3FFF)
            h = 1 + ((bits >> 14) & 0x3FFF)
            return (w, h) if w > 0 and h > 0 else None
        if chunk == b"VP8 ":
            idx = data.find(b"\x9d\x01\x2a", 16, 40)
            if idx != -1 and idx + 7 <= len(data):
                w = int.from_bytes(data[idx + 3 : idx + 5], "little") & 0x3FFF
                h = int.from_bytes(data[idx + 5 : idx + 7], "little") & 0x3FFF
                return (w, h) if w > 0 and h > 0 else None
    if data.startswith(b"\xff\xd8"):
        pos = 2
        sof_markers = {
            0xC0, 0xC1, 0xC2, 0xC3,
            0xC5, 0xC6, 0xC7,
            0xC9, 0xCA, 0xCB,
            0xCD, 0xCE, 0xCF,
        }
        while pos + 9 < len(data):
            if data[pos] != 0xFF:
                pos += 1
                continue
            marker = data[pos + 1]
            if marker in (0xD8, 0xD9, 0x01) or (0xD0 <= marker <= 0xD7):
                pos += 2
                continue
            if pos + 4 > len(data):
                break
            seg_len = int.from_bytes(data[pos + 2 : pos + 4], "big")
            if seg_len < 2 or pos + 2 + seg_len > len(data):
                break
            if marker in sof_markers and pos + 9 <= len(data):
                h = int.from_bytes(data[pos + 5 : pos + 7], "big")
                w = int.from_bytes(data[pos + 7 : pos + 9], "big")
                return (w, h) if w > 0 and h > 0 else None
            pos += 2 + seg_len
    return None


def _matches_dimension_spec(
    width: int,
    height: int,
    min_width: int,
    target_ratio: float | None,
    ratio_tolerance: float,
) -> bool:
    if width < min_width or height <= 0:
        return False
    if target_ratio is not None:
        actual_ratio = width / height
        rel_err = abs(actual_ratio - target_ratio) / target_ratio
        if rel_err > ratio_tolerance:
            return False
    return True


def _http_get_text(url: str, timeout: float = 8.0) -> str:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": _USER_AGENT,
            "Accept": "text/html,application/json,*/*;q=0.8",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        charset = resp.headers.get_content_charset() or "utf-8"
        return resp.read().decode(charset, errors="replace")


def _extract_upstream_urls(pkg_name: str, raw_html: str) -> list[str]:
    urls: list[str] = []
    seen: set[str] = set()

    def _add(u: str) -> None:
        cleaned = html.unescape(u).strip().strip("\"\'")
        if cleaned.startswith(("http://", "https://")) and cleaned not in seen:
            seen.add(cleaned)
            urls.append(cleaned)

    for m in re.finditer(
        r"(?is)(?:upstream\s*url|url|homepage|source)[^a-z0-9_.-]{0,20}(https?://[^\s<>\"]+)",
        raw_html,
    ):
        _add(m.group(1))

    pkg_low = pkg_name.lower()
    for m in re.finditer(r"(?is)<a\b[^>]*href=[\"\']([^\"\']+)[\"\'][^>]*>(.*?)</a>", raw_html):
        href = m.group(1)
        label = re.sub(r"(?is)<[^>]+>", " ", m.group(2)).strip().lower()
        if any(host in href.lower() for host in ("github.com", "gitlab.com", "codeberg.org", "sr.ht", "freedesktop.org")):
            if pkg_low and (pkg_low in href.lower() or "upstream" in label or "home" in label or "source" in label):
                _add(href)

    if pkg_name:
        aur_q = urllib.parse.urlencode({"v": "5", "type": "info", "arg[]": pkg_name})
        aur_api = f"https://aur.archlinux.org/rpc/?{aur_q}"
        try:
            payload = json.loads(_http_get_text(aur_api, timeout=6.0))
            for item in payload.get("results", []):
                if item.get("URL"):
                    _add(str(item["URL"]))
        except (urllib.error.URLError, TimeoutError, ValueError, OSError):
            pass

    return urls


def _github_repo_from_url(url: str) -> tuple[str, str] | None:
    parsed = urllib.parse.urlparse(url)
    if parsed.netloc.lower() not in {"github.com", "www.github.com"}:
        return None
    parts = [p for p in parsed.path.split("/") if p]
    if len(parts) < 2:
        return None
    owner = parts[0]
    repo = re.sub(r"\.git$", "", parts[1], flags=re.IGNORECASE)
    return owner, repo


def _collect_github_candidates(pkg_name: str, upstream_urls: list[str]) -> list[str]:
    candidates: list[str] = []
    seen: set[str] = set()

    def _add_url(u: str) -> None:
        if u and u not in seen:
            seen.add(u)
            candidates.append(u)

    for up_url in upstream_urls:
        repo_pair = _github_repo_from_url(up_url)
        if not repo_pair:
            continue
        owner, repo = repo_pair
        api_url = f"https://api.github.com/repos/{owner}/{repo}/git/trees/HEAD?recursive=1"
        try:
            tree_data = json.loads(_http_get_text(api_url, timeout=8.0))
            for node in tree_data.get("tree", []):
                if node.get("type") != "blob":
                    continue
                path_str = str(node.get("path", ""))
                low_path = path_str.lower()
                if not any(low_path.endswith(ext) for ext in _IMAGE_EXTS):
                    continue
                if any(k in low_path for k in _IMAGE_KEYWORDS):
                    raw_img = f"https://raw.githubusercontent.com/{owner}/{repo}/HEAD/{urllib.parse.quote(path_str)}"
                    _add_url(raw_img)
        except (urllib.error.URLError, TimeoutError, ValueError, OSError):
            pass

    if pkg_name and len(pkg_name) >= 2:
        q = urllib.parse.quote(f"\"{pkg_name}\" screenshot OR preview")
        search_api = f"https://api.github.com/search/code?q={q}&per_page=10"
        try:
            res = json.loads(_http_get_text(search_api, timeout=8.0))
            for item in res.get("items", []):
                repo_full = (item.get("repository") or {}).get("full_name", "")
                fpath = str(item.get("path", ""))
                if not repo_full:
                    continue
                for m in re.findall(
                    r"https?://[^\s)\"\'<>;]+\.(?:png|jpg|jpeg|webp|gif|avif)",
                    fpath,
                    flags=re.IGNORECASE,
                ):
                    _add_url(m)
                low_fp = fpath.lower()
                if any(low_fp.endswith(ext) for ext in _IMAGE_EXTS) and any(
                    k in low_fp for k in _IMAGE_KEYWORDS
                ):
                    raw_u = f"https://raw.githubusercontent.com/{repo_full}/HEAD/{urllib.parse.quote(fpath)}"
                    _add_url(raw_u)
        except (urllib.error.URLError, TimeoutError, ValueError, OSError):
            pass

    return candidates


def _collect_bing_candidates(pkg_name: str, upstream_urls: list[str]) -> list[str]:
    if not pkg_name:
        return []
    found: list[str] = []
    seen: set[str] = set()
    query = urllib.parse.quote(f"{pkg_name} screenshot OR preview")
    url = f"https://www.bing.com/images/search?q={query}&first=1"
    try:
        page = _http_get_text(url, timeout=7.0)
        for m in re.finditer(r"murl&quot;:&quot;(https?://[^&]+)&quot;", page):
            raw_u = html.unescape(m.group(1) or "").strip()
            if raw_u and raw_u not in seen:
                seen.add(raw_u)
                found.append(raw_u)
        for m in re.findall(
            r"https?://[^\s)\"\'<>;]+\.(?:png|jpg|jpeg|webp|gif|avif)",
            html.unescape(page),
            flags=re.IGNORECASE,
        ):
            if m not in seen:
                seen.add(m)
                found.append(m)
    except (urllib.error.URLError, TimeoutError, ValueError, OSError):
        pass
    return found


def _collect_archive_candidates(pkg_name: str, upstream_urls: list[str]) -> list[str]:
    if not pkg_name:
        return []
    found: list[str] = []
    seen: set[str] = set()
    q_parts = [f"({pkg_name})"]
    for up in upstream_urls[:2]:
        host = urllib.parse.urlparse(up).netloc
        if host:
            q_parts.append(f"\"{host}\"")
    query = urllib.parse.quote(" ".join(q_parts))
    api_url = (
        f"https://archive.org/advancedsearch.php?q={query}"
        "&fl[]=identifier&rows=5&output=json"
    )
    try:
        payload = json.loads(_http_get_text(api_url, timeout=7.0))
        docs = ((payload.get("response") or {}).get("docs") or [])
        for doc in docs[:5]:
            ident = str(doc.get("identifier") or "").strip()
            if not ident:
                continue
            meta_url = f"https://archive.org/metadata/{urllib.parse.quote(ident)}/files"
            meta = json.loads(_http_get_text(meta_url, timeout=6.0))
            for f_item in (meta.get("result") or []):
                fname = str(f_item.get("name") or "")
                low_f = fname.lower()
                if any(low_f.endswith(ext) for ext in _IMAGE_EXTS) and any(
                    k in low_f for k in _IMAGE_KEYWORDS
                ):
                    raw_u = f"https://archive.org/download/{urllib.parse.quote(ident)}/{urllib.parse.quote(fname)}"
                    if raw_u not in seen:
                        seen.add(raw_u)
                        found.append(raw_u)
    except (urllib.error.URLError, TimeoutError, ValueError, OSError):
        pass
    return found


def _collect_google_candidates(pkg_name: str, upstream_urls: list[str]) -> list[str]:
    if not pkg_name:
        return []
    found: list[str] = []
    seen: set[str] = set()
    query = urllib.parse.quote(f"{pkg_name} screenshot preview")
    url = f"https://www.google.com/search?q={query}&tbm=isch&hl=en"
    try:
        page = _http_get_text(url, timeout=7.0)
        unescaped = html.unescape(page)
        for m in re.findall(
            r"https?://[^\s)\"\'<>;]+\.(?:png|jpg|jpeg|webp|gif|avif)",
            unescaped,
            flags=re.IGNORECASE,
        ):
            if "gstatic.com/images" in m:
                continue
            if m not in seen:
                seen.add(m)
                found.append(m)
    except (urllib.error.URLError, TimeoutError, ValueError, OSError):
        pass
    return found


def _score_candidate(url: str, pkg_name: str, upstream_urls: list[str]) -> int:
    low_u = url.lower()
    parsed = urllib.parse.urlparse(low_u)
    path_low = parsed.path.lower()

    if not any(path_low.endswith(ext) for ext in _IMAGE_EXTS):
        return -100

    if any(bad in low_u for bad in _REJECT_WORDS):
        return -100

    pkg_low = pkg_name.lower().strip()
    if not pkg_low:
        return -100

    tokens = [t for t in re.split(r"[^a-z0-9]+", pkg_low) if len(t) >= 2]
    score = 0

    for up in upstream_urls:
        up_host = urllib.parse.urlparse(up.lower()).netloc
        up_parts = [p for p in urllib.parse.urlparse(up.lower()).path.split("/") if p]
        if up_host and up_host in low_u:
            score += 25
        if len(up_parts) >= 2 and f"/{up_parts[0]}/{up_parts[1]}/" in path_low:
            score += 35

    if pkg_low in path_low:
        score += 30
    elif tokens and all(tok in path_low for tok in tokens):
        score += 20
    elif len(pkg_low) <= 3:
        score -= 25

    for kw in _IMAGE_KEYWORDS:
        if kw in path_low:
            score += 15

    return score


def _verify_image_url(
    url: str,
    min_width: int = 1280,
    target_ratio: float | None = 19.0 / 6.0,
    ratio_tolerance: float = 0.15,
    timeout: float = 6.0,
    min_bytes: int = 4096,
    max_read_bytes: int = 131072,
) -> bool:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": _USER_AGENT,
            "Accept": "image/*,*/*;q=0.5",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status = getattr(resp, "status", 200)
            if status != 200:
                return False
            ctype = (resp.headers.get("Content-Type") or "").lower().split(";")[0].strip()
            if not ctype.startswith("image/"):
                return False
            clen_raw = resp.headers.get("Content-Length")
            if clen_raw and clen_raw.isdigit() and int(clen_raw) < min_bytes:
                return False
            buf = resp.read(max_read_bytes)
            if len(buf) < min_bytes:
                return False
            dims = _get_image_dimensions(buf)
            if dims is None:
                return False
            return _matches_dimension_spec(
                width=dims[0],
                height=dims[1],
                min_width=min_width,
                target_ratio=target_ratio,
                ratio_tolerance=ratio_tolerance,
            )
    except (urllib.error.URLError, TimeoutError, ValueError, OSError):
        return False


def _load_cache(cache_path: Path | None) -> dict[str, list[str]]:
    if not cache_path or not cache_path.is_file():
        return {}
    try:
        data = json.loads(cache_path.read_text(encoding="utf-8"))
        if isinstance(data, dict):
            return {str(k): [str(x) for x in v] for k, v in data.items() if isinstance(v, list)}
    except (ValueError, OSError):
        pass
    return {}


def _save_cache(cache_path: Path | None, cache_data: dict[str, list[str]]) -> None:
    if not cache_path:
        return
    try:
        cache_path.parent.mkdir(parents=True, exist_ok=True)
        cache_path.write_text(json.dumps(cache_data, indent=2, sort_keys=True), encoding="utf-8")
    except OSError:
        pass


def resolve_online_screenshots(
    pkg_name: str,
    raw_html: str,
    fallback_url: str,
    min_width: int = 1280,
    target_ratio: float | None = 19.0 / 6.0,
    ratio_tolerance: float = 0.15,
    max_results: int = 3,
    cache_path: Path | None = None,
    app_screenshot: str = "",
) -> tuple[list[str], bool]:
    pkg_key = pkg_name.strip().lower()
    cache = _load_cache(cache_path)
    ratio_label = f"{round(target_ratio, 4)}" if target_ratio else "any"
    cache_key = f"{pkg_key}|w>={min_width}|r={ratio_label}|t={ratio_tolerance}"
    if cache_key in cache and cache[cache_key]:
        return cache[cache_key][:max_results], True

    upstream_urls = _extract_upstream_urls(pkg_name, raw_html)
    candidates: list[str] = []
    if app_screenshot and app_screenshot.strip():
        candidates.append(app_screenshot.strip())
    for c in _collect_github_candidates(pkg_name, upstream_urls):
        if c not in candidates:
            candidates.append(c)

    ranked = sorted(
        candidates,
        key=lambda u: _score_candidate(u, pkg_name, upstream_urls),
        reverse=True,
    )

    verified: list[str] = []
    checked = 0
    for cand_url in ranked:
        if cand_url != app_screenshot.strip() and _score_candidate(cand_url, pkg_name, upstream_urls) < 15:
            continue
        checked += 1
        if checked > 15:
            break
        if _verify_image_url(
            cand_url,
            min_width=min_width,
            target_ratio=target_ratio,
            ratio_tolerance=ratio_tolerance,
        ):
            verified.append(cand_url)
            if len(verified) >= max_results:
                break

    if not verified:
        fallback_cands: list[str] = []
        for fn in (_collect_bing_candidates, _collect_archive_candidates, _collect_google_candidates):
            for c in fn(pkg_name, upstream_urls):
                if c not in fallback_cands:
                    fallback_cands.append(c)
        ranked_fb = sorted(
            fallback_cands,
            key=lambda u: _score_candidate(u, pkg_name, upstream_urls),
            reverse=True,
        )
        fb_checked = 0
        for cand_url in ranked_fb:
            if _score_candidate(cand_url, pkg_name, upstream_urls) < 0:
                continue
            fb_checked += 1
            if fb_checked > 15:
                break
            if _verify_image_url(
                cand_url,
                min_width=min_width,
                target_ratio=target_ratio,
                ratio_tolerance=ratio_tolerance,
            ):
                verified.append(cand_url)
                if len(verified) >= max_results:
                    break

    if verified:
        cache[cache_key] = verified
        _save_cache(cache_path, cache)
        return verified, True

    return [fallback_url], False


def build_screenshots_markdown(pkg_name: str, urls: list[str]) -> str:
    label = pkg_name.strip() or "Package"
    if len(urls) == 1:
        return f"![{label} screenshot]({urls[0]})"
    return "\n\n".join(f"![{label} screenshot {i}]({u})" for i, u in enumerate(urls, start=1))


def _replace_markdown_targets(content: str, markdown_block: str, found_online: bool) -> str:
    if found_online and _FALLBACK_LINK_RE.search(content):
        return _FALLBACK_LINK_RE.sub(lambda _: markdown_block, content)
    return content


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Resolve contextual package screenshots online and update README."
    )
    parser.add_argument("--pkg", required=True, help="Package name")
    parser.add_argument("--target", help="Target README file path to update in place")
    parser.add_argument(
        "--fallback",
        default="/assets/image/readme.webp",
        help="Fallback image URL/path if no verified online screenshot is found",
    )
    parser.add_argument(
        "--min-width",
        type=int,
        default=1280,
        help="Minimum image width in pixels (default: 1280)",
    )
    parser.add_argument(
        "--ratio",
        default="19/6",
        help="Target aspect ratio as W/H, W:H, or float (default: 19/6; use \"any\" to disable)",
    )
    parser.add_argument(
        "--ratio-tolerance",
        type=float,
        default=0.15,
        help="Allowed relative deviation from target aspect ratio (default: 0.15 = 15%%)",
    )
    parser.add_argument(
        "--screenshot",
        "--app-screenshot",
        dest="app_screenshot",
        default="",
        help="Optional application screenshot URL to prioritize",
    )
    parser.add_argument("--max", type=int, default=3, help="Maximum screenshots to include")
    parser.add_argument("--cache", help="Optional JSON cache file path")
    return parser


def main() -> int:
    args = _build_parser().parse_args()
    raw_html = sys.stdin.read() if not sys.stdin.isatty() else ""
    cache_p = Path(args.cache) if args.cache else None

    ratio_str = (args.ratio or "").strip().lower()
    target_ratio = None if ratio_str in ("", "any", "none") else _parse_ratio(args.ratio)

    urls, found_online = resolve_online_screenshots(
        pkg_name=args.pkg,
        raw_html=raw_html,
        fallback_url=args.fallback,
        min_width=max(1, args.min_width),
        target_ratio=target_ratio,
        ratio_tolerance=max(0.0, args.ratio_tolerance),
        max_results=max(1, args.max),
        cache_path=cache_p,
        app_screenshot=args.app_screenshot,
    )
    markdown_block = build_screenshots_markdown(args.pkg, urls)

    if args.target:
        target_p = Path(args.target)
        if not target_p.is_file():
            print(f"[ERROR] Target file not found: {target_p}", file=sys.stderr)
            return 1
        content = target_p.read_text(encoding="utf-8")
        updated = _replace_markdown_targets(content, markdown_block, found_online=found_online)
        target_p.write_text(updated, encoding="utf-8")
    else:
        print(markdown_block)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
