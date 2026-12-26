import SwiftUI
import AppKit
import ImageIO

/// Keep the scene order and UTF-8 arithmetic in sync with windows/src/renderer/scenery.js.
struct ConferenceScenery: Hashable {
    static let scenes = Preferences.artScenes
    private static let originals = [
        "NEURIPS": "glacier", "ICML": "karst", "CVPR": "alpine", "SIGKDD": "canyon",
        "ACL": "sakura", "ICLR": "falls", "AAAI": "volcano", "EMNLP": "autumn",
        "SIGGRAPH": "coast", "SIGIR": "dunes", "ICCV": "winter", "ECCV": "cloudsea"
    ]

    let scene: String
    let hue: Int
    let zoom: Double
    let anchor: Double

    init(_ conference: String) {
        let name = ConferenceItem.extractBaseConferenceName(conference).uppercased()
        let key = name == "ACM SIGGRAPH" ? "SIGGRAPH" : name == "KDD" ? "SIGKDD" : name
        if let scene = Self.originals[key] {
            self.scene = scene
            hue = 0
            zoom = 1
            anchor = 0.75
            return
        }
        // Hash the name only, so a new deadline or a change in list order never changes the view.
        var code = Int(key.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 })
        scene = Self.scenes[code % Self.scenes.count]
        code /= Self.scenes.count
        hue = code % 29 - 14
        code /= 29
        zoom = 1 + Double(1 + code % 16) / 100
        anchor = 0.60 + Double(code / 16 % 4) / 10
    }
}

/// Only store the appearance fields needed to render a timeline entry.
struct LandscapeStyle: Equatable {
    enum Phase: String, CaseIterable {
        case dawn = "晨曦", day = "日光", dusk = "暮色", night = "夜幕"

        init(hour: Int) {
            switch hour {
            case 5..<9: self = .dawn
            case 9..<17: self = .day
            case 17..<20: self = .dusk
            default: self = .night
            }
        }

        var hours: String {
            switch self {
            case .dawn: return "05:00–09:00"
            case .day: return "09:00–17:00"
            case .dusk: return "17:00–20:00"
            case .night: return "20:00–05:00"
            }
        }

        var symbol: String {
            switch self {
            case .dawn: return "sunrise"
            case .day: return "sun.max"
            case .dusk: return "sunset"
            case .night: return "moon.stars"
            }
        }

        var gradient: LinearGradient {
            let sky: Color, ground: Color
            switch self {
            case .dawn:
                sky = Color(red: 1, green: 0.65, blue: 0.46).opacity(0.36)
                ground = Color(red: 0.35, green: 0.32, blue: 0.61).opacity(0.28)
            case .day:
                sky = Color(red: 0.49, green: 0.80, blue: 1).opacity(0.12)
                ground = Color(red: 0.23, green: 0.61, blue: 0.53).opacity(0.1)
            case .dusk:
                sky = Color(red: 0.91, green: 0.40, blue: 0.21).opacity(0.38)
                ground = Color(red: 0.32, green: 0.14, blue: 0.41).opacity(0.40)
            case .night:
                sky = Color(red: 0.05, green: 0.12, blue: 0.36).opacity(0.58)
                ground = Color(red: 0.02, green: 0.15, blue: 0.20).opacity(0.40)
            }
            return LinearGradient(colors: [sky, ground], startPoint: .top, endPoint: .bottom)
        }
    }

    var mode: String
    var scene: String
    var phase: Phase
    var photoStamp: TimeInterval?
    var scale: CGFloat = 1
    var opacity = 1.0
    var layout = "standard"

    static let allScenes = ConferenceScenery.scenes + Preferences.extraScenes

    static func seasonalScene(month: Int) -> String {
        switch month {
        case 3...5: return "spring"
        case 6...8: return "summer"
        case 9...11: return "fall"
        default: return "frost"
        }
    }

