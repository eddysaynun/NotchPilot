import AppKit
import SwiftUI
import PilotCore

struct IntegrationsView: View {
    @ObservedObject var model: Model
    @Environment(\.palette) private var palette
    @State private var renaming: Agent?
    @State private var name = ""
    @State private var removing: Agent?

    var body: some View {
        HStack {
            if !model.prefs.agents.isEmpty {
                let reports = model.usage
                TimelineView(.explicit(quotaRefreshDates(for: reports.flatMap(\.limits)))) { clock in
                    quotaMenu(reports, at: clock.date)
                }
            }
            Spacer()
            Menu {
                ForEach(Client.allCases, id: \.self) { client in
                    Button(client.rawValue + "…") { choose(client) }
                }
            } label: {
                Label("添加 Agent", systemImage: "plus")
            }.fixedSize().controlSize(.regular)
        }
        .alert("重命名账号", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        ), presenting: renaming) { agent in
            TextField("账号名称", text: $name)
            Button("取消", role: .cancel) {}
            Button("保存") { save(agent.client, name: name, root: agent.root(), replacing: agent) }
        }
        .alert("移除“\(removing?.name ?? "")”？", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { agent in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
                if model.canDetach(agent) { model.prefs.replace(agent, with: nil) }
            }
        } message: { _ in
            Text("仅从 NotchPilot 移除，保留本地配置和会话日志。")
        }
        if model.prefs.agents.isEmpty && model.candidates.isEmpty {
            ContentUnavailableView("尚未接入账号", systemImage: "person.crop.circle.badge.plus")
                .frame(minHeight: 190)
        } else if !model.prefs.agents.isEmpty {
            GroupBoxView {
                HStack(spacing: 12) {
                    Text("Agent / 账号").frame(maxWidth: .infinity, alignment: .leading)
                    Text("近 24 小时").frame(width: 88, alignment: .trailing)
                    Text("监控").frame(width: 64)
                    Text("审批").frame(width: 64)
                    Color.clear.frame(width: 28)
                }.font(.caption).foregroundStyle(palette.secondary).frame(height: 36)
                ForEach(model.prefs.agents) { agent in
                    Divider()
                    accountRow(agent)
                }
            }
        }
        if !model.candidates.isEmpty {
            GroupBoxView("本机发现") {
                ForEach(model.candidates) { agent in
                    if agent.id != model.candidates.first?.id { Divider() }
                    HStack(spacing: 12) {
                        Text(agent.name).fontWeight(.medium)
                        Text((agent.root().path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("添加") { save(agent.client, name: agent.name, root: agent.root()) }.controlSize(.regular)
                    }.frame(minHeight: 46)
                }
            }
        }
        if !model.bridgeReady {
            Label("审批服务不可用，请检查诊断页", systemImage: "exclamationmark.triangle").foregroundStyle(palette.warning)
        }
    }

    private func quotaMenu(_ reports: [Session], at now: Date) -> some View {
        let preferred = model.prefs.agents.first { $0.id == model.prefs.quotaAccountID }
        return HStack(spacing: 7) {
            Text("顶栏额度")
            Menu {
                Button {
                    model.prefs.quotaAccountID = nil
                } label: {
                    if preferred == nil { Label("自动", systemImage: "checkmark") } else { Text("自动") }
                }
                Divider()
                ForEach(model.prefs.agents) { agent in
                    let paused = model.prefs.disabled.contains(agent.id)
                    let enabled = model.quotaEnabled(agent)
                    let available = enabled || agent.client == .claude || agent.client == .hermes
                    let limits = reports.first { $0.agent == agent }?.limits ?? []
                    let limit = model.prefs.quotas.selected(from: limits, at: now)
                    let status: String = {
                        if paused { return "已暂停" }
                        if !available { return "仅会话" }
                        if !enabled { return "启用同步…" }
                        if model.querying.contains(agent.id) { return "查询中" }
                        if let error = model.quotaErrors[agent.id] { return error }
                        if let limit, !limit.expired(at: now) { return limit.shortWindow + " " + (model.prefs.remaining ? "剩余 " : "已用 ") + model.prefs.percent(limit) }
                        return "待同步"
                    }()
                    let title = agent.name + "   ·   " + status
                    Button {
                        guard enabled || model.changeQuotaSync(agent, enable: true) else { return }
                        model.prefs.quotaAccountID = agent.id
                    } label: {
                        if preferred == agent { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }.disabled(paused || !available)
                }
            } label: {
                Text(preferred?.name ?? "自动").lineLimit(1).truncationMode(.middle)
            }.controlSize(.regular).frame(maxWidth: 175).fixedSize(horizontal: true, vertical: false)
            .help("优先显示所选账号的额度，暂无数据时自动显示其他账号")
        }
    }

    private func accountRow(_ agent: Agent) -> some View {
        let enabled = !model.prefs.disabled.contains(agent.id)
        let connected = model.integrated.contains(agent)
        let available = model.logsAvailable(agent)
        let count = model.sessions.filter { $0.agent == agent }.count
        let path = (agent.logs().path as NSString).abbreviatingWithTildeInPath
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(agent.name).fontWeight(.semibold).lineLimit(1)
                    if !agent.name.localizedCaseInsensitiveContains(agent.client.rawValue) {
                        Text(agent.client.rawValue).font(.caption).foregroundStyle(palette.secondary)
                    }
                }
                Text(path).font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.secondary)
                    .lineLimit(1).truncationMode(.middle).help(path)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if !available { Text("目录不可用").foregroundStyle(palette.warning) }
                else if !enabled { Text("已暂停") }
                else if model.refreshing || !model.ready { Text("读取中") }
                else { Text("\(count) 个会话").monospacedDigit() }
            }.font(.caption).foregroundStyle(palette.secondary).frame(width: 88, alignment: .trailing)
            Switch(label: "监控 " + agent.name, value: Binding(get: {
                !model.prefs.disabled.contains(agent.id)
            }, set: { enabled in
                if enabled { model.prefs.disabled.remove(agent.id) }
                else { model.prefs.disabled.insert(agent.id) }
            })).frame(width: 64)
            if agent.client.supportsApproval {
                Switch(label: "审批 " + agent.name, value: Binding(get: {
                    model.integrated.contains(agent)
                }, set: { model.changeHook(agent, enable: $0) }))
                    .disabled(!connected && (!model.bridgeReady || !available)).frame(width: 64)
            } else {
                Text("—").foregroundStyle(palette.secondary).frame(width: 64).help("仅支持会话监控")
            }
            Menu {
                if agent.client == .claude || agent.client == .hermes {
                    let sync = model.quotaEnabled(agent)
                    Button(sync ? "关闭额度同步…" : "启用额度同步…") {
                        model.changeQuotaSync(agent, enable: !sync)
                    }.disabled(!enabled && !sync)
                    Divider()
                }
                Button("重命名…") { name = agent.name; renaming = agent }
                Button("更换目录…") { choose(agent.client, replacing: agent) }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([agent.logs()]) }.disabled(!available)
                Divider()
                Button("移除账号…", role: .destructive) { removing = agent }
            } label: {
                Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(HighlightButtonStyle()).menuIndicator(.hidden)
                .help("管理 " + agent.name).accessibilityLabel("管理 " + agent.name)
        }.frame(minHeight: 66)
    }

    private func choose(_ client: Client, replacing original: Agent? = nil) {
        let panel = NSOpenPanel()
        panel.title = "选择 " + client.rawValue + " 配置目录"
        panel.prompt = original == nil ? "添加" : "更换"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.showsHiddenFiles = true
        panel.directoryURL = original?.root().deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = original?.name ?? Agent.suggestedName(for: client, existing: model.prefs.agents)
        save(client, name: name, root: url, replacing: original)
    }

    private func save(_ client: Client, name: String, root: URL, replacing original: Agent? = nil) {
        do {
            let agent = try Agent.make(name: name, client: client, path: root.path, existing: model.prefs.agents, editing: original)
            if let original, original.id != agent.id, !model.canDetach(original) { return }
            model.prefs.replace(original, with: agent)
        } catch {
            let alert = NSAlert()
            alert.messageText = error.localizedDescription
            alert.runModal()
        }
    }
}

private extension Model {
    func canDetach(_ agent: Agent) -> Bool {
        let alert = NSAlert()
        if config(agent).quotaEnabled {
            alert.messageText = "请先关闭“\(agent.name)”的额度同步"
        } else if config(agent).enabled {
            alert.messageText = "请先关闭“\(agent.name)”的审批接入"
        } else if requests.contains(where: { $0.agent.id == agent.id }) {
            alert.messageText = "请先处理“\(agent.name)”的待审批请求"
        } else { return true }
        alert.runModal()
        return false
    }
}
