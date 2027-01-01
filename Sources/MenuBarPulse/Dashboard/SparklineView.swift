import AppKit

/// Pure CoreGraphics 60-sample sparkline with interactive hover scrubbing (Light/Dark adaptive).
@MainActor
final class SparklineView: NSView {
    var primaryColor: NSColor
    var secondaryColor: NSColor?
    var fixedMax: Double?
    var minAutoScale: Double
    var capacity: Int
    var showGridline: Bool
    var hoverFormatter: ((_ primary: Double, _ secondary: Double?, _ secondsAgo: Int) -> String)?

    private var primaryValues: [MetricPoint] = []
    private var secondaryValues: [MetricPoint] = []
    private var hoveredIndex: Int?
    private var trackingArea: NSTrackingArea?

    init(
        primaryColor: NSColor,
        secondaryColor: NSColor? = nil,
        fixedMax: Double? = 1.0,
        minAutoScale: Double = 102_400,
        capacity: Int = 60,
        showGridline: Bool = true
    ) {
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
        self.fixedMax = fixedMax
        self.minAutoScale = minAutoScale
        self.capacity = max(2, capacity)
        self.showGridline = showGridline
        super.init(frame: .zero)
        wantsLayer = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    nonisolated static func sameGraph(_ lhs: [MetricPoint], _ rhs: [MetricPoint]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for i in lhs.indices where lhs[i].value != rhs[i].value { return false }
        return true
    }

    func setSecondaryColor(_ color: NSColor?) {
        guard secondaryColor != color else { return }
        secondaryColor = color
        needsDisplay = true
    }

    func update(primary: [MetricPoint], secondary: [MetricPoint] = []) {
        // 数值不变时也要保存新时间。没有悬停提示时才可跳过重绘。
        let redraw = hoveredIndex != nil
            || !Self.sameGraph(primary, primaryValues)
            || !Self.sameGraph(secondary, secondaryValues)
        primaryValues = primary
        secondaryValues = secondary
        if let idx = hoveredIndex, idx >= min(primaryValues.count, capacity) {
            hoveredIndex = nil
        }
        if redraw { needsDisplay = true }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let sliceCount = min(primaryValues.count, capacity)
        guard sliceCount > 0, bounds.width > 8 else { return }
        let localX = convert(event.locationInWindow, from: nil).x
        let plot = bounds.insetBy(dx: 2.0, dy: 3.0)
        let step = plot.width / CGFloat(max(1, capacity - 1))
        let startIndex = capacity - sliceCount
        let slotFloat = (localX - plot.minX) / max(0.1, step)
        let slot = Int(slotFloat.rounded())
        let dataIndex = min(max(slot - startIndex, 0), sliceCount - 1)
        if hoveredIndex != dataIndex {
            hoveredIndex = dataIndex
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil {
            hoveredIndex = nil
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        guard rect.width > 4, rect.height > 4 else { return }

        let bgPath = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        NSColor.labelColor.withAlphaComponent(0.035).setFill()
        bgPath.fill()
        NSColor.labelColor.withAlphaComponent(0.065).setStroke()
        bgPath.lineWidth = 0.75
        bgPath.stroke()

        NSGraphicsContext.saveGraphicsState()
        bgPath.addClip()

        let plot = rect.insetBy(dx: 1.5, dy: 2.5)
        if showGridline {
            let midY = plot.midY
            let guide = NSBezierPath()
            guide.move(to: NSPoint(x: plot.minX, y: midY))
            guide.line(to: NSPoint(x: plot.maxX, y: midY))
            guide.lineWidth = 0.6
            guide.setLineDash([2.5, 3.0], count: 2, phase: 0)
            NSColor.labelColor.withAlphaComponent(0.09).setStroke()
            guide.stroke()
        }

        let maxValue: Double
        if let fixedMax, fixedMax > 0 {
            maxValue = fixedMax
        } else {
            let peakPrimary = primaryValues.reduce(0.0) { max($0, $1.value) }
            let peakSecondary = secondaryValues.reduce(0.0) { max($0, $1.value) }
            maxValue = max(minAutoScale, max(peakPrimary, peakSecondary) * 1.15)
        }

        if let secondaryColor, !secondaryValues.isEmpty {
            let path = makeLinePath(values: secondaryValues, in: plot, maxValue: maxValue)
            secondaryColor.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 1.1
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.stroke()
        }

        if !primaryValues.isEmpty {
            let linePath = makeLinePath(values: primaryValues, in: plot, maxValue: maxValue)
            let pointsCount = min(primaryValues.count, capacity)
            let step = plot.width / CGFloat(max(1, capacity - 1))
            if pointsCount >= 2 {
                let areaPath = linePath.copy() as! NSBezierPath
                let startX = plot.maxX - step * CGFloat(pointsCount - 1)
                areaPath.line(to: NSPoint(x: plot.maxX, y: rect.minY))
                areaPath.line(to: NSPoint(x: startX, y: rect.minY))
                areaPath.close()

                if let gradient = NSGradient(
                    starting: primaryColor.withAlphaComponent(0.28),
                    ending: primaryColor.withAlphaComponent(0.02)
                ) {
                    gradient.draw(in: areaPath, angle: -90)
                }
            }

            primaryColor.setStroke()
            linePath.lineWidth = 1.35
            linePath.lineJoinStyle = .round
            linePath.lineCapStyle = .round
            linePath.stroke()

            if let hIdx = hoveredIndex, hIdx >= 0, hIdx < pointsCount {
                drawHoverOverlay(index: hIdx, count: pointsCount, plot: plot, step: step, maxValue: maxValue)
            } else if let lastVal = primaryValues.last?.value {
                let norm = CGFloat(min(max(lastVal / maxValue, 0), 1))
                let dotY = plot.minY + norm * plot.height
                let dotRect = NSRect(x: plot.maxX - 2.0, y: dotY - 2.0, width: 4.0, height: 4.0)
                primaryColor.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            }
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawHoverOverlay(index: Int, count: Int, plot: NSRect, step: CGFloat, maxValue: Double) {
        let primaryIndex = primaryValues.count - count + index
        guard primaryValues.indices.contains(primaryIndex) else { return }
        let point = primaryValues[primaryIndex]

        let startIndex = capacity - count
        let x = plot.minX + CGFloat(startIndex + index) * step

        // Vertical hairline cursor
        let cursor = NSBezierPath()
        cursor.move(to: NSPoint(x: x, y: bounds.minY))
        cursor.line(to: NSPoint(x: x, y: bounds.maxY))
        cursor.lineWidth = 0.75
        NSColor.labelColor.withAlphaComponent(0.28).setStroke()
        cursor.stroke()

        // Highlighted dots
        let pVal = point.value
        let pNorm = CGFloat(min(max(pVal / maxValue, 0), 1))
        let pY = plot.minY + pNorm * plot.height
        let pDot = NSRect(x: x - 2.8, y: pY - 2.8, width: 5.6, height: 5.6)
        NSColor.controlBackgroundColor.setFill()
        NSBezierPath(ovalIn: pDot.insetBy(dx: -0.8, dy: -0.8)).fill()
        primaryColor.setFill()
        NSBezierPath(ovalIn: pDot).fill()

        var sVal: Double?
        if let secondaryColor, !secondaryValues.isEmpty {
            let sOffset = secondaryValues.count - count + index
            if secondaryValues.indices.contains(sOffset),
               abs(secondaryValues[sOffset].uptime - point.uptime) < 0.01 {
                let sv = secondaryValues[sOffset].value
                sVal = sv
                let sNorm = CGFloat(min(max(sv / maxValue, 0), 1))
                let sY = plot.minY + sNorm * plot.height
                secondaryColor.setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 2.2, y: sY - 2.2, width: 4.4, height: 4.4)).fill()
            }
        }

        // Value + relative time pill
        guard let formatter = hoverFormatter else { return }
        let secondsAgo = point.secondsAgo(at: ProcessInfo.processInfo.systemUptime)
        let label = formatter(pVal, sVal, secondsAgo) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium),
            .foregroundColor: NSColor.labelColor
        ]
        let textSize = label.size(withAttributes: attrs)
        let padX: CGFloat = 4.5
        let pillW = textSize.width + padX * 2
        let pillH = min(bounds.height - 3.0, textSize.height + 2.0)
        var pillX = x + 6.0
        if pillX + pillW > bounds.maxX - 2.0 {
            pillX = max(bounds.minX + 2.0, x - pillW - 6.0)
        }
        let pillY = bounds.maxY - pillH - 1.5
        let pillRect = NSRect(x: pillX, y: pillY, width: pillW, height: pillH)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 3.5, yRadius: 3.5)
        NSColor.controlBackgroundColor.withAlphaComponent(0.92).setFill()
        pillPath.fill()
        NSColor.labelColor.withAlphaComponent(0.16).setStroke()
        pillPath.lineWidth = 0.6
        pillPath.stroke()
        label.draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.midY - textSize.height / 2.0), withAttributes: attrs)
    }

    private func makeLinePath(values: [MetricPoint], in plot: NSRect, maxValue: Double) -> NSBezierPath {
        let path = NSBezierPath()
        let slice = values.suffix(capacity)
        let count = slice.count
        guard count > 0 else { return path }

        let step = plot.width / CGFloat(max(1, capacity - 1))
        let startIndex = capacity - count

        for (offset, point) in slice.enumerated() {
            let x = plot.minX + CGFloat(startIndex + offset) * step
            let norm = CGFloat(min(max(point.value / maxValue, 0), 1))
            let y = plot.minY + norm * plot.height
            let pt = NSPoint(x: x, y: y)
            if offset == 0 {
                path.move(to: pt)
                if count == 1 {
                    path.line(to: NSPoint(x: x + 0.5, y: y))
                }
            } else {
                path.line(to: pt)
            }
        }
        return path
    }
}

