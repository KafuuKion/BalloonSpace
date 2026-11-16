# 各平台读取同一份项目标准

核对日期：2026-11-16。统一正文为根`AGENTS.md`，目录定义为`PROJECT_LAYOUT.md`，当前状态为`PROJECT_STATUS.md`。目前根AGENTS已存在；项目内没有CLAUDE/GEMINI适配文件。平台官方能力与本机具体会话实际加载情况分开记录。

|平台|官方能力|本项目拟采用方式|
|---|---|---|
|Codex|启动时沿项目目录读取AGENTS，子目录指引可覆盖上层|沿用根AGENTS，无需新增同义文件。[官方说明](https://learn.chatgpt.com/docs/agent-configuration/agents-md)|
|Claude Code|较新版本可直接读取AGENTS；加载受版本、配置和上层CLAUDE影响。CLAUDE支持`@`导入|先确认实际版本及已加载入口；直接读取成功则无适配。确有兼容缺口时才用下面的短CLAUDE草稿。[官方说明](https://code.claude.com/docs/en/memory)|
|Gemini CLI|默认GEMINI，`context.fileName`可设文件名列表|实际使用时用项目级配置指定AGENTS，无需复制正文。[官方说明](https://geminicli.com/docs/cli/gemini-md/)|
|Kiro|可自动纳入项目根AGENTS|沿用根AGENTS；特定自定义agent如自行限制资源，按其配置核对。[官方说明](https://kiro.dev/docs/steering/)|
|Antigravity|项目根AGENTS可作为常驻目录规则|沿用根AGENTS；不另造第二份长规则。[官方说明](https://antigravity.google/docs/rules/)|

Claude的兼容草稿仅在实际缺口确认后应用到根`CLAUDE.md`：

```markdown
@AGENTS.md

按共享指引读取PROJECT_STATUS.md与PROJECT_LAYOUT.md。
```

Gemini CLI的项目级配置草稿按当前版本支持格式合并到`.gemini/settings.json`，保留其他已有配置：

```json
{"context":{"fileName":["AGENTS.md"]}}
```

这两项是条件性方案，实际支持根AGENTS的平台只维护共同入口。共享正文中的路径说明采用项目相对路径，平台配置留在本项目；不修改全局权限、模型和服务配置。

待确认：拟执行时核对实际使用的平台版本及加载结果，决定是否需要Claude/Gemini CLI适配。
