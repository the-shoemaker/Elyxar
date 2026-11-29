#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

extension PlatformImage {
    /// Largest pixel dimensions available.
    var pixelSize: CGSize {
        #if os(macOS)
        let rep = representations.max { $0.pixelsWide < $1.pixelsWide }
        if let rep, rep.pixelsWide > 0 { return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh) }
        return size
        #else
        return CGSize(width: size.width * scale, height: size.height * scale)
        #endif
    }
}
