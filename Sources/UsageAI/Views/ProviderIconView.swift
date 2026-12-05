import AppKit
import SwiftUI
import UsageAICore

// MARK: - Antigravity Vector Mark

struct AntigravityMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(Self.cgPath(in: rect))
    }

    static func cgPath(in rect: CGRect) -> CGPath {
        let w = rect.width
        let h = rect.height
        let x0 = rect.minX
        let y0 = rect.minY

        func pt(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
            CGPoint(x: x0 + nx * w, y: y0 + ny * h)
        }

        let path = CGMutablePath()
        path.move(to: pt(0.50, 0.13))
        path.addCurve(to: pt(0.84, 0.80), control1: pt(0.64, 0.13), control2: pt(0.71, 0.54))
        path.addCurve(to: pt(0.79, 0.87), control1: pt(0.87, 0.85), control2: pt(0.84, 0.89))
        path.addCurve(to: pt(0.50, 0.56), control1: pt(0.69, 0.83), control2: pt(0.61, 0.56))
        path.addCurve(to: pt(0.21, 0.87), control1: pt(0.39, 0.56), control2: pt(0.31, 0.83))
        path.addCurve(to: pt(0.16, 0.80), control1: pt(0.16, 0.89), control2: pt(0.13, 0.85))
        path.addCurve(to: pt(0.50, 0.13), control1: pt(0.29, 0.54), control2: pt(0.36, 0.13))
        path.closeSubpath()
        return path
    }
}

struct AntigravityMarkView: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.99, green: 0.72, blue: 0.16),
                    Color(red: 0.24, green: 0.73, blue: 0.44),
                    Color(red: 0.21, green: 0.53, blue: 0.99)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [
                    Color(red: 0.96, green: 0.28, blue: 0.25).opacity(0.95),
                    Color(red: 0.96, green: 0.28, blue: 0.25).opacity(0.0)
                ],
                center: UnitPoint(x: 0.62, y: 0.22),
                startRadius: 1,
                endRadius: 18
            )

            RadialGradient(
                colors: [
                    Color(red: 0.20, green: 0.52, blue: 0.99).opacity(0.95),
                    Color(red: 0.20, green: 0.52, blue: 0.99).opacity(0.0)
                ],
                center: UnitPoint(x: 0.50, y: 0.72),
                startRadius: 1,
                endRadius: 18
            )
        }
        .clipShape(AntigravityMarkShape())
    }
}

// MARK: - Claude Starburst Vector Mark

struct ClaudeMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(Self.cgPath(in: rect))
    }

    static func cgPath(in rect: CGRect) -> CGPath {
        let size = min(rect.width, rect.height)
        let cx = rect.midX
        let cy = rect.midY

        let path = CGMutablePath()

        // Central starburst core
        let coreRadius = size * 0.155
        path.addEllipse(in: CGRect(
            x: cx - coreRadius,
            y: cy - coreRadius,
            width: coreRadius * 2,
            height: coreRadius * 2
        ))

        // 12 organic rays matching Claude's sunburst mark
        let rays: [(angleDeg: CGFloat, lengthRatio: CGFloat, tipWidthRatio: CGFloat)] = [
            (-92, 0.43, 0.085),
            (-58, 0.44, 0.095),
            (-26, 0.41, 0.085),
            (6,   0.45, 0.095),
            (38,  0.40, 0.082),
            (68,  0.44, 0.090),
            (96,  0.42, 0.085),
            (126, 0.43, 0.092),
            (156, 0.40, 0.082),
            (186, 0.44, 0.092),
            (218, 0.42, 0.088),
            (248, 0.45, 0.095)
        ]

        for ray in rays {
            let rad = ray.angleDeg * .pi / 180.0
            let tipX = cx + cos(rad) * (size * ray.lengthRatio)
            let tipY = cy + sin(rad) * (size * ray.lengthRatio)

            let seg = CGMutablePath()
            seg.move(to: CGPoint(x: cx, y: cy))
            seg.addLine(to: CGPoint(x: tipX, y: tipY))

            let stroked = seg.copy(
                strokingWithWidth: size * ray.tipWidthRatio,
                lineCap: .round,
                lineJoin: .round,
                miterLimit: 2
            )
            path.addPath(stroked)
        }

        return path
    }
}

