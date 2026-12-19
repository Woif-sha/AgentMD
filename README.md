# AgentMD

AgentMD 用一个仓库维护 Codex、Claude Code 和 WorkBuddy 的全局指令。公共行为写在同一份 `AGENTS.md` 中，细分规则放进 `global/rules/`，Windows 客户端和 Linux 服务器各自使用合适的分支与脚本。

它主要解决两个问题：一是避免在多个 Agent 配置目录里重复修改同一条规则；二是当本地指令文件已经包含其他来源的内容时，只同步 AgentMD 管理的部分，不覆盖其余内容。

## 从哪个分支开始

仓库维护两个使用分支：

| 分支 | 适用环境 | 内容 |
| --- | --- | --- |
| `main` | Windows、本地客户端 | 公共规则和 PowerShell 脚本 |
| `server` | Linux、服务器 | 服务器专用规则和 Bash 脚本 |

Windows 用户从 `main` 开始，Linux 服务器使用 `server`。公共规则先在 `main` 中维护；服务器是否采纳一项公共改动，取决于服务器环境是否需要它。

## 仓库结构

```text
AgentMD/
├─ global/
│  ├─ AGENTS.md          全局指令的唯一内容源
│  ├─ CLAUDE.md          指向 AGENTS.md 的软链接
│  └─ rules/             按主题分类的详细规则
├─ scripts/
│  ├─ managed-files.ps1  安装和校验共用的文件清单与区块处理逻辑
│  ├─ install-links.ps1  首次安装与后续同步
│  ├─ validate-links.ps1 检查安装状态和文档链接
│  └─ validate-isolated-links.ps1 在临时用户目录中验证并自动清理
├─ AGENTS.md             维护本仓库时使用的规则
└─ CLAUDE.md             指向根目录 AGENTS.md 的软链接
```

`AGENTS.md` 是每一层的内容源。对应的 `CLAUDE.md` 只负责让 Claude Code 读取同一份内容，不维护副本。只有需要同步到用户目录的 `global/AGENTS.md` 使用 `AGENTMD_START/END` 标记。

全局文件保留每次任务都需要的约定，以及读取详细规则的触发条件。编码、范围控制和 Git 交付等较长说明集中在 `global/rules/`。

