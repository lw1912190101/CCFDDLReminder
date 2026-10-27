#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
CCFDDL Reminder - 本地存储、偏好设置与过滤逻辑
提供：
  - Preferences: 用户偏好（级别/关键词/会议名过滤、提醒天数等）的读写
  - DataStore: 会议数据本地缓存（JSON 文件存储）
  - filter_conferences: 根据偏好过滤会议
"""

import json
import os
import tempfile
import re
from datetime import datetime, timedelta, timezone

# 数据与偏好存放目录：~/Library/Application Support/CCFDDLReminder
APP_SUPPORT_DIR = os.path.expanduser(
    "~/Library/Application Support/CCFDDLReminder")
DATA_FILE = os.path.join(APP_SUPPORT_DIR, "conferences.json")
PREFERENCES_FILE = os.path.join(APP_SUPPORT_DIR, "preferences.json")

# App Group 共享目录（供 Widget 扩展读取）
# 注意：App Group 容器路径形如 ~/Library/Group Containers/<group_id>/
# 但 launchd/Python 进程无权直接创建该容器（需系统授权），
# 因此 Widget 实际通过 UserDefaults(suiteName:) 读取共享数据。
APP_GROUP_ID = "group.com.ccfddl.reminder"

# 默认偏好
DEFAULT_PREFERENCES = {
    # 会议级别过滤：只提醒这些 CCF 级别的会议（空列表 = 不限制）
    "ccf_levels": ["A", "B"],  # A/B/C
    # 是否也提醒无 CCF 级别的会议
    "include_no_ccf": False,
    # 研究方向/关键词过滤（匹配会议全名、类别、名称，空 = 不限制）
    "keywords": [],
    # 会议名称黑名单（不提醒这些会议，支持子串匹配）
    "excluded_conferences": [],
    # 只提醒这些会议（白名单，空 = 不限制；与黑名单互斥，白名单优先）
    "included_conferences": [],
    # 只关注这些截止类型（Paper Submission/Abstract Deadline/Rebuttal/Notification/...）
    "deadline_types": ["Paper Submission", "Abstract Deadline"],
    # 提前提醒天数：截止日期前 N 天开始提醒
    "remind_days_ahead": 7,
    # 是否每天通知
    "notify_daily": True,
    # 每日通知时间（本地时间，HH:MM）
    "notify_hour": 9,
    "notify_minute": 0,
    # 菜单栏显示的最大条目数
    "max_menu_items": 10,
    # 菜单栏倒计时显示的最大天数（超过则显示日期）
    "countdown_max_days": 30,
}


def ensure_dirs():
    os.makedirs(APP_SUPPORT_DIR, exist_ok=True)


def load_preferences():
    """读取偏好设置，缺失字段用默认值补齐。"""
    ensure_dirs()
    prefs = dict(DEFAULT_PREFERENCES)
    if os.path.exists(PREFERENCES_FILE):
        try:
            with open(PREFERENCES_FILE, "r", encoding="utf-8") as f:
                saved = json.load(f)
            prefs.update(saved)
        except Exception:
            pass
    return prefs


def save_preferences(prefs):
    """保存偏好设置。"""
    ensure_dirs()
    atomic_json(PREFERENCES_FILE, prefs)


def load_data():
    """读取本地缓存的会议数据。"""
    ensure_dirs()
    if os.path.exists(DATA_FILE):
        try:
            with open(DATA_FILE, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return None
    return None


def save_data(data):
    """保存会议数据到本地缓存。"""
    ensure_dirs()
    atomic_json(DATA_FILE, data)


def _matches_keywords(item, keywords):
    """判断条目是否匹配任意关键词（匹配会议名/全名/类别）。"""
    if not keywords:
        return True
    haystack = " ".join([
        item.get("conference", ""),
        item.get("full_name", ""),
        item.get("category", {}).get("name", ""),
        item.get("category", {}).get("abbr", ""),
        item.get("title", ""),
    ]).lower()
    for kw in keywords:
        if kw.strip().lower() in haystack:
            return True
    return False


def filter_conferences(items, prefs):
    """根据偏好过滤会议条目，返回符合条件的条目列表。"""
    result = []
    levels = set(prefs.get("ccf_levels", []))
    include_no_ccf = prefs.get("include_no_ccf", False)
    keywords = prefs.get("keywords", [])
    excluded = [e.lower() for e in prefs.get("excluded_conferences", [])]
    included = [e.lower() for e in prefs.get("included_conferences", [])]
    types = set(prefs.get("deadline_types", []))

    for item in items:
        ccf = item.get("ccf", {}).get("ccf")

        # 1. 级别过滤
        if ccf is None:
            if not include_no_ccf:
                continue
        elif levels and ccf not in levels:
            continue

        # 2. 截止类型过滤
        if types and item.get("type") not in types:
            continue

        # 3. 白名单（若设置，仅保留白名单内的会议）
        conf_lower = item.get("conference", "").lower()
        if included:
            if not any(inc in conf_lower for inc in included):
                continue
        # 4. 黑名单
        elif excluded:
            if any(exc in conf_lower for exc in excluded):
                continue

        # 5. 关键词过滤
        if not _matches_keywords(item, keywords):
            continue

        result.append(item)

    result.sort(key=lambda x: x.get("deadline_ts") or 0)
    return result


def get_upcoming(items, prefs, now=None):
    """获取「即将到期」的会议（在未来 remind_days_ahead 天内截止）。"""
    now = now or datetime.now(timezone.utc)
    days = prefs.get("remind_days_ahead", 7)
    horizon = now + timedelta(days=days)
    upcoming = []
    for item in filter_conferences(items, prefs):
        ts = item.get("deadline_ts")
        if ts is None:
            continue
        dl = datetime.fromtimestamp(ts, tz=timezone.utc)
        if now <= dl <= horizon:
            upcoming.append(item)
    return upcoming


def format_remaining(item, now=None):
    """生成人类可读的剩余时间描述，如 '3 天后'、'12 小时后'、'已截止'。"""
    now = now or datetime.now(timezone.utc)
    ts = item.get("deadline_ts")
    if ts is None:
        return "未知"
    dl = datetime.fromtimestamp(ts, tz=timezone.utc)
    delta = dl - now
    total_sec = delta.total_seconds()
    if total_sec < 0:
        return "已截止"
    days = total_sec // 86400
    hours = (total_sec % 86400) // 3600
    if days > 0:
        return f"{int(days)} 天 {int(hours)} 小时后"
    if hours > 0:
        return f"{int(hours)} 小时后"
    minutes = total_sec // 60
    return f"{int(minutes)} 分钟后"


if __name__ == "__main__":
    # 简单自测
    prefs = load_preferences()
    print("当前偏好：", json.dumps(prefs, ensure_ascii=False, indent=2))
    data = load_data()
    if data:
        items = data.get("items", [])
        matched = filter_conferences(items, prefs)
        print(f"\n过滤后符合条件的会议：{len(matched)} 条")
        upcoming = get_upcoming(items, prefs)
        print(f"未来 {prefs['remind_days_ahead']} 天内到期：{len(upcoming)} 条")
        for it in upcoming[:10]:
            print(f"  - {it['conference']} [{it['type']}] {format_remaining(it)}")


def atomic_json(path, value):
    fd, temp = tempfile.mkstemp(dir=os.path.dirname(path), suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(value, stream, ensure_ascii=False, indent=2)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp, path)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)
