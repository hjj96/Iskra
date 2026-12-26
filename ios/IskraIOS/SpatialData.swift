import Foundation
#if canImport(UIKit) && !SWIFT_PACKAGE
import UIKit
#endif

/// Source geometry from the asset catalogue. Device and headless tests
/// read the same data, independently of display density.
struct SpatialData {
    let data: Data
    init?(name: String) {
        #if canImport(UIKit) && !SWIFT_PACKAGE
        guard let item = NSDataAsset(name: name) else { return nil }
        data = item.data
        #else
        let fallback = URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Assets.xcassets")
        let root = ProcessInfo.processInfo.environment["ISKRA_ASSETS"] ?? fallback.path
        let url = URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent(name + ".dataset")
        struct Entry: Decodable {
            struct File: Decodable { let filename: String }
            let data: [File]
        }
        guard let contents = try? Data(contentsOf: url.appendingPathComponent("Contents.json")),
              let file = (try? JSONDecoder().decode(Entry.self, from: contents))?.data.first,
              let payload = try? Data(contentsOf: url.appendingPathComponent(file.filename), options: .mappedIfSafe)
        else { return nil }
        data = payload
        #endif
    }
}

extension SIMD4 where Scalar == Float {
    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.init(Float(red), Float(green), Float(blue), Float(alpha))
    }
}