    init(mode: String = "scenery", scene: String = "auto", phase: Phase = .day) {
        self.mode = mode
        self.scene = Self.allScenes.contains(scene) ? scene : "auto"
        if mode == "photo" {
            photoStamp = (try? SharedDataStore.shared.backgroundFile.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate?.timeIntervalSince1970
        }
        self.phase = phase
    }

    init(_ preferences: Preferences, at date: Date) {
        self.init(mode: preferences.art_mode, scene: preferences.art_scene,
                  phase: Phase(hour: Calendar.current.component(.hour, from: date)))
        if mode == "season" {
            scene = Self.seasonalScene(month: Calendar(identifier: .gregorian).component(.month, from: date))
        }
        scale = CGFloat(preferences.widget_scale) / 100
        opacity = Double(preferences.widget_opacity) / 100
        layout = preferences.widget_layout
    }

    var minimal: Bool { mode == "minimal" }
    static let sceneNames = [
        "glacier": "冰川", "karst": "喀斯特", "alpine": "高山", "canyon": "峡谷",
        "sakura": "樱花", "falls": "瀑布", "volcano": "火山", "autumn": "秋林",
        "coast": "海岸", "dunes": "沙丘", "winter": "冬雪", "cloudsea": "云海",
        "spring": "春樱", "summer": "夏野", "fall": "秋山", "frost": "霜冬",
        "bamboo": "竹林", "moonlake": "月湖", "snowpeak": "雪峰", "lavender": "薰衣草",
        "grassland": "草原", "aurora": "极光", "bay": "海湾", "maple": "红枫"
    ]
}

private enum LandscapeKey: EnvironmentKey {
    static let defaultValue = LandscapeStyle()
}

extension EnvironmentValues {
    var landscapeStyle: LandscapeStyle {
        get { self[LandscapeKey.self] }
        set { self[LandscapeKey.self] = newValue }
    }
}

struct ConferenceLandscape: View {
    @Environment(\.landscapeStyle) private var style
    let conference: String
    var thumbnail = false

    /// The dot uses the same scene as the cover without loading a bitmap for every selected conference.
    static func swatch(_ conference: String, style: LandscapeStyle) -> some View {
        let art = ConferenceScenery(conference)
        let color: Color
        switch style.scene == "auto" ? art.scene : style.scene {
        case "glacier": color = Color(red: 0.25, green: 0.60, blue: 0.74)
        case "karst": color = Color(red: 0.15, green: 0.57, blue: 0.52)
        case "alpine": color = Color(red: 0.29, green: 0.47, blue: 0.72)
        case "canyon": color = Color(red: 0.79, green: 0.35, blue: 0.20)
        case "sakura": color = Color(red: 0.85, green: 0.42, blue: 0.58)
        case "falls": color = Color(red: 0.27, green: 0.56, blue: 0.36)
        case "volcano": color = Color(red: 0.78, green: 0.24, blue: 0.15)
        case "autumn": color = Color(red: 0.84, green: 0.43, blue: 0.13)
        case "coast": color = Color(red: 0.15, green: 0.53, blue: 0.69)
        case "dunes": color = Color(red: 0.83, green: 0.59, blue: 0.22)
        case "winter": color = Color(red: 0.34, green: 0.46, blue: 0.62)
        default: color = Color(red: 0.55, green: 0.45, blue: 0.68)
        }
        return Circle().fill(color.gradient).frame(width: 9, height: 9)
            .hueRotation(.degrees(style.scene == "auto" ? Double(art.hue) : 0))
            .accessibilityHidden(true)
    }

    private static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 35
        cache.totalCostLimit = 14 * 1024 * 1024
        return cache
    }()