Claude Code 会在启动时加载 `~/.claude/rules/` 下没有 `paths` 条件的规则。当前安装的规则均没有此条件，因此 Claude 端会自动加载这些详细规则；入口中的任务条件不改变宿主的加载时机。[Claude Code 官方说明](https://code.claude.com/docs/en/memory#organize-rules-with-clauderules)

## 安装位置

在 `main` 分支使用 PowerShell 7 运行安装脚本。

```powershell
.\scripts\install-links.ps1
```

脚本会处理以下位置：

| 用户目录 | 仓库来源 |
| --- | --- |
| `%USERPROFILE%\.codex\AGENTS.md` | `global/AGENTS.md` |
| `%USERPROFILE%\.workbuddy\rules\AGENTS.md` | `global/AGENTS.md` |
| `%USERPROFILE%\.claude\CLAUDE.md` | `global/CLAUDE.md` |
| `%USERPROFILE%\.codex\rules\*.md` | `global/rules/*.md` |
| `%USERPROFILE%\.claude\rules\*.md` | `global/rules/*.md` |

每个客户端的全局指令入口都是独立普通文件。首次安装时，脚本为缺失的入口写入公共规则，为缺失的辅助规则创建软链接。

## 独立指令文件

各客户端的 CLI、MCP 和用户可以在自己的入口中追加内容。同步脚本只替换下面两个标记之间的公共规则。没有其他内容时，整个文件与 `global/AGENTS.md` 一致。

```markdown
<!-- AGENTMD_START -->
...AgentMD 管理的全局指令...
<!-- AGENTMD_END -->
```

安装脚本会把指向预期仓库文件的旧软链接转成独立副本，并拆分硬链接。拆分时，各副本都保留原有的区块外内容。请在迁移后检查各客户端继承的工具指令，按实际安装情况清理。后续写入只影响当前客户端。

WorkBuddy 的 `rules/` 目录中只管理 `AGENTS.md`。

如果普通文件没有完整标记、标记重复或顺序错误，脚本会停止。指向未知位置的软链接也不会被接管。这些情况需要先由用户确认文件的实际归属。

`rules/*.md` 的文件名和完整内容由 AgentMD 管理。它们如果变成普通文件，同步脚本会原位更新内容，但仍保留普通文件形态。

## 更新与验证

修改 `global/AGENTS.md` 或 `global/rules/` 后，再次运行安装脚本：

```powershell
.\scripts\install-links.ps1
```

其他电脑拉取更新后，也需重新运行安装脚本。

随后验证仓库链接、独立指令文件、辅助规则以及 Markdown 内的本地路径。

```powershell
.\scripts\validate-links.ps1
```

需要在隔离的临时用户目录中验证安装时，使用专用入口：

```powershell
.\scripts\validate-isolated-links.ps1
```

隔离测试在 `%TEMP%` 下复制规则源，验证全新安装、旧链接迁移、客户端独立写入、仅大小写变化的同步和重复安装。测试结束时清理临时目录。

验证会拒绝用户级指令入口的软链接和硬链接，并区分大小写核对公共规则。仓库内的两个 `CLAUDE.md` 仍须是软链接。

如果同步失败，先看错误中指出的具体文件，再检查：

- 文件是否缺少 `AGENTMD_START/END` 标记；
- 同一个标记是否出现多次；
- 软链接是否指向另一个位置；
- Rules 普通文件是否尚未同步到当前版本。

同步脚本不会在这些情况中猜测用户意图。

## 规则来源

AgentMD 从上游仓库和官方文档中吸收适用的规则。表格固定仓库的审阅 revision，记录文档的查阅日期，以及实际整合建议的 AgentMD 提交。研究笔记保存在本地 `research/` 目录，不进入 Git，也不从 README 链接。

| 来源 | 审阅版本 | 状态 | 对 AgentMD 的影响 | AgentMD 提交 |
| --- | --- | --- | --- | --- |
| [`lili-luo/aicoding-cookbook`](https://github.com/lili-luo/aicoding-cookbook) | [`beb8270`](https://github.com/lili-luo/aicoding-cookbook/commit/beb82701534bc4043fc0f136a3622cbc24547409) | 初始采用，后续整理并复审 | 形成可观察失败、根因修复、结构性工作、有限计划和 Agent 执行规则的初稿；要求关键结论回查权威实现，声明不超出证据能力 | [`f72b8db`](https://github.com/Woif-sha/AgentMD/commit/f72b8dbbe81054530dfec8e68fef11707176aa32)、[`cb36920`](https://github.com/Woif-sha/AgentMD/commit/cb36920dabf1158e5d5e74e89a043de65c8da085) |
| [`multica-ai/andrej-karpathy-skills`](https://github.com/multica-ai/andrej-karpathy-skills)（原 `forrestchang/andrej-karpathy-skills`） | [`2c60614`](https://github.com/multica-ai/andrej-karpathy-skills/commit/2c606141936f1eeef17fa3043a72095b4765b9c2) | 调整后采用 | 引入先思考、保持简单、限制改动范围和按目标验证四项原则 | [`b7e2d8c`](https://github.com/Woif-sha/AgentMD/commit/b7e2d8c0eb928b9e84e5ced95d5b5f24154a7492) |
| [`LB623/no-negative-echo`](https://github.com/LB623/no-negative-echo) | [`eba9f1d`](https://github.com/LB623/no-negative-echo/commit/eba9f1d2b4c19e699786a49427189988ad6d8d65) | 调整后采用 | 要求制品、提交、PR 和交接说明只描述最终接受的状态 | [`9f422e8`](https://github.com/Woif-sha/AgentMD/commit/9f422e8b5fe83b89773401cc1d0bcb808f1906e0) |
| [`lennney/stop-that-shit`](https://github.com/lennney/stop-that-shit) | [`32fff44`](https://github.com/lennney/stop-that-shit/commit/32fff44ecea4754e1579be8fa56aca57a76b391a) | 调整后采用，已复审 | 明确回答、解释、审查、状态报告和诊断请求默认只读；以真实需求和既有保证判断校验必要性，移除哈希的成本替代限制 | [`d56b7e1`](https://github.com/Woif-sha/AgentMD/commit/d56b7e1965afb60c0b7f05c5045afe9a663099fa)、[`d6efee7`](https://github.com/Woif-sha/AgentMD/commit/d6efee771e72cb3238a9586bd74f23a938b7f391) |
| [`conorbronsdon/avoid-ai-writing`](https://github.com/conorbronsdon/avoid-ai-writing) | [`a465548`](https://github.com/conorbronsdon/avoid-ai-writing/commit/a465548fe813969dc7006c2e042efa305c09c96f) | 调整后采用，已复审 | 引入结论先行、信息密度、按内容组织、以事实承载强调和保留作者事实与声音边界的写作规则 | [`5339754`](https://github.com/Woif-sha/AgentMD/commit/533975453d7a81cf0494a9699c257c8766770b52)、[`285a5f3`](https://github.com/Woif-sha/AgentMD/commit/285a5f3d9f155816574ae6d2d473a0df40c2fa3e) |
| [`cursor/plugins`](https://github.com/cursor/plugins) | [`6e359ce`](https://github.com/cursor/plugins/commit/6e359ce0aba9e927914d8a940510aa2ef66a8f23) | 调整后采用，已复审 | 要求精简时保留必要行动者和关系，并用实际机制、输入输出、失败条件、决策或测量结果约束项目文档和交接；补充测试有效性与性能测量证据要求 | [`b1fae26`](https://github.com/Woif-sha/AgentMD/commit/b1fae26635dad9d83adde74e4d92195632e102b0)、[`d6efee7`](https://github.com/Woif-sha/AgentMD/commit/d6efee771e72cb3238a9586bd74f23a938b7f391) |
| [OpenAI GPT-6 Astra 模型指南](https://developers.openai.com/api/docs/guides/latest-model?model=gpt-6-astra) | 2026-09-16 查阅 | 调整后采用 | 先用上下文和证据解决普通不确定性，仅在缺少用户信息、无法确定预期结果时提问 | [`6919de2`](https://github.com/Woif-sha/AgentMD/commit/6919de2bc8b229eefa237b3267eb8d0ce3fba325) |
| [Eric Provencher：Rethinking skills and prompts for GPT-6 Astra](https://developers.openai.com/blog/rethinking-skills-and-prompts-for-gpt-6-astra) | 2026-09-11 发布，2026-09-16 查阅 | 调整后采用 | 将版本发布流程独立为单独规则文件，缩短常规 Git 交付规则 | [`6919de2`](https://github.com/Woif-sha/AgentMD/commit/6919de2bc8b229eefa237b3267eb8d0ce3fba325) |
| [Claude Code 规则加载文档](https://code.claude.com/docs/en/memory#organize-rules-with-clauderules) | 2026-11-13 查阅 | 采用机制说明 | 明确无 `paths` 条件的用户级规则在启动时加载，区分文件分类与任务级加载 | [`d6efee7`](https://github.com/Woif-sha/AgentMD/commit/d6efee771e72cb3238a9586bd74f23a938b7f391) |

只读审阅保存在本地研究记录中。实际整合后，再用一手证据更新来源台账，并填写准确的 AgentMD 整合提交。
