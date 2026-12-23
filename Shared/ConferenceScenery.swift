import SwiftUI
import AppKit
import ImageIO

/// Keep the scene order and UTF-8 arithmetic in sync with windows/src/renderer/scenery.js.
struct ConferenceScenery: Hashable {
    static let scenes = ["glacier", "karst", "alpine", "canyon", "sakura", "falls",
                         "volcano", "autumn", "coast", "dunes", "winter", "cloudsea"]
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
        hue = code % 55 - 27
        code /= 55
        zoom = 1 + Double(1 + code % 16) / 100
        anchor = 0.60 + Double(code / 16 % 4) / 10
    }
}

struct ConferenceLandscape: View {
    let conference: String
    var thumbnail = false

    private static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 16
        cache.totalCostLimit = 14 * 1024 * 1024
        return cache
    }()

    private func image(for scene: String) -> NSImage? {
        let key = (thumbnail ? "small-" + scene : scene) as NSString
        if let image = Self.images.object(forKey: key) { return image }
        guard let url = Bundle.main.url(forResource: scene, withExtension: "jpg", subdirectory: "Landscapes"),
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
        GeometryReader { geo in
            ZStack {
                Color(red: 0.02, green: 0.12, blue: 0.15)
                if let image = image(for: art.scene) {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height,
                               alignment: geo.size.width < geo.size.height * 1.5 ? .trailing : .center)
                        .scaleEffect(art.zoom, anchor: UnitPoint(x: art.anchor, y: 0.5))
                        .hueRotation(.degrees(Double(art.hue)))
                }
                LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0),
                                       .init(color: .black.opacity(0.24), location: 0.46),
                                       .init(color: .clear, location: 0.72)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, .black.opacity(0.64)], startPoint: .center, endPoint: .bottom)
            }
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
