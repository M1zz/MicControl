// MenuBarIcon.swift
// The menu bar mark: the app icon's mic capsule inside its level ring,
// so it never reads as the system's own microphone indicator.

import AppKit

enum MenuBarIcon {
    static let normal = make(muted: false)
    static let muted = make(muted: true)

    private static func make(muted: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()

            // Level ring, open at the bottom, two-thirds "filled" like the app icon.
            let center = NSPoint(x: 9, y: 9)
            let ring = NSBezierPath()
            ring.appendArc(withCenter: center, radius: 7.6, startAngle: 135, endAngle: 45, clockwise: false)
            ring.lineWidth = 1.6
            ring.lineCapStyle = .round
            ring.stroke()

            // Mic capsule.
            NSBezierPath(roundedRect: NSRect(x: 6.6, y: 3.8, width: 4.8, height: 8), xRadius: 2.4, yRadius: 2.4).fill()

            // Stand.
            let stand = NSBezierPath()
            stand.move(to: NSPoint(x: 9, y: 12.2))
            stand.line(to: NSPoint(x: 9, y: 14.6))
            stand.lineWidth = 1.4
            stand.lineCapStyle = .round
            stand.stroke()

            if muted {
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: 3.2, y: 3.2))
                slash.line(to: NSPoint(x: 14.8, y: 14.8))
                slash.lineWidth = 1.6
                slash.lineCapStyle = .round
                // Clear a gap around the slash so it stays legible over the capsule.
                NSGraphicsContext.current?.compositingOperation = .clear
                slash.lineWidth = 3.6
                slash.stroke()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                slash.lineWidth = 1.6
                slash.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = muted ? String(localized: "MicDial, mic muted") : "MicDial"
        return image
    }
}
