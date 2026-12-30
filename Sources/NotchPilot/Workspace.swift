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

struct SessionsView: View {
    @ObservedObject var model: Model
    private struct Selection: Identifiable { let id: String }
    @State private var selection: Selection?
    @Binding var query: SessionQuery
    @FocusState private var searching: Bool
    @Environment(\.palette) private var palette
    @FocusState private var listFocused: Bool
    @State private var highlightedID: String?

    var body: some View {
        let results = query.results(in: model.sessions, privacy: model.hiddenText, stars: model.prefs.stars,
                                    order: model.prefs.sessionOrder)
        GeometryReader { geometry in
            let compact = geometry.size.width < 650
            let inset: CGFloat = compact ? 16 : 22
            rows(results, compact: compact, inset: inset)
                .onChange(of: model.focusSearch, initial: true) { _, requested in
                    if requested {
                        searching = true
                        model.focusSearch = false
                    }
                }
        }
        .sheet(item: $selection) { selected in
            SessionInspector(model: model, id: selected.id)
        }
    }

    private func filters(count: Int, compact: Bool) -> some View {
        HStack(spacing: compact ? 7 : 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                let prompt = model.hiddenText ? "搜索账号" : "搜索会话、回复或项目"
                SearchInput(prompt: prompt, text: $query.text, focus: $searching)
                    .id(model.hiddenText) // Discard undo history at the privacy boundary.
                    .onExitCommand {
                        if query.text.isEmpty { searching = false } else { query.text = "" }
                    }
                    .onSubmit {
                        if count > 0 {
                            searching = false
                            listFocused = true
                        }
                    }
                    .help(model.hiddenText ? "搜索账号 (⌘F)" : "搜索会话、回复、路径、账号、模型或 ID (⌘F)")
                if !query.text.isEmpty {
                    Button { query.text = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 24, height: 26)
                    }.buttonStyle(.plain).accessibilityLabel("清空搜索").help("清空搜索")
                }
            }.padding(.leading, 6).padding(.trailing, 2)
                .frame(minWidth: 100, maxWidth: .infinity, minHeight: 30)
                .contentShape(Rectangle())
                .onTapGesture { searching = true }
                .overlay {
                    if searching {
                        Capsule().strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                }
            Divider().frame(height: 18)
            if compact {
                Menu {
                    accountPicker.pickerStyle(.menu)
                    statusPicker.pickerStyle(.menu)
                } label: {
                    let active = query.accountID != nil || query.status != .all
                    Label(compactFilters, systemImage: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .lineLimit(1).truncationMode(.middle).frame(minHeight: 28)
                        .frame(maxWidth: active ? 142 : 64).contentShape(Rectangle())
                }.help("按账号和状态筛选")
            } else {
                Menu {
                    accountPicker.pickerStyle(.inline)
                } label: {
                    let account = model.prefs.monitored.first { $0.id == query.accountID }?.name ?? "所有账号"
                    menuLabel(account, icon: "person.crop.circle")
                }.help("按账号筛选")
                Menu {
                    statusPicker.pickerStyle(.inline)
                } label: {
                    menuLabel(statusTitle, icon: "line.3.horizontal.decrease")
                }.help("按状态筛选")
            }
            if query.accountID != nil || query.status != .all || query.onlyStarred || query.slot != nil {
                Button { query = SessionQuery() } label: {
                    Image(systemName: "arrow.uturn.backward.circle").frame(width: 28, height: 28)
                }.accessibilityLabel("清除全部筛选").help("清除全部筛选")
            }
        }
        .font(.body).lineLimit(1)
        .menuStyle(.button).buttonStyle(HighlightButtonStyle()).menuIndicator(.hidden)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .controlSurface(model.prefs.theme)
    }

