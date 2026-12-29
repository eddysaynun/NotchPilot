import SwiftUI
import PilotCore

func quotaRefreshDates(for limits: [Limit], now: Date = Date()) -> [Date] {
    let resets = Set(limits.compactMap(\.resets).filter { $0 > now })
    guard !resets.isEmpty else { return [now] }
    // SwiftUI can skip the final entry of an explicit schedule on macOS.
    // Keep every actual reset before the end, including after waking from sleep.
    return [now] + resets.sorted() + [.distantFuture]
}

struct QuotaRow: View {
    let limit: Limit
    let prefs: Preferences
    var compact = false
    @Environment(\.palette) private var palette

    var body: some View {
        // The row displays absolute times. It only needs to redraw at reset.
        TimelineView(.explicit(quotaRefreshDates(for: [limit]))) { clock in
            let expired = limit.expired(at: clock.date)
            let warning = prefs.quotas.warns(limit, at: clock.date)
            let tint = warning ? Color.orange : palette.accent
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(limit.label + (compact ? "" : prefs.quotaTitle))
                    Spacer()
                    if expired {
                        Text("待同步").foregroundStyle(.secondary)
                    } else {
                        if compact { resetTime }
                        Text(prefs.percent(limit)).monospacedDigit()
                            .font(.system(size: compact ? 13 : 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(tint)
                    }
                }
                if !expired {
                    GeometryReader { geo in
                        Capsule().fill(tint.opacity(0.15)).overlay(alignment: .leading) {
                            Capsule().fill(tint.gradient)
                                .frame(width: geo.size.width * (prefs.remaining ? 100 - limit.used : limit.used) / 100)
                        }
                    }.frame(height: 6)
                    if !compact { resetTime }
                }
            }.frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var resetTime: some View {
        if let date = limit.resets {
            Text(date.formatted(.dateTime.month().day().hour().minute()) + " 重置")
                .foregroundStyle(.secondary).font(.caption)
        }
    }
}

struct QuotaPin: View {
    @ObservedObject var model: Model
    let agent: Agent
    @Environment(\.palette) private var palette

    var body: some View {
        let pinned = model.prefs.quotaAccountID == agent.id
        let label = pinned ? "顶栏恢复自动选择" : "顶栏优先显示 " + agent.name
        Button {
            model.prefs.quotaAccountID = pinned ? nil : agent.id
        } label: {
            Image(systemName: pinned ? "pin.fill" : "pin")
                .foregroundStyle(pinned ? palette.accent : palette.fg.opacity(0.6))
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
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
