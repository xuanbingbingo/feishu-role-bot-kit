# feishu-role-bot-kit

在**飞书**里挂多个**不同人格**的 Claude 角色机器人——每个角色可以单独 @、有独立人设、
独立私有记忆，并共享一份团队公共记忆。底座是开源的 [cc-connect](https://github.com/chenhg5/cc-connect)，
人设直接复用「一段 Markdown 人设文件」，加新角色一条命令搞定（手机扫码即可，**不用手动进飞书开放平台配权限**）。

> 这套架构最初是我自己用来在飞书挂「A股分析师、内容选题官、B站专家、法律顾问……」一排角色 bot 的。
> 本仓库把它抽成了任何人都能复刻的脚手架。

---

## 它能给你什么

```
                          飞书（手机/电脑都能 @）
     ┌──────────────┬──────────────┬──────────────┐
   @通用助手        @选题官        @B站专家        …更多角色
     │              │              │
  独立人设       独立人设       独立人设       ← 每个角色一份 persona.md
  独立私有记忆   独立私有记忆   独立私有记忆   ← 各自 memory.md，互不可见
     └──────────────┴──────┬───────┘
                           ↓ 全员读 / 仅显式写
                  _shared/memory.md           ← 团队公共记忆（黑板）
```

- **多角色**：每个角色一个独立目录 + 一个独立飞书应用，互不串味。
- **人设即文件**：一份 Markdown 就是一个角色，改文件即改人格。仓库自带 3 个示例人设。
- **三层记忆**：全局规范 / 角色私有（默认读写）/ 团队公共（默认只读、显式才写）。
- **会发文件**：角色产出报告/图表/视频，能直接发回当前飞书聊天。
- **省钱**：消息驱动，不 @ 不跑，开 N 个 bot ≠ N 倍开销。

---

## ⚠️ 先看清楚：两样东西得你自己有

脚本能帮你装的（`install.sh` 全自动）：**Node、cc-connect、ffmpeg**。

脚本**装不了、得你自己准备**的（账号类，本质属于你）：

1. **飞书企业号** —— 一个能登录[飞书开放平台](https://open.feishu.cn)的企业（个人可免费注册一个）。
   建 bot 时手机扫码即可，cc-connect 自动建应用、配权限、订阅事件，**你不用手点权限**。
2. **Claude Code（已登录）** —— bot 的引擎。需要 Claude 订阅或 API key。
   安装见 [Claude Code 文档](https://docs.claude.com/claude-code)。

> 所以这不是「点链接即用的 SaaS」，是「开源脚手架」：照下面走一遍，10~15 分钟就能有你的第一个角色 bot。

---

## 快速开始

```bash
git clone https://github.com/xuanbingbingo/feishu-role-bot-kit.git
cd feishu-role-bot-kit

# 1) 装可装的依赖（Node / cc-connect / ffmpeg）
chmod +x install.sh add-bot.sh
./install.sh

# 2) 确保 Claude Code 已登录（跑一次 claude 能正常对话即可）

# 3) 创建第一个角色 bot（交互式）
./add-bot.sh
```

`add-bot.sh` 会问你：

| 问题 | 说明 |
|---|---|
| 角色名 | 飞书里显示的中文名，如「B站专家」 |
| slug | 英文小写目录名，如 `bilibili` |
| 人设 | 从 `personas/` 选一个，或填自己的人设文件路径 |
| 模型 | 默认 `sonnet`；关键角色可 `opus`，轻量角色 `haiku` |

然后它会：建目录 → **弹出二维码（手机飞书扫）** → 自动建飞书应用 → patch 配置 → 重启 cc-connect。
扫码成功、日志出现 `platform ready` 后，在飞书里搜你的角色名即可对话。

---

## 目录结构

```
feishu-role-bot-kit/
├── install.sh                 # 装依赖
├── add-bot.sh                 # 加一个角色 bot（主入口）
├── personas/                  # 示例人设（一份 .md = 一个角色人格）
│   ├── general-assistant.md   #   通用助手
│   ├── content-strategist.md  #   内容选题官
│   └── bilibili-expert.md     #   B站运营专家
├── templates/                 # 生成角色目录用的模板
│   ├── CLAUDE.md.tpl          #   角色身份 + 记忆纪律
│   ├── memory.md.tpl          #   私有记忆
│   ├── shared-memory.md.tpl   #   公共记忆
│   └── project-block.toml.tpl #   cc-connect 配置块（手动配置时参考）
├── scripts/
│   └── patch_config.py        # 把 onboarding 写入的配置块修成角色 bot 形态
└── docs/
    └── ARCHITECTURE.md        # 架构与三层记忆模型详解
```

每个角色 bot 创建后长这样（默认在 `~/cc-bots/<slug>/`）：

```
~/cc-bots/
├── _shared/memory.md          # 公共记忆（全员读 / 显式写）
└── bilibili/
    ├── .claude/CLAUDE.md      # 身份(@import persona.md) + 记忆纪律
    ├── persona.md             # 这个角色的人设
    └── memory.md              # 这个角色的私有记忆
```

---

## 自定义人设

最简单：复制 `personas/general-assistant.md` 改成你要的角色（开头 frontmatter 的 name/description +
正文的能力与风格），创建时选「自定义」填这个文件路径即可。

人设文件就是一段普通 Markdown，写清「你是谁 / 能力 / 风格 / 红线」就行，不需要特殊格式。

---

## 常见问题

**Q：能不能不扫码、用已有的飞书应用？**
可以。手动建好应用拿到 `cli_xxx` / `sec_xxx` 后，用 BIND 流程：
`cc-connect feishu bind --project <slug>-feishu --app cli_xxx:sec_xxx`，再手动按
`templates/project-block.toml.tpl` 把配置块改对、重启。

**Q：怎么控制只有我自己能用这个 bot？**
两道门：①飞书应用「可用范围」设成仅你自己（最关键，锁死即安全）；②cc-connect 的
`allow_from`（默认 `*` 不过滤）。门①锁死即可。

**Q：角色之间会互相看到记忆吗？**
私有记忆（各自 `memory.md`）**互不可见**；只有公共记忆 `_shared/memory.md` 全员可读，
且默认禁写——只有用户明确说「记入公共记忆」时角色才写。

**Q：Linux 能用吗？**
能。`install.sh` 的自动装包主要针对 macOS（brew）；Linux 请自行装好 Node 18+ / cc-connect /
ffmpeg，其余脚本通用。

**Q：开很多 bot 会不会很烧钱？**
不会。消息驱动，不 @ 不跑，闲置不耗 token。但建议克制——3~5 个高频角色就够，开太多反而
增加「该 @ 谁」的认知负担。

---

## 鸣谢

- 底座引擎：[cc-connect](https://github.com/chenhg5/cc-connect) by chenhg5
- 角色人格运行于 [Claude Code](https://docs.claude.com/claude-code)

## License

MIT
