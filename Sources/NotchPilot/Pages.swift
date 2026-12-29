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
            if model.splitQuota { PanelActions(model: model).fixedSize() }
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
                            Spacer()
                            Text(age(session.limitDate) + "更新").foregroundStyle(soft).font(.caption)
                        }.frame(height: 30)
                        ForEach(session.limits, id: \.minutes) { limit in
                            VStack(spacing: 9) {
                                HStack {
                                    Text(limit.label)
                                    Text(model.prefs.percent(limit)).fontWeight(.semibold).foregroundStyle(limit.isNearLimit ? amber : model.prefs.theme.signal)
                                    Spacer()
                                    if let date = limit.resets {
                                        Text(date < Date() ? "已到重置时间，等待同步" : date.formatted(.dateTime.month().day().hour().minute()) + " 重置")
                                            .font(.caption).foregroundStyle(soft)
                                    }
                                }
                                Meter(limit: limit, agent: session.agent, remaining: model.prefs.remaining)
                            }.frame(height: 65)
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
    @State private var copied = false
    var body: some View {
        if let s = model.sessions.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 0) {
                PageBar(model: model, title: model.hiddenText ? s.agent.name : s.displayTitle)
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
                    TinyButton(icon: "folder", name: "在访达中打开") {
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: s.cwd)
                    }.disabled(s.cwd.isEmpty)
                    TinyButton(icon: copied ? "checkmark" : "doc.on.doc", name: "复制会话 ID") {
                        model.copy(s.thread)
                        copied = true
                    }
                    Spacer()
                    Text(age(s.updated)).font(.caption).foregroundStyle(soft)
                    Button { model.jump(s) } label: {
                        Label(s.agent.client == .cursor ? "打开 Cursor" : s.desktop ? "打开会话" : "切换到终端", systemImage: "arrow.up.right")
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
                            let selected = answers[key]?.contains(option.label) == true && custom[key, default: ""].isEmpty
                            Button {
                                custom[key] = ""
                                var values = answers[key] ?? []
                                if selected { values.removeAll { $0 == option.label } }
                                else if question.multiSelect == true { values.append(option.label) }
                                else { values = [option.label] }
                                answers[key] = values
                            } label: {
                                HStack {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? model.prefs.theme.signal : soft)
                                    VStack(alignment: .leading) {
                                        Text(option.label)
                                        if let desc = option.description { Text(desc).font(.caption).foregroundStyle(soft) }
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                        }
                        TextField("自定义回答", text: Binding(get: { custom[key] ?? "" }, set: { custom[key] = $0 }))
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
                }.disabled(request.questions.contains { (output[$0.question] ?? "").isEmpty })
            }.frame(height: 56).padding(.horizontal, 6)
        }
    }
}
