#!/usr/bin/env python3
# Al Muhdil Karim <null@yuros.org>
# Parse Arch Linux package page dependencies and build Markdown table

import argparse
import html
import re
import sys

_VOID_TAGS = {
    "area", "base", "br", "col", "embed", "hr", "img",
    "input", "link", "meta", "param", "source", "track", "wbr",
}


_SECTION_ALIASES = {
    "dependencies": "dependencies",
    "depends": "dependencies",
    "runtime dependencies": "dependencies",
    "main": "dependencies",
    "make dependencies": "make dependencies",
    "makedepends": "make dependencies",
    "make": "make dependencies",
    "optional dependencies": "optional dependencies",
    "optdepends": "optional dependencies",
    "optional": "optional dependencies",
    "check dependencies": "check dependencies",
    "checkdepends": "check dependencies",
    "check": "check dependencies",
}


def _clean_pkg_name(raw_text: str) -> str:
    text = re.sub(r"\s+", " ", html.unescape(raw_text)).strip()
    if not text or text.startswith("("):
        return ""
    if ":" in text and not text.startswith("http"):
        text = text.split(":", 1)[0].strip()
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

    return raw_html[pos : pos + 200000]


def _extract_li_entries(chunk_html: str) -> list[tuple[str, str]]:
    entries: list[tuple[str, str]] = []
    seen: set[str] = set()

    for li_inner in re.findall(r"(?is)<li\b[^>]*>(.*?)</li>", chunk_html):
        li_plain = re.sub(r"(?is)<[^>]+>", " ", html.unescape(li_inner))
        li_plain_lower = re.sub(r"\s+", " ", li_plain).strip().lower()

        anchors = re.findall(r"(?is)<a\b[^>]*>(.*?)</a>", li_inner)
        if anchors:
            for a_inner in anchors:
                plain = re.sub(r"(?is)<[^>]+>", " ", a_inner)
                name = _clean_pkg_name(plain)
                if name and not name.startswith("#") and name not in seen:
                    seen.add(name)
                    entries.append((name, li_plain_lower))
        else:
            name = _clean_pkg_name(li_plain)
            if name and name not in seen:
                seen.add(name)
                entries.append((name, li_plain_lower))

    return entries


def _classify_inline_tag(li_text_lower: str) -> str | None:
    if re.search(r"\(\s*make(?:\s+dependencies)?\s*\)", li_text_lower):
        return "make dependencies"
    if re.search(r"\(\s*opt(?:ional)?(?:\s+dependencies)?\s*\)", li_text_lower):
        return "optional dependencies"
    if re.search(r"\(\s*check(?:\s+dependencies)?\s*\)", li_text_lower):
        return "check dependencies"
    return None


def _append_unique(target: list[str], name: str) -> None:
    if name and name not in target:
        target.append(name)


def parse_pkgdeps_sections(raw_html: str) -> dict[str, list[str]]:
    result: dict[str, list[str]] = {
        "dependencies": [],
        "make dependencies": [],
        "optional dependencies": [],
        "check dependencies": [],
    }

    block_html = _slice_block_by_id(raw_html, "pkgdepslist")
    if not block_html:
        return result

    marker_re = re.compile(
        r"(?is)(<(?:h[1-6]|dt|summary|p|div|span|strong|b|li)\b[^>]*>.*?</(?:h[1-6]|dt|summary|p|div|span|strong|b|li)>)",
        re.IGNORECASE,
    )

    parts = marker_re.split(block_html)
    current_key: str | None = None
    buffers: dict[str, list[str]] = {k: [] for k in result}
    found_any_header = False

    for part in parts:
        stripped = part.strip()
        if not stripped:
            continue

        plain_text = re.sub(r"(?is)<[^>]+>", " ", html.unescape(stripped))
        norm_text = re.sub(r"\s+", " ", plain_text).strip().lower()
        norm_no_count = re.sub(r"\s*\([^)]*\)\s*$", "", norm_text).rstrip(":").strip()

        is_header_tag = bool(
            re.match(r"^<(?:h[1-6]|dt|summary)\b", stripped, re.IGNORECASE)
            or (
                re.match(r"^<(?:p|div|span|strong|b|li)\b", stripped, re.IGNORECASE)
                and "<a " not in stripped.lower()
                and "=" not in norm_text
                and len(norm_no_count) <= 45
            )
        )

        if is_header_tag and norm_no_count in _SECTION_ALIASES:
            current_key = _SECTION_ALIASES[norm_no_count]
            found_any_header = True
            continue

        if current_key is not None:
            buffers[current_key].append(part)

    if not found_any_header:
        for name, li_lower in _extract_li_entries(block_html):
            inline_cat = _classify_inline_tag(li_lower)
            if inline_cat:
                _append_unique(result[inline_cat], name)
            else:
                _append_unique(result["dependencies"], name)
        return result

    for key, chunks in buffers.items():
        if not chunks:
            continue
        for name, li_lower in _extract_li_entries("".join(chunks)):
            inline_cat = _classify_inline_tag(li_lower)
            if inline_cat and key == "dependencies":
                _append_unique(result[inline_cat], name)
            else:
                _append_unique(result[key], name)

    return result


