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
    @State private var inspected: Int?
    // The original presets keep a dark overview even in light mode.
    private var ink: Color { frost == nil ? .white : palette.fg }
    private var accent: Color { frost == nil ? model.prefs.theme.signal : palette.accent }

    private func number(_ value: Int, _ label: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.opacity(0.83))
            }
            Text(model.ready ? String(value) : "–").font(.system(size: 34, weight: .medium, design: .rounded))
                .monospacedDigit().foregroundStyle(ink)
        }.frame(minWidth: 63, alignment: .leading)
    }
    var body: some View {
        HStack(spacing: 24) {
            number(model.sessions.filter { $0.phase == .running }.count, "进行中", accent)
            number(model.attention, "待处理", model.attention > 0 ? amber : ink.opacity(0.48))
            number(model.sessions.filter { $0.phase == .done }.count, "已完成", ink.opacity(0.6))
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
        let end = Int(date.timeIntervalSince1970 / 1800)
        let values = (0..<48).map { i in model.sessions.filter { $0.activitySlots.contains(end - 47 + i) }.count }
        let peak = max(1, values.max() ?? 0)
        let title: String
        if let i = inspected {
            let start = Date(timeIntervalSince1970: Double(end - 47 + i) * 1800)
            title = start.formatted(date: .omitted, time: .shortened) + "  ·  \(values[i]) 个活跃会话"
        } else { title = "会话活动" }
        return VStack(spacing: 10) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                Text("近 24 小时").foregroundStyle(ink.opacity(0.68))
            }.font(.system(size: 12))
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<48, id: \.self) { i in
                        let value = values[i]
                        let color = inspected == i ? accent : inspected != nil ? accent.opacity(value == 0 ? 0.09 : 0.45) : value == 0 ? ink.opacity(0.19) : accent
                        let height = max(3, geo.size.height * Double(value) / Double(peak))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color).frame(width: max(2, geo.size.width / 48 - 2.5), height: height)
                            .frame(width: geo.size.width/48, height: geo.size.height, alignment: .bottom)
                    }
                }.contentShape(Rectangle()).onContinuousHover { phase in
                    if case let .active(point) = phase { inspected = min(47, max(0, Int(48 * point.x / max(1, geo.size.width)))) }
                    else { inspected = nil }
                }
            }.frame(height: 44)
        }.foregroundStyle(ink)
    }
}

struct SessionsView: View {
    @ObservedObject var model: Model
    @State private var search = ""
    @State private var agent: Agent?
    @State private var live = false
    @State private var hovered: String?
    @Environment(\.palette) private var palette
    private var rows: [Session] {
        model.sessions.filter { s in
            (agent == nil || s.agent == agent) && (!live || s.phase.live) &&
            (search.isEmpty || s.agent.name.localizedCaseInsensitiveContains(search) ||
             (!model.hiddenText && (s.displayTitle.localizedCaseInsensitiveContains(search) || s.project.localizedCaseInsensitiveContains(search))))
        }.sorted { a, b in
            if a.phase.live != b.phase.live { return a.phase.live }
            if a.phase.live { return (a.started ?? .distantPast) > (b.started ?? .distantPast) }
            return a.updated > b.updated
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Text("近期会话").font(.system(size: 17, weight: .semibold))
            Text("\(rows.count)").foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(model.hiddenText ? "搜索账号" : "搜索会话或项目", text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 9).frame(width: 178, height: 29).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            Picker("账号", selection: $agent) {
                Text("所有账号").tag(Agent?.none)
                ForEach(model.prefs.agents) { a in Text(a.name).tag(Optional(a)) }
            }.labelsHidden().frame(width: 112)
            Toggle("仅进行中", isOn: $live).toggleStyle(.checkbox)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Overview(model: model).padding(.top, 9)
            toolbar.frame(height: 68)
            HStack(spacing: 16) {
                Text("会话 / 项目").frame(maxWidth: .infinity, alignment: .leading)
                Text("账号").frame(width: 112, alignment: .leading)
                Text("状态").frame(width: 82, alignment: .leading)
                Text("最后活动").frame(width: 84, alignment: .trailing)
                Color.clear.frame(width: 14)
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 13).frame(height: 31).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { s in
                        row(s)
                        Divider().padding(.horizontal, 13)
                    }
                    if rows.isEmpty {
                        ContentUnavailableView(model.ready ? "没有匹配的会话" : "正在同步会话", systemImage: "rectangle.stack").padding(.top, 56)
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }.padding(.horizontal, ManagerView.leadingInset).padding(.bottom, 12)
    }

    private func row(_ s: Session) -> some View {
        let state: Color = s.phase == .running ? palette.accent :
            s.phase == .waiting ? .orange : s.phase == .failed ? .red : .secondary
        return Button { model.jump(s) } label: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.hiddenText ? String(s.thread.suffix(6)) : s.displayTitle).fontWeight(.medium).lineLimit(1)
                    Text(model.hiddenText ? "•••••" : s.project).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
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
                Image(systemName: "arrow.up.right").foregroundStyle(.secondary).opacity(hovered == s.id ? 1 : 0.45).frame(width: 14)
            }.font(.system(size: 12.5, design: model.prefs.theme.type.design)).padding(.horizontal, 13).frame(height: 61)
                .background(palette.fg.opacity(hovered == s.id ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 ? s.id : nil }
        .contextMenu {
            Button("复制会话 ID") { model.copy(s.thread) }
            Button("在访达中打开") { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: s.cwd) }.disabled(s.cwd.isEmpty)
        }
    }
}
