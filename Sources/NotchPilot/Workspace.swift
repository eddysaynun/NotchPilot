import SwiftUI
import PilotCore

struct BrandMark: View {
    let tint: Color
    var body: some View {
        Canvas { context, size in
            let u = min(size.width, size.height) / 32
            context.scaleBy(x: u, y: u)
            var arc = Path()
            arc.addArc(center: CGPoint(x: 16, y: 16), radius: 13.6,
                       startAngle: .degrees(-12), endAngle: .degrees(282), clockwise: false)
            context.stroke(arc, with: .color(tint), style: StrokeStyle(lineWidth: 3.05, lineCap: .round))
            var pointer = Path()
            pointer.move(to: CGPoint(x: 20.8, y: 10.8))
            pointer.addLine(to: CGPoint(x: 17.7, y: 24.6))
            pointer.addLine(to: CGPoint(x: 14.6, y: 18.1))
            pointer.addLine(to: CGPoint(x: 7.7, y: 15.2))
            pointer.closeSubpath()
            context.fill(pointer, with: .color(tint))
            context.fill(Path(ellipseIn: CGRect(x: 22.0, y: 2.6, width: 7.2, height: 7.2)), with: .color(tint))
        }.aspectRatio(1, contentMode: .fit)
    }
}

struct Overview: View {
    @ObservedObject var model: Model
    @Environment(\.palette) private var palette
    @Environment(\.frost) private var frost
    @Binding var query: SessionQuery
    let results: SessionQuery.Results
    @State private var inspected: Int?
    // The original presets keep a dark overview even in light mode.
    private var ink: Color { frost == nil ? .white : palette.fg }
    private var accent: Color { frost == nil ? model.prefs.theme.signal : palette.accent }

