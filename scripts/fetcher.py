#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
CCFDDL Reminder - 数据抓取与解析模块
从 https://ccfddl.com/conference/deadlines/deadlines_en.xml 抓取 CCF 会议 DDL 数据，
解析出会议名、CCF 级别、研究类别、截止日期与类型等字段，并输出为 JSON。

数据源说明：
  ccfddl.com 是一个 WASM 前端应用，但提供标准 RSS 源（deadlines_en.xml），
  内含全部会议的历史与未来截止日期条目，结构稳定，适合作为抓取源。

用法：
  python3 fetcher.py [--out data.json] [--max-days 365]
"""

import argparse
import json
import re
import sys
import urllib.request
from datetime import datetime, timedelta, timezone

RSS_URL = "https://ccfddl.com/conference/deadlines/deadlines_en.xml"

# 截止条目类型关键词（用于识别该 deadline 属于哪个阶段）
# 按优先级排序：更具体的类型在前，避免 "deadline" 匹配到所有条目
TYPE_KEYWORDS = [
    ("Abstract Deadline", ["abstract"]),
    ("Rebuttal", ["rebuttal", "author response"]),
    ("Notification", ["notification", "decision", "acceptance", "author notification"]),
    ("Conference Opening", ["conference opening", "opening"]),
    ("Camera Ready", ["camera ready", "camera-ready"]),
    ("Workshop", ["workshop"]),
    ("Paper Submission", ["paper submission", "submission"]),
    ("Deadline", ["deadline"]),
]

# 研究类别简写 → 全称（CCF 官方分类）
CATEGORY_MAP = {
    "AI": "人工智能",
    "DS": "计算机体系结构/并行与分布计算/存储系统",
    "SE": "软件工程",
    "NS": "网络与信息安全",
    "NW": "计算机网络",
    "DB": "数据库/数据挖掘",
    "CS": "计算机科学理论",
    "CG": "计算机图形学与多媒体",
    "HC": "人机交互与普适计算",
    "CN": "计算机系统",
    "SC": "交叉/综合/新兴",
    "HI": "人机交互",
    "CT": "交叉/综合/新兴",
    "MX": "交叉/综合/新兴",
    "AR": "交叉/综合/新兴",
    "RO": "交叉/综合/新兴",
    "OS": "操作系统",
}


def http_get(url, timeout=30):
    """下载 URL 内容，带 UA 头。"""
    req = urllib.request.Request(url, headers={
        "User-Agent": "CCFDDLReminder/1.0 (+macOS menu bar app)",
        "Accept": "application/xml, text/xml, */*",
    })
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def parse_ccf_levels(text):
    """从文本中提取 CCF / CORE / THCPL 等级别信息。"""
    result = {"ccf": None, "core": None, "thcpl": None}
    # CCF A / CCF B / CCF C
    m = re.search(r"\bCCF\s+([ABC])\b", text, re.IGNORECASE)
    if m:
        result["ccf"] = m.group(1).upper()
    # CORE A* / A / B / C
    m = re.search(r"\bCORE\s+(A\*|A|B|C)\b", text, re.IGNORECASE)
    if m:
        result["core"] = m.group(1).upper()
    # THCPL
    m = re.search(r"\bTHCPL\s+(A|B|C)\b", text, re.IGNORECASE)
    if m:
        result["thcpl"] = m.group(1).upper()
    return result


def parse_category(text):
    """从文本中提取研究类别。"""
    m = re.search(r"Category:\s*(.+)", text)
    if m:
        raw = m.group(1).strip()
        # 形如 "人工智能 (AI)" 或 "计算机体系结构/并行与分布计算/存储系统 (DS)"
        m2 = re.search(r"\(([A-Z]{2,})\)\s*$", raw)
        if m2:
            abbr = m2.group(1).upper()
            name = raw[: m2.start()].strip()
            return {"abbr": abbr, "name": name or CATEGORY_MAP.get(abbr, abbr)}
        return {"abbr": None, "name": raw}
    return {"abbr": None, "name": None}


def parse_deadline_date(text):
    """从 description 中解析截止日期字符串，返回 datetime（含时区）。"""
    # 形如 "Deadline (UTC-12): 2026-10-12 23:59:59" 或 "Deadline (AoE): ..."
    m = re.search(r"Deadline\s*\(([^)]+)\):\s*(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})", text)
    if not m:
        return None
    tz_label = m.group(1).strip()
    date_str = m.group(2)
    time_str = m.group(3)
    dt = datetime.strptime(f"{date_str} {time_str}", "%Y-%m-%d %H:%M:%S")
    # 解析时区偏移
    tz_offset = timezone.utc
    tzm = re.fullmatch(r"UTC([+-]\d{1,2})(?::(\d{2}))?", tz_label, re.IGNORECASE)
    if tzm:
        hours = int(tzm.group(1))
        minutes = int(tzm.group(2) or 0)
        tz_offset = timezone(timedelta(hours=hours, minutes=minutes if hours >= 0 else -minutes))
    elif tz_label.upper() in ("UTC", "GMT", "Z"):
        tz_offset = timezone.utc
    elif tz_label.upper() == "AOE":
        tz_offset = timezone(timedelta(hours=-12))
    else:
        return None
    dt = dt.replace(tzinfo=tz_offset)
    return dt


def detect_type(title, description):
    """识别截止条目类型。优先匹配 title，其次 description。"""
    title_lower = title.lower()
    # 先在 title 中匹配（title 更精确）
    for tname, keywords in TYPE_KEYWORDS:
        for kw in keywords:
            if kw in title_lower:
                return tname
    # 再在 description 中匹配
    desc_lower = description.lower()
    for tname, keywords in TYPE_KEYWORDS:
        for kw in keywords:
            if kw in desc_lower:
                return tname
    return "Other"


# 需要从会议名中剥离的类型词（含 "Submission" 等泛化词）
_TYPE_WORDS = [
    "abstract deadline", "abstract", "rebuttal submission", "rebuttal",
    "submission deadline", "paper submission", "submission",
    "notification", "decision", "acceptance", "camera ready",
    "camera-ready", "conference opening", "opening", "workshop", "deadline",
]


def parse_conference_name(title):
    """从 title 中提取会议名（去掉类型后缀与方括号备注）。"""
    name = title
    # 去掉方括号内的备注，如 "[ARR Submission]" "[1st round of 2 total rounds]"
    name = re.sub(r"\[[^\]]*\]", "", name)
    # 去掉末尾的类型词
    for w in _TYPE_WORDS:
        name = re.sub(rf"\s+{re.escape(w)}\s*$", "", name, flags=re.IGNORECASE)
    # 去掉可能残留的 "Round N" 等
    name = re.sub(r"\s+[Rr]ound\s*\d+\s*$", "", name)
    return name.strip()


def extract_description_fields(description):
    """从 description 多行文本中提取结构化字段。"""
    fields = {}
    lines = [l.strip() for l in description.split("\n") if l.strip()]

    # 会议全名是第一行
    if lines:
        fields["full_name"] = lines[0]

    # 会议日期
    m = re.search(r"^Date:\s*(.+)$", description, re.MULTILINE)
    fields["date"] = m.group(1).strip() if m else None

    # 地点
    m = re.search(r"^Location:\s*(.+)$", description, re.MULTILINE)
    fields["location"] = m.group(1).strip() if m else None

    # 官网
    m = re.search(r"^Conference Website:\s*(.+)$", description, re.MULTILINE)
    fields["website"] = m.group(1).strip() if m else None

    # DBLP
    m = re.search(r"^DBLP:\s*(.+)$", description, re.MULTILINE)
    fields["dblp"] = m.group(1).strip() if m else None

    return fields


def parse_rss(xml_bytes):
    """解析 RSS XML，返回会议 deadline 条目列表。"""
    import xml.etree.ElementTree as ET
    root = ET.fromstring(xml_bytes)
    items = []
    for item in root.iter("item"):
        title = (item.findtext("title") or "").strip()
        link = (item.findtext("link") or "").strip()
        description = (item.findtext("description") or "").strip()
        pub_date = (item.findtext("pubDate") or "").strip()
        guid = (item.findtext("guid") or "").strip()
        category = (item.findtext("category") or "").strip()

        deadline_dt = parse_deadline_date(description)
        # 若 description 无 deadline 字段，回退用 pubDate
        if deadline_dt is None:
            try:
                deadline_dt = datetime.strptime(
                    pub_date, "%a, %d %b %Y %H:%M:%S %z")
            except Exception:
                deadline_dt = None

        entry = {
            "title": title,
            "conference": parse_conference_name(title),
            "type": detect_type(title, description),
            "link": link,
            "guid": guid,
            "category": parse_category(description),
            "ccf": parse_ccf_levels(description),
            "deadline": deadline_dt.isoformat() if deadline_dt else None,
            "deadline_ts": deadline_dt.timestamp() if deadline_dt else None,
            **extract_description_fields(description),
        }
        items.append(entry)

    return items


def filter_future(items, now=None, max_days=None):
    """只保留未来（尚未截止）的条目，可限制时间范围。"""
    now = now or datetime.now(timezone.utc)
    result = []
    for it in items:
        if it["deadline_ts"] is None:
            continue
        dl = datetime.fromtimestamp(it["deadline_ts"], tz=timezone.utc)
        if dl < now:
            continue
        if max_days is not None:
            if dl > now + timedelta(days=max_days):
                continue
        result.append(it)
    return result


def fetch_and_parse(max_days=365):
    """主流程：抓取并解析，返回未来 deadline 列表。"""
    xml_bytes = http_get(RSS_URL)
    all_items = parse_rss(xml_bytes)
    future = filter_future(all_items, max_days=max_days)
    # 按截止时间排序
    future.sort(key=lambda x: x["deadline_ts"] or 0)
    return future


def main():
    parser = argparse.ArgumentParser(description="抓取 ccfddl.com 会议 DDL 数据")
    parser.add_argument("--out", default="data.json", help="输出 JSON 文件路径")
    parser.add_argument("--max-days", type=int, default=365,
                        help="只保留未来 N 天内的截止日期（默认 365）")
    args = parser.parse_args()

    items = fetch_and_parse(max_days=args.max_days)
    output = {
        "fetched_at": datetime.now(timezone.utc).isoformat(),
        "source": RSS_URL,
        "count": len(items),
        "items": items,
    }
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(output, f, ensure_ascii=False, indent=2)
    print(f"抓取完成：共 {len(items)} 条未来 DDL，已写入 {args.out}")


if __name__ == "__main__":
    main()