struct ClaudeMarkView: View {
    var color: Color = Color(red: 0.85, green: 0.46, blue: 0.33)

    var body: some View {
        ClaudeMarkShape()
            .fill(color)
    }
}

// MARK: - Grok Orbit & Slash Vector Mark

struct GrokMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(Self.cgPath(in: rect))
    }

    static func cgPath(in rect: CGRect) -> CGPath {
        let size = min(rect.width, rect.height)
        let cx = rect.midX
        let cy = rect.midY + size * 0.02

        let path = CGMutablePath()

        // Open circular orbit ring with upper-right slash gap
        let ringRadius = size * 0.31
        let arcPath = CGMutablePath()
        arcPath.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: ringRadius,
            startAngle: -18 * .pi / 180.0,
            endAngle: 288 * .pi / 180.0,
            clockwise: false
        )
        let strokedArc = arcPath.copy(
            strokingWithWidth: size * 0.105,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 2
        )
        path.addPath(strokedArc)

        // Sweeping diagonal Grok slash from lower-left to upper-right
        let slash = CGMutablePath()
        slash.move(to: CGPoint(x: rect.minX + size * 0.17, y: rect.minY + size * 0.83))
        slash.addLine(to: CGPoint(x: rect.minX + size * 0.85, y: rect.minY + size * 0.15))
        let strokedSlash = slash.copy(
            strokingWithWidth: size * 0.125,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 2
        )
        path.addPath(strokedSlash)

        return path
    }
}

struct GrokMarkView: View {
    var color: Color = .primary

    var body: some View {
        GrokMarkShape()
            .fill(color)
    }
}

// MARK: - Shared Provider Icon Views

struct ProviderIconBadgeView: View {
    let provider: AIProviderID
    let containerSize: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(backgroundColor)
                .frame(width: containerSize, height: containerSize)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 0.5)
                )

            switch provider {
            case .antigravity:
                AntigravityMarkView()
                    .frame(width: containerSize * 0.66, height: containerSize * 0.66)
            case .claude:
                ClaudeMarkView(color: .white)
                    .frame(width: containerSize * 0.66, height: containerSize * 0.66)
            case .grok:
                GrokMarkView(color: .white)
                    .frame(width: containerSize * 0.66, height: containerSize * 0.66)
            }
        }
    }

    private var backgroundColor: Color {
        switch provider {
        case .antigravity: Color.blue.opacity(0.11)
        case .claude: Color(red: 0.85, green: 0.46, blue: 0.33)
        case .grok: Color(white: 0.11)
        }
    }

    private var borderColor: Color {
        switch provider {
        case .antigravity: Color.blue.opacity(0.18)
        case .claude: Color.black.opacity(0.08)
        case .grok: Color.white.opacity(0.16)
        }
    }
}

struct ProviderGlyphView: View {
    let provider: AIProviderID
    let size: CGFloat

    var body: some View {
        switch provider {
        case .antigravity:
            AntigravityMarkView()
                .frame(width: size, height: size)
        case .claude:
            ClaudeMarkView()
                .frame(width: size, height: size)
        case .grok:
            GrokMarkView()
                .frame(width: size, height: size)
        }
    }
}

// MARK: - Menu Bar NSImage Renderer

@MainActor
enum StatusBarIconRenderer {
    static let claudeBrandNSColor = NSColor(calibratedRed: 0.85, green: 0.46, blue: 0.33, alpha: 1.0)

    static func image(
        for provider: AIProviderID,
        size: CGFloat = 15,
        statusDot: NSColor? = nil,
        appearance: NSAppearance? = nil
    ) -> NSImage {
        switch provider {
        case .antigravity:
            return antigravityColorImage(size: size, statusDot: statusDot)
        case .claude:
            return claudeColorImage(size: size, statusDot: statusDot)
        case .grok:
            return grokMenuBarImage(size: size, statusDot: statusDot, appearance: appearance)
        }
    }

