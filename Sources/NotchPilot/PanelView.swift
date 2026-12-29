import SwiftUI
import PilotCore

let amber = Color(red: 1, green: 0.75, blue: 0.31)
let soft = Color.white.opacity(0.58)
extension Phase {
    var color: Color {
        switch self {
        case .waiting: return amber
        case .running: return .white
        case .failed: return .red
        case .done: return .white.opacity(0.8)
        default: return soft
        }
    }
    var icon: String {
        switch self {
        case .waiting: return "questionmark.bubble.fill"
        case .running: return "waveform"
        case .failed: return "exclamationmark.triangle.fill"
        case .done: return "checkmark.circle"
        case .stopped: return "stop.circle"
        case .idle: return "clock"
        }
    }
}

func age(_ date: Date, now: Date = Date()) -> String {
    let seconds = max(0, Int(now.timeIntervalSince(date)))
    if seconds < 60 { return "刚刚" }
    if seconds < 3600 { return "\(seconds / 60) 分钟前" }
    return "\(seconds / 3600) 小时前"
}

struct Notch: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let b = min(25, h * 0.44)
        var path = Path()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: 10, y: 10), control: CGPoint(x: 10, y: 0))
        path.addLine(to: CGPoint(x: 10, y: h-b))
        path.addQuadCurve(to: CGPoint(x: 10+b, y: h), control: CGPoint(x: 10, y: h))
        path.addLine(to: CGPoint(x: w-10-b, y: h))
        path.addQuadCurve(to: CGPoint(x: w-10, y: h-b), control: CGPoint(x: w-10, y: h))
        path.addLine(to: CGPoint(x: w-10, y: 10))
        path.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w-10, y: 0))
        path.closeSubpath()
        return path
    }
}

struct Wave: View {
    var live: Bool
    var tint: Color
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1/10, paused: !live || reduceMotion)) { ctx in
            HStack(spacing: 2) {
                ForEach(0..<5) { i in
                    let v = live && !reduceMotion ? sin(ctx.date.timeIntervalSinceReferenceDate * 5 + Double(i) * 1.35) : 0
                    Capsule().fill(tint).frame(width: 2.6, height: [6,12,17,10,6][i] + v * 3.5)
                }
            }
        }.frame(width: 23, height: 22)
    }
}

struct CollapsedView: View {
    @ObservedObject var model: Model
    var body: some View {
        let small = model.prefs.compact
        let tint = model.prefs.theme.signal
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                if !small { BrandMark(tint: tint).frame(width: 18, height: 18) }
                Text("\(model.active.count)").monospacedDigit()
                    .font(.system(size: small ? 12 : 14, weight: .semibold))
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth: .infinity)
            Color.clear.frame(width: model.gap)
            Group {
                if model.attention > 0 {
                    Image(systemName: "bell.fill").foregroundStyle(amber).font(.system(size: small ? 11 : 14))
                } else {
                    Wave(live: model.prefs.animate && !model.active.isEmpty,
                         tint: model.active.isEmpty ? soft : tint).scaleEffect(small ? 0.62 : 1)
                }
            }.frame(maxWidth: .infinity)
        }.padding(.horizontal, 10).accessibilityElement(children: .ignore)
            .accessibilityLabel("\(model.active.count) 个活跃会话，\(model.attention) 个待处理")
    }
}

