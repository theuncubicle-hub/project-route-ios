import CoreText
import SwiftUI

/// "Midnight": navy close to black, warm ivory buttons on dark, sea glass for the route,
/// and a little brass for time spent at a stop. Each color has one job.
enum Theme {
    static let deep = Color(hex: 0x0B1424)
    static let deepTop = Color(hex: 0x17243B)
    static let ivory = Color(hex: 0xEFE8DA)
    static let ivoryTop = Color(hex: 0xFBF8F1)
    /// The route and links on navy.
    static let glass = Color(hex: 0xB5DDD4)
    /// Quiet text on navy.
    static let softOnDeep = Color(hex: 0xC2C9D4)
    /// Time at a stop.
    static let brass = Color(hex: 0xD8B77C)
    static let brassEdge = Color(hex: 0xC9AC74)

    /// The route and links on light pages.
    static let accent = Color(light: 0x1D5F62, dark: 0xB5DDD4)
    /// A switch that is on.
    static let toggle = Color(light: 0x1D5F62, dark: 0x3C8C86)
    static let ground = Color(light: 0xF4F5F7, dark: 0x070D18)
    static let surface = Color(light: 0xFFFFFF, dark: 0x141D2D)
    static let well = Color(light: 0xEBECEF, dark: 0x0F1726)
    static let line = Color(light: 0xE1E4E9, dark: 0x2B364A)
    static let ink = Color(light: 0x111A29, dark: 0xFFFFFF)
    static let quiet = Color(light: 0x596474, dark: 0xB3BAC6)
    /// Stop markers, and the filled part of a selected control.
    static let marker = Color(light: 0x0B1424, dark: 0xFFFFFF)
    static let onMarker = Color(light: 0xFFFFFF, dark: 0x0B1424)
    static let danger = Color(light: 0x96302A, dark: 0xF2A59E)

    enum Weight: String { case medium = "Overpass-Medium", semibold = "Overpass-SemiBold", bold = "Overpass-Bold" }

    /// Overpass (SIL Open Font License) for headings, times and buttons. Scales with Dynamic Type.
    static func display(_ size: CGFloat, _ weight: Weight = .semibold, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    static func registerFonts() {
        for name in ["Overpass-Medium", "Overpass-SemiBold", "Overpass-Bold"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    /// Navigation titles use the display face too.
    static func styleBars() {
        if let large = UIFont(name: Weight.semibold.rawValue, size: 32), let small = UIFont(name: Weight.semibold.rawValue, size: 18) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
            UINavigationBar.appearance().titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small, maximumPointSize: 24)]
        }
    }
}

extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }

    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
