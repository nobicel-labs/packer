#!/usr/bin/env python3
"""Parse Arch Linux package HTML from stdin for description, upstream link, and provides."""

from __future__ import annotations

import argparse
import html
import re
import sys
from html.parser import HTMLParser


class PkgInfoParser(HTMLParser):
    """Extract meta description and #pkginfo table rows."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.meta_desc: str = ""
        self.rows: dict[str, str] = {}

        self._in_pkginfo: bool = False
        self._table_depth: int = 0
        self._in_tr: bool = False
        self._cell_tag: str | None = None
        self._cell_buf: list[str] = []
        self._cur_th: str = ""
        self._cur_td: str = ""

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        attr_map = {k.lower(): (v or "") for k, v in attrs}
        t = tag.lower()

        if t == "meta" and not self.meta_desc:
            if attr_map.get("name", "").strip().lower() == "description":
                self.meta_desc = self._clean(attr_map.get("content", ""))

        if t == "table":
            if not self._in_pkginfo and attr_map.get("id", "") == "pkginfo":
                self._in_pkginfo = True
                self._table_depth = 1
                return
            if self._in_pkginfo:
                self._table_depth += 1

        if not self._in_pkginfo:
            return

        if t == "tr" and self._table_depth == 1:
            self._in_tr = True
            self._cur_th = ""
            self._cur_td = ""
            return

        if self._in_tr and t in ("th", "td"):
            self._cell_tag = t
            self._cell_buf = []

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()

        if self._in_pkginfo and self._in_tr and t == self._cell_tag:
            text = self._clean("".join(self._cell_buf))
            if t == "th" and not self._cur_th:
                self._cur_th = text.rstrip(":").strip().lower()
            elif t == "td" and not self._cur_td:
                self._cur_td = text
            self._cell_tag = None
            self._cell_buf = []
            return

        if self._in_tr and t == "tr":
            if self._cur_th and self._cur_td and self._cur_th not in self.rows:
                self.rows[self._cur_th] = self._cur_td
            self._in_tr = False
            self._cell_tag = None
            return

        if self._in_pkginfo and t == "table":
            self._table_depth -= 1
            if self._table_depth <= 0:
                self._in_pkginfo = False
                self._table_depth = 0

    def handle_data(self, data: str) -> None:
        if self._in_pkginfo and self._in_tr and self._cell_tag is not None:
            self._cell_buf.append(data)

    @staticmethod
    def _clean(raw: str) -> str:
        unescaped = html.unescape(raw)
        return re.sub(r"\s+", " ", unescaped).strip()


def main() -> int:
    parser = argparse.ArgumentParser(description="Parse Arch Linux package HTML.")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--desc", action="store_true", help="Extract package description")
    group.add_argument("--link", action="store_true", help="Extract upstream URL")
    group.add_argument("--tags", action="store_true", help="Extract provides list")
    args = parser.parse_args()

    raw_html = sys.stdin.read()
    if not raw_html.strip():
        return 0

    pkg_parser = PkgInfoParser()
    pkg_parser.feed(raw_html)
    pkg_parser.close()

    if args.desc:
        value = pkg_parser.meta_desc or pkg_parser.rows.get("description", "")
        if value:
            print(value)
        return 0

    if args.link:
        value = pkg_parser.rows.get("upstream url", "")
        if value:
            print(value.split()[0])
        return 0

    if args.tags:
        value = pkg_parser.rows.get("provides", "")
        if value:
            print(value)
        return 0

    return 0


if __name__ == "__main__":
    raise SystemExit(main())