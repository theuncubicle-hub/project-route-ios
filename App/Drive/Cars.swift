import SwiftUI

/// The marker on the driving map. All car art is original.
struct CarStyle: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case sedan, suv, pickup, roadster, van, arrow
        case tree, sleigh, bow, pumpkins

        static let everyday: [Kind] = [.sedan, .suv, .pickup, .roadster, .van, .arrow]
        static let holiday: [Kind] = [.tree, .sleigh, .bow, .pumpkins]

        var title: String {
            switch self {
            case .sedan: return "Sedan"
            case .suv: return "SUV"
            case .pickup: return "Pickup"
            case .roadster: return "Roadster"
            case .van: return "Minivan"
            case .arrow: return "Arrow"
            case .tree: return "Tree truck"
            case .sleigh: return "Sleigh"
            case .bow: return "Big bow"
            case .pumpkins: return "Pumpkins"
            }
        }

        var hasColors: Bool { Self.everyday.contains(self) && self != .arrow }

        /// First and last day each year, as month and day.
        private var season: (from: (Int, Int), to: (Int, Int))? {
            switch self {
            case .tree, .sleigh: return ((11, 20), (12, 31))
            case .bow: return ((12, 1), (12, 31))
            case .pumpkins: return ((9, 22), (11, 30))
            default: return nil
            }
        }

        func inSeason(_ date: Date = Date()) -> Bool {
            guard let season else { return true }
            let day = Calendar.current.dateComponents([.month, .day], from: date)
            let now = (day.month ?? 0) * 100 + (day.day ?? 0)
            return now >= season.from.0 * 100 + season.from.1 && now <= season.to.0 * 100 + season.to.1
        }
    }

    enum Paint: String, Codable, CaseIterable {
        case red, blue, green, gold, silver, white, black

        var color: Color {
            switch self {
            case .red: return Color(hex: 0xA32B26)
            case .blue: return Color(hex: 0x3E5C78)
            case .green: return Color(hex: 0x4C6B58)
            case .gold: return Color(hex: 0xD0A53F)
            case .silver: return Color(hex: 0x8D97A5)
            case .white: return Color(hex: 0xF2F2F0)
            case .black: return Color(hex: 0x20262F)
            }
        }
    }

    var kind = Kind.sedan
    var paint = Paint.red
    /// The everyday car to go back to when a holiday ends.
    var usual = Kind.sedan

    /// What to draw today.
    var shown: Kind { kind.inSeason() ? kind : usual }
    var image: String { shown.hasColors ? "car-\(shown.rawValue)-\(paint.rawValue)" : "car-\(shown.rawValue)" }
    var label: String { shown.hasColors ? "\(paint.rawValue) \(shown.title.lowercased())" : shown.title.lowercased() }

    static var saved: CarStyle {
        get {
            UserDefaults.standard.data(forKey: AppSettings.carKey)
                .flatMap { try? JSONDecoder().decode(CarStyle.self, from: $0) } ?? CarStyle()
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: AppSettings.carKey) }
    }
}

/// The car seen from above, pointing up.
struct CarIcon: View {
    let style: CarStyle
    var height: CGFloat = 68

    var body: some View {
        Group {
            if style.shown == .arrow {
                ZStack {
                    Circle().fill(.white).shadow(color: .black.opacity(0.28), radius: 4, y: 2)
                    ArrowMark().fill(Color(hex: 0x1D5F62)).padding(height * 0.15)
                }
                .frame(width: height * 0.72, height: height * 0.72)
                .frame(height: height)
            } else {
                Image(style.image).resizable().scaledToFit().frame(height: height)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ArrowMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.maxY * 0.98))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.76))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.maxY * 0.98))
        path.closeSubpath()
        return path
    }
}

/// Pick a car and color. Holiday cars show up in season.
struct CarSheet: View {
    @State private var style = CarStyle.saved
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize.isAccessibilitySize ? 2 : 3) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Your car")
            ScrollView {
                VStack(spacing: 14) {
                    LazyVGrid(columns: columns, spacing: 8) { ForEach(CarStyle.Kind.everyday, id: \.self, content: tile) }
                    if style.kind.hasColors { paints }
                    let holidays = CarStyle.Kind.holiday.filter { $0.inSeason() }
                    if !holidays.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            SectionTitle("Holidays")
                            Text("Each one appears in season").font(.subheadline).foregroundStyle(Theme.quiet)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                        LazyVGrid(columns: columns, spacing: 8) { ForEach(holidays, id: \.self, content: tile) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            Button("Use \(style.label)") {
                CarStyle.saved = style
                dismiss()
            }
            .buttonStyle(MainButtonStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onAppear { if !style.kind.inSeason() { style.kind = style.usual } }
    }

    private func tile(_ kind: CarStyle.Kind) -> some View {
        let on = style.kind == kind
        var sample = style
        sample.kind = kind
        return Button {
            style.kind = kind
            if CarStyle.Kind.everyday.contains(kind) { style.usual = kind }
        } label: {
            VStack(spacing: 8) {
                CarIcon(style: sample, height: 84)
                Text(kind.title).font(.subheadline.weight(on ? .semibold : .medium)).foregroundStyle(Theme.ink)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .card()
            .overlay { if on { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var paints: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Color").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 0)], spacing: 0) {
                ForEach(CarStyle.Paint.allCases, id: \.self) { paint in
                    Button { style.paint = paint } label: {
                        Circle().fill(paint.color)
                            .overlay(Circle().strokeBorder(Theme.quiet.opacity(0.5), lineWidth: 1))
                            .frame(width: 28, height: 28)
                            .padding(4)
                            .overlay { if style.paint == paint { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(paint.rawValue.capitalized)
                    .accessibilityAddTraits(style.paint == paint ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .card()
    }
}
