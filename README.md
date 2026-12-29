# NotchPilot

macOS 14+ 的原生 SwiftUI / AppKit 刘海面板。通过本地日志监控多个 Agent 和账号。默认仅在本机运行，无需登录。

<img src="docs/list.png" width="458" alt="示例会话和已用额度">

## 安装与更新

Apple 芯片 Mac 可从 [GitHub Releases](https://github.com/eddysaynun/NotchPilot/releases/latest) 下载 DMG 和 SHA-256 文件。按发布说明完成校验后，打开 DMG，将 NotchPilot.app 拖到窗口中的「应用程序」文件夹。复制完成后，推出磁盘映像，从「应用程序」中打开 NotchPilot。

也可以从源码安装。需要 macOS 14+ 和带 Swift 6 的 Xcode 或 Command Line Tools。首次构建会通过 SwiftPM 下载锁定版本的 Sparkle。

```sh
git clone https://github.com/eddysaynun/NotchPilot.git
cd NotchPilot
make install
```

`make install` 运行检查并替换、启动 `~/Applications/NotchPilot.app`。从源码升级可在干净的 main 分支执行 `make update`，只允许快进拉取。升级前请处理待审批请求。

「偏好设置 → 关于」可手动检查更新或开启「自动更新」。默认关闭。开启后 Sparkle 每天检查一次，后台下载经签名的正式版，正常退出时安装。待审批时暂缓升级。更新请求访问 GitHub，不发送会话日志或账号额度。Sparkle 使用内置公钥验证更新清单和安装包。应用内升级面向 Apple 芯片，Intel Mac 可从源码更新。

[版本记录](https://github.com/eddysaynun/NotchPilot/releases) · [发布流程](docs/updates.md) · [MIT 许可](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)

在工作台右上角的「更多」菜单或「偏好设置 → 关于」中打开「使用说明」。可离线搜索操作步骤，直接跳转到相应设置。

## 工作台

“会话活动”按半小时统计写入日志的不同会话数。最近 48 个时间段包含当前时段。将指针移到柱子上可以查看时段起点和活跃会话数。

<img src="docs/sessions.png" width="840" alt="示例工作台">


点击菜单栏的导航指针或刘海面板的齿轮打开。右键菜单栏图标可快速展开、刷新或退出。关闭管理窗口后仍会监控会话。

- **偏好设置 → 通用、面板** 可调整悬停延迟、隐私、收起尺寸、面板行数和显示器。默认显示最多 3 行，可选 3–7 行，更多会话可滚动查看。
- **工作台** 支持按标题、项目和账号筛选。点击会话尝试返回对应应用。
- **接入** 可添加、修改和移除账号，按账号分别开关日志监控和审批。关掉监控会清除该账号在内存中的会话，保留原日志。
- **通知、声音** 可调整提醒事件和时长，发送本地测试通知，选择系统音效并试听。
- **用量** 可切换已用和剩余百分比，也可隐藏刘海面板的额度栏。
- **快捷键** 可更换展开快捷键或关闭。**诊断** 可检查本机服务和导出仅含版本、会话数量与接入状态的文本报告。

## 外观

默认使用 NotchPilot 主题和紧凑刘海。工作台跟随系统在墨黑和雾白之间切换，也可选择烟灰色的 Smoke。两套主题都采用雾面玻璃效果。升级会保留已保存的主题和自定义配色。

在菜单栏导航指针 → 偏好设置 → 外观中，可选择浅色、深色或跟随系统，调整高对比度、字体和配色。切换预设会清除自定义颜色。点击「恢复默认外观」可切回 NotchPilot。刘海保留黑底并使用主题的深色配色。警告和错误单独着色。

内置预设选取下列公开色板的代表色并适配 macOS 控件。它们由 NotchPilot 实现，未经各项目官方发布或认证。

[Catppuccin](https://catppuccin.com/palette/) · [Everforest](https://github.com/sainnhe/everforest/blob/master/autoload/everforest.vim) · [GitHub](https://github.com/primer/github-vscode-theme) · [Gruvbox](https://github.com/morhetz/gruvbox/blob/master/colors/gruvbox.vim) · [Nord](https://www.nordtheme.com/docs/colors-and-palettes/) · [Solarized](https://ethanschoonover.com/solarized/)

## 使用

- 将鼠标移到刘海中央、下缘或两侧即可展开，移开后自动收起。点击收起的面板、从菜单展开或按 ⌃⌥I 都不会自动固定。用快捷键或菜单展开后有 3 秒时间移入面板。点图钉可固定或取消固定，再按快捷键或 Esc 收起。审批页会保持展开，方便处理请求。
- 点击会话尝试返回对应应用。右侧箭头可查看提示词、最近回复节选、上下文估算、项目目录和会话 ID。
- 顶栏显示账号、额度周期、百分比和重置倒计时，例如 `7d` 表示 7 天周期，`6d19h` 表示距离重置还有 6 天 19 小时。到期后显示「待同步」，收到新的额度数据后更新。
- 在「接入 → 顶栏额度」选择优先显示的账号。默认「自动」按接入顺序显示首个有额度数据的账号。所选账号暂停监控或暂无额度数据时暂用自动选择，恢复后切回。其余有额度数据的账号以 `+N` 标记。点击额度或 `+N` 查看全部账号的额度。额外账号有任一周期已用达 95% 时，`+N` 会变为橙色。没有额度数据的 Agent 仍可显示任务。
- 菜单栏导航指针和面板齿轮可设置提醒、声音、隐私、显示器、登录启动、审批接入，也可退出应用。登录启动、提示音和审批接入默认关闭。

## 接入 Agent

在「接入」的「本机发现」中点「添加」即可开启监控。其他安装位置可通过「添加 Agent」选择客户端和配置目录。同一客户端可添加多个账号，每个账号使用独立目录。账号行末的菜单可以编辑名称、更换目录、打开访达或移除接入。移除会保留本地文件。更换目录或移除前，先关闭该账号的审批并处理剩余请求。

| 客户端 | 默认配置目录 | 读取范围 |
| --- | --- | --- |
| Codex | `~/.codex`、`~/.codex-b` | `sessions` 中的 JSONL 和会话索引 |
| Claude Code | `~/.claude` | `projects/<项目>/<ID>.jsonl` |
| Cursor | `~/.cursor` | `projects/<项目>/agent-transcripts` 下的 JSONL |
| Hermes | `~/.hermes` | `sessions/*.jsonl` |
| [Gemini CLI](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/session-management.md) | `~/.gemini` | `tmp/<项目>/chats/session-*.jsonl` 或 JSON |
| [Copilot CLI](https://github.com/github/copilot-sdk/blob/main/docs/features/streaming-events.md) | `~/.copilot` | `session-state/<ID>/events.jsonl` |
| Pi | `~/.pi/agent` | `sessions/<项目>/*.jsonl` |
| [OpenClaw](https://docs.openclaw.ai/cli/doctor/sqlite-maintenance) | `~/.openclaw` | 仅 `agents/<Agent>/sessions/*.jsonl`，不读取 SQLite |

除原有的 Codex 和 Claude Code 接入外，发现新目录后需要手动添加。日志格式决定可见信息。仅提供消息记录的客户端会根据用户消息、工具调用与回复推断状态，无法保证每次都能识别任务结束。只有 Codex 和 Claude Code 有审批开关。

## 额度同步

「接入 → 顶栏额度」列出所有已接入账号。可直接选择标有「启用同步…」的账号，确认后启用并优先显示。也可在账号行末的菜单中单独开关同步。暂停监控时不再接收该账号的额度。

- **Codex** 随会话日志更新，无需额外设置。
- **Claude Code** 使用[状态栏提供的额度](https://code.claude.com/docs/en/statusline)。启用时备份并更新该账号的 `settings.json`。如已有命令型状态栏，NotchPilot 提取额度后会把原始输入交给原命令显示。关闭同步时仅移除 NotchPilot 部分，保留其他设置。重开 Claude Code 会话后，支持的订阅在收到响应后可同步 5 小时及 7 天额度。只有额度和重置时间通过本机连接发送给 NotchPilot，无需开启审批。
- **Hermes** 启用后每 5 分钟运行一次 `hermes usage --json`，由 Hermes 使用该账号的配置访问服务商。点击工作台刷新可立即重试。需要支持此命令的 Hermes 版本和提供 5 小时或每周额度的服务商。余额和单模型限制不会计入账号额度。
- **仅会话** 表示当前只监控任务，不能作为顶栏额度来源。没有额度时不会用 token 数或上下文占比代替。

## 任务通知

默认停留 10 秒。升级时将旧的 5 秒设置调整为 10 秒，可在「偏好设置 → 通知」重新选择 3–60 秒或「手动关闭」。鼠标悬停时暂停，移开后至少保留 3 秒。点击正文跳转，点击右侧关闭按钮查看下一条。多个任务的提示按顺序显示。展开面板时直接查看会话状态。

完成、待回复、出错、中断可独立开关和测试。「显示结果摘要」控制提示中的简短内容。隐私模式下隐藏标题、项目和正文。

## 监控范围

读取 24 小时内更新的 JSONL 和 Codex 的 `session_index.jsonl`。约每 1.6 秒增量读取，约每 25 秒重新发现旧日期目录中恢复的会话。运行中的会话连续 15 分钟没有日志时标记为「无更新」。Codex 额度跟随 token_count 事件变化。上下文百分比按最近一次请求的 token 总量估算。

日志格式会随客户端版本变化。首次启动和休眠后可能需要几秒同步。脚本调用、挂起和部分异步提问未必有明确的等待或完成事件。Codex 的会话跳转依赖桌面端接受链接，可能只激活窗口。B 未运行时先打开本机的 ChatGPT B 启动器。终端暂不定位具体标签页。暂不支持手机转发和远程通知。

## 可选审批

先在其他同类工具中停用对应的审批接入，避免两个处理程序对同一请求作出决定。再点菜单栏导航指针，进入「接入」，在对应账号的「审批」列启用。请保持应用路径不变。修改前在配置文件旁生成带 UUID 的备份。关闭相应审批开关可移除本应用写入的配置，其他工具的配置保留。

- Codex 在各自目录的 `hooks.json` 中注册 PermissionRequest。重启客户端，并在客户端中审核、信任钩子。只在客户端确实发起权限请求时生效。不会自动修改信任或权限策略。
- Claude Code 在各自目录的 `settings.json` 注册 PermissionRequest 和限定 AskUserQuestion 的 PreToolUse。重新打开会话生效。支持多选和自由输入。
- 钩子通过当前用户的临时目录下的 Unix socket 通信，校验进程用户和可执行文件路径。仅在用户点击确认后返回一次性允许。应用未运行、请求超过 128 KiB、超时 55 秒或点击「交回原应用」时不返回决定。审批内容只在内存中处理。
- 隐私模式隐藏会话标题、项目名和正文。手动打开审批时仍显示待审参数，以便核对。

接口参考 [Codex Hooks](https://developers.openai.com/codex/hooks/) 和 [Claude Code Hooks](https://code.claude.com/docs/en/hooks)。

## 构建与验证

| 命令 | 用途 |
| --- | --- |
| `make test` | 运行发布流程测试和使用模拟日志的核心检查 |
| `make build` | 生成本地签名的 `dist/NotchPilot.zip` |
| `make dmg` | 生成仅供本机测试的 `-local.dmg` 和 SHA-256 文件 |
| `make test-updates` | 在 Apple 芯片 Mac 上用临时密钥、本机服务和一次性 App 验证自动升级 |

正式发布由 [GitHub Actions](https://github.com/eddysaynun/NotchPilot/actions/workflows/release.yml) 完成。`make release-check` 和 `make publish` 仅触发云端验证和发布。详见[发布流程](docs/updates.md)。

如需检查本机真实日志，运行 `swift run -c release PilotChecks --live`。构建后可用 `.build/release/NotchPilot --preview docs` 从示例数据生成截图。

卸载前请在管理窗口中关闭审批、Claude Code 额度同步和登录启动，再移除应用。

## 许可

Copyright © 2026 NotchPilot contributors. [MIT License](LICENSE).

应用内的「关于 → 开源许可」包含项目许可、第三方声明和 Sparkle 随附的完整许可。
