#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
CCFDDL Reminder - 每日更新与通知脚本
被 launchd 定时任务调用（每天定时运行）：
  1. 抓取 ccfddl.com 最新 DDL 数据
  2. 更新本地缓存
  3. 根据用户偏好，对即将到期的会议发出 macOS 系统通知
"""

import json
import os
import subprocess
import sys
from datetime import datetime, timezone

# 允许脚本独立运行或作为模块导入
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

import fetcher
import storage


def notify(title, message):
    """发送 macOS 系统通知（通过 osascript，用列表传参避免转义问题）。"""
    # 换行在通知中显示为空格，避免多行内容导致语法错误
    message = json.dumps(message.replace("\n", "  "), ensure_ascii=False)[1:-1]
    title = json.dumps(title, ensure_ascii=False)[1:-1]
    script = (
        f'display notification "{message}" '
        f'with title "{title}" '
        'sound name "Glass"'
    )
    try:
        subprocess.run(
            ["osascript", "-e", script],
            check=True, capture_output=True, text=True,
        )
        return True
    except Exception as e:
        print(f"通知发送失败：{e}", file=sys.stderr)
        return False


def build_notifications(upcoming, max_items=5):
    """为即将到期的会议构造通知内容。"""
    now = datetime.now(timezone.utc)
    lines = []
    for it in upcoming[:max_items]:
        conf = it.get("conference", "未知会议")
        typ = it.get("type", "")
        remain = storage.format_remaining(it, now)
        ccf = it.get("ccf", {}).get("ccf") or ""
        level_str = f"[CCF-{ccf}] " if ccf else ""
        lines.append(f"{level_str}{conf} · {typ} · {remain}")
    return lines


def sync_widget_cache():
    from pathlib import Path
    target = Path.home() / "Library/Containers/com.ccfddl.reminder.widget/Data/Library/Application Support/CCFDDLReminder"
    try:
        target.mkdir(parents=True, exist_ok=True)
        for source in (storage.DATA_FILE, storage.PREFERENCES_FILE):
            if os.path.isfile(source):
                with open(source, encoding="utf-8") as stream:
                    storage.atomic_json(str(target / Path(source).name), json.load(stream))
    except OSError as error:
        print(f"小组件缓存同步失败：{error}", file=sys.stderr)


def run_daily():
    """执行每日更新任务。"""
    print(f"[{datetime.now().isoformat()}] 开始每日更新...")

    # 1. 抓取最新数据
    try:
        items = fetcher.fetch_and_parse(max_days=365)
        data = {
            "fetched_at": datetime.now(timezone.utc).isoformat(),
            "source": fetcher.RSS_URL,
            "count": len(items),
            "items": items,
        }
        storage.save_data(data)
        sync_widget_cache()
        print(f"抓取成功：{len(items)} 条未来 DDL，已更新本地缓存。")
    except Exception as e:
        print(f"抓取失败：{e}", file=sys.stderr)
        # 使用本地缓存兜底
        data = storage.load_data()
        if data is None:
            print("无本地缓存，跳过通知。", file=sys.stderr)
            return 1
        print("使用本地缓存数据。")

    # 2. 读取偏好并过滤
    prefs = storage.load_preferences()
    upcoming = storage.get_upcoming(data.get("items", []), prefs)
    print(f"即将到期（未来 {prefs['remind_days_ahead']} 天内）的会议：{len(upcoming)} 条")

    # 3. 发送通知
    if "--no-notify" in sys.argv or not prefs.get("notify_daily", True):
        print("通知已关闭，跳过。")
        return 0

    if not upcoming:
        print("暂无需要提醒的会议。")
        return 0

    lines = build_notifications(upcoming, max_items=5)
    title = f"📅 会议投稿截止提醒（{len(upcoming)} 个）"
    message = "\n".join(lines)
    if notify(title, message):
        print("已发送系统通知。")

    # 若有更多会议，额外发一条汇总
    if len(upcoming) > 5:
        more = upcoming[5:]
        summary = "\n".join(
            f"{it['conference']} · {storage.format_remaining(it)}"
            for it in more[:10]
        )
        notify("还有更多截止提醒", summary)

    return 0


if __name__ == "__main__":
    sys.exit(run_daily())