struct TinyButton: View {
    var icon: String
    var name: String
    var tint: Color = soft
    var action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(over ? .white : tint).frame(width: 26, height: 25)
                .background(.white.opacity(over ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(name).onHover { over = $0 }
    }
}

struct PanelView: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 0) {
            if model.expanded {
                crown.frame(height: model.bar)
            } else {
                CollapsedView(model: model).frame(height: model.bar)
            }
            if model.expanded {
                Group {
                    switch model.page {
                    case .list: dashboard
                    case .quota: QuotaView(model: model)
                    case .details(let id): Detail(model: model, id: id)
                    case .approvals:
                        if let request = model.requests.first { ApprovalView(model: model, request: request).id(request.id) }
                    }
                }.padding(.horizontal, 22).frame(maxHeight: .infinity, alignment: .top)
            } else if let toast = model.toast {
                TaskNotice(model: model, session: toast)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LinearGradient(colors: [.black, model.expanded ? model.prefs.theme.effective(true).bg : .black], startPoint: .top, endPoint: .bottom))
        .clipShape(Notch()).contentShape(Notch())
        .contrast(model.prefs.theme.contrast ? 1.22 : 1)
        .foregroundStyle(model.prefs.theme.effective(true).fg).buttonStyle(.plain).font(.system(size: 13, design: model.prefs.theme.type.design))
        .fontDesign(model.prefs.theme.type.design)
        .environment(\.colorScheme, .dark).environment(\.palette, model.prefs.theme.effective(true))
        .tint(model.prefs.theme.signal)
    }

    private var crown: some View {
        HStack(spacing: 0) {
            Group {
                if let quotas = model.headerQuotas, !quotas.accounts.isEmpty {
                    quotaButton(quotas)
                } else {
                    HStack(spacing: 5) {
                        BrandMark(tint: model.prefs.theme.signal).frame(width: 14, height: 14)
                        Text(productName).font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                }
            }.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: model.gap)
            PanelActions(model: model).frame(minWidth: 0, maxWidth: .infinity)
        }.padding(.horizontal, 26)
    }

    private func quotaButton(_ quotas: AccountQuotas) -> some View {
        let prefs = model.prefs
        let more = quotas.accounts.count - 1
        return Button { model.show(.quota) } label: {
            TimelineView(.periodic(from: .now, by: 1)) { clock in
                let now = clock.date
                if let session = quotas.primary(at: now), let limit = prefs.quotas.selected(from: session.limits, at: now) {
                    let warning = prefs.quotas.warns(limit, at: now)
                    HStack(spacing: more > 0 ? 3 : 5) {
                        Text(session.agent.name).fontWeight(.semibold).minimumScaleFactor(0.9).truncationMode(.middle)
                        Text(limit.shortWindow).foregroundStyle(soft).fixedSize()
                        if !limit.expired(at: now) {
                            Text(prefs.percent(limit)).fontWeight(.bold).fixedSize()
                                .foregroundStyle(warning ? amber : prefs.theme.signal)
                        }
                        if let countdown = limit.resetCountdown(at: now) {
                            Text(countdown).foregroundStyle(soft).fixedSize()
                        }
                        if !warning && session.limits.contains(where: { prefs.quotas.warns($0, at: now) }) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(amber)
                                .accessibilityLabel("其他周期已达到预警值")
                        }
                        if more > 0 {
                            let overflow = quotas.additionalWarning(using: prefs.quotas, at: now)
                            Text("+\(more)").font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(overflow ? amber : .white)
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(.white.opacity(0.13), in: Capsule()).fixedSize()
                                .accessibilityLabel("另有 \(more) 个额度账号" + (overflow ? "，有账号已达到预警值" : ""))
                        }
                    }.font(.system(size: 11)).monospacedDigit().lineLimit(1)
                        .help(session.agent.name + " · " + prefs.quotaTitle + " · 查看所有账号")
                }
            }.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(Filter.allCases, id: \.self) { filter in
                    let selected = model.filter == filter
                    Button {
                        model.filter = filter
                        model.resize()
                    } label: {
                        Text(filter.rawValue)
                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .white : soft)
                            .padding(.horizontal, 10).frame(height: 22)
                            .background(.white.opacity(selected ? 0.13 : 0), in: Capsule())
                            .contentShape(Capsule())
                    }
                }
                Spacer()
                if !model.requests.isEmpty {
                    Button("待审批 \(model.requests.count)") { model.show(.approvals) }
                        .foregroundStyle(amber).padding(.trailing, 12)
                }
                Button(action: model.manage) {
                    HStack(spacing: 5) {
                        Text("工作台")
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                    }.font(.system(size: 11)).foregroundStyle(soft).padding(.trailing, 9)
                }
            }.frame(height: PanelMetrics.filters)
            let visible = model.visible
            if visible.isEmpty {
                Text(!model.ready ? "正在读取本地会话…" : model.filter == .all ? "过去 24 小时没有会话" :
                     model.filter == .starred ? "右键会话即可关注" : "暂无匹配的会话")
                    .foregroundStyle(soft).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { session in SessionRow(model: model, session: session) }
                    }
                }.scrollBounceBehavior(.basedOnSize)
            }
        }.padding(.bottom, PanelMetrics.bottom)
    }
}

