import AppKit

/// UI tokens for the Mac app. Every colour, font, size, space and symbol in a view comes from here.
/// Names follow design/tokens.css. scripts/check-tokens.sh fails when a literal appears in another file.
enum Tokens {
    enum Color {
        static let menuTextSecondary = NSColor.secondaryLabelColor
        static let danger = NSColor.systemRed
        /// Template images are drawn in black; macOS tints them for the menu bar.
        static let template = NSColor.black
    }

    enum Font {
        static let menu = NSFont.menuFont(ofSize: 0)
        static let menuBold = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        static let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    }

    enum Space {
        static let s1: CGFloat = 2
        static let s2: CGFloat = 4
        static let s3: CGFloat = 6
        static let s4: CGFloat = 10
        static let s5: CGFloat = 14
        static let s6: CGFloat = 20
    }

    enum Size {
        /// Width of the status rows at the top of a menu.
        static let info: CGFloat = 252
        /// Right tab stop for the status text in a folder row.
        static let statusTab: CGFloat = 200
        /// Width of the text fields in the Google client alert.
        static let alertField: CGFloat = 300
        static let alertFieldHeight: CGFloat = 24
        /// Menu bar icon: drawn on Lucide's 24-unit grid with a 2-unit stroke, shown at 18 pt.
        static let menuBarIcon: CGFloat = 18
        static let iconGrid: CGFloat = 24
        static let iconStroke: CGFloat = 2
    }

    enum Motion {
        /// The upload arrow moves up and down while files upload.
        static let frameInterval: TimeInterval = 1.0 / 20
        static let framesPerCycle = 24
        /// How far the arrow moves, in grid units.
        static let lift: CGFloat = 1.4
    }

    enum Symbol {
        static let folder = "folder"
    }
}
