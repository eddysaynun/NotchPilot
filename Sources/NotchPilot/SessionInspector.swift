import SwiftUI
import PilotCore

extension Session {
    var openLabel: String {
        agent.client == .cursor ? "打开 Cursor" : desktop ? "打开会话" : "切换到终端"
    }
}

struct SessionMenu: View {
    @ObservedObject var model: Model
    let session: Session
    let showDetails: () -> Void

    var body: some View {
        let starred = model.prefs.stars.contains(session)
        Button("会话详情", action: showDetails)
        Button(starred ? "取消关注" : "关注会话") { model.prefs.stars.toggle(session) }
        let muted = model.prefs.muted.contains(session)
        Button(muted ? "恢复会话通知" : "静音此会话") { model.prefs.muted.toggle(session) }
        if !model.hiddenText {
            Divider()
            SessionCopyActions(model: model, session: session)
            if !session.cwd.isEmpty {
                Divider()
                Button("在访达中打开") { model.revealProject(session) }
            }
        }
    }
}

struct SessionCopyActions: View {
    @ObservedObject var model: Model
    let session: Session
    var body: some View {
        ForEach(SessionField.allCases, id: \.self) { field in
            if field.value(in: session, privacy: model.hiddenText) != nil {
                Button(field.rawValue) { model.copy(field, from: session) }
            }
        }
    }
}

struct SessionStar: View {
    @ObservedObject var model: Model
    let session: Session
    @Environment(\.palette) private var palette

    var body: some View {
        let starred = model.prefs.stars.contains(session)
        let label = starred ? "取消关注" : "关注会话"
        Button {
            model.prefs.stars.toggle(session)
        } label: {
            Image(systemName: starred ? "star.fill" : "star")
                .foregroundStyle(starred ? palette.warning : palette.secondary)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(HighlightButtonStyle()).help(label).accessibilityLabel(label)
    }
}

struct SessionMute: View {
    @ObservedObject var model: Model
    let session: Session
    @Environment(\.palette) private var palette

    var body: some View {
        let muted = model.prefs.muted.contains(session)
        let label = muted ? "恢复会话通知" : "静音此会话"
        Button { model.prefs.muted.toggle(session) } label: {
            Image(systemName: muted ? "bell.slash.fill" : "bell")
                .foregroundStyle(muted ? palette.warning : palette.secondary)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(HighlightButtonStyle()).help(label).accessibilityLabel(label)
    }
}

struct SessionInspector: View {
    @ObservedObject var model: Model
    let id: String
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    private var session: Session? { model.sessions.first { $0.id == id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if let s = session {
                    SessionStar(model: model, session: s)
                    SessionMute(model: model, session: s)
                    Text(model.hiddenText ? "会话 " + s.privateLabel : s.displayTitle)
                        .font(.title3.weight(.semibold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let s = session {
                metadata(s)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if model.hiddenText {
                            Label("隐私模式已开启", systemImage: "eye.slash").foregroundStyle(palette.secondary)
                        } else {
                            if !s.prompt.isEmpty { excerpt("提示词", s.prompt) }
                            if !s.reply.isEmpty { excerpt("最近回复", s.reply) }
                            if s.phase.live && !s.activity.isEmpty { excerpt("当前活动", s.activity) }
                            if s.prompt.isEmpty && s.reply.isEmpty && (!s.phase.live || s.activity.isEmpty) {
                                Text("暂无消息内容").foregroundStyle(palette.secondary)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16).textSelection(.enabled)
                }.frame(maxHeight: .infinity).background { GroupSurface() }
                HStack(spacing: 12) {
                    if !model.hiddenText {
                        Menu("复制") { SessionCopyActions(model: model, session: s) }.fixedSize()
                    }
                    Text("最后活动 " + s.updated.formatted(date: .abbreviated, time: .standard))
                        .font(.caption).foregroundStyle(palette.secondary)
                    Spacer()
                    Button {
                        dismiss()
                        model.jump(s)
                    } label: {
                        Label(s.openLabel, systemImage: "arrow.up.right")
                    }.buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView("会话已移出列表", systemImage: "rectangle.stack")
            }
        }.padding(22).frame(width: 564, height: 422)
            .background(palette.bg).foregroundStyle(palette.fg)
            .controlSize(.regular)
    }

    private func metadata(_ s: Session) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                Label(s.phase.rawValue, systemImage: s.phase.icon).fixedSize()
                    .foregroundStyle(palette.status(s.phase))
                Text(s.agent.name)
                if !s.model.isEmpty { Text(s.model).foregroundStyle(palette.secondary) }
                Spacer()
                if let ratio = s.context {
                    Ring(tint: palette.accent, value: ratio).frame(width: 13, height: 13)
                    Text("上下文 \(Int(ratio * 100))%").fixedSize()
                }
            }.lineLimit(1)
            if !model.hiddenText && !s.cwd.isEmpty {
                Button { model.revealProject(s) } label: {
                    Label(s.cwd, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                        .frame(minHeight: 28).contentShape(Rectangle())
                }.buttonStyle(HighlightButtonStyle()).foregroundStyle(palette.accent)
                    .accessibilityHint("在访达中打开").help(s.cwd)
            }
        }.font(.callout)
    }

    private func excerpt(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.callout.weight(.medium)).foregroundStyle(palette.secondary).accessibilityAddTraits(.isHeader)
            Text(verbatim: text).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}