/// CPU per-core live utilization bars with hover highlight & tooltip.
@MainActor
final class CoreBarsView: NSView {
    private var ratios: [Double] = []
    private var hoveredCoreIndex: Int?
    private var trackingArea: NSTrackingArea?

    func update(ratios: [Double]) {
        guard ratios != self.ratios else { return }
        self.ratios = ratios
        if let idx = hoveredCoreIndex {
            if idx < ratios.count {
                toolTip = L10n.fmt("cpu.core_tooltip", idx + 1, Int((ratios[idx] * 100).rounded()))
            } else {
                hoveredCoreIndex = nil
                toolTip = nil
            }
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let count = ratios.count
        guard count > 0, bounds.width > 10 else { return }
        let gap: CGFloat = 2.0
        let barW = max(2.0, (bounds.width - gap * CGFloat(max(0, count - 1))) / CGFloat(count))
        let x = convert(event.locationInWindow, from: nil).x
        let idx = min(max(Int(x / (barW + gap)), 0), count - 1)
        if hoveredCoreIndex != idx {
            hoveredCoreIndex = idx
            toolTip = L10n.fmt("cpu.core_tooltip", idx + 1, Int((ratios[idx] * 100).rounded()))
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredCoreIndex != nil {
            hoveredCoreIndex = nil
            toolTip = nil
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let count = ratios.count
        guard count > 0, bounds.width > 10, bounds.height > 4 else { return }

        let gap: CGFloat = 2.0
        let totalGap = gap * CGFloat(max(0, count - 1))
        let barW = max(2.0, (bounds.width - totalGap) / CGFloat(count))
        let radius = min(2.0, barW / 2.0)

        for (idx, raw) in ratios.enumerated() {
            let isHovered = hoveredCoreIndex == idx
            let x = CGFloat(idx) * (barW + gap)
            let trackRect = NSRect(x: x, y: 0, width: barW, height: bounds.height)
            let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: radius, yRadius: radius)
            NSColor.labelColor.withAlphaComponent(isHovered ? 0.16 : 0.09).setFill()
            trackPath.fill()

            let clamped = CGFloat(min(max(raw, 0), 1))
            let fillH = clamped > 0.01 ? max(2.0, bounds.height * clamped) : 0
            if fillH > 0 {
                let color = MonitorStatusRenderer.accentColor(
                    for: AlertThresholds.cpuUsage.tier(for: raw), fallback: .systemBlue
                )
                NSGraphicsContext.saveGraphicsState()
                trackPath.addClip()
                color.withAlphaComponent(isHovered ? 1.0 : 0.85).setFill()
                NSBezierPath(rect: NSRect(x: x, y: 0, width: barW, height: fillH)).fill()
                NSGraphicsContext.restoreGraphicsState()
            }

            if isHovered {
                NSColor.labelColor.withAlphaComponent(0.32).setStroke()
                trackPath.lineWidth = 0.75
                trackPath.stroke()
            }
        }
    }
}

/// Activity Monitor style segmented memory bar (App / Wired / Compressed).
@MainActor
final class MemorySegmentedBarView: NSView {
    private var appRatio: Double = 0
    private var wiredRatio: Double = 0
    private var compressedRatio: Double = 0

    func update(appRatio: Double, wiredRatio: Double, compressedRatio: Double) {
        guard appRatio != self.appRatio || wiredRatio != self.wiredRatio || compressedRatio != self.compressedRatio else {
            return
        }
        self.appRatio = appRatio
        self.wiredRatio = wiredRatio
        self.compressedRatio = compressedRatio
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds
        guard rect.width > 6, rect.height > 2 else { return }
        let radius = rect.height / 2.0
        let trackPath = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        trackPath.fill()

        NSGraphicsContext.saveGraphicsState()
        trackPath.addClip()

        var x = rect.minX
        let segments: [(Double, NSColor)] = [
            (appRatio, .systemBlue),
            (wiredRatio, .systemOrange),
            (compressedRatio, .systemPurple)
        ]
        for (rawRatio, color) in segments {
            let clamped = min(max(rawRatio, 0), 1)
            let w = rect.width * CGFloat(clamped)
            guard w > 0.4 else { continue }
            color.withAlphaComponent(0.90).setFill()
            NSBezierPath(rect: NSRect(x: x, y: rect.minY, width: w, height: rect.height)).fill()
            x += w
            if x >= rect.maxX { break }
        }

        NSGraphicsContext.restoreGraphicsState()
    }
}
