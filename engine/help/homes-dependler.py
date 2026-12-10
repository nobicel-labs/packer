#!/usr/bin/env python3
# Al Muhdil Karim <null@yuros.org>
# Parse Arch Linux package dependencies and reverse dependencies from HTML

import argparse
import html
from html.parser import HTMLParser
import re
import sys


class _ArchDepsParser(HTMLParser):
    def __init__(self, target_block_id: str, target_label: str) -> None:
        super().__init__(convert_charrefs=True)
        self.target_block_id = target_block_id.lower()
        self.target_label = target_label.lower()

        self._tag_stack: list[tuple[str, str]] = []
        self._block_depth: int = 0
        self._in_target_block: bool = False

        self._heading_tags = {"h1", "h2", "h3", "h4", "h5", "h6", "dt", "summary"}
        self._in_heading: bool = False
        self._heading_buf: list[str] = []

        self._active_section: bool = False
        self._in_anchor: bool = False
        self._anchor_buf: list[str] = []

        self._in_li: bool = False
        self._li_buf: list[str] = []

        self.items: list[str] = []
        self._seen: set[str] = set()

    def _add_item(self, raw_name: str) -> None:
        cleaned = re.sub(r"\s+", " ", raw_name).strip()
        if not cleaned or cleaned.startswith("("):
            return
        # Buang catatan versi di belakang nama jika ikut terbaca, misal "glibc >= 2.38" -> "glibc"
        pkg_token = re.split(r"\s*(?:>=|<=|!=|=|>|<)\s*", cleaned, maxsplit=1)[0].strip()
        if not pkg_token:
            return
        if pkg_token not in self._seen:
            self._seen.add(pkg_token)
            self.items.append(pkg_token)

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        attr_map = {k.lower(): (v or "") for k, v in attrs}
        elem_id = attr_map.get("id", "").lower()

        if not self._in_target_block and elem_id == self.target_block_id:
            self._in_target_block = True
            self._block_depth = 1
            self._tag_stack.append((t, elem_id))
            return

        if self._in_target_block:
            self._block_depth += 1
            self._tag_stack.append((t, elem_id))

            if t in self._heading_tags:
                self._in_heading = True
                self._heading_buf = []
                return

            if self._active_section:
                if t == "a":
                    self._in_anchor = True
                    self._anchor_buf = []
                elif t == "li":
                    self._in_li = True
                    self._li_buf = []

    def handle_data(self, data: str) -> None:
        if not self._in_target_block:
            return
        if self._in_heading:
            self._heading_buf.append(data)
        if self._active_section and self._in_anchor:
            self._anchor_buf.append(data)
        if self._active_section and self._in_li:
            self._li_buf.append(data)

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if not self._in_target_block:
            return

        if self._in_heading and t in self._heading_tags:
            heading_text = re.sub(r"\s+", " ", "".join(self._heading_buf)).strip().lower()
            # Hilangkan angka jumlah di akhir judul seperti "Dependencies (12)"
            heading_norm = re.sub(r"\s*\([^)]*\)\s*$", "", heading_text).rstrip(":").strip()
            if heading_norm == self.target_label or heading_norm.startswith(self.target_label):
                self._active_section = True
            elif self._active_section:
                self._active_section = False
            self._in_heading = False
            self._heading_buf = []

        if self._active_section:
            if t == "a" and self._in_anchor:
                self._add_item("".join(self._anchor_buf))
                self._in_anchor = False
                self._anchor_buf = []
            elif t == "li" and self._in_li:
                if not self.items:
                    li_text = re.sub(r"\s+", " ", "".join(self._li_buf)).strip()
                    first_word = li_text.split()[0] if li_text.split() else ""
                    self._add_item(first_word)
                self._in_li = False
                self._li_buf = []

        if self._tag_stack:
            self._tag_stack.pop()
        self._block_depth -= 1
        if self._block_depth <= 0:
            self._in_target_block = False
            self._active_section = False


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
    unescaped_html = html.unescape(raw_html)
    parser = _ArchDepsParser(block_id, label_key)
    parser.feed(unescaped_html)
    parser.close()
    return parser.items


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