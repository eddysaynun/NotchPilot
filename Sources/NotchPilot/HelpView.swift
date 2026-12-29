import SwiftUI

struct HelpView: View {
    let navigate: (SectionID) -> Void
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selection = topics[0].id

    private struct Topic: Identifiable {
        let id: String
        let symbol: String
        let destination: SectionID
        let steps: [String]

        init(_ title: String, _ symbol: String, _ destination: SectionID, _ steps: [String]) {
            id = title
            self.symbol = symbol
            self.destination = destination
            self.steps = steps
        }
    }

    private static let topics = [
        Topic("查看任务", "macbook", .display, [
            "将鼠标移到刘海中央或两侧展开面板。点击图钉可让面板保持展开，按 Esc 收起。",
            "切换「进行中」「已结束」或「已关注」筛选任务。点击任务返回原应用，点击右侧箭头查看详情。",
            "默认显示 3 行，滚动可查看更多。在「面板」里可以调整行数、收起尺寸和显示器。"
        ]),
        Topic("筛选工作台", "line.3.horizontal.decrease.circle", .sessions, [
            "按 ⌘F 搜索标题、提示词、最近回复、项目路径、账号、模型或会话 ID。用空格分隔关键词，按 ⌘R 刷新。",
            "点顶部数字筛选状态，点活动图中的柱子筛选时段。再点一次取消该条件。组合筛选时，点会话数旁的 × 全部清除。",
            "点击「最后活动」，依次切换到最近优先、最早优先和默认排序。排序会保存在本机。",
            "可以同时选择账号和状态。「活跃会话」包括进行中和待回复。待审批请求通过「待审批」单独打开。"
        ]),
        Topic("关注与详情", "star", .sessions, [
            "点会话左侧的星标，或右键选择「关注会话」。默认先显示待回复，再显示已关注的会话。",
            "点表头的星标只看已关注会话。关注会保存在本机，列表仍只显示近 24 小时有日志的会话。",
            "点行末的信息按钮查看详情。在「复制」菜单中选择提示词、回复节选、项目路径或会话 ID。"
        ]),
        Topic("接入 Agent", "point.3.connected.trianglepath.dotted", .integrations, [
            "在「接入」的「本机发现」中找到客户端，点击「添加」。如果没有列出，点「添加 Agent」选择配置目录。",
            "同一客户端有多个账号时，为每个账号选择独立的配置目录，并取一个容易识别的名称。",
            "开启「监控」，在客户端发起一次任务。若没有出现，检查目录里是否有最近 24 小时的会话日志。"
        ]),
        Topic("切换顶栏额度", "chart.bar", .integrations, [
            "在「接入 → 顶栏额度」选择账号。「自动」优先显示首个额度仍有效的账号。固定账号的额度到期后显示「待同步」。",
            "Codex 从日志读取额度。Claude Code 和 Hermes 需要启用额度同步。Claude Code 可保留原有状态栏，重开会话后生效。",
            "点击顶栏额度或 +N 查看全部账号。7d 表示 7 天周期，6d19h 表示距离重置还有 6 天 19 小时。"
        ]),
        Topic("周期与预警", "clock", .usage, [
            "顶栏默认显示已用比例最高的有效周期。在「用量」可改为优先显示 5 小时或 7 天。重置后缺少新数据的周期显示「待同步」。",
            "点击账号旁的图钉让顶栏优先显示该账号，再点一次恢复自动选择。",
            "默认已用 95% 时变色。三角标记表示同一账号的其他周期达到预警值，橙色 +N 表示其他账号达到预警值。可调整或关闭预警。"
        ]),
        Topic("处理审批", "checkmark.circle", .integrations, [
            "在「接入」里开启 Codex 或 Claude Code 的「审批」。应用会先备份配置。请避免同时启用其他审批工具。",
            "重启客户端，按提示核对并信任钩子。收到请求时，展开刘海并核对工具名称和参数。",
            "不确定是否允许时，选择「交回原应用」。超时或 NotchPilot 未运行时，也会交回原应用处理。"
        ]),
        Topic("调整通知", "bell", .notifications, [
            "打开「显示面板通知」，选择提醒事件。可开启「仅提醒已关注会话」或关闭结果摘要。",
            "在这里或右键菜单栏图标选择「暂停任务通知」。暂停期间仍会监控会话并处理审批。点击刘海的月亮图标可提前恢复，恢复后不会补发旧提醒。",
            "「停留时间」可选 3 到 60 秒或「手动关闭」。将鼠标停在通知上可暂停倒计时。",
            "点事件旁的纸飞机发送测试通知。点工作台右上角的时钟查看最近 30 条任务通知，点击一条可跳转。退出应用后记录清空。"
        ]),
        Topic("免打扰与静音", "moon", .notifications, [
            "打开「每日免打扰」，设置本地开始和结束时间。可以跨午夜，时间相同时不生效。",
            "手动暂停和每日免打扰可连续生效。点击「立即恢复」或刘海里的月亮可跳过本次暂停，保留以后的计划。",
            "在工作台或刘海面板右键选择「静音此会话」。即使已关注，也不再弹出任务通知或播放任务提示音。右键可恢复，也可在「通知」里点「全部恢复」。",
            "审批仍会送达。要单独关闭审批声音，请在「声音」里把「待审批」设为「静音」。"
        ]),
        Topic("选择提示音", "speaker.wave.2", .sound, [
            "打开「提醒音」，或点击刘海面板的扬声器。点音效名称展开列表，点播放图标试听，点名称选用。试听不需要开启提醒音。",
            "每个事件可跟随默认、单独选音或静音。「使用推荐搭配」为五类事件分配不同的声音。只将事件设为静音仍会显示通知。",
            "点击「打开声音文件夹」，将最长 10 秒、最大 8 MB 的 WAV、AIFF、CAF、MP3 或 M4A 音频放入 ~/Library/Sounds。切回应用，在「我的音效」里选用。",
            "如果已选文件被移走，实际提醒会暂用 Pop。放回同名文件即可恢复。"
        ]),
        Topic("隐藏会话内容", "eye.slash", .general, [
            "共享屏幕前，右键菜单栏图标或在「通用」里开启「隐藏会话内容」。标题、项目和正文会隐藏，工作台清空搜索词，之后只匹配账号。",
            "隐私模式用短标识区分会话，隐藏复制和打开项目目录的入口。点击会话仍会切换到原应用。",
            "手动打开审批时仍会显示待审参数。请在结束共享后再查看敏感请求。"
        ]),
        Topic("更新应用", "arrow.triangle.2.circlepath", .about, [
            "在「关于」里点「检查更新」，或从菜单栏图标的右键菜单手动检查。",
            "开启「自动更新」后，应用每天检查并在后台下载新版，验证 Sparkle 签名后在退出时安装。关闭管理窗口不会退出应用。",
            "先完成待审批请求。手动升级时，请替换原位置的应用，以保持审批和状态栏命令有效。"
        ]),
        Topic("排查问题", "waveform.path.ecg", .diagnostics, [
            "悬停没有反应时，检查「通用」里的「悬停展开」和「面板」里的显示器选择。也可从菜单栏右键展开面板。",
            "任务没有更新时，确认账号监控已开启，然后点击工作台右上角的刷新按钮。",
            "「诊断」显示日志文件数量、读取问题、跳过的异常记录和合并的重复会话。导出报告后，请先检查内容再分享。"
        ])
    ]

