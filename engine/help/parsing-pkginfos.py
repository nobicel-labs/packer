#!/usr/bin/env python3
"""
Parse Arch Linux package HTML from stdin for #pkginfo fields and metadata.
Al Muhdil Karim <null@yuros.org>
Available CLI parameters & usage examples:
  # Retained parameters:
  #   --desc          : Package meta description or #pkginfo Description row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --desc
  #   --link          : First URL/token from #pkginfo Upstream URL row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --link
  #   --tags          : Provides row, falling back to Repository row; maps Extra -> auxile
  #                     and Core -> corest.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --tags
  #
  # Additional #pkginfo parameters:
  #   --arch          : Architecture row (e.g., x86_64).
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --arch
  #   --repo          : Repository row (e.g., Extra).
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --repo
  #   --licenses      : License(s) row (e.g., GPL-2.0-or-later).
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --licenses
  #   --groups        : Groups row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --groups
  #   --provides      : Raw Provides row without fallback or alias mapping.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --provides
  #   --replaces      : Replaces row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --replaces
  #   --conflicts     : Conflicts row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --conflicts
  #   --pkg-size      : Package Size row (e.g., 18.0 MB).
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --pkg-size
  #   --inst-size     : Installed Size row (e.g., 53.0 MB).
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --inst-size
  #   --dl-size       : Download Size row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --dl-size
  #   --maintainers   : Maintainers row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --maintainers
  #   --packager      : Last Packager row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --packager
  #   --build-date    : Build Date row (e.g., 2026-06-04 21:57 UTC).
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --build-date
  #   --signed-by     : Signed By row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --signed-by
  #   --sig-date      : Signature Date row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --sig-date
  #   --last-updated  : Last Updated row.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --last-updated
  #   --field NAME    : Custom/arbitrary #pkginfo row label (case-insensitive).
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --field "packager"
  #   --dump-json     : All parsed #pkginfo rows and meta_description as JSON.
  #                     Example: echo "$HTML" | python3 parsing-pkginfos_2.py --dump-json
"""

from __future__ import annotations

import argparse
import html
import json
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


def _map_repo_alias(raw_val: str) -> str:
    """Map Extra -> auxile and Core -> corest when present."""
    cleaned = raw_val.strip()
    lowered = cleaned.lower()
    if lowered == "extra":
        return "auxile"
    if lowered == "core":
        return "corest"
    return cleaned


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Parse Arch Linux package HTML.")
    group = parser.add_mutually_exclusive_group(required=True)

    # Retained parameters
    group.add_argument("--desc", action="store_true", help="Extract package description")
    group.add_argument("--link", action="store_true", help="Extract upstream URL")
    group.add_argument("--tags", action="store_true", help="Extract provides or mapped repository tags")

    # Additional #pkginfo parameters
    group.add_argument("--arch", action="store_true", help="Extract Architecture")
    group.add_argument("--repo", action="store_true", help="Extract Repository")
    group.add_argument("--licenses", action="store_true", help="Extract License(s)")
    group.add_argument("--groups", action="store_true", help="Extract Groups")
    group.add_argument("--provides", action="store_true", help="Extract raw Provides")
    group.add_argument("--replaces", action="store_true", help="Extract Replaces")
    group.add_argument("--conflicts", action="store_true", help="Extract Conflicts")
    group.add_argument("--pkg-size", action="store_true", help="Extract Package Size")
    group.add_argument("--inst-size", action="store_true", help="Extract Installed Size")
    group.add_argument("--dl-size", action="store_true", help="Extract Download Size")
    group.add_argument("--maintainers", action="store_true", help="Extract Maintainers")
    group.add_argument("--packager", action="store_true", help="Extract Last Packager")
    group.add_argument("--build-date", action="store_true", help="Extract Build Date")
    group.add_argument("--signed-by", action="store_true", help="Extract Signed By")
    group.add_argument("--sig-date", action="store_true", help="Extract Signature Date")
    group.add_argument("--last-updated", action="store_true", help="Extract Last Updated")
    group.add_argument("--field", metavar="NAME", help="Extract arbitrary #pkginfo row by label")
    group.add_argument("--dump-json", action="store_true", help="Dump all parsed fields as JSON")

    return parser


def main() -> int:
    parser = _build_parser()
    args = parser.parse_args()

    raw_html = sys.stdin.read()
    if not raw_html.strip():
        return 0

    pkg_parser = PkgInfoParser()
    pkg_parser.feed(raw_html)
    pkg_parser.close()

    # 1. --desc (retained)
    if args.desc:
        value = pkg_parser.meta_desc or pkg_parser.rows.get("description", "")
        if value:
            print(value)
        return 0

    # 2. --link (retained)
    if args.link:
        value = pkg_parser.rows.get("upstream url", "")
        if value:
            print(value.split()[0])
        return 0

    # 3. --tags (retained: provides fallback to repository + Extra/Core mapping)
    if args.tags:
        value = pkg_parser.rows.get("provides", "").strip()
        if not value:
            repo_val = pkg_parser.rows.get("repository", "").strip()
            repo_lower = repo_val.lower()
            if repo_lower == "extra":
                value = "auxile"
            elif repo_lower == "core":
                value = "corest"
            else:
                value = repo_val
        else:
            val_lower = value.lower()
            if val_lower == "extra":
                value = "auxile"
            elif val_lower == "core":
                value = "corest"

        if value:
            print(value)
        return 0


    # 4. All other #pkginfo fields
    if args.dump_json:
        payload = dict(pkg_parser.rows)
        if pkg_parser.meta_desc and "meta_description" not in payload:
            payload["meta_description"] = pkg_parser.meta_desc
        print(json.dumps(payload, ensure_ascii=False))
        return 0

    field_map: dict[bool, str] = {
        args.arch: "architecture",
        args.repo: "repository",
        args.licenses: "license(s)",
        args.groups: "groups",
        args.provides: "provides",
        args.replaces: "replaces",
        args.conflicts: "conflicts",
        args.pkg_size: "package size",
        args.inst_size: "installed size",
        args.dl_size: "download size",
        args.maintainers: "maintainers",
        args.packager: "last packager",
        args.build_date: "build date",
        args.signed_by: "signed by",
        args.sig_date: "signature date",
        args.last_updated: "last updated",
    }

    row_key = field_map.get(True)
    if row_key:
        value = pkg_parser.rows.get(row_key, "")
        if value:
            print(value)
        return 0

    if args.field:
        lookup_key = args.field.rstrip(":").strip().lower()
        value = pkg_parser.rows.get(lookup_key, "")
        if value:
            print(value)
        return 0

    return 0


if __name__ == "__main__":
    raise SystemExit(main())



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
        value = pkg_parser.rows.get("provides", "").strip()
        if not value:
            repo_val = pkg_parser.rows.get("repository", "").strip()
            repo_lower = repo_val.lower()
            if repo_lower == "extra":
                value = "auxile"
            elif repo_lower == "core":
                value = "corest"
            else:
                value = repo_val
        else:
            val_lower = value.lower()
            if val_lower == "extra":
                value = "auxile"
            elif val_lower == "core":
                value = "corest"

        if value:
            print(value)
        return 0

    return 0


if __name__ == "__main__":
    raise SystemExit(main())