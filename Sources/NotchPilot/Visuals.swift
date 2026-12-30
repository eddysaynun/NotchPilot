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
            let tint = warning ? palette.warning : palette.accent
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(limit.label + (compact ? "" : prefs.quotaTitle))
                    Spacer()
                    if expired {
                        Text("待同步").foregroundStyle(palette.secondary)
                    } else {
                        if compact { resetTime }
                        if warning {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(tint)
                                .accessibilityLabel("已达到额度预警值")
                        }
                        Text(prefs.percent(limit)).monospacedDigit()
                            .font(.system(size: compact ? 13 : 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(tint)
                    }
                }
                if !expired {
                    GeometryReader { geo in
                        Capsule().fill(tint.opacity(0.15)).overlay(alignment: .leading) {
                            Capsule().fill(tint)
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
                .foregroundStyle(palette.secondary).font(compact ? .caption : .callout)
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
                .foregroundStyle(pinned ? palette.accent : palette.secondary)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(HighlightButtonStyle()).help(label).accessibilityLabel(label)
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

struct HighlightButtonStyle: ButtonStyle {
    var selected = false
    @Environment(\.palette) private var palette
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .background {
                shape.fill((selected ? palette.accent : palette.fg)
                    .opacity(configuration.isPressed ? 0.15 : selected ? 0.10 : hovered ? 0.06 : 0))
                if selected { shape.strokeBorder(palette.accent, lineWidth: 1) }
            }
            .onHover { hovered = $0 }
    }
}

extension Palette {
    func status(_ phase: Phase) -> Color {
        switch phase {
        case .running: return accent
        case .waiting: return warning
        case .failed: return error
        default: return secondary
        }
    }
}

// A plain macOS field dims its native placeholder even on dark glass.
// Draw the hint using the same adaptive foreground as the other controls.
struct SearchInput: View {
    let prompt: String
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    @Environment(\.palette) private var palette
    @State private var composing = false

    var body: some View {
        let fullContrast = palette.highContrast || Palette.ratio(palette.foreground, palette.groupColor) < 7
        TextField("", text: $text)
            .textFieldStyle(.plain).focused(focus).accessibilityLabel(prompt)
            // AppKit shows marked text before SwiftUI updates the binding.
            .onReceive(NotificationCenter.default.publisher(for: NSText.didChangeNotification)) { note in
                guard focus.wrappedValue, let editor = note.object as? NSTextView, editor.isFieldEditor,
                      editor.window?.firstResponder === editor else { return }
                composing = editor.hasMarkedText()
            }
            .onChange(of: focus.wrappedValue) { _, active in if !active { composing = false } }
            .background(alignment: .leading) {
                if text.isEmpty && !composing {
                    Text(prompt).opacity(fullContrast ? 1 : 0.82).lineLimit(1)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}
