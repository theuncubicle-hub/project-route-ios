import SwiftUI

// MARK: Surfaces

private struct CardStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.05), radius: 1, y: 1)
                    .shadow(color: Theme.deep.opacity(scheme == .dark ? 0.5 : 0.10), radius: 12, y: 8)
            )
    }
}

extension View {
    /// A white (or deep navy) card: hairline border and one soft shadow.
    func card() -> some View { modifier(CardStyle()) }

    /// A translucent panel on the navy header.
    func deepPanel() -> some View {
        background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
    }

    /// Navy top bar with light controls, joined to a navy header below it.
    func deepBar() -> some View {
        toolbarBackground(Theme.deepTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }

    /// Page color, with navy above the top so pulling down never shows a seam.
    func page() -> some View {
        background {
            VStack(spacing: 0) {
                Theme.deepTop.frame(height: 340)
                Theme.ground
            }
            .ignoresSafeArea()
        }
    }

    /// Lists and forms on the app's own colors.
    func themedList() -> some View {
        scrollContentBackground(.hidden).background(Theme.ground.ignoresSafeArea())
    }
}

/// The navy block at the top of a page.
struct DeepHeader<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .background(LinearGradient(colors: [Theme.deepTop, Theme.deep], startPoint: .top, endPoint: .bottom))
    }
}

/// Title and close button for sheets.
struct SheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var close: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(Theme.display(25, relativeTo: .title2))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { if let close { close() } else { dismiss() } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.display(20, relativeTo: .title3))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Buttons

/// The main action. Navy on light pages; warm ivory on navy and in dark mode.
struct MainButtonStyle: ButtonStyle {
    var onDeep = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let ivory = onDeep || scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        configuration.label
            .font(Theme.display(18, relativeTo: .headline))
            .foregroundStyle(ivory ? Theme.deep : .white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(shape
                .fill(LinearGradient(colors: ivory ? [Theme.ivoryTop, Theme.ivory] : [Theme.deepTop, Theme.deep],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(ivory ? 0.35 : 0.22), radius: 9, y: 6))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(ivory ? 0.7 : 0.22), .clear],
                                                       startPoint: .top, endPoint: .center), lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .contentShape(shape)
    }
}

/// A quiet full-width action on a white card.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 50)
            .card()
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.5)
    }
}

/// Two to four choices side by side.
struct ChoiceBar<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(Theme.display(16, relativeTo: .subheadline))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.top, 2)
                        .foregroundStyle(on ? Theme.onMarker : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if on { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? Theme.selected : .clear) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

extension Theme {
    static let selected = Color(light: 0x0B1424, dark: 0xEFE8DA)
}

/// A button showing the time at one stop. Tap it to pick a length or type any number of minutes.
struct StopMinutesButton: View {
    let name: String
    @Binding var minutes: Int
    var prefix = ""
    @State private var typing = false
    @State private var typed = ""

    var body: some View {
        Menu {
            Picker("Time at \(name)", selection: $minutes) {
                ForEach(StopMinutes.choices(including: minutes), id: \.self) { Text(StopMinutes.label($0)).tag($0) }
            }
            Button("Other…", systemImage: "keyboard") {
                typed = ""
                typing = true
            }
        } label: {
            HStack(spacing: 5) {
                Text(minutes == 0 ? "Add time" : prefix + Format.duration(Double(minutes) * 60))
                    .font(Theme.display(15, relativeTo: .subheadline))
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 2)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.brassEdge)
            }
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.brassEdge, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Time at \(name): \(StopMinutes.label(minutes))")
        .accessibilityHint("Changes how long you stay")
        .alert("Time at \(name)", isPresented: $typing) {
            TextField("Minutes", text: $typed).keyboardType(.numberPad)
            Button("Set") { if let value = Int(typed) { minutes = min(max(value, 0), 24 * 60) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("How many minutes will you be there?")
        }
    }
}

// MARK: The route line

/// The route line from the app icon, drawn down the side of a list of stops.
struct RouteRail: View {
    enum Mark: Equatable { case start, stop, number(Int), end, none }

    let mark: Mark
    var above = true
    var below = true
    /// Distance from the top of the row to the middle of the marker.
    var center: CGFloat = 27

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                (above ? Theme.accent : .clear).frame(height: mark == .none ? 0 : center)
                (below ? Theme.accent : .clear)
            }
            .frame(width: 2.5)
            marker
        }
        .frame(width: 28)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var marker: some View {
        switch mark {
        case .start:
            ring(16, 3).padding(.top, center - 8)
        case .stop:
            Circle().fill(Theme.marker).frame(width: 12, height: 12)
                .background(Circle().fill(Theme.surface).padding(-3))
                .padding(.top, center - 6)
        case .number(let value):
            Text("\(value)")
                .font(.custom(Theme.Weight.bold.rawValue, fixedSize: value > 9 ? 12 : 14))
                .foregroundStyle(Theme.onMarker)
                .padding(.top, 2)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.marker))
                .background(Circle().fill(Theme.surface).padding(-3))
                .padding(.top, center - 12)
        case .end:
            ArrowHead().fill(Theme.marker).frame(width: 20, height: 18)
                .padding(.top, center - 9)
        case .none:
            EmptyView()
        }
    }

    private func ring(_ size: CGFloat, _ width: CGFloat) -> some View {
        Circle().strokeBorder(Theme.marker, lineWidth: width)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.surface).padding(-3))
    }
}

