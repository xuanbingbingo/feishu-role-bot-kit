# cc-connect config.toml 的单个角色块模板（供参考 / 手动配置时使用）
# add-bot.sh 扫码 onboarding 后，会用本模板渲染出角色块直接写入 config.toml（占位符 {{...}} 会被替换）。
# 若你想完全手动配置：把本块追加到 ~/.cc-connect/config.toml，填好 app_id/app_secret 再重启。

[[projects]]
name = "{{SLUG}}-feishu"
admin_from = "{{ADMIN}}"

[projects.agent]
type = "claudecode"

[projects.agent.options]
mode = "bypassPermissions"      # 角色需要 Read/Write/Bash 来读写记忆文件
model = "{{MODEL}}"            # 关键角色用 opus/sonnet；轻量角色可 haiku
work_dir = "{{BOT_DIR}}"      # 关键：各角色独立目录，否则人设/记忆隔离失效

[[projects.platforms]]
type = "feishu"

[projects.platforms.options]
allow_from = "*"               # 不做来源过滤；真正的访问控制靠飞书应用「可用范围」
app_id = "{{APP_ID}}"         # 飞书自建应用 App ID（扫码 onboarding 自动写入）
app_secret = "{{APP_SECRET}}" # 飞书自建应用 App Secret
stream_preview_enabled = true  # 流式预览（边想边显示）
progress_style = "card"
stream_preview_interval_ms = 800
reply_to_trigger = false       # 必须 false，否则发文件/视频走 thread 回复、主聊天流看不到
