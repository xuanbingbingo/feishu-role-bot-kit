#!/usr/bin/env python3
"""
把 cc-connect `feishu new` 扫码 onboarding 自动写入的 project 块，patch 成角色 bot 需要的形态：
  - [projects.agent.options]   : work_dir 改到角色目录、补 model / mode
  - [projects.platforms.options]: 补 allow_from / 流式三项 / reply_to_trigger=false
  - 顶层补 admin_from

onboarding 默认把 work_dir 设成 ~/.cc-connect（错的），不 patch 则人设/记忆隔离失效。
本脚本只改目标 project 块、操作前自动备份 config.toml，幂等（重复跑结果一致）。

用法：
  patch_config.py --config ~/.cc-connect/config.toml --project bilibili-feishu \
      --work-dir ~/cc-bots/bilibili --model sonnet --admin LiBin
"""
import argparse
import os
import re
import shutil
import sys
import time

# 子表里要保证存在的键（值，是否字符串）
AGENT_OPTS = lambda work_dir, model: [
    ("mode", "bypassPermissions", True),
    ("model", model, True),
    ("work_dir", work_dir, True),
]
PLATFORM_OPTS = [
    ("allow_from", "*", True),
    ("stream_preview_enabled", "true", False),
    ("progress_style", "card", True),
    ("stream_preview_interval_ms", "800", False),
    ("reply_to_trigger", "false", False),
]


def fmt(value, is_str):
    return f'"{value}"' if is_str else str(value)


def find_project_blocks(lines):
    """返回 [(start, end)]，每个 project 块的行号区间 [start, end)。"""
    idxs = [i for i, ln in enumerate(lines) if ln.strip() == "[[projects]]"]
    blocks = []
    for k, start in enumerate(idxs):
        end = idxs[k + 1] if k + 1 < len(idxs) else len(lines)
        blocks.append((start, end))
    return blocks


def subsection_range(lines, start, end, header):
    """在 [start,end) 内找到名为 header 的子表区间 [h, sub_end)；找不到返回 None。"""
    for i in range(start, end):
        if lines[i].strip() == header:
            sub_end = end
            for j in range(i + 1, end):
                if lines[j].lstrip().startswith("["):
                    sub_end = j
                    break
            return (i, sub_end)
    return None


def upsert_key(lines, sec_start, sec_end, key, value, is_str):
    """在子表区间内 upsert 一个键。返回新的 sec_end（可能因插入而 +1）。"""
    pat = re.compile(r"^\s*" + re.escape(key) + r"\s*=")
    for i in range(sec_start + 1, sec_end):
        if pat.match(lines[i]):
            lines[i] = f"{key} = {fmt(value, is_str)}\n"
            return sec_end
    # 没有则插入到子表末尾（跳过尾部空行）
    insert_at = sec_end
    while insert_at - 1 > sec_start and lines[insert_at - 1].strip() == "":
        insert_at -= 1
    lines.insert(insert_at, f"{key} = {fmt(value, is_str)}\n")
    return sec_end + 1


def ensure_subsection(lines, blk_start, blk_end, header):
    """保证子表存在；不存在则在块末尾追加表头。返回 (lines, 重新计算后的块 end)。"""
    rng = subsection_range(lines, blk_start, blk_end, header)
    if rng:
        return rng
    insert_at = blk_end
    while insert_at - 1 > blk_start and lines[insert_at - 1].strip() == "":
        insert_at -= 1
    # platforms.options 需要先有 [[projects.platforms]]
    if header == "[projects.platforms.options]" and not subsection_range(
        lines, blk_start, blk_end, "[[projects.platforms]]"
    ):
        lines.insert(insert_at, "\n[[projects.platforms]]\ntype = \"feishu\"\n")
        insert_at += 3
    lines.insert(insert_at, f"\n{header}\n")
    return (insert_at + 1, insert_at + 2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True)
    ap.add_argument("--project", required=True, help="如 bilibili-feishu")
    ap.add_argument("--work-dir", required=True)
    ap.add_argument("--model", default="sonnet")
    ap.add_argument("--admin", default="")
    args = ap.parse_args()

    cfg = os.path.expanduser(args.config)
    work_dir = os.path.expanduser(args.work_dir)
    if not os.path.exists(cfg):
        sys.exit(f"[patch] 找不到 config: {cfg}")

    with open(cfg, "r", encoding="utf-8") as f:
        lines = f.readlines()

    # 定位目标 project 块
    target = None
    namepat = re.compile(r'^\s*name\s*=\s*"' + re.escape(args.project) + r'"\s*$')
    for (s, e) in find_project_blocks(lines):
        if any(namepat.match(lines[i]) for i in range(s, e)):
            target = (s, e)
            break
    if not target:
        sys.exit(f"[patch] 在 {cfg} 里没找到 project name = \"{args.project}\"，"
                 f"先确认扫码 onboarding 成功（它会写入该块）。")

    # 备份
    bak = f"{cfg}.bak.{int(time.time())}"
    shutil.copy2(cfg, bak)

    blk_start, blk_end = target

    # 顶层 admin_from（紧跟 name 行）
    if args.admin:
        has_admin = any(re.match(r"^\s*admin_from\s*=", lines[i]) for i in range(blk_start, blk_end))
        if not has_admin:
            for i in range(blk_start, blk_end):
                if namepat.match(lines[i]):
                    lines.insert(i + 1, f'admin_from = "{args.admin}"\n')
                    blk_end += 1
                    break

    # agent.options
    sec = ensure_subsection(lines, blk_start, blk_end, "[projects.agent.options]")
    s, e = sec
    for key, val, is_str in AGENT_OPTS(work_dir, args.model):
        # 每次 upsert 后区间可能变长，重新定位最稳
        rng = subsection_range(lines, blk_start, len(lines), "[projects.agent.options]")
        s, e = rng
        upsert_key(lines, s, e, key, val, is_str)

    # platforms.options
    ensure_subsection(lines, blk_start, len(lines), "[projects.platforms.options]")
    for key, val, is_str in PLATFORM_OPTS:
        rng = subsection_range(lines, blk_start, len(lines), "[projects.platforms.options]")
        s, e = rng
        upsert_key(lines, s, e, key, val, is_str)

    with open(cfg, "w", encoding="utf-8") as f:
        f.writelines(lines)

    # 语法校验（tomllib，Python 3.11+）
    try:
        import tomllib
        with open(cfg, "rb") as f:
            d = tomllib.load(f)
        names = [p.get("name") for p in d.get("projects", [])]
        print(f"[patch] OK，备份在 {bak}")
        print(f"[patch] 当前 projects: {names}")
    except ModuleNotFoundError:
        print(f"[patch] 已写入（备份 {bak}）；当前 Python<3.11 跳过 TOML 校验。")
    except Exception as ex:
        shutil.copy2(bak, cfg)
        sys.exit(f"[patch] 写入后 TOML 解析失败，已回滚到备份。错误：{ex}")


if __name__ == "__main__":
    main()
