#!/usr/bin/env python3
"""Rebuild windows/assets/journals.json from CCF's 2026-04-09 corrected PDF.

Maintenance only. Requires Python 3.9+ and pdfplumber==0.11.9.
Run python3 scripts/update_journals.py /path/to/ccf.pdf using the attachment
from RELEASE below. Optionally pass --fetched-at YYYY-MM-DD for reproducibility.
The PDF snapshot, page layout and count checks are specific to the 7th edition.
Some CCF category HTML pages still show the previous edition.
"""
import argparse
import hashlib
import io
import json
import re
from collections import defaultdict
from datetime import date
from pathlib import Path

import pdfplumber


RELEASE = "https://www.ccf.org.cn/Academic_Evaluation/By_category/2026-03-31/870181.shtml"
PDF = ("https://www.ccf.org.cn/ccf/contentcore/resource/download?"
       "ID=112CF3BF7E1140ACEB271ADAED12A67ADFABB8FF099E40C2759502A85C8A281F")
SHA256 = "271b630b576bf8a4f802e767f5694caded93680e22b3a19bef7902591c45c1d3"
OUTPUT = Path(__file__).resolve().parents[1] / "windows/assets/journals.json"

# First journal page and row counts by tier, in source order. Conference pages
# follow each subject and are never imported. AI spans three additional pages.
SECTIONS = {
    "DS": (2, (6, 10, 12)),
    "NW": (10, (3, 6, 12)),
    "SC": (17, (3, 5, 9)),
    "SE": (24, (4, 12, 9)),
    "DB": (32, (4, 14, 16)),
    "CT": (38, (3, 13, 12)),
    "CG": (44, (4, 9, 15)),
    "AI": (51, (4, 21, 39)),
    "HI": (61, (2, 8, 5)),
    "MX": (67, (4, 15, 16)),
}

# Only links are corrected. Keep the CCF category, rank and publisher.
# In particular, PR points to a conference and JATS has a blank URL in the PDF.
DBLP_KEYS = {"High-Confidence Computing": "hcc", "Pattern Recognition": "pr",
             "Blockchain: Research and Applications": "bcra"}
PUBLISHERS = {
    "The Journal of the Acoustical Society of America": ("jasa", "https://pubs.aip.org/asa/jasa"),
    "Journal of Speech, Language, and Hearing Research":
        ("jslhr", "https://pubs.asha.org/jslhr/aboutjslhr"),
    "ACM Journal on Autonomous Transportation Systems": ("jats", "https://dl.acm.org/journal/jats"),
    "Cognition": ("cognition", "https://www.sciencedirect.com/journal/cognition"),
    "IET Intelligent Transport Systems": ("iet-its", "https://ietresearch.onlinelibrary.wiley.com/journal/17519578"),
    "ENGINEERING Information Technology & Electronic Engineering": ("eitee", "https://www.academax.com/EITEE/home"),
}


def link(title, address):
    if title in PUBLISHERS:
        return PUBLISHERS[title]
    key = DBLP_KEYS.get(title)
    if not key:
        # Preserve case-sensitive paths and link to the journal instead of one issue.
        match = re.fullmatch(r"https?://dblp\.(?:org|uni-trier\.de)/db/journals/"
                             r"([\w-]+)(?:/(?:index\.html|tsmc12\.html)?)?", address)
        if not match:
            raise ValueError(f"Review journal link for {title!r}: {address!r}")
        key = match.group(1)
    return key.lower(), f"https://dblp.org/db/journals/{key}/index.html"


def current(value):
    # Do not index former names as current abbreviations (e.g. Discover Computing).
    text = " ".join(value.partition("（原")[0].split())
    text = re.sub(r"(?<=[\u4e00-\u9fff]) (?=[\u4e00-\u9fff])", "", text)
    return text.replace("- ", "-").replace("/ ", "/").replace(" /", "/").replace(",and", ", and")


def extract(pdf):
    for category, (number, expected) in SECTIONS.items():
        for level, count in zip("ABC", expected):
            index = 0
            while index < count:
                page = pdf.pages[number - 1]
                table = page.extract_table({"text_x_tolerance": 1})
                if not table:
                    raise ValueError(f"Missing journal table on p. {number}")
                if index == 0:
                    if (table[0][:2] != ["序号", "期刊简称"] or
                            f"{level} 类" not in page.extract_text().split("序号")[0]):
                        raise ValueError(f"Expected {category} {level} journals on p. {number}")
                    table = table[1:]
                for ordinal, abbr, name, publisher, address in table:
                    index += 1
                    if ordinal != str(index) or index > count or not name or not publisher:
                        raise ValueError(f"Unexpected row {index} on p. {number}")
                    title = current(name)
                    key, url = link(title, "".join(address.split()))
                    yield {
                        "id": f"{category}-{key}",
                        "abbr": current(abbr.replace("\n", "")),
                        "title": title,
                        "category": category,
                        "level": level,
                        "publisher": current(publisher),
                        "url": url,
                        "source": f"{PDF}#page={number}",
                    }
                number += 1


def build(data, fetched_at):
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise ValueError(f"Expected the corrected CCF 7th edition PDF from {RELEASE}")
    with pdfplumber.open(io.BytesIO(data)) as pdf:
        journals = list(extract(pdf))
    # 295 subject entries represent 291 journals. Retain separate favorite IDs for
    # TOMM (NW/CG), DKE (DB/AI), IPL (DB/CT) and IJIS (DB/AI). CC is ambiguous.
    subjects = defaultdict(set)
    for journal in journals:
        subjects[journal["title"]].add(journal["id"])
    repeated = {tuple(sorted(ids)) for ids in subjects.values() if len(ids) > 1}
    if (len(journals) != 295 or len({item["id"] for item in journals}) != 295 or
            len(subjects) != 291 or len({item["url"] for item in journals}) != 291 or
            repeated != {("CG-tomccap", "NW-tomccap"), ("AI-dke", "DB-dke"),
                         ("CT-ipl", "DB-ipl"), ("AI-ijis", "DB-ijis")}):
        raise ValueError("Unexpected journal count or category assignments")
    return {"edition": "第七版", "source": RELEASE, "fetched_at": fetched_at.isoformat(),
            "journals": journals}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pdf", type=Path, help=PDF)
    parser.add_argument("--fetched-at", type=date.fromisoformat, default=date.today())
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    try:
        catalog = build(args.pdf.read_bytes(), args.fetched_at)
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
    args.output.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Saved 295 CCF entries for 291 distinct journals to {args.output}")


if __name__ == "__main__":
    main()