/// The icon's arrowhead, pointing down.
struct ArrowHead: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.26))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// One row on the route line.
struct RailRow<Trailing: View>: View {
    let mark: RouteRail.Mark
    var above = true
    var below = true
    let title: String
    var details: [String] = []
    var divider = false
    var action: (() -> Void)?
    var hint = ""
    @ViewBuilder let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var textSize

    /// Very large text puts the trailing control under the words instead of squeezing them.
    private var layout: AnyLayout {
        textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RouteRail(mark: mark, above: above, below: below)
            layout {
                if let action {
                    Button(action: action) { words }
                        .buttonStyle(.plain)
                        .accessibilityHint(hint)
                } else {
                    words
                }
                trailing
            }
            .padding(.vertical, 7)
            .frame(minHeight: 54)
            .overlay(alignment: .bottom) { if divider { Theme.line.frame(height: 1) } }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
            ForEach(details, id: \.self) { detail in
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(2)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension RailRow where Trailing == EmptyView {
    init(mark: RouteRail.Mark, above: Bool = true, below: Bool = true, title: String, details: [String] = [],
         divider: Bool = false, action: (() -> Void)? = nil, hint: String = "") {
        self.init(mark: mark, above: above, below: below, title: title, details: details, divider: divider,
                  action: action, hint: hint) { EmptyView() }
    }
}

struct Chevron: View {
    var color = Theme.quiet
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

/// The small route from the icon with one ring per stop, for saved trips.
struct MiniRoute: View {
    let stops: Int

    var body: some View {
        let count = min(max(stops, 1), 4)
        Canvas { context, size in
            let x: CGFloat = 7, top: CGFloat = 8, gap: CGFloat = 12
            let bottom = top + 10 + CGFloat(count - 1) * gap
            var line = Path()
            line.move(to: CGPoint(x: x, y: bottom))
            line.addLine(to: CGPoint(x: x, y: top))
            line.addLine(to: CGPoint(x: 21, y: top))
            context.stroke(line, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            var head = Path()
            head.move(to: CGPoint(x: 28, y: top))
            head.addLine(to: CGPoint(x: 19, y: top - 5.5))
            head.addLine(to: CGPoint(x: 21, y: top))
            head.addLine(to: CGPoint(x: 19, y: top + 5.5))
            head.closeSubpath()
            context.fill(head, with: .color(Theme.marker))
            for index in 0..<count {
                let spot = CGRect(x: x - 4, y: bottom - 4 - CGFloat(index) * gap, width: 8, height: 8)
                context.fill(Path(ellipseIn: spot), with: .color(Theme.surface))
                context.stroke(Path(ellipseIn: spot.insetBy(dx: 1, dy: 1)), with: .color(Theme.marker), lineWidth: 2)
            }
        }
        .frame(width: 30, height: 23 + CGFloat(count - 1) * 12)
        .accessibilityHidden(true)
    }
}

// MARK: The dial

/// The trip drawn to scale over fine minute marks, like a watch dial: sea glass for driving, brass for stops.
struct TripDial: View {
    struct Part: Hashable {
        let minutes: Double
        let isStop: Bool
    }

    let parts: [Part]

    /// A mark every 1, 2, 5… minutes, so there are never too many to read.
    static func step(for total: Double) -> Double {
        [1, 2, 5, 10, 15, 30, 60, 120].first { total / $0 <= 30 } ?? 240
    }

    var body: some View {
        let total = max(parts.reduce(0) { $0 + $1.minutes }, 1)
        Canvas { context, size in
            var x: CGFloat = 0
            for part in parts where part.minutes > 0 {
                let width: CGFloat = size.width * CGFloat(part.minutes / total)
                let height: CGFloat = part.isStop ? 7 : 5
                let bar = CGRect(x: x + (x > 0 ? 1 : 0), y: (7 - height) / 2, width: max(width - (x > 0 ? 2 : 1), 1.5), height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(part.isStop ? Theme.brass : Theme.glass))
                x += width
            }
            let step = Self.step(for: total)
            for index in 0...Int(total / step) {
                let major = index % 6 == 0
                let spot: CGFloat = size.width * CGFloat(Double(index) * step / total)
                let at: CGFloat = min(max(spot, 0.5), size.width - 0.5)
                var tick = Path()
                tick.move(to: CGPoint(x: at, y: 12))
                tick.addLine(to: CGPoint(x: at, y: major ? 19 : 16))
                context.stroke(tick, with: .color(.white.opacity(major ? 0.8 : 0.4)), lineWidth: 1)
            }
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }
}