    static func antigravityColorImage(size: CGFloat = 16, statusDot: NSColor? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)
            let path = AntigravityMarkShape.cgPath(in: insetRect)

            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let baseColors = [
                NSColor(calibratedRed: 0.99, green: 0.72, blue: 0.16, alpha: 1.0).cgColor,
                NSColor(calibratedRed: 0.24, green: 0.73, blue: 0.44, alpha: 1.0).cgColor,
                NSColor(calibratedRed: 0.21, green: 0.53, blue: 0.99, alpha: 1.0).cgColor
            ] as CFArray
            if let baseGrad = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: [0.0, 0.42, 1.0]) {
                ctx.drawLinearGradient(
                    baseGrad,
                    start: CGPoint(x: insetRect.midX, y: insetRect.minY),
                    end: CGPoint(x: insetRect.midX, y: insetRect.maxY),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            let warmColors = [
                NSColor(calibratedRed: 0.96, green: 0.28, blue: 0.25, alpha: 0.95).cgColor,
                NSColor(calibratedRed: 0.96, green: 0.28, blue: 0.25, alpha: 0.0).cgColor
            ] as CFArray
            if let warmGrad = CGGradient(colorsSpace: colorSpace, colors: warmColors, locations: [0.0, 1.0]) {
                ctx.drawRadialGradient(
                    warmGrad,
                    startCenter: CGPoint(x: insetRect.minX + insetRect.width * 0.62, y: insetRect.minY + insetRect.height * 0.24),
                    startRadius: 0,
                    endCenter: CGPoint(x: insetRect.minX + insetRect.width * 0.62, y: insetRect.minY + insetRect.height * 0.24),
                    endRadius: insetRect.width * 0.42,
                    options: []
                )
            }

            let blueColors = [
                NSColor(calibratedRed: 0.20, green: 0.52, blue: 0.99, alpha: 0.95).cgColor,
                NSColor(calibratedRed: 0.20, green: 0.52, blue: 0.99, alpha: 0.0).cgColor
            ] as CFArray
            if let blueGrad = CGGradient(colorsSpace: colorSpace, colors: blueColors, locations: [0.0, 1.0]) {
                ctx.drawRadialGradient(
                    blueGrad,
                    startCenter: CGPoint(x: insetRect.midX, y: insetRect.minY + insetRect.height * 0.72),
                    startRadius: 0,
                    endCenter: CGPoint(x: insetRect.midX, y: insetRect.minY + insetRect.height * 0.72),
                    endRadius: insetRect.width * 0.46,
                    options: []
                )
            }

            ctx.restoreGState()
            drawStatusDotIfNeeded(statusDot, in: rect, size: size, ctx: ctx)
            return true
        }
        image.isTemplate = false
        return image
    }

    static func claudeColorImage(size: CGFloat = 16, statusDot: NSColor? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)
            ctx.addPath(ClaudeMarkShape.cgPath(in: insetRect))
            ctx.setFillColor(claudeBrandNSColor.cgColor)
            ctx.fillPath()
            drawStatusDotIfNeeded(statusDot, in: rect, size: size, ctx: ctx)
            return true
        }
        image.isTemplate = false
        return image
    }

    static func grokMenuBarImage(
        size: CGFloat = 16,
        statusDot: NSColor? = nil,
        appearance: NSAppearance? = nil
    ) -> NSImage {
        let foregroundColor: NSColor = if let resolvedAppearance = appearance {
            resolvedAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
        } else {
            .labelColor
        }

        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)
            ctx.addPath(GrokMarkShape.cgPath(in: insetRect))
            ctx.setFillColor((statusDot == nil && appearance == nil ? NSColor.black : foregroundColor).cgColor)
            ctx.fillPath()
            drawStatusDotIfNeeded(statusDot, in: rect, size: size, ctx: ctx)
            return true
        }
        image.isTemplate = (statusDot == nil && appearance == nil)
        return image
    }

    private static func drawStatusDotIfNeeded(_ statusDot: NSColor?, in rect: CGRect, size: CGFloat, ctx: CGContext) {
        guard let statusDot else { return }
        let dotDiameter = max(4.5, size * 0.30)
        let dotRect = CGRect(
            x: rect.maxX - dotDiameter - 0.5,
            y: rect.maxY - dotDiameter - 0.5,
            width: dotDiameter,
            height: dotDiameter
        )
        ctx.setFillColor(statusDot.cgColor)
        ctx.fillEllipse(in: dotRect)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokeEllipse(in: dotRect)
    }
}
