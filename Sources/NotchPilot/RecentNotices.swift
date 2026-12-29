import SwiftUI
import PilotCore

struct RecentNotices: View {
    @ObservedObject var model: Model
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var hovered: UUID?

    var body: some View {
        let entries = model.history.entries
        VStack(spacing: 0) {
            HStack {
                Text("最近通知").font(.headline)
                Spacer()
                if !entries.isEmpty {
                    Button("清空") { model.history = NoticeHistory() }
                        .buttonStyle(.plain).foregroundStyle(palette.accent)
                }
            }.frame(height: 44).padding(.horizontal, 16)
            Divider()
            if entries.isEmpty {
                Text("暂无任务通知").foregroundStyle(.secondary).frame(height: 90)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            if let session = entry.session(in: model.sessions) {
                                row(entry, session)
                            }
                        }
                    }.padding(6)
                }.frame(height: CGFloat(min(6, entries.count)) * 58 + 12)
                    .scrollBounceBehavior(.basedOnSize)
            }
        }.frame(width: 368).font(.system(size: 13, design: model.prefs.theme.type.design))
            .foregroundStyle(palette.fg).background(palette.bg)
    }

    private func row(_ entry: NoticeHistory.Entry, _ session: Session) -> some View {
        let phase = entry.phase
        let tint: Color = phase == .failed ? .red : phase == .waiting ? .orange : palette.accent
        return Button {
            dismiss()
            model.jump(session)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: phase.icon).foregroundStyle(tint).frame(width: 18)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.hiddenText ? "会话 " + session.privateLabel : session.displayTitle)
                        .fontWeight(.medium).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(phase.rawValue).fixedSize()
                        Text(session.agent.name).lineLimit(1)
                    }.font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(entry.time, style: .time).monospacedDigit().font(.caption)
                    .foregroundStyle(.secondary).fixedSize()
            }.padding(.horizontal, 10).frame(height: 58)
                .background(palette.fg.opacity(hovered == entry.id ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 ? entry.id : nil }
            .help(session.openLabel + " · " + entry.time.formatted(date: .abbreviated, time: .standard))
    }
}
