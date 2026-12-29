import SwiftUI
import PilotCore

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
