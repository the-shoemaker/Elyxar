import AppKit
import SwiftUI

/// A pure blur of what is behind the window: the system blur with its grey
/// tint layers switched off and an adjustable radius, clipped to rounded corners.
final class PureBlurView: NSVisualEffectView {
    var radius: CGFloat = 20 { didSet { applyRadius() } }
    var cornerRadius: CGFloat = 16 { didSet { updateMask() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        appearance = NSAppearance(named: .darkAqua)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        applyRadius()
        updateMask()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyRadius()
    }

    private func applyRadius() {
        guard let root = layer else { return }
        // Follow the slider exactly: no implicit Core Animation fade between values.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        func walk(_ layer: CALayer) {
            switch layer.name {
            case "backdrop":
                layer.setValue(radius, forKeyPath: "filters.gaussianBlur.inputRadius")
                // Without this, small radii pull in transparent pixels past the edge: a dark rim.
                layer.setValue(true, forKeyPath: "filters.gaussianBlur.inputNormalizeEdges")
                layer.setValue(1.0, forKeyPath: "filters.colorSaturate.inputAmount")
            case "fill", "tone", "desktop tint":
                layer.isHidden = true // no grey wash: only the blur
            default: break
            }
            layer.sublayers?.forEach(walk)
        }
        walk(root)
    }

    private func updateMask() {
        guard cornerRadius > 0 else { maskImage = nil; return }
        let r = cornerRadius
        let size = NSSize(width: r * 2 + 1, height: r * 2 + 1)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        maskImage = image
    }
}

struct BackdropBlur: NSViewRepresentable {
    var radius: CGFloat
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> PureBlurView {
        let view = PureBlurView(frame: .zero)
        view.radius = radius
        view.cornerRadius = cornerRadius
        return view
    }

    func updateNSView(_ view: PureBlurView, context: Context) {
        if view.radius != radius { view.radius = radius }
        if view.cornerRadius != cornerRadius { view.cornerRadius = cornerRadius }
    }
}
