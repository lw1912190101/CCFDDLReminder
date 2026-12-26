#!/usr/bin/env python3
"""Rebuild the T1/T2/T3 catalog using Python 3.9+ (standard library only).

Save the original HTML from RELEASE and run
python3 scripts/update_domestic_journals.py /path/to/ccf.html
Optionally pass --fetched-at YYYY-MM-DD to reproduce a snapshot.
"""
import argparse
import json
import re
from collections import Counter
from datetime import date
from html.parser import HTMLParser
from pathlib import Path


# Final publication, not the April 8 public consultation draft.
RELEASE = "https://www.ccf.org.cn/ccftjgjxskwml/2025-04-16/841096.shtml"
OUTPUT = Path(__file__).resolve().parents[1] / "windows/assets/domestic-journals.json"
COUNTS = {"T1": 19, "T2": 22, "T3": 27}


class JournalTables(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows = []
        self.cell = None

    def handle_starttag(self, tag, attrs):
        if tag == "tr":
            self.rows.append([])
        elif tag == "td":
            self.cell = []

    def handle_data(self, data):
        if self.cell is not None:
            self.cell.append(data)

    def handle_endtag(self, tag):
        if tag == "td" and self.cell is not None:
            self.rows[-1].append(" ".join("".join(self.cell).split()))
            self.cell = None


def build(html, fetched_at):
    if "<h1>CCF发布计算领域高质量科技期刊分级目录（2025）</h1>" not in html:
        raise ValueError(f"Expected the April 16, 2025 publication from {RELEASE}")
    tables = JournalTables()
    tables.feed(html)
    tables.close()
    journals = []
    counts = Counter()
    level = None
    for row in tables.rows:
        if not any(row):  # The source contains a blank spacer inside T2.
            continue
        ordinal, title, cn, language, publisher = row
        if ordinal == "顺号":
            level = title.removesuffix("类")
            if level not in COUNTS or row[2:] != ["CN号", "语种", "主办单位"]:
                raise ValueError(f"Unexpected table header {row!r}")
            continue

        # CCF omits the leading 1. Confirmed by Tsinghua and the national portal:
        # https://www.sciopen.com/journal/2096-0654?year=0
        # https://coaa.istic.ac.cn/openjournal/periodical/dsjwjyfx-e
        if cn == "0-1514/G2" and "Big Data Mining and Analytics" in title:
            cn = "10-1514/G2"
        if (not level or ordinal != str(counts[level] + 1) or not title or not publisher or
                language not in ("中文", "英文") or not re.fullmatch(r"[0-9]{2}-[0-9]{4}/[A-Z0-9]+", cn)):
            raise ValueError(f"Unexpected journal row {row!r}")

        counts[level] += 1
        title = re.sub(r"([）)])\s*(?=[A-Za-z])", r"\1 ", title)
        # This catalog gives the sponsoring organization (主办单位), no per-title
        # subject code, short name or journal URL. The CN suffix is not a CCF field.
        journals.append({
            "id": "CN-" + cn.replace("/", "-"),
            "abbr": "",
            "title": title,
            "category": "",
            "level": level,
            "publisher": publisher,
            "cn": cn,
            "language": language,
            "url": "",
            "source": RELEASE,
        })

    if counts != COUNTS or len({item["id"] for item in journals}) != len(journals):
        raise ValueError(f"Incomplete or duplicate journal data, found {counts}")
    return {"edition": "2025 版", "source": RELEASE, "fetched_at": fetched_at.isoformat(),
            "journals": journals}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path, help=RELEASE)
    parser.add_argument("--fetched-at", type=date.fromisoformat, default=date.today())
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    try:
        catalog = build(args.html.read_text(encoding="utf-8"), args.fetched_at)
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
    args.output.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Saved {len(catalog['journals'])} domestic journal entries to {args.output}")


if __name__ == "__main__":
    main()
