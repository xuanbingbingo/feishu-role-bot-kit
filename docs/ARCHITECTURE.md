# 架构与三层记忆模型

> 底座：[cc-connect](https://github.com/chenhg5/cc-connect)（开源，npm 全局包）。
> 目标：在飞书挂多个**不同人格**的 Claude 角色 bot，每个角色有**独立私有记忆**，
> 全员**共读一份公共记忆**，且**仅在用户显式指令时**才写公共记忆。

---

## 1. 核心机制

cc-connect 把一个 IM 平台账号接到一个「引擎」（这里是 Claude Code）。它的配置 `config.toml`
里每个 `[[projects]]` 块 = 一个 bot：

```
[[projects]]                       一个 bot
  [projects.agent]                 引擎：claudecode
    [projects.agent.options]
      work_dir = ...               ← 关键：bot 的工作目录，决定它读哪个 CLAUDE.md
      model    = ...               ← 这个 bot 用哪个模型
      mode     = bypassPermissions ← 让它能 Read/Write/Bash 操作记忆文件
  [[projects.platforms]]           接到哪个平台
    [projects.platforms.options]
      app_id / app_secret          ← 飞书自建应用凭据（扫码 onboarding 自动写入）
```

**多角色 = 多个 `[[projects]]` 块**，每块指向一个独立 `work_dir` + 一个独立飞书应用。

人设怎么来？claudecode 引擎在 `work_dir` 启动一个 Claude 会话，原生读该目录的
`.claude/CLAUDE.md`。我们在里面 `@import` 一份人设文件，这个 bot 就有了人格。

---

## 2. 三层记忆模型

| 层 | 位置 | 谁能读 | 谁能写 | 时机 |
|---|---|---|---|---|
| **全局规范** | `~/.claude/CLAUDE.md` | 所有 bot（自动继承） | 你（人工） | — |
| **角色人设** | `<bot>/.claude/CLAUDE.md`（`@import persona.md`） | 该 bot | 改人设文件 | — |
| **私有记忆** | `<bot>/memory.md` | **仅该角色** | 该角色（默认写这） | 对话中自动 append |
| **公共记忆** | `_shared/memory.md` | **所有角色** | 该角色，**仅显式指令** | 用户说「记入公共」时 |

- 私有记忆是**默认落点**——角色想记什么写自己的，互不可见。
- 公共记忆**默认只读**；写入是受控、显式触发、append-only 的特例（黑板式协作）。

记忆纪律由 `templates/CLAUDE.md.tpl` 注入到每个角色的 CLAUDE.md，靠提示词约束行为。

---

## 3. 加一个角色的完整流程（add-bot.sh 自动化的就是这个）

1. **建目录**：`<bot>/.claude/CLAUDE.md`（人设 + 记忆纪律）、`<bot>/persona.md`、`<bot>/memory.md`，
   以及（首次）`_shared/memory.md`。
2. **扫码 onboarding**：`cc-connect feishu new --project <slug>-feishu --qr-image qr.png`，
   手机飞书扫码 → 自动在你企业建应用 + 配权限（im:message 等）+ 订阅 `im.message.receive_v1`
   长连接事件 + 把 `app_id`/`app_secret` 写进 config.toml。**全程不进开放平台点权限。**
3. **patch 配置**：onboarding 默认把 `work_dir` 设成 `~/.cc-connect`（错的），必须改到角色目录，
   并补 `model` / 流式三项 / `reply_to_trigger=false`。`scripts/patch_config.py` 做这步。
4. **重启 cc-connect**：使新 project 生效。
5. **验收**：日志出现 `platform ready project=<slug>-feishu`，飞书里搜角色名能对话。

---

## 4. 已验证事实（实测）

| # | 结论 |
|---|---|
| 1 | cc-connect 原生支持飞书，多角色 = 多 `[[projects]]` 块 |
| 2 | `@import` 一个 Markdown 当人设，非交互 `claude -p` 下生效（会自称该角色、守红线） |
| 3 | import 的 frontmatter（tools/model）**不作配置、只当文本**；模型/权限由 config 的 model/mode 定 |
| 4 | CLAUDE.md 里「必须先读公共记忆」是可靠强指令（实测会主动读到并使用） |
| 5 | 共享同一 work_dir = 人设无法差异化；**真·多角色必须一角色一目录** |
| 6 | 出站发文件：`cc-connect send --file/--image/--video` 自动定位当前飞书会话发回 |
| 7 | 扫码 onboarding 后必须改 work_dir，否则人设/记忆隔离失效 |

---

## 5. 已知局限

- **「显式才写公共」靠提示词约束，非硬保证**：模型行为非 100% 确定。高价值写入建议加二次确认，
  或改成「私有记录 → 人工搬运到公共」。
- **全局 `~/.claude/CLAUDE.md` 会被所有 bot 继承**：里面的偏好会带到每个角色，project 级压不掉，
  只能靠人设提示词压制。把跟角色无关的个人偏好从全局 CLAUDE.md 里挪走可缓解。
- **裸文件记忆适合 3~5 角色、低频、轻量状态**：文件越长每轮越烧 token。规模化请换数据库/检索层
  （SQLite / 向量库等），角色通过工具读写。
- **公共写并发**：本设计公共写=显式低频已极大降风险，append-only 兜底；要强一致可加 `flock`。

---

## 6. 访问控制

两道门：
1. **飞书应用「可用范围」**：设成「部分成员 → 仅你自己」= 只有你能用这个 bot。**最关键，锁死即安全。**
2. **cc-connect `allow_from`**：默认 `*` 不过滤。可按 open_id 收紧。

门 1 锁死即可，无需依赖门 2。