def parse_pkgreqs(raw_html: str) -> list[str]:
    block_html = _slice_block_by_id(raw_html, "pkgreqslist")
    if not block_html:
        return []
    return [name for name, _ in _extract_li_entries(block_html)]


def build_markdown_table(raw_html: str) -> str:
    sections = parse_pkgdeps_sections(raw_html)
    deps = sections["dependencies"] or ["None"]
    make = sections["make dependencies"] or ["None"]
    opts = sections["optional dependencies"] or ["None"]
    check = sections["check dependencies"] or ["None"]
    reqs = parse_pkgreqs(raw_html) or ["None"]

    columns = [deps, make, opts, check, reqs]
    headers = [
        "Main",
        "Make",
        "Optional",
        "Check",
        "Required",
    ]

    widths = [
        max(len(headers[i]), max(len(item) for item in columns[i]))
        for i in range(5)
    ]

    header_row = "| " + " | ".join(f"{headers[i]:<{widths[i]}}" for i in range(5)) + " |"
    sep_row = "|" + "|".join("-" * (widths[i] + 2) for i in range(5)) + "|"

    max_rows = max(len(col) for col in columns)
    body_rows: list[str] = []
    for r_idx in range(max_rows):
        cells = []
        for c_idx in range(5):
            val = columns[c_idx][r_idx] if r_idx < len(columns[c_idx]) else ""
            cells.append(f"{val:<{widths[c_idx]}}")
        body_rows.append("| " + " | ".join(cells) + " |")

    return "\n".join([header_row, sep_row, *body_rows])


def _replace_deps_placeholder(readme_text: str, table_md: str) -> tuple[str, bool]:
    if "[DEPS_TABLE]" in readme_text:
        return readme_text.replace("[DEPS_TABLE]", table_md), True

    block_pattern = re.compile(
        r"(?ms)^\|[^\n]*(?:Dependencies|Main)[^\n]*\|[ \t]*\r?\n\|[-| :\t]+\|[ \t]*\r?\n\|[^\n]*\[DEPS_DATA\][^\n]*\|"
    )
    if block_pattern.search(readme_text):
        return block_pattern.sub(lambda _: table_md, readme_text, count=1), True

    row_pattern = re.compile(r"(?m)^\|[^\n]*\[DEPS_DATA\][^\n]*\|")
    if row_pattern.search(readme_text):
        return row_pattern.sub(lambda _: table_md, readme_text, count=1), True

    return readme_text, False


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Build Arch Linux dependency Markdown table from HTML stdin."
    )
    parser.add_argument(
        "--target",
        help="Optional README file path to replace dependency table/placeholder directly",
    )
    return parser


def main() -> int:
    parser = _build_parser()
    args = parser.parse_args()
    raw_html = sys.stdin.read()
    table_md = build_markdown_table(raw_html)

    if args.target:
        with open(args.target, "r", encoding="utf-8") as fh:
            readme_text = fh.read()
        updated_text, replaced = _replace_deps_placeholder(readme_text, table_md)
        if not replaced:
            print(f"[WARN] Placeholder not found in {args.target}", file=sys.stderr)
        with open(args.target, "w", encoding="utf-8") as fh:
            fh.write(updated_text)
    else:
        print(table_md)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