    private func number(_ phase: Phase, _ tint: Color) -> some View {
        let selected = query.status == .phase(phase)
        let count = results.counts[phase, default: 0]
        return Button {
            query.status = selected ? .all : .phase(phase)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Circle().fill(tint).frame(width: 7, height: 7)
                    Text(phase.rawValue).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.opacity(0.83))
                }
                Text(model.ready ? String(count) : "–").font(.system(size: 34, weight: .medium, design: .rounded))
                    .monospacedDigit().foregroundStyle(ink)
            }.frame(minWidth: 63, alignment: .leading).padding(10)
                .background(ink.opacity(selected ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).padding(-10)
            .help(selected ? "清除状态筛选" : "查看" + phase.rawValue + "的会话")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        HStack(spacing: 24) {
            number(.running, accent)
            number(.waiting, results.counts[.waiting, default: 0] > 0 ? .orange : ink.opacity(0.48))
            number(.done, ink.opacity(0.6))
            Rectangle().fill(ink.opacity(0.15)).frame(width: 1, height: 61)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                activity(at: context.date)
            }
        }
        .padding(.horizontal, 27).frame(height: 119)
        .background {
            if let frost {
                frost.card(radius: 19)
            } else {
                let bg = model.prefs.theme.effective(true).bg
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(LinearGradient(colors: [bg, bg.opacity(0.91)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
    }

    private func activity(at date: Date) -> some View {
        let slots = SessionQuery.chartSlots(at: date)
        let selected = inspected ?? query.slot
        let peak = max(1, slots.compactMap { results.activity[$0] }.max() ?? 0)
        return VStack(spacing: 10) {
            HStack {
                if let selected, slots.contains(selected) {
                    Text(interval(selected) + "  ·  \(results.activity[selected, default: 0]) 个会话").fontWeight(.medium)
                } else { Text("会话活动").fontWeight(.medium) }
                Spacer(minLength: 4)
                if query.slot != nil {
                    Button { query.slot = nil } label: {
                        Label("清除时段", systemImage: "xmark.circle.fill")
                    }.buttonStyle(.plain)
                } else { Text("近 24 小时").foregroundStyle(ink.opacity(0.68)) }
            }.font(.system(size: 12)).lineLimit(1)
            GeometryReader { geo in
                let width = geo.size.width / CGFloat(slots.count)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(slots, id: \.self) { slot in
                        bar(slot, selected: selected, peak: peak, width: width, height: geo.size.height)
                    }
                }
            }.frame(height: 44)
        }.foregroundStyle(ink)
            .onChange(of: slots, initial: true) { _, window in
                if let slot = query.slot, !window.contains(slot) { query.slot = nil }
                if let inspected, !window.contains(inspected) { self.inspected = nil }
            }
    }

    private func interval(_ slot: Int) -> String {
        let start = Date(timeIntervalSince1970: Double(slot) * 1800)
        let end = start.addingTimeInterval(1800)
        return start.formatted(date: .omitted, time: .shortened) + "–" + end.formatted(date: .omitted, time: .shortened)
    }

    private func bar(_ slot: Int, selected: Int?, peak: Int, width: CGFloat, height: CGFloat) -> some View {
        let value = results.activity[slot, default: 0]
        let active = slot == query.slot
        let tint = value == 0 ? ink.opacity(0.19) : accent
        let highlighted = selected == slot || active
        return Button {
            query.slot = active ? nil : slot
        } label: {
            RoundedRectangle(cornerRadius: 2)
                .fill(highlighted ? accent : tint.opacity(selected == nil ? 1 : 0.4))
                .frame(width: max(2, width - 2.5), height: max(3, height * Double(value) / Double(peak)))
                .frame(width: width, height: height, alignment: .bottom)
                .background(accent.opacity(active ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 2))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(value == 0 && !active)
            .onHover { inside in
                if inside { inspected = slot }
                else if inspected == slot { inspected = nil }
            }
            .accessibilityLabel(interval(slot) + "，\(value) 个会话")
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct SessionsView: View {
    @ObservedObject var model: Model
    private struct Selection: Identifiable { let id: String }
    @State private var selection: Selection?
    @Binding var query: SessionQuery
    @FocusState private var searching: Bool
    @Environment(\.palette) private var palette

    private func toolbar(count: Int) -> some View {
        let filters = [!query.text.isEmpty, query.onlyStarred, query.slot != nil, query.accountID != nil, query.status != .all]
        return HStack(spacing: 10) {
            Text("近期会话").font(.system(size: 17, weight: .semibold))
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
            if count > 0 && filters.filter({ $0 }).count > 1 {
                Button { query = SessionQuery() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 20, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).help("清除全部筛选").accessibilityLabel("清除全部筛选")
            }
            if !model.requests.isEmpty {
                Button("待审批 \(model.requests.count)", action: model.openApprovals)
                    .buttonStyle(.plain).foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(model.hiddenText ? "搜索账号" : "搜索会话或项目", text: $query.text)
                    .id(model.hiddenText) // Drop the old field's undo history at the privacy boundary.
                    .textFieldStyle(.plain).focused($searching).onExitCommand {
                        if query.text.isEmpty { searching = false } else { query.text = "" }
                    }
                if !query.text.isEmpty {
                    Button { query.text = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("清空搜索")
                }
            }.padding(.horizontal, 9).frame(minWidth: 122, idealWidth: 178, maxWidth: 200).frame(height: 29)
                .background(palette.fg.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.accent.opacity(searching ? 0.55 : 0)))
                .background { Button("") { searching = true }.keyboardShortcut("f").hidden() }
                .help(model.hiddenText ? "搜索账号 (⌘F)" : "搜索会话、回复、路径、账号、模型或 ID (⌘F)")
            Picker("账号", selection: $query.accountID) {
                Text("所有账号").tag(String?.none)
                ForEach(model.prefs.monitored) { a in Text(a.name).tag(Optional(a.id)) }
            }.labelsHidden().frame(width: 112)
            Picker("状态", selection: $query.status) {
                Text("全部状态").tag(SessionQuery.Status.all)
                Text("活跃会话").tag(SessionQuery.Status.live)
                Divider()
                ForEach(Phase.allCases, id: \.self) { phase in
                    Text(phase.rawValue).tag(SessionQuery.Status.phase(phase))
                }
            }.labelsHidden().frame(width: 98)
        }.lineLimit(1)
    }

    var body: some View {
        let results = query.results(in: model.sessions, privacy: model.hiddenText, stars: model.prefs.stars,
                                    order: model.prefs.sessionOrder)
        VStack(spacing: 0) {
            Overview(model: model, query: $query, results: results).padding(.top, 9)
            toolbar(count: results.rows.count).frame(height: 68)
            HStack(spacing: 12) {
                Button { query.onlyStarred.toggle() } label: {
                    Image(systemName: query.onlyStarred ? "star.fill" : "star")
                        .foregroundStyle(query.onlyStarred ? .orange : palette.fg.opacity(0.62))
                        .frame(width: 24, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(query.onlyStarred ? "取消关注筛选" : "只看已关注")
                    .accessibilityLabel("只看已关注").accessibilityAddTraits(query.onlyStarred ? .isSelected : [])
                Text("会话 / 项目").frame(maxWidth: .infinity, alignment: .leading)
                Text("账号").frame(width: 112, alignment: .leading)
                Text("状态").frame(width: 82, alignment: .leading)
                sortButton
                Color.clear.frame(width: 24)
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 13).frame(height: 31).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results.rows) { s in
                        WorkspaceRow(model: model, session: s, excerpt: results.excerpts[s.id]) {
                            selection = Selection(id: s.id)
                        }
                        Divider().padding(.horizontal, 13)
                    }
                    if results.rows.isEmpty { emptyState.padding(.top, 50) }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }.padding(.horizontal, ManagerView.leadingInset).padding(.bottom, 12)
            .sheet(item: $selection) { selected in
                SessionInspector(model: model, id: selected.id)
            }
    }

    private var sortButton: some View {
        let order = model.prefs.sessionOrder
        let icon = order == .priority ? "arrow.up.arrow.down" : order == .newest ? "arrow.down" : "arrow.up"
        let action = order == .priority ? "最近活动优先" : order == .newest ? "最早活动优先" : "恢复默认排序"
        return Button {
            model.prefs.sessionOrder = order == .priority ? .newest : order == .newest ? .oldest : .priority
        } label: {
            HStack(spacing: 4) {
                Text("最后活动")
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
            }.frame(width: 84, height: 26, alignment: .trailing).contentShape(Rectangle())
        }.buttonStyle(.plain).help(action).accessibilityLabel(action)
    }

    @ViewBuilder private var emptyState: some View {
        if !model.ready {
            ProgressView("正在同步会话")
        } else if model.prefs.monitored.isEmpty {
            ContentUnavailableView {
                Label(model.prefs.agents.isEmpty ? "尚未接入账号" : "已暂停所有监控", systemImage: "person.crop.circle")
            } actions: {
                Button("管理接入") { model.section = .integrations }
            }
        } else if query != SessionQuery() {
            ContentUnavailableView {
                Label("没有匹配的会话", systemImage: "magnifyingglass")
            } actions: {
                Button("清除筛选") { query = SessionQuery() }
            }
        } else {
            ContentUnavailableView {
                Label("过去 24 小时没有会话", systemImage: "rectangle.stack")
            } actions: {
                Button("查看诊断") { model.section = .diagnostics }
            }
        }
    }
}

private struct WorkspaceRow: View {
    @ObservedObject var model: Model
    let session: Session
    let excerpt: String?
    let showDetails: () -> Void
    @Environment(\.palette) private var palette
    @State private var hovered = false

    var body: some View {
        let s = session
        let state: Color = s.phase == .running ? palette.accent :
            s.phase == .waiting ? .orange : s.phase == .failed ? .red : .secondary
        return HStack(spacing: 12) {
            SessionStar(model: model, session: s)
            Button { model.jump(s) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            if model.prefs.muted.contains(s) {
                                Image(systemName: "bell.slash.fill").font(.caption).foregroundStyle(.secondary)
                                    .accessibilityLabel("已静音")
                            }
                            Text(model.hiddenText ? "会话 " + s.privateLabel : s.displayTitle)
                                .fontWeight(.medium).lineLimit(1)
                        }
                        if !model.hiddenText {
                            Text(verbatim: excerpt ?? s.project).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(excerpt == nil ? .middle : .tail)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Text(s.agent.name).lineLimit(1).help(s.agent.name)
                        .frame(width: 112, alignment: .leading)
                    HStack(spacing: 6) {
                        Image(systemName: s.phase.icon)
                        Text(s.phase.rawValue)
                    }.foregroundStyle(state).frame(width: 82, alignment: .leading)
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text(age(s.updated, now: ctx.date)).foregroundStyle(.secondary)
                    }.frame(width: 84, alignment: .trailing)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).help(s.openLabel)
            Button(action: showDetails) {
                Image(systemName: "info.circle").foregroundStyle(.secondary).opacity(hovered ? 1 : 0.65)
                    .frame(width: 24, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).help("会话详情").accessibilityLabel("会话详情")
        }.font(.system(size: 12.5, design: model.prefs.theme.type.design)).padding(.horizontal, 13).frame(height: 61)
            .background(palette.fg.opacity(hovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
            .onHover { hovered = $0 }
            .contextMenu { SessionMenu(model: model, session: s, showDetails: showDetails) }
    }
}