private struct PanelActions: View {
    @ObservedObject var model: Model

    var body: some View {
        HStack(spacing: 3) {
            if model.attention > 0 {
                Button {
                    if !model.requests.isEmpty { model.show(.approvals) }
                    else if let s = model.active.first(where: { $0.phase == .waiting }) { model.jump(s) }
                } label: {
                    HStack(spacing: 4) { Image(systemName: "bell.fill"); Text("\(model.attention)") }
                        .foregroundStyle(amber).font(.system(size: 12, weight: .semibold))
                }
            } else {
                HStack(spacing: 4) {
                    Wave(live: model.prefs.animate && !model.active.isEmpty, tint: model.active.isEmpty ? soft : .white)
                        .scaleEffect(0.62).frame(width: 16)
                    Text("\(model.active.count)").monospacedDigit().fontWeight(.semibold)
                }.help("活跃会话")
            }
            Spacer(minLength: 4)
            if model.prefs.notify, let end = model.pauseLabel {
                TinyButton(icon: "moon.fill", name: "任务通知暂停至 " + end + "，点击恢复",
                           tint: amber) { model.prefs.resumeNotifications() }
            }
            TinyButton(icon: model.prefs.sound ? "speaker.wave.2.fill" : "speaker.slash",
                       name: model.prefs.sound ? "关闭提示音" : "开启提示音") { model.prefs.sound.toggle() }
            TinyButton(icon: model.pinned ? "pin.fill" : "pin", name: model.pinned ? "取消固定" : "固定面板",
                       tint: model.pinned ? model.prefs.theme.signal : soft) { model.pinned.toggle() }
            TinyButton(icon: "gearshape", name: "面板设置", action: model.menu)
        }
    }
}

enum PanelMetrics {
    static let row: CGFloat = 70
    static let filters: CGFloat = 34
    static let bottom: CGFloat = 10
}

struct Ring: View {
    let tint: Color
    let value: Double
    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.22), lineWidth: 2.5)
            Circle().trim(from: 0, to: value).stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

struct SessionRow: View {
    @ObservedObject var model: Model
    let session: Session
    @State private var over = false

