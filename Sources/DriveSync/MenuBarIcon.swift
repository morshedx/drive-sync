import AppKit

/// The menu bar icon, in the app icon's line style: Lucide's open cloud on a 24-unit grid with a 2-unit stroke.
/// The cloud never changes. The mark in its middle shows the state.
enum MenuBarIcon {
    enum Mark: Equatable {
        case upload
        case check
        case cross
        case pause
        case off
    }

    /// Draws the icon. `lift` moves the upload arrow up (negative) or down (positive), in grid units.
    static func image(_ mark: Mark, lift: CGFloat = 0, label: String) -> NSImage {
        let side = Tokens.Size.menuBarIcon
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let scale = side / Tokens.Size.iconGrid
            let path = cloud()
            path.append(markPath(mark, lift: lift))
            path.transform(using: AffineTransform(scale: scale))
            path.lineWidth = Tokens.Size.iconStroke * scale
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            Tokens.Color.template.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = label
        return image
    }

    // MARK: - Geometry (24-unit grid, y down, same as SVG)

    /// Lucide "cloud-upload" outline: M4 14.899 A7 7 0 1 1 15.71 8 h1.79 a4.5 4.5 0 0 1 2.5 8.242
    private static func cloud() -> NSBezierPath {
        let path = NSBezierPath()
        let start = NSPoint(x: 4, y: 14.899)
        let bigCentre = NSPoint(x: 9, y: 10)
        let shoulder = NSPoint(x: 15.71, y: 8)
        let smallCentre = NSPoint(x: 17.5, y: 12.5)
        let end = NSPoint(x: 20, y: 16.242)
        path.move(to: start)
        path.appendArc(
            withCenter: bigCentre, radius: 7,
            startAngle: angle(from: bigCentre, to: start), endAngle: angle(from: bigCentre, to: shoulder),
            clockwise: false)
        path.line(to: NSPoint(x: 17.5, y: 8))
        path.appendArc(
            withCenter: smallCentre, radius: 4.5,
            startAngle: 270, endAngle: angle(from: smallCentre, to: end),
            clockwise: false)
        return path
    }

    private static func markPath(_ mark: Mark, lift: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        func line(_ points: [(CGFloat, CGFloat)]) {
            guard let first = points.first else { return }
            path.move(to: NSPoint(x: first.0, y: first.1))
            for point in points.dropFirst() { path.line(to: NSPoint(x: point.0, y: point.1)) }
        }
        switch mark {
        case .upload:
            line([(12, 13 + lift), (12, 21 + lift)])
            line([(8, 17 + lift), (12, 13 + lift), (16, 17 + lift)])
        case .check:
            line([(8.5, 16.8), (11, 19.3), (15.5, 14.8)])
        case .cross:
            line([(9.5, 14.5), (14.5, 19.5)])
            line([(14.5, 14.5), (9.5, 19.5)])
        case .pause:
            line([(10.5, 14.5), (10.5, 19.5)])
            line([(13.5, 14.5), (13.5, 19.5)])
        case .off:
            line([(9, 19.5), (15, 13.5)])
        }
        return path
    }

    private static func angle(from centre: NSPoint, to point: NSPoint) -> CGFloat {
        atan2(point.y - centre.y, point.x - centre.x) * 180 / .pi
    }
}
