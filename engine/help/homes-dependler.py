#!/usr/bin/env python3
# Al Muhdil Karim <null@yuros.org>
# Parse Arch Linux package dependencies and reverse dependencies from HTML

import argparse
import html
import re
import sys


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


def extract_section_items(raw_html: str, block_id: str, label_key: str) -> list[str]:
    if not raw_html.strip():
        return []

    id_pat = re.compile(rf"""id=["']{re.escape(block_id)}["']""", re.IGNORECASE)
    match = id_pat.search(raw_html)
    if not match:
        return []

    start_pos = raw_html.rfind("<", 0, match.start())
    if start_pos == -1:
        start_pos = match.start()
    slice_html = raw_html[start_pos : start_pos + 120000]

    sections = re.split(
        r"(?is)(<(?:h[2-4]|dt|summary)\b[^>]*>.*?</(?:h[2-4]|dt|summary)>)",
        slice_html,
    )

    target_chunk = ""
    matched_heading = False
    for part in sections:
        clean_part = re.sub(r"(?is)<[^>]+>", " ", part)
        clean_part = re.sub(r"\s+", " ", html.unescape(clean_part)).strip().lower()

        if re.match(r"^(?:h[2-4]|dt|summary)\b", part.strip().lstrip("<"), re.IGNORECASE):
            if clean_part.startswith(label_key):
                matched_heading = True
                target_chunk = ""
                continue
            if matched_heading:
                break

        if matched_heading:
            target_chunk += part

    if not matched_heading:
        plain_slice = re.sub(r"(?is)<[^>]+>", " ", html.unescape(slice_html))
        if re.search(re.escape(label_key), plain_slice, re.IGNORECASE):
            target_chunk = slice_html[match.start() - start_pos :]

    items: list[str] = []
    seen: set[str] = set()

    for link_text in re.findall(r"(?is)<a\b[^>]*>(.*?)</a>", target_chunk):
        name = re.sub(r"(?is)<[^>]+>", "", link_text)
        name = re.sub(r"\s+", " ", html.unescape(name)).strip()
        if not name or name.startswith("("):
            continue
        if name not in seen:
            seen.add(name)
            items.append(name)

    if not items and target_chunk:
        for li_text in re.findall(r"(?is)<li\b[^>]*>(.*?)</li>", target_chunk):
            clean_li = re.sub(r"(?is)<[^>]+>", " ", li_text)
            clean_li = re.sub(r"\s+", " ", html.unescape(clean_li)).strip()
            token = clean_li.split()[0] if clean_li.split() else ""
            if token and not token.startswith("(") and token not in seen:
                seen.add(token)
                items.append(token)

    return items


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