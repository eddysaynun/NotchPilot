import SwiftUI
import PilotCore

struct ActivityOverview: View {
    @Binding var query: SessionQuery
    let results: SessionQuery.Results
    let ready: Bool
    let compact: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: compact ? 12 : 22) {
            HStack(spacing: compact ? 4 : 12) {
                counter(.running, palette.accent)
                counter(.waiting, palette.warning)
                counter(.done, palette.secondary)
            }
            Divider().frame(height: 60)
            TimelineView(.periodic(from: .now, by: 60)) { clock in
                ActivityPlot(window: SessionQuery.chartSlots(at: clock.date), counts: results.activity,
                             selection: $query.slot)
            }
        }
        .padding(.horizontal, compact ? 10 : 16)
        .padding(.vertical, 12)
        .background { GroupSurface() }
    }

    private func counter(_ phase: Phase, _ tint: Color) -> some View {
        let selected = query.status == .phase(phase)
        let count = results.counts[phase, default: 0]
        return Button {
            query.status = selected ? .all : .phase(phase)
        } label: {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: phase.icon).foregroundStyle(count > 0 ? tint : palette.secondary)
                    Text(phase.rawValue)
                }.font(.callout).foregroundStyle(palette.secondary)
                Text(ready ? String(count) : "–")
                    .font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(selected ? palette.accent : palette.fg)
            }
            .frame(minWidth: compact ? 60 : 70, minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(HighlightButtonStyle(selected: selected))
        .help(selected ? "取消状态筛选" : "只看" + phase.rawValue + "的会话")
        .accessibilityLabel(phase.rawValue).accessibilityValue(ready ? "\(count) 个会话" : "正在读取")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// The pointer, keyboard, VoiceOver and menu share one half-hour scale.
struct ActivityScale {
    let window: ClosedRange<Int>
    let counts: [Int: Int]

    func available(including selected: Int?) -> [Int] {
        window.filter { counts[$0, default: 0] > 0 || selected == $0 }
    }

    func adjacent(to selected: Int?, forward: Bool) -> Int? {
        let slots = available(including: selected)
        if forward { return slots.first { $0 > (selected ?? Int.min) } }
        return slots.last { $0 < (selected ?? Int.max) }
    }

    func slot(at x: CGFloat, width: CGFloat) -> Int {
        guard width > 0 else { return window.lowerBound }
        let fraction = max(0, min(1, x / width))
        return min(window.upperBound, window.lowerBound + Int(fraction * CGFloat(window.count)))
    }
}

private struct ActivityPlot: View {
    let window: ClosedRange<Int>
    let counts: [Int: Int]
    @Binding var selection: Int?
    @Environment(\.palette) private var palette
    @State private var hover: Int?
    @GestureState private var dragging: Int?
    @FocusState private var focused: Bool

    private var period: Int? { dragging ?? hover ?? selection }
    private var scale: ActivityScale { ActivityScale(window: window, counts: counts) }

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                if let period {
                    Text(interval(period) + " · \(counts[period, default: 0]) 个会话")
                        .monospacedDigit().lineLimit(1)
                } else {
                    Text("会话活动").fontWeight(.medium)
                }
                Spacer(minLength: 0)
                if selection != nil {
                    Button { selection = nil } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 24, height: 24)
                    }.buttonStyle(HighlightButtonStyle()).accessibilityLabel("清除时段").help("清除时段")
                }
                Menu {
                    Picker("活跃时段", selection: $selection) {
                        Text("近 24 小时").tag(Int?.none)
                        Divider()
                        ForEach(scale.available(including: selection).reversed(), id: \.self) { slot in
                            Text(interval(slot) + " · \(counts[slot, default: 0]) 个会话").tag(Optional(slot))
                        }
                    }.pickerStyle(.inline)
                } label: {
                    HStack(spacing: 3) {
                        if period == nil { Text("近 24 小时") }
                        Image(systemName: "chevron.down").font(.caption.weight(.medium))
                    }.frame(minWidth: 22, minHeight: 24).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(HighlightButtonStyle()).menuIndicator(.hidden)
                .foregroundStyle(palette.secondary)
                .accessibilityLabel("选择活跃时段").help("选择活跃时段")
            }.font(.callout).frame(height: 24)
            bars
            HStack {
                Text(time(window.lowerBound))
                Spacer()
                Text(time(window.lowerBound + 24))
                Spacer()
                Text("现在")
            }.font(.caption).monospacedDigit().foregroundStyle(palette.secondary)
                .accessibilityHidden(true)
        }
        .onChange(of: window, initial: true) { _, slots in
            if let selection, !slots.contains(selection) { self.selection = nil }
            if let hover, !slots.contains(hover) { self.hover = nil }
        }
    }

    private var bars: some View {
        let peak = max(1, window.compactMap { counts[$0] }.max() ?? 0)
        return GeometryReader { geometry in
            let width = geometry.size.width / CGFloat(window.count)
            Canvas { context, size in
                for (offset, slot) in window.enumerated() {
                    let value = counts[slot, default: 0]
                    let selected = selection == slot
                    let highlighted = slot == period || selected
                    let height = max(2, size.height * Double(value) / Double(peak))
                    let x = CGFloat(offset) * width
                    let color = value == 0 ? palette.fg.opacity(0.16) : palette.accent
                    let column = CGRect(x: x + 1, y: size.height - height, width: max(1, width - 2), height: height)
                    if highlighted {
                        let band = CGRect(x: x, y: 0, width: width, height: size.height)
                        context.fill(Path(roundedRect: band, cornerRadius: 2), with: .color(palette.accent.opacity(0.16)))
                    }
                    let opacity = period == nil || highlighted ? 1.0 : 0.37
                    context.fill(Path(roundedRect: column, cornerRadius: 2), with: .color(color.opacity(opacity)))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { state in
                if case let .active(point) = state { hover = scale.slot(at: point.x, width: geometry.size.width) }
                else { hover = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .updating($dragging) { value, state, _ in
                    state = scale.slot(at: value.location.x, width: geometry.size.width)
                }
                .onEnded { value in
                    let index = scale.slot(at: value.location.x, width: geometry.size.width)
                    guard counts[index, default: 0] > 0 || selection == index else { return }
                    selection = selection == index ? nil : index
                })
        }
        .frame(height: 36)
        .focusable().focused($focused).focusEffectDisabled()
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 4).strokeBorder(palette.accent, lineWidth: 2)
                    .padding(-2).allowsHitTesting(false)
            }
        }
        .onKeyPress(.leftArrow) { step(forward: false); return .handled }
        .onKeyPress(.rightArrow) { step(forward: true); return .handled }
        .onKeyPress(.escape) { selection = nil; return .handled }
        .accessibilityElement(children: .ignore).accessibilityLabel("会话活动")
        .accessibilityValue(selection.map { interval($0) + "，\(counts[$0, default: 0]) 个会话" } ?? "近 24 小时")
        .accessibilityAdjustableAction { direction in step(forward: direction == .increment) }
        .help("拖动或点击选择时段，也可用左右方向键切换")
    }

    private func step(forward: Bool) {
        hover = nil
        selection = scale.adjacent(to: selection, forward: forward)
    }

    private func time(_ slot: Int) -> String {
        Date(timeIntervalSince1970: Double(slot) * 1800).formatted(date: .omitted, time: .shortened)
    }
    private func interval(_ slot: Int) -> String { time(slot) + "–" + time(slot + 1) }
}
