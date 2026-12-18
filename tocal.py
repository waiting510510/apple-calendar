#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
tocal.py — 把自然语言文本变成 macOS「日历」事件（不依赖微信 / OpenClaw）

用法:
  python3 tocal.py "明天下午3点开会"                 # 用文本建日程
  python3 tocal.py --clipboard                       # 用剪贴板里的文本
  python3 tocal.py "下周一9点到11点见客户" --dry-run  # 只看解析结果，不写入
  python3 tocal.py --mode llm "周五下午两点半跟老王吃饭"  # 用 LLM 解析（BYOK）

解析模式:
  --mode auto   (默认) 有 LLM key 就用 llm，否则用 local
  --mode local  纯本地规则解析，常见说法，无需 API key
  --mode llm    调用 LLM 解析，更灵活，需先 export DEEPSEEK_API_KEY（或 OPENAI_API_KEY）

LLM 配置（环境变量）:
  DEEPSEEK_API_KEY / OPENAI_API_KEY   你的 key（BYOK）
  TOCAL_LLM_BASE_URL                 默认 https://api.deepseek.com
  TOCAL_LLM_MODEL                    默认 deepseek-flash
"""
import argparse
import datetime as dt
import json
import os
import re
import subprocess
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
WRITE_SCRIPT = os.path.join(HERE, "scripts", "add-calendar-event.sh")


def _load_dotenv():
    """从仓库目录的 .env 读环境变量（gitignore 掉，不会上传）。已有同名环境变量时不动它。"""
    p = os.path.join(HERE, ".env")
    if os.path.exists(p):
        for line in open(p, encoding="utf-8"):
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


_load_dotenv()

WEEKDAYS = {"一": 0, "二": 1, "三": 2, "四": 3, "五": 4, "六": 5, "日": 6, "天": 6}

_LOC_STOP = "吃饭|开会|见面|碰面|面试|复查|上课|健身|打球|谈事|签合同|出差|办事|聊天|休息|睡觉|加班|工作|聚餐|碰头|跟|和|同|与|聊|见|谈|签"
_LOC_RE = re.compile(r"在\s*([一-龥A-Za-z0-9·-]{1,12}?)(?=" + _LOC_STOP + r"|$|[，。！？；;、：:\s])")
_LOC_MARK_RE = re.compile(r"(?:地点|位置)[：:]\s*([^\s，。！？；;、]{1,15})")
_LOC_AT_RE = re.compile(r"@([一-龥A-Za-z0-9·-]{1,15})")


# ---------------------------------------------------------------- local parse

def _next_weekday(base, wd, delta_week=0):
    if delta_week:
        return base + dt.timedelta(days=wd-base.weekday()+7*delta_week)
    days = (wd - base.weekday()) % 7
    if days == 0:
        days = 7  # 今天就是该周几 -> 取下周
    return base + dt.timedelta(days=days + 7 * delta_week)


def _match_date(text, now):
    """返回 (date, 匹配到的原文span)。找不到则 None。"""
    # 1. 完整日期 YYYY-MM-DD / YYYY年M月D日
    m = re.search(r"(20\d{2})[-/年](\d{1,2})[-/月](\d{1,2})日?", text)
    if m:
        y, mo, d = int(m.group(1)), int(m.group(2)), int(m.group(3))
        return dt.date(y, mo, d), m.group(0)
    # 2. M月D日 / M月D号（今年）
    m = re.search(r"(\d{1,2})月(\d{1,2})[日号]", text)
    if m:
        return dt.date(now.year, int(m.group(1)), int(m.group(2))), m.group(0)
    # 3. 相对日
    for kw, days in [("大后天", 3), ("后天", 2), ("明天", 1), ("今天", 0), ("昨天", -1)]:
        if kw in text:
            return (now + dt.timedelta(days=days)).date(), kw
    # 4. 周几（支持 下周X / 上(一)周X / 周X / 星期X / 礼拜X）
    m = re.search(r"(下|上)个?周([一二三四五六日天])|周([一二三四五六日天])|星期([一二三四五六日天])|礼拜([一二三四五六日天])", text)
    if m:
        if m.group(1) == "下":
            delta_week = 1
            wd = WEEKDAYS[m.group(2)]
        elif m.group(1) == "上":
            delta_week = -1
            wd = WEEKDAYS[m.group(2)]
        else:
            delta_week = 0
            wd = WEEKDAYS[m.group(3) or m.group(4) or m.group(5)]
        return _next_weekday(now, wd, delta_week).date(), m.group(0)
    return None


def _to_24(hour, minute, period):
    hour = int(hour)
    if period in ("下午", "晚上", "傍晚", "夜里"):
        if hour < 12:
            hour += 12
    elif period == "中午":
        hour = 12 if hour == 0 else hour
        if hour < 12:
            hour += 12
    elif period in ("上午", "早上", "凌晨"):
        if hour == 12:
            hour = 0
    else:
        # 没给时段：≤7 点默认为下午/晚上（"3点"→15:00，"7点"→19:00）
        if hour <= 7:
            hour += 12
    return hour, minute


_CN_NUM = {"零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9}


def _cn_to_int(s):
    if s.isdigit():
        return int(s)
    if "十" in s:
        parts = s.split("十")
        tens = 1 if parts[0] == "" else _CN_NUM.get(parts[0], 1)
        ones = _CN_NUM.get(parts[1], 0) if len(parts) > 1 and parts[1] else 0
        return tens * 10 + ones
    return _CN_NUM.get(s, 0)


_TIME_RE = re.compile(r"(上午|中午|下午|晚上|傍晚|夜里|早上|凌晨)?\s*(\d{1,2}|[零一二两三四五六七八九十]{1,3})[点:](\d{1,2})?(半|分)?")
_HHMM_RE = re.compile(r"(\d{1,2}):(\d{2})")


def _match_times(text):
    """从文本里抽出 [ (hour24, minute, span), ... ]，按出现顺序。"""
    times = []
    for m in _TIME_RE.finditer(text):
        period, hh, mm, suffix = m.group(1), m.group(2), m.group(3), m.group(4)
        hour = _cn_to_int(hh)
        minute = _cn_to_int(mm) if mm else 0
        if suffix == "半":
            minute = 30
        if period or ":" not in m.group(0) or (times and len(hh) == 1):
            if not period and times and hour <= 7:
                if times[0][0] >= 12 and hour + 12 > times[0][0]:
                    hour += 12
            elif period or hour:
                hour, minute = _to_24(hour, minute, period)
        times.append((hour, minute, m.group(0)))
    return times


def _find_time_range(text):
    """返回 (start_hhmm, end_hhmm, spans) 或 (start, None, spans)。"""
    ts = _match_times(text)
    if not ts:
        return None, None, []
    # 找形如 "3点到5点" 的区间：第二段时间紧跟在"到/至/-"之后
    m = re.search(r"(到|至|~|～|-)\s*" + _TIME_RE.pattern, text)
    if m and len(ts) >= 2:
        return ts[0][:2], ts[1][:2], [t[2] for t in ts[:2]]
    return ts[0][:2], None, [ts[0][2]]


def parse_local(text):
    now = dt.datetime.now()
    dres = _match_date(text, now)
    if not dres:
        raise ValueError("没识别出日期，请带上「今天/明天/下周X/具体日期」")
    day, dspan = dres
    st, et, tspans = _find_time_range(text)

    # 去掉已匹配的日期和时间片段，剩下的是标题
    title = text
    for span in [dspan] + tspans:
        title = title.replace(span, "", 1)
    title = re.sub(r"^(要|去|想|帮我|请|记得|记着)\s*", "", title.strip())

    # 提取地点（尽力而为；准确的地点提取主要靠 llm 模式）
    location = ""
    for rx in (_LOC_RE, _LOC_MARK_RE, _LOC_AT_RE):
        m = rx.search(title)
        if m:
            location = m.group(1).strip()
            title = title.replace(m.group(0), "", 1)
            break

    title = title.strip(" ，,。.;；:：到至").strip()
    if not title:
        title = location or "日程"

    sh, sm = st if st else (9, 0)  # 没给时间，默认 9:00
    start = dt.datetime(day.year, day.month, day.day, sh, sm)
    if et:
        end = dt.datetime(day.year, day.month, day.day, et[0], et[1])
        if end <= start:  # 跨天，比如 晚上10点到1点
            end += dt.timedelta(days=1)
    else:
        end = start + dt.timedelta(hours=1)  # 默认 1 小时
    return title, start, end, location, None


# ----------------------------------------------------------------- LLM parse

def parse_llm(text):
    api_key = os.environ.get("DEEPSEEK_API_KEY") or os.environ.get("OPENAI_API_KEY")
    if not api_key:
        raise SystemExit("未找到 LLM key：请先 export DEEPSEEK_API_KEY=你的key（或 OPENAI_API_KEY）")
    deepseek = bool(os.environ.get("DEEPSEEK_API_KEY"))
    base = os.environ.get("TOCAL_LLM_BASE_URL", "https://api.deepseek.com" if deepseek else "https://api.openai.com/v1")
    model = os.environ.get("TOCAL_LLM_MODEL", "deepseek-flash" if deepseek else "gpt-4o-mini")
    today = dt.date.today().isoformat()

    sys_prompt = (
        "你是一个日程解析器。把用户的中文自然语言转成 JSON："
        '{"title":"事件名","start":"YYYY-MM-DD HH:MM","end":"YYYY-MM-DD HH:MM",'
        '"location":"地点，没有就空字符串","notes":"其他重要信息，没有就空字符串"}。'
        f"今天是 {today}。规则：title 用简洁的事件名（去掉时间地点等修饰）；"
        "只给月日没给年份时用今年；只给开始时间时默认时长 1 小时；"
        "地点放 location，与会者/事由/备注放 notes；只输出 JSON，不要任何解释或代码块。"
    )
    body = json.dumps({
        "model": model,
        "messages": [
            {"role": "system", "content": sys_prompt},
            {"role": "user", "content": text},
        ],
        "temperature": 0,
    }).encode("utf-8")

    req = urllib.request.Request(
        base.rstrip("/") + "/chat/completions", data=body,
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {api_key}"},
    )
    with urllib.request.urlopen(req, timeout=30) as r:
        data = json.loads(r.read().decode("utf-8"))
    content = data["choices"][0]["message"]["content"].strip()
    content = re.sub(r"```(json)?", "", content).strip()
    obj = json.loads(content)
    start = dt.datetime.strptime(obj["start"], "%Y-%m-%d %H:%M")
    end = dt.datetime.strptime(obj["end"], "%Y-%m-%d %H:%M")
    if end <= start:
        raise ValueError("结束时间必须晚于开始时间")
    return (obj["title"], start, end,
            (obj.get("location") or "").strip(),
            (obj.get("notes") or "").strip())


def _friendly_when(d):
    now = dt.datetime.now()
    today = dt.date(now.year, now.month, now.day)
    dd = dt.date(d.year, d.month, d.day)
    hm = d.strftime("%H:%M")
    if dd == today:
        return "今天 " + hm
    if dd == today + dt.timedelta(days=1):
        return "明天 " + hm
    return d.strftime("%m-%d %H:%M")


def _concise(title, start, location):
    parts = [title, _friendly_when(start)]
    if location:
        parts.append(location)
    return " · ".join(parts)


def _notify(message):
    msg = message.replace("\\", "\\\\").replace('"', '\\"')
    subprocess.run(
        ["osascript", "-e", f'display notification "{msg}" with title "已添加日程"'],
        capture_output=True,
    )


# --------------------------------------------------------------------- main

def main():
    p = argparse.ArgumentParser(description="把自然语言文本变成 macOS 日历事件（脱离微信/OpenClaw）")
    p.add_argument("text", nargs="?", help="要建日程的话；省略则配合 --clipboard")
    p.add_argument("--clipboard", action="store_true", help="从剪贴板读取文本")
    p.add_argument("--mode", choices=["auto", "local", "llm"], default="auto")
    p.add_argument("--dry-run", action="store_true", help="只打印解析结果，不写入日历")
    p.add_argument("--notify", action="store_true", help="成功后弹出 macOS 通知")
    args = p.parse_args()

    if args.clipboard:
        args.text = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout.strip()
    if not args.text:
        p.error("请提供文本，或使用 --clipboard")

    mode = args.mode
    if mode == "auto":
        has_key = bool(os.environ.get("DEEPSEEK_API_KEY") or os.environ.get("OPENAI_API_KEY"))
        mode = "llm" if has_key else "local"

    if mode == "llm":
        title, start, end, location, notes = parse_llm(args.text)
    else:
        title, start, end, location, notes = parse_local(args.text)

    s, e = start.strftime("%Y-%m-%d %H:%M"), end.strftime("%Y-%m-%d %H:%M")
    if args.dry_run:
        print(f"标题 : {title}")
        print(f"时间 : {s} → {e}")
        print(f"地点 : {location or '—'}")
        print(f"备注 : {notes or '—'}")
        print("（dry-run，未写入）")
        return

    r = subprocess.run(
        ["bash", WRITE_SCRIPT, title, s, e, "", location or "", notes or ""],
        capture_output=True, text=True,
    )
    if r.returncode == 0:
        print(f"✅ 已添加：{title}")
        print(f"   时间：{s} → {e}")
        if location:
            print(f"   地点：{location}")
        if notes:
            print(f"   备注：{notes}")
        if args.notify:
            _notify(_concise(title, start, location))
    else:
        print(r.stdout, file=sys.stderr)
        print(r.stderr, file=sys.stderr)
        sys.exit(r.returncode)


if __name__ == "__main__":
    main()