    private var statusColor: Color {
        switch session.phase {
        case .running: return model.prefs.theme.signal
        case .done: return soft
        default: return session.phase.color
        }
    }
    private var activity: String {
        switch session.activity {
        case "js": return "操作界面"
        case "wait": return "等待结果"
        case "apply_patch": return "编辑文件"
        case "exec", "exec_command": return "执行命令"
        default: return session.activity
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text).lineLimit(1).font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.72)).padding(.horizontal, 6).frame(height: 17)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
    }

    private func shortAge(_ now: Date) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(session.updated)))
        if elapsed < 60 { return "刚刚" }
        return elapsed < 3600 ? "\(elapsed / 60)m" : "\(elapsed / 3600)h"
    }

    @ViewBuilder private var descriptionLines: some View {
        let s = session
        if model.hiddenText {
            Text(s.phase.rawValue + " · " + s.privateLabel).foregroundStyle(statusColor)
        } else {
            let prompt = s.promptPreview
            let result = s.reply.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !prompt.isEmpty && prompt != s.displayTitle {
                Text("你 · " + prompt).foregroundStyle(.white.opacity(0.64))
            }
            if s.phase.live || s.phase == .stopped || s.phase == .failed {
                HStack(spacing: 7) {
                    Text(s.phase.rawValue).foregroundStyle(statusColor).fixedSize()
                    let info = s.phase == .failed || activity.isEmpty ? result : activity
                    if !info.isEmpty { Text("· " + info).foregroundStyle(soft) }
                }
            } else {
                Text(result.isEmpty ? s.phase.rawValue : result).foregroundStyle(soft)
            }
        }
    }

    var body: some View {
        let s = session
        HStack(spacing: 6) {
            Button { model.jump(s) } label: {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: s.phase.icon)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(statusColor)
                        .frame(width: 16, height: 17).help(s.phase.rawValue)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if model.prefs.stars.contains(s) {
                                Image(systemName: "star.fill").foregroundStyle(amber).font(.system(size: 10))
                                    .accessibilityLabel("已关注")
                            }
                            if model.prefs.muted.contains(s) {
                                Image(systemName: "bell.slash.fill").foregroundStyle(soft).font(.system(size: 10))
                                    .accessibilityLabel("已静音")
                            }
                            if !model.hiddenText && !s.cwd.isEmpty && s.displayTitle != s.project {
                                Text(s.project).lineLimit(1).truncationMode(.middle).frame(maxWidth: 144, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                                Text("·").foregroundStyle(soft)
                            }
                            Text(model.hiddenText ? s.agent.name : s.displayTitle)
                                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            if !model.hiddenText {
                                badge(s.agent.name).frame(maxWidth: 84).fixedSize(horizontal: true, vertical: false)
                                if !s.model.isEmpty { badge(s.model).frame(maxWidth: 96).fixedSize(horizontal: true, vertical: false) }
                            }
                        }.font(.system(size: 12.5, weight: .semibold)).frame(height: 17)
                        descriptionLines.font(.system(size: 11.5)).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            Button { model.show(.details(s.id)) } label: {
                VStack {
                    if over {
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            .frame(height: 17)
                    } else {
                        TimelineView(.periodic(from: .now, by: 30)) { ctx in
                            Text(shortAge(ctx.date)).monospacedDigit().font(.system(size: 10))
                                .foregroundStyle(soft).frame(height: 17)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(.top, (model.hiddenText || s.promptPreview.isEmpty || s.promptPreview == s.displayTitle) ? 16 : 7)
                    .frame(width: 30).contentShape(Rectangle())
            }.help("会话详情").accessibilityLabel("会话详情")
        }
        .padding(.leading, 10).padding(.trailing, 6).frame(height: PanelMetrics.row - 4)
        .background(.white.opacity(over ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 11))
        .frame(height: PanelMetrics.row).onHover { over = $0 }
        .contextMenu { SessionMenu(model: model, session: s) { model.show(.details(s.id)) } }
    }
}

private struct TaskNotice: View {
    @ObservedObject var model: Model
    let session: Session

    private var summary: String {
        guard model.prefs.summary, !model.hiddenText else { return "" }
        let pending = session.phase == .waiting || session.phase == .stopped
        let text = pending && !session.activity.isEmpty ? session.activity : session.reply
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var body: some View {
        HStack(spacing: 6) {
            Button { model.jump(session) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: session.phase.icon)
                        Text(session.phase.rawValue).fontWeight(.semibold).fixedSize()
                        Text(session.agent.name).foregroundStyle(soft)
                        if model.hiddenText {
                            Text(session.privateLabel).foregroundStyle(soft)
                        } else if !session.cwd.isEmpty {
                            Text("·").foregroundStyle(soft)
                            Text(session.project).foregroundStyle(soft)
                        }
                        Spacer(minLength: 0)
                        if model.queuedNotices > 0 { Text("+\(model.queuedNotices)").monospacedDigit().fixedSize() }
                    }.font(.system(size: 11)).foregroundStyle(session.phase.color)
                    if !model.hiddenText {
                        Text(session.displayTitle).font(.system(size: 13, weight: .semibold))
                        if !summary.isEmpty && summary != session.displayTitle {
                            Text(summary).font(.system(size: 11)).foregroundStyle(soft)
                        }
                    }
                }.lineLimit(1).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            TinyButton(icon: "xmark", name: "关闭通知", action: model.dismissToast)
        }.padding(.leading, 30).padding(.trailing, 23).padding(.bottom, 7)
    }
}
