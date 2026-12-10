#!/usr/bin/env python3
# Al Muhdil Karim <null@yuros.org>
# Parse Arch Linux package dependencies and reverse dependencies from HTML

import argparse
import html
import re
import sys

_VOID_TAGS = {
    "area", "base", "br", "col", "embed", "hr", "img",
    "input", "link", "meta", "param", "source", "track", "wbr",
}

_LABEL_ALIASES = {
    "dependencies": {"dependencies", "depends", "runtime dependencies"},
    "make dependencies": {"make dependencies", "makedepends"},
    "optional dependencies": {"optional dependencies", "optdepends"},
    "check dependencies": {"check dependencies", "checkdepends"},
    "required by": {"required by", "required by (package groups)", "required by (packages)"},
}


def _clean_pkg_name(raw_text: str) -> str:
    text = re.sub(r"\s+", " ", html.unescape(raw_text)).strip()
    if not text or text.startswith("("):
        return ""
    # Buang deskripsi opsional setelah titik dua, misal "python-pillow: image processing" -> "python-pillow"
    if ":" in text and not text.startswith("http"):
        text = text.split(":", 1)[0].strip()
    # Buang constraint versi, misal "glibc>=2.38" atau "glibc >= 2.38" -> "glibc"
    text = re.split(r"\s*(?:>=|<=|!=|=|>|<)\s*", text, maxsplit=1)[0].strip()
    return text


def _slice_block_by_id(raw_html: str, block_id: str) -> str:
    pat = re.compile(
        rf"""<([a-zA-Z0-9:-]+)\b[^>]*\bid=["']{re.escape(block_id)}["'][^>]*>""",
        re.IGNORECASE,
    )
    match = pat.search(raw_html)
    if not match:
        return ""

    tag_name = match.group(1).lower()
    pos = match.end()
    depth = 1
    token_re = re.compile(r"</?([a-zA-Z0-9:-]+)\b[^>]*>", re.IGNORECASE)

    for tok in token_re.finditer(raw_html, pos):
        t_name = tok.group(1).lower()
        full_tok = tok.group(0)
        if t_name in _VOID_TAGS or full_tok.endswith("/>"):
            continue
        if full_tok.startswith("</"):
            if t_name == tag_name:
                depth -= 1
                if depth <= 0:
                    return raw_html[pos : tok.start()]
        else:
            if t_name == tag_name:
                depth += 1

    return raw_html[pos : pos + 150000]


def _extract_links_from_html(chunk_html: str) -> list[str]:
    items: list[str] = []
    seen: set[str] = set()

    for inner in re.findall(r"(?is)<a\b[^>]*>(.*?)</a>", chunk_html):
        plain = re.sub(r"(?is)<[^>]+>", " ", inner)
        name = _clean_pkg_name(plain)
        # Abaikan link navigasi/anchor internal atau eksternal non-paket
        if not name or name.startswith("#") or name.lower() in {"pgp", "sig", "source", "arch linux"}:
            continue
        if name not in seen:
            seen.add(name)
            items.append(name)

    if items:
        return items

    for li_inner in re.findall(r"(?is)<li\b[^>]*>(.*?)</li>", chunk_html):
        plain = re.sub(r"(?is)<[^>]+>", " ", li_inner)
        first_tok = plain.split()[0] if plain.split() else ""
        name = _clean_pkg_name(first_tok)
        if name and name not in seen:
            seen.add(name)
            items.append(name)

    return items


def extract_section_items(raw_html: str, block_id: str, label_key: str) -> list[str]:
    if not raw_html.strip():
        return []

    block_html = _slice_block_by_id(raw_html, block_id)
    if not block_html:
        return []

    aliases = _LABEL_ALIASES.get(label_key, {label_key})

    # Potong berdasarkan heading/label section di dalam blok
    marker_re = re.compile(
        r"(?is)(<(?:h[1-6]|dt|summary|p|div|span|strong|b)\b[^>]*>.*?</(?:h[1-6]|dt|summary|p|div|span|strong|b)>)",
        re.IGNORECASE,
    )

    parts = marker_re.split(block_html)
    active = False
    collected: list[str] = []

    for part in parts:
        stripped = part.strip()
        if not stripped:
            continue

        plain_text = re.sub(r"(?is)<[^>]+>", " ", html.unescape(stripped))
        norm_text = re.sub(r"\s+", " ", plain_text).strip().lower()
        norm_no_count = re.sub(r"\s*\([^)]*\)\s*$", "", norm_text).rstrip(":").strip()

        is_heading_like = bool(
            re.match(r"^<(?:h[1-6]|dt|summary)\b", stripped, re.IGNORECASE)
            or (
                re.match(r"^<(?:p|div|span|strong|b)\b", stripped, re.IGNORECASE)
                and "<a " not in stripped.lower()
                and "<ul" not in stripped.lower()
                and "<li" not in stripped.lower()
                and len(norm_no_count) <= 45
            )
        )

        if is_heading_like and norm_no_count:
            if norm_no_count in aliases or any(norm_no_count.startswith(a + " ") for a in aliases):
                active = True
                collected = []
                continue
            if active and any(
                norm_no_count.startswith(prefix)
                for prefix in (
                    "dependencies",
                    "make dependencies",
                    "optional dependencies",
                    "check dependencies",
                    "required by",
                    "sources",
                    "package contents",
                )
            ):
                break

        if active:
            collected.append(part)

    # Jika tidak ada pemecah section (misal blok #pkgreqs hanya berisi satu daftar Required By)
    if not collected and block_id == "pkgreqs":
        collected = [block_html]

    return _extract_links_from_html("".join(collected))


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Extract Arch Linux package dependency sections from HTML stdin."
    )
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--deps", action="store_true", help="Extract Dependencies")
    group.add_argument("--make", action="store_true", help="Extract Make Dependencies")
    group.add_argument("--opts", action="store_true", help="Extract Optional Dependencies")
    group.add_argument("--check", action="store_true", help="Extract Check Dependencies")
    group.add_argument("--reqs", action="store_true", help="Extract Required By")
    return parser


def main() -> int:
    parser = _build_parser()
    args = parser.parse_args()
    raw_html = sys.stdin.read()

    if args.deps:
        block_id, label_key = "pkgdepslist", "dependencies"
    elif args.make:
        block_id, label_key = "pkgdepslist", "make dependencies"
    elif args.opts:
        block_id, label_key = "pkgdepslist", "optional dependencies"
    elif args.check:
        block_id, label_key = "pkgdepslist", "check dependencies"
    else:
        block_id, label_key = "pkgreqs", "required by"

    items = extract_section_items(raw_html, block_id, label_key)
    print(", ".join(items))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())