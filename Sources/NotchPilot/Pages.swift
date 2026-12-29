import SwiftUI
import PilotCore

struct PageBar: View {
    let model: Model
    let title: String
    var body: some View {
        HStack(spacing: 7) {
            TinyButton(icon: "chevron.left", name: "返回") { model.show(.list) }
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Spacer()
        }.frame(height: 42)
    }
}

struct QuotaView: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageBar(model: model, title: model.prefs.quotaTitle)
            if model.usage.isEmpty {
                Text("近期会话未报告额度").foregroundStyle(soft).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.usage) { session in
                        HStack {
                            Text(session.agent.name).fontWeight(.semibold).lineLimit(1)
                            QuotaPin(model: model, agent: session.agent)
                            Spacer()
                            TimelineView(.periodic(from: .now, by: 30)) { context in
                                Text(age(session.limitDate, now: context.date) + "更新").foregroundStyle(soft).font(.caption)
                            }
                        }.frame(height: 30)
                        ForEach(session.limits, id: \.minutes) { limit in
                            QuotaRow(limit: limit, prefs: model.prefs, compact: true).frame(height: 65)
                        }
                    }
                }.padding(.horizontal, 8)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct Detail: View {
    @ObservedObject var model: Model
    let id: String
    var body: some View {
        if let s = model.sessions.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 0) {
                PageBar(model: model, title: model.hiddenText ? "会话 " + s.privateLabel : s.displayTitle)
                HStack(spacing: 10) {
                    Text(s.agent.name).lineLimit(1).foregroundStyle(model.prefs.theme.signal)
                    Text(s.model).foregroundStyle(soft).lineLimit(1)
                    Spacer()
                    if let ratio = s.context {
                        Ring(tint: model.prefs.theme.signal, value: ratio).frame(width: 13, height: 13)
                        Text("上下文 \(Int(ratio * 100))%")
                    }
                }.font(.system(size: 12)).padding(.horizontal, 8).frame(height: 29)
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        Label(s.phase.rawValue, systemImage: s.phase.icon).foregroundStyle(s.phase.color)
                        if model.hiddenText { Text("隐私模式已开启").foregroundStyle(soft) }
                        else {
                            if !s.prompt.isEmpty { Text(s.prompt).foregroundStyle(soft) }
                            Text(verbatim: s.reply.isEmpty ? s.activity : s.reply).lineSpacing(3)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(12)
                }.background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12)).padding(.top, 7)
                HStack(spacing: 10) {
                    let starred = model.prefs.stars.contains(s)
                    TinyButton(icon: starred ? "star.fill" : "star", name: starred ? "取消关注" : "关注会话",
                               tint: starred ? amber : soft) { model.prefs.stars.toggle(s) }
                    SessionMute(model: model, session: s)
                    if !model.hiddenText {
                        TinyButton(icon: "folder", name: "在访达中打开") {
                            model.revealProject(s)
                        }.disabled(s.cwd.isEmpty)
                        Menu {
                            SessionCopyActions(model: model, session: s)
                        } label: {
                            Image(systemName: "doc.on.doc").foregroundStyle(soft)
                                .frame(width: 26, height: 25).contentShape(Rectangle())
                        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                            .help("复制").accessibilityLabel("复制")
                    }
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 30)) { clock in
                        Text(age(s.updated, now: clock.date)).font(.caption).foregroundStyle(soft)
                    }
                    Button { model.jump(s) } label: {
                        Label(s.openLabel, systemImage: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).frame(height: 29)
                            .background(model.prefs.theme.signal, in: Capsule()).foregroundStyle(.black)
                    }
                }.frame(height: 58)
            }
        } else { PageBar(model: model, title: "会话已移出列表") }
    }
}

struct ApprovalView: View {
    @ObservedObject var model: Model
    let request: Approval
    @State private var answers = [String: [String]]()
    @State private var custom = [String: String]()
    @State private var confirm = false
    private var output: [String: String] {
        var result = answers.mapValues { $0.joined(separator: ", ") }
        for (key, value) in custom where !value.isEmpty { result[key] = value }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                PageBar(model: model, title: request.agent.name + " · " + request.tool)
                Text(request.deadline, style: .timer).monospacedDigit().foregroundStyle(amber).frame(width: 54)
            }
            Text(request.cwd).font(.caption).foregroundStyle(soft).textSelection(.enabled).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if request.questions.isEmpty {
                        Text(verbatim: request.details).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    }
                    ForEach(request.questions, id: \.question) { question in
                        let key = question.question
                        Text(key).fontWeight(.semibold)
                        ForEach(question.options.indices, id: \.self) { i in
                            let option = question.options[i]
                            let selected = answers[key]?.contains(option.label) == true
                            let shape = question.multiSelect == true ? "square" : "circle"
                            Button {
                                custom[key] = nil
                                var values = answers[key] ?? []
                                if selected { values.removeAll { $0 == option.label } }
                                else if question.multiSelect == true { values.append(option.label) }
                                else { values = [option.label] }
                                answers[key] = values
                            } label: {
                                HStack {
                                    Image(systemName: selected ? "checkmark.\(shape).fill" : shape)
                                        .foregroundStyle(selected ? model.prefs.theme.signal : soft).accessibilityHidden(true)
                                    VStack(alignment: .leading) {
                                        Text(option.label)
                                        if let desc = option.description { Text(desc).font(.caption).foregroundStyle(soft) }
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.accessibilityAddTraits(selected ? .isSelected : [])
                        }
                        TextField("自定义回答", text: Binding(get: { custom[key] ?? "" }, set: { text in
                            if !text.isEmpty { answers[key] = nil }
                            custom[key] = text
                        }))
                    }
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            }.background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
            HStack(spacing: 16) {
                Button("交回原应用") { model.respond(request.id, nil) }.foregroundStyle(soft)
                Spacer()
                if request.questions.isEmpty {
                    Button("拒绝") { model.respond(request.id, request.response(allow: false)) }.foregroundStyle(.red)
                }
                Button {
                    if request.questions.isEmpty && !confirm { confirm = true }
                    else { model.respond(request.id, request.response(allow: true, answers: output)) }
                } label: {
                    Text(request.questions.isEmpty ? (confirm ? "确认允许一次" : "允许一次") : "提交回答")
                        .fontWeight(.semibold).foregroundStyle(.black).padding(.horizontal, 13).frame(height: 30)
                        .background(confirm ? amber : model.prefs.theme.signal, in: Capsule())
                }.disabled(!request.hasAllAnswers(output))
            }.frame(height: 56).padding(.horizontal, 6)
        }
    }
}
