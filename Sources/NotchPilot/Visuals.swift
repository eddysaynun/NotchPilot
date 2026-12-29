import SwiftUI
import PilotCore

struct AgentMark: View {
    let agent: Agent
    let tint: Color
    var body: some View {
        let symbol = agent == .codex ? "terminal.fill" : agent == .second ? "square.stack.3d.up.fill" : "sun.max.fill"
        Image(systemName: symbol).resizable().scaledToFit().foregroundStyle(tint)
    }
}

struct Avatar: View {
    let agent: Agent
    @Environment(\.palette) private var palette
    var body: some View {
        let color = palette.fg.opacity(0.80)
        AgentMark(agent: agent, tint: color).frame(width: 18, height: 18).frame(width: 36, height: 36)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(color.opacity(0.11)))
            .help(agent.rawValue)
    }
}

struct Meter: View {
    let limit: Limit
    let agent: Agent
    let remaining: Bool
    @Environment(\.palette) private var palette
    var body: some View {
        let tint = limit.used >= 90 ? Color.orange : palette.accent
        GeometryReader { geo in
            Capsule().fill(tint.opacity(0.15)).overlay(alignment: .leading) {
                Capsule().fill(tint.gradient)
                    .frame(width: geo.size.width * (remaining ? 100 - limit.used : limit.used) / 100)
            }
        }.frame(height: 6)
    }
}

struct PanelPreview: View {
    @ObservedObject var model: Model
    var body: some View {
        CollapsedView(model: model)
            .frame(width: model.gap + (model.prefs.compact ? 80 : 146), height: model.bar)
            .background(.black, in: Notch())
            .frame(maxWidth: .infinity).frame(height: 78, alignment: .top)
            .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }
}