    private func image(for scene: String) -> NSImage? {
        let photo = style.mode == "photo" && style.photoStamp != nil
        let name = photo ? "user-" + String(style.photoStamp ?? 0) : scene
        let key = (thumbnail ? "small-" + name : name) as NSString
        if let image = Self.images.object(forKey: key) { return image }
        let file = photo ? SharedDataStore.shared.backgroundFile : Bundle.main.url(forResource: scene, withExtension: "jpg", subdirectory: "Landscapes")
        guard let url = file,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Render list art at its actual display scale rather than decoding a full cover per row.
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: thumbnail ? 192 : 1100]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: bitmap, size: .zero)
        Self.images.setObject(image, forKey: key, cost: bitmap.bytesPerRow * bitmap.height)
        return image
    }

    var body: some View {
        let art = ConferenceScenery(conference)
        let automatic = style.scene == "auto" && style.mode != "photo"
        GeometryReader { geo in
            ZStack {
                Color(red: 0.02, green: 0.12, blue: 0.15)
                if style.mode == "solid" {
                    Color(red: 0.032, green: 0.263, blue: 0.251)
                } else if !style.minimal, let image = image(for: style.scene == "auto" ? art.scene : style.scene) {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height,
                               alignment: style.mode != "photo" && (thumbnail || geo.size.width < geo.size.height * 1.5) ? .trailing : .center)
                        .scaleEffect(automatic ? art.zoom : 1, anchor: UnitPoint(x: art.anchor, y: 0.5))
                        .hueRotation(.degrees(automatic ? Double(art.hue) : 0))
                        .saturation(style.mode == "ink" ? 0.08 : 1)
                    if style.mode == "daylight" { style.phase.gradient }
                    if style.mode == "ink" {
                        LinearGradient(colors: [Color(red: 0.24, green: 0.40, blue: 0.36).opacity(0.26),
                                                Color(red: 0.78, green: 0.75, blue: 0.63).opacity(0.12)],
                                       startPoint: .bottomLeading, endPoint: .topTrailing)
                    }
                    if style.mode == "glass" {
                        RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial)
                            .environment(\.colorScheme, .dark)
                            .mask(LinearGradient(colors: [.white, .white.opacity(0.84), .clear],
                                                 startPoint: .leading, endPoint: .trailing))
                        LinearGradient(colors: [.white.opacity(0.18), .clear, .white.opacity(0.09)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    if style.mode == "photo" { Color.black.opacity(0.28) }
                }
                if style.mode != "solid" {
                    LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0),
                                       .init(color: .black.opacity(0.24), location: 0.46),
                                       .init(color: .clear, location: 0.72)],
                               startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black.opacity(0.64)], startPoint: .center, endPoint: .bottom)
                }
            }
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A single vector mark for the menu, settings and all three widget sizes.
struct SummitMark: View {
    var tint: Color = .primary
    var width: CGFloat = 35

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path(ellipseIn: CGRect(x: 4, y: 1.5, width: 7.2, height: 7.2))
                .fill(Color(red: 0.97, green: 0.58, blue: 0.23))
            Path { p in
                p.move(to: CGPoint(x: 0.8, y: 19.3))
                p.addLine(to: CGPoint(x: 10, y: 9.1))
                p.addQuadCurve(to: CGPoint(x: 12.9, y: 9.2), control: CGPoint(x: 11.5, y: 7.6))
                p.addLine(to: CGPoint(x: 15.7, y: 12.4))
                p.addLine(to: CGPoint(x: 9.6, y: 20.2))
                p.addLine(to: CGPoint(x: 1.2, y: 20.2))
                p.closeSubpath()
            }.fill(tint.opacity(0.62))
            Path { p in
                p.move(to: CGPoint(x: 11.6, y: 20.2))
                p.addLine(to: CGPoint(x: 22.1, y: 5.7))
                p.addQuadCurve(to: CGPoint(x: 24.9, y: 5.8), control: CGPoint(x: 23.5, y: 3.8))
                p.addLine(to: CGPoint(x: 34.2, y: 19.0))
                p.addQuadCurve(to: CGPoint(x: 33.3, y: 20.2), control: CGPoint(x: 35, y: 20.2))
                p.closeSubpath()
                p.move(to: CGPoint(x: 18.3, y: 14.5))
                p.addLine(to: CGPoint(x: 23.6, y: 7.2))
                p.addLine(to: CGPoint(x: 27, y: 12.6))
                p.addLine(to: CGPoint(x: 23.5, y: 11.3))
                p.addLine(to: CGPoint(x: 21.5, y: 14.6))
                p.addLine(to: CGPoint(x: 20.6, y: 13.5))
                p.closeSubpath()
            }.fill(tint, style: FillStyle(eoFill: true))
        }
        .frame(width: 35, height: 22)
        .scaleEffect(width / 35)
        .frame(width: width, height: width * 22 / 35)
        .accessibilityHidden(true)
    }
}