    private var results: [Topic] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.topics.filter { topic in
            term.isEmpty || ([topic.id, topic.destination.rawValue] + topic.steps)
                .contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        let matches = results
        let selected = matches.first { $0.id == selection } ?? matches.first
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("使用说明").font(.headline)
                Spacer()
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索使用说明", text: $query,
                              prompt: Text("搜索使用说明").foregroundColor(palette.fg.opacity(0.62)))
                        .textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("清空搜索")
                    }
                }.padding(7).frame(width: 198).background(palette.fg.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 20).frame(height: 60)
            Divider()
            if let selected {
                HStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(matches) { topic in
                                Button { selection = topic.id } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: topic.symbol).frame(width: 18)
                                        Text(topic.id)
                                        Spacer()
                                    }.padding(.horizontal, 10).frame(height: 35)
                                        .background(palette.accent.opacity(topic.id == selected.id ? 0.11 : 0),
                                                    in: RoundedRectangle(cornerRadius: 8))
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }.padding(12)
                    }.scrollBounceBehavior(.basedOnSize).frame(width: 174)
                    Divider()
                    VStack(alignment: .leading, spacing: 18) {
                        Text(selected.id).font(.system(size: 19, weight: .semibold))
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                ForEach(selected.steps.indices, id: \.self) { index in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text(String(index + 1)).font(.system(size: 11, weight: .semibold))
                                            .frame(width: 19, height: 19).background(palette.fg.opacity(0.08), in: Circle())
                                        Text(selected.steps[index]).lineSpacing(4).textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        }.id(selected.id).scrollBounceBehavior(.basedOnSize)
                        Button {
                            dismiss()
                            navigate(selected.destination)
                        } label: {
                            Label("前往「" + selected.destination.rawValue + "」", systemImage: "arrow.right.circle")
                        }.buttonStyle(.plain).foregroundStyle(palette.accent)
                    }.padding(24)
                }
            } else {
                ContentUnavailableView("未找到相关说明", systemImage: "magnifyingglass")
            }
        }
        .frame(width: 640, height: 424)
        .foregroundStyle(palette.fg).background(palette.bg).tint(palette.accent)
    }
}