    private func menuLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(title).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
        }.frame(maxWidth: 144, minHeight: 28).contentShape(Rectangle())
    }

    private var compactFilters: String {
        let account = model.prefs.monitored.first { $0.id == query.accountID }?.name
        let status = query.status == .all ? nil : statusTitle
        let filters = [account, status].compactMap { $0 }
        return filters.isEmpty ? "筛选" : filters.joined(separator: " · ")
    }
    private var accountPicker: some View {
        Picker("账号", selection: $query.accountID) {
            Text("所有账号").tag(String?.none)
            ForEach(model.prefs.monitored) { a in Text(a.name).tag(Optional(a.id)) }
        }
    }
    private var statusPicker: some View {
        Picker("状态", selection: $query.status) {
            Text("全部状态").tag(SessionQuery.Status.all)
            Text("活跃会话").tag(SessionQuery.Status.live)
            Divider()
            ForEach(Phase.allCases, id: \.self) { phase in
                Text(phase.rawValue).tag(SessionQuery.Status.phase(phase))
            }
        }
    }
    private var statusTitle: String {
        switch query.status {
        case .all: return "全部状态"
        case .live: return "活跃会话"
        case .phase(let phase): return phase.rawValue
        }
    }

    private func columnHeadings(compact: Bool, count: Int) -> some View {
        HStack(spacing: 10) {
            Button { query.onlyStarred.toggle() } label: {
                Image(systemName: query.onlyStarred ? "star.fill" : "star")
                    .foregroundStyle(query.onlyStarred ? palette.warning : palette.secondary)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }.buttonStyle(HighlightButtonStyle(selected: query.onlyStarred))
                .help(query.onlyStarred ? "取消关注筛选" : "只看已关注")
                .accessibilityLabel("只看已关注").accessibilityAddTraits(query.onlyStarred ? .isSelected : [])
            HStack(spacing: 8) {
                Text("会话").fontWeight(.semibold).foregroundStyle(palette.fg)
                Text("\(count)").monospacedDigit()
                if model.refreshing { ProgressView().controlSize(.small).accessibilityLabel("正在刷新") }
                if !model.requests.isEmpty {
                    Button(action: model.openApprovals) {
                        Label("待审批 \(model.requests.count)", systemImage: "bell.badge")
                            .foregroundStyle(palette.warning).frame(minHeight: 28)
                            .contentShape(Rectangle())
                    }.buttonStyle(HighlightButtonStyle())
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !compact { Text("账号").frame(width: 108, alignment: .leading) }
            Text("状态").frame(width: 78, alignment: .leading)
            sortButton
            Color.clear.frame(width: 28, height: 28)
        }
        .lineLimit(1).font(.callout).foregroundStyle(palette.secondary)
        .padding(.horizontal, 8).frame(height: 36)
        .overlay(alignment: .bottom) { Divider() }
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
                Image(systemName: icon).font(.caption.weight(.semibold))
            }.frame(width: 84, height: 28, alignment: .trailing).contentShape(Rectangle())
        }.buttonStyle(HighlightButtonStyle()).help(action).accessibilityLabel("最后活动")
            .accessibilityValue(order == .priority ? "默认排序" : order == .newest ? "最近优先" : "最早优先")
            .accessibilityHint(action)
    }

    private func rows(_ results: SessionQuery.Results, compact: Bool, inset: CGFloat) -> some View {
        let items = results.rows
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ActivityOverview(query: $query, results: results, ready: model.ready, compact: compact)
                        .padding(.bottom, 12).id("overview")
                    Section {
                        ForEach(items) { s in
                            WorkspaceRow(model: model, session: s, excerpt: results.excerpts[s.id], compact: compact,
                                         focused: listFocused && !searching && highlightedID == s.id) {
                                selection = Selection(id: s.id)
                            }
                            .overlay(alignment: .bottom) {
                                if s.id != items.last?.id { Divider().padding(.leading, 46) }
                            }
                            .id(s.id)
                        }
                        if items.isEmpty { emptyState.padding(.vertical, 36) }
                    } header: {
                        columnHeadings(compact: compact, count: items.count)
                            .background(palette.bg)
                    }
                }.padding(.horizontal, inset).padding(.bottom, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .focusable(!items.isEmpty).focused($listFocused).focusEffectDisabled()
            .onChange(of: listFocused) { _, active in
                if active {
                    highlightedID = highlightedID ?? items.first?.id
                    if let highlightedID { proxy.scrollTo(highlightedID) }
                }
            }
            .onChange(of: items.map(\.id)) { _, ids in
                if let highlightedID, !ids.contains(highlightedID) { self.highlightedID = ids.first }
            }
            .onChange(of: query) { _, _ in
                highlightedID = listFocused ? items.first?.id : nil
                proxy.scrollTo("overview", anchor: .top)
            }
            .onKeyPress(keys: [.upArrow, .downArrow, .return, .space]) { press in
                guard listFocused, !searching, !items.isEmpty else { return .ignored }
                let current = items.firstIndex { $0.id == highlightedID } ?? 0
                switch press.key {
                case .return: model.jump(items[current])
                case .space: selection = Selection(id: items[current].id)
                default:
                    let next = min(items.count - 1, max(0, current + (press.key == .upArrow ? -1 : 1)))
                    highlightedID = items[next].id
                    // The pinned header overlays the top of the viewport. When
                    // moving up, reveal one preceding row so the title stays clear.
                    if next == 0 { proxy.scrollTo("overview", anchor: .top) }
                    else { proxy.scrollTo(items[press.key == .upArrow ? next - 1 : next].id) }
                }
                return .handled
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                filters(count: items.count, compact: compact)
                    .padding(.horizontal, inset).padding(.top, 8).padding(.bottom, 14)
            }
        }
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
    let compact: Bool
    let focused: Bool
    let showDetails: () -> Void
    @Environment(\.palette) private var palette
    @State private var hovered = false

    var body: some View {
        let s = session
        let subtitle = model.hiddenText ? nil : excerpt ?? s.project
        let name = model.hiddenText ? "会话 " + s.privateLabel : s.displayTitle
        HStack(spacing: 10) {
            SessionStar(model: model, session: s)
            Button { model.jump(s) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            if model.prefs.muted.contains(s) {
                                Image(systemName: "bell.slash.fill").font(.caption).foregroundStyle(palette.secondary)
                                    .accessibilityLabel("已静音")
                            }
                            Text(verbatim: name).fontWeight(.medium).lineLimit(1).truncationMode(.tail)
                        }
                        if compact || subtitle != nil {
                            HStack(spacing: 5) {
                                if compact {
                                    Text(s.agent.name).truncationMode(.middle).frame(maxWidth: 110, alignment: .leading)
                                        .fixedSize(horizontal: true, vertical: false)
                                    if subtitle?.isEmpty == false { Text("·") }
                                }
                                if let subtitle, !subtitle.isEmpty {
                                    Text(verbatim: subtitle).truncationMode(excerpt == nil ? .middle : .tail)
                                }
                            }.font(.callout).foregroundStyle(palette.secondary).lineLimit(1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if !compact {
                        Text(s.agent.name).lineLimit(1).truncationMode(.middle).help(s.agent.name)
                            .frame(width: 108, alignment: .leading)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: s.phase.icon).frame(width: 15)
                        Text(s.phase.rawValue)
                    }.font(.callout.weight(.medium))
                        .foregroundStyle(palette.status(s.phase)).frame(width: 78, alignment: .leading)
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text(age(s.updated, now: ctx.date)).font(.callout).foregroundStyle(palette.secondary)
                    }.lineLimit(1).frame(width: 84, alignment: .trailing)
                }.frame(minHeight: 56).contentShape(Rectangle())
            }.buttonStyle(.plain).help(s.openLabel).accessibilityHint(s.openLabel)
            Button(action: showDetails) {
                Image(systemName: "info.circle").font(.system(size: 15))
                    .foregroundStyle(hovered || focused ? palette.accent : palette.secondary)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }.buttonStyle(HighlightButtonStyle()).help("会话详情").accessibilityLabel("会话详情").accessibilityValue(name)
        }
        .padding(.horizontal, 8)
        .background(palette.fg.opacity(hovered ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 8).strokeBorder(palette.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovered = $0 }
        .contextMenu { SessionMenu(model: model, session: s, showDetails: showDetails) }
    }
}
