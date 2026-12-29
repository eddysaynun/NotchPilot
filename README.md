# NotchPilot

macOS 14+ 的原生 SwiftUI / AppKit 刘海面板。用本地日志监控 Codex A、Codex B 和 Claude Code。无需登录、订阅或网络服务。

<img src="docs/list.png" width="458" alt="示例会话和已用额度">

## 工作台

“会话活动”按半小时统计写入日志的不同会话数。最近 48 个时间段包含当前时段。将指针移到柱子上可以查看时段起点和活跃会话数。

<img src="docs/sessions.png" width="840" alt="示例工作台">


点击菜单栏的导航指针或刘海面板的齿轮打开。右键菜单栏图标可快速展开、刷新或退出。关闭管理窗口后仍会监控会话。

- **偏好设置 → 通用、面板** 可调整悬停延迟、隐私、收起尺寸、面板行数和显示器。
- **工作台** 支持按标题、项目和账号筛选。点击会话尝试返回对应应用。
- **接入** 可按账号分别开关日志监控和审批接入。关掉监控会清除该账号在内存中的会话，保留原日志。
- **通知、声音** 可调整提醒事件和时长，发送本地测试通知，选择系统音效并试听。
- **用量** 可切换已用和剩余百分比，也可隐藏刘海面板的额度栏。
- **快捷键** 可更换展开快捷键或关闭。**诊断** 可检查本机服务和导出仅含版本、会话数量与接入状态的文本报告。

## 外观

默认使用 Monochrome 黑白主题和紧凑刘海。菜单栏导航指针 → 偏好设置 → 外观，可以设置跟随系统、浅色、深色、高对比度、字体和配色。切换预设会清除自定义颜色。工作台跟随所选模式，刘海保留黑底并使用主题的深色配色。警告和错误单独着色。

内置预设选取下列公开色板的代表色并适配 macOS 控件。它们由 NotchPilot 实现，未经各项目官方发布或认证。

[Catppuccin](https://catppuccin.com/palette/) · [Everforest](https://github.com/sainnhe/everforest/blob/master/autoload/everforest.vim) · [GitHub](https://github.com/primer/github-vscode-theme) · [Gruvbox](https://github.com/morhetz/gruvbox/blob/master/colors/gruvbox.vim) · [Nord](https://www.nordtheme.com/docs/colors-and-palettes/) · [Solarized](https://ethanschoonover.com/solarized/)

## 使用

- 将鼠标移入刘海展开，移开后收起。点击收起状态的刘海或按 ⌃⌥I 固定面板。点击固定面板左上角的导航指针或再次按快捷键收起。
- 点击会话尝试返回对应应用。右侧箭头可查看提示词、最近回复节选、上下文估算、项目目录和会话 ID。
- 底部默认显示最近一次报告的已用额度。点击查看额度窗口及重置时间。
- 菜单栏导航指针和面板齿轮可设置提醒、声音、隐私、显示器、登录启动、审批接入，也可退出应用。登录启动、提示音和审批接入默认关闭。

## 监控范围

| 来源 | 路径 | 返回会话 |
| --- | --- | --- |
| Codex A | `~/.codex/sessions` | 按进程定向发送 Codex 会话链接 |
| Codex B | `~/.codex-b/sessions` | 用启动参数中的 `/.codex-b/desktop-data` 区分实例 |
| Claude Code | `~/.claude/projects` | 尝试激活正在运行的终端 |

读取 24 小时内更新的 JSONL 和 Codex 的 `session_index.jsonl`。约每 1.6 秒增量读取，约每 25 秒重新发现旧日期目录中恢复的会话。运行中的会话连续 15 分钟没有日志时标记为「无更新」。额度跟随 token_count 事件变化。上下文百分比按最近一次请求的 token 总量估算。

日志格式会随客户端版本变化。首次启动和休眠后可能需要几秒同步。脚本调用、挂起和部分异步提问未必有明确的等待或完成事件。Codex 的会话跳转依赖桌面端接受链接，可能只激活窗口。B 未运行时先打开本机的 ChatGPT B 启动器。终端暂不定位具体标签页。未实现原版所有代理、手机转发和远程通知。

## 可选审批

先在其他同类工具中停用对应的审批接入，避免两个处理程序对同一请求作出决定。再点菜单栏导航指针，进入「接入」，在「审批接入」下按账号启用。请保持应用路径不变。修改前在配置文件旁生成带 UUID 的备份。关闭相应审批开关可移除本应用写入的配置，其他工具的配置保留。

- Codex 在各自目录的 `hooks.json` 中注册 PermissionRequest。重启客户端，并在客户端中审核、信任钩子。只在客户端确实发起权限请求时生效。不会自动修改信任或权限策略。
- Claude Code 在 `~/.claude/settings.json` 注册 PermissionRequest 和限定 AskUserQuestion 的 PreToolUse。重新打开会话生效。支持多选和自由输入。
- 钩子通过当前用户的临时目录下的 Unix socket 通信，校验进程用户和可执行文件路径。仅在用户点击确认后返回一次性允许。应用未运行、请求超过 128 KiB、超时 55 秒或点击「交回原应用」时不返回决定。审批内容只在内存中处理。
- 隐私模式隐藏会话标题、项目名和正文。手动打开审批时仍显示待审参数，以便核对。

接口参考 [Codex Hooks](https://developers.openai.com/codex/hooks/) 和 [Claude Code Hooks](https://code.claude.com/docs/en/hooks)。

## 构建与验证

安装 Apple Command Line Tools，使用 Swift 5.10 或更新版本。无需第三方包。检查程序使用临时目录和独立的测试套接字，默认不访问真实日志。

```sh
swift run -c release PilotChecks
swift run -c release PilotChecks --live
./scripts/build.sh --install
```

使用 `--install` 会退出旧版本，替换并启动 `~/Applications/NotchPilot.app`。不带参数运行 `./scripts/build.sh` 只生成 `dist/NotchPilot.zip`，构建目录不会保留第二份应用。应用使用本地 ad hoc 签名，仅用于本机。卸载前若启用了审批或登录启动，请在管理窗口中关闭它们。使用示例数据重新生成截图可执行以下命令。

```sh
.build/release/NotchPilot --preview docs
```
