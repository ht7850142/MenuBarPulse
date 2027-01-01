import AppKit

/// 状态栏各监控模块的具体 CoreGraphics / AppKit 绘制例程
extension MonitorStatusRenderer {
    static func drawLine(
        _ text: String,
        font: NSFont,
        color: NSColor,
        in rect: NSRect,
        align: NSTextAlignment
    ) {
        guard !text.isEmpty, rect.width > 0, rect.height > 0 else { return }
        // 合并槽位因网速改变而重绘时，复用其余文字。只存排版结果，颜色仍在绘制时解析。
        let attributes = AttrCacheKey(fontID: ObjectIdentifier(font), colorID: ObjectIdentifier(color))
        let key = LineKey(text: text, attributes: attributes)
        let str: NSAttributedString
        let size: NSSize
        if let cached = lineCache[key] {
            (str, size) = cached
        } else if let warm = warmLineCache[key] {
            (str, size) = warm
            if lineCache.count >= maxAttrCacheEntries {
                warmLineCache = lineCache
                lineCache.removeAll(keepingCapacity: true)
            }
            lineCache[key] = warm
        } else {
            str = NSAttributedString(string: text, attributes: textAttributes(font: font, color: color))
            size = str.size()
            if lineCache.count >= maxAttrCacheEntries {
                warmLineCache = lineCache
                lineCache.removeAll(keepingCapacity: true)
            }
            lineCache[key] = (str, size)
        }
        let x: CGFloat
        switch align {
        case .right: x = rect.maxX - size.width
        case .center: x = rect.midX - size.width / 2.0
        default: x = rect.minX
        }

        let context = NSGraphicsContext.current?.cgContext
        context?.saveGState()
        context?.clip(to: rect.insetBy(dx: 0, dy: -1))
        str.draw(at: NSPoint(x: x, y: rect.maxY - size.height))
        context?.restoreGState()
    }

    static func drawDualSpeedBlock(
        in rect: NSRect,
        topLabel: String,
        topValue: String,
        bottomLabel: String,
        bottomValue: String,
        labelFont: NSFont,
        labelWidth: CGFloat,
        drawLabels: Bool = true,
        primaryColor: NSColor,
        labelColor: NSColor
    ) {
        let valueX = rect.minX + labelWidth
        let valueW = rect.width - labelWidth
        let rowH: CGFloat = 10.2

        if drawLabels {
            drawLine(topLabel, font: labelFont, color: labelColor,
                     in: NSRect(x: rect.minX, y: 10.8, width: labelWidth, height: rowH), align: .left)
        }
        drawLine(topValue, font: speedFont, color: primaryColor,
                 in: NSRect(x: valueX, y: 10.8, width: valueW, height: rowH), align: .right)
        if drawLabels {
            drawLine(bottomLabel, font: labelFont, color: labelColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: labelWidth, height: rowH), align: .left)
        }
        drawLine(bottomValue, font: speedFont, color: primaryColor,
                 in: NSRect(x: valueX, y: 1.0, width: valueW, height: rowH), align: .right)
    }

    static func drawVerticalBarWithCaptionBlock(
        in rect: NSRect,
        caption: String,
        valueText: String,
        percent: Int,
        captionColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        let barW: CGFloat = 3.5
        let barH: CGFloat = 15.0
        let barX = rect.minX + 0.5
        let barY: CGFloat = 3.5
        let trackRect = NSRect(x: barX, y: barY, width: barW, height: barH)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barW / 2.0, yRadius: barW / 2.0)

        trackColor.setFill()
        trackPath.fill()

        let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
        let fillH = ratio > 0 ? min(barH, max(2.5, barH * ratio)) : 0
        if fillH > 0 {
            NSGraphicsContext.saveGraphicsState()
            trackPath.addClip()
            accentColor.setFill()
            NSBezierPath(rect: NSRect(x: barX, y: barY, width: barW, height: fillH)).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        let textX = rect.minX + 6.0
        let textW = rect.width - 6.0
        drawLine(caption, font: captionFont, color: captionColor,
                 in: NSRect(x: textX, y: 11.4, width: textW, height: 9.0), align: .center)
        drawLine(valueText, font: valueFont, color: accentColor,
                 in: NSRect(x: textX, y: 1.0, width: textW, height: 10.5), align: .center)
    }

    static func drawCPUBlock(
        in rect: NSRect,
        style: CPUStyle,
        usageText: String,
        userText: String,
        sysText: String,
        percent: Int,
        drawStatic: Bool,
        captionColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        switch style {
        case .compact:
            if drawStatic {
                drawLine("CPU", font: captionFont, color: captionColor,
                         in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
            }
            drawLine(usageText, font: valueFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

        case .barAndPercent:
            drawVerticalBarWithCaptionBlock(
                in: rect, caption: "CPU", valueText: usageText, percent: percent,
                captionColor: captionColor, trackColor: trackColor, accentColor: accentColor
            )

        case .userSystem:
            drawDualSpeedBlock(
                in: rect,
                topLabel: "U", topValue: userText,
                bottomLabel: "S", bottomValue: sysText,
                labelFont: captionFont, labelWidth: 7.0, drawLabels: drawStatic,
                primaryColor: accentColor, labelColor: captionColor
            )
        }
    }

    static func drawGPUBlock(
        in rect: NSRect,
        style: GPUStyle,
        usageText: String,
        percent: Int,
        drawStatic: Bool,
        captionColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        switch style {
        case .compact:
            if drawStatic {
                drawLine("GPU", font: captionFont, color: captionColor,
                         in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
            }
            drawLine(usageText, font: valueFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

        case .barAndPercent:
            drawVerticalBarWithCaptionBlock(
                in: rect, caption: "GPU", valueText: usageText, percent: percent,
                captionColor: captionColor, trackColor: trackColor, accentColor: accentColor
            )
        }
    }

    static func drawMemoryBlock(
        in rect: NSRect,
        style: MemoryStyle,
        percentText: String,
        sizeText: String,
        pressureText: String,
        percent: Int,
        alertTier: Int,
        primaryColor: NSColor,
        captionColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        switch style {
        case .barUsageAndPressure:
            let barW: CGFloat = 3.5
            let barH: CGFloat = 15.0
            let barX = rect.minX + 0.5
            let barY: CGFloat = 3.5
            let trackRect = NSRect(x: barX, y: barY, width: barW, height: barH)
            let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barW / 2.0, yRadius: barW / 2.0)

            trackColor.setFill()
            trackPath.fill()

            let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
            let fillH = ratio > 0 ? min(barH, max(2.5, barH * ratio)) : 0
            if fillH > 0 {
                NSGraphicsContext.saveGraphicsState()
                trackPath.addClip()
                accentColor.setFill()
                NSBezierPath(rect: NSRect(x: barX, y: barY, width: barW, height: fillH)).fill()
                NSGraphicsContext.restoreGraphicsState()
            }

            let textX = rect.minX + 6.0
            let usageW: CGFloat = 26.0
            drawLine(percentText, font: compactValueFont, color: accentColor,
                     in: NSRect(x: textX, y: 10.8, width: usageW, height: 10.2), align: .left)
            drawLine(sizeText, font: compactValueFont,
                     color: alertTier > 0 ? accentColor : primaryColor,
                     in: NSRect(x: textX, y: 1.0, width: usageW, height: 10.2), align: .left)

            let pressureX = textX + usageW + 3.0
            let pressureW = rect.maxX - pressureX
            drawLine("PR", font: captionFont, color: captionColor,
                     in: NSRect(x: pressureX, y: 11.4, width: pressureW, height: 9.0), align: .center)
            drawLine(pressureText, font: valueFont, color: accentColor,
                     in: NSRect(x: pressureX, y: 1.0, width: pressureW, height: 10.5), align: .center)

        case .barPercentAndBytes, .barPressureAndBytes, .barPercentAndPressure:
            let barW: CGFloat = 3.5
            let barH: CGFloat = 15.0
            let barX = rect.minX + 0.5
            let barY: CGFloat = 3.5
            let trackRect = NSRect(x: barX, y: barY, width: barW, height: barH)
            let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barW / 2.0, yRadius: barW / 2.0)

            trackColor.setFill()
            trackPath.fill()

            let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
            let fillH = ratio > 0 ? min(barH, max(2.5, barH * ratio)) : 0
            if fillH > 0 {
                NSGraphicsContext.saveGraphicsState()
                trackPath.addClip()
                accentColor.setFill()
                NSBezierPath(rect: NSRect(x: barX, y: barY, width: barW, height: fillH)).fill()
                NSGraphicsContext.restoreGraphicsState()
            }

            let textX = rect.minX + 6.0
            let textW = rect.width - 6.0
            drawLine(percentText, font: compactValueFont, color: accentColor,
                     in: NSRect(x: textX, y: 10.8, width: textW, height: 10.2), align: .left)
            drawLine(sizeText, font: compactValueFont,
                     color: alertTier > 0 ? accentColor : primaryColor,
                     in: NSRect(x: textX, y: 1.0, width: textW, height: 10.2), align: .left)

        case .percentage, .usedBytes, .pressure:
            let caption = style == .pressure ? "MEM P" : "MEM"
            let value = style == .usedBytes ? sizeText : percentText
            drawLine(caption, font: captionFont, color: captionColor,
                     in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
            drawLine(value, font: valueFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

        case .barAndPercentage:
            drawLine(percentText, font: compactValueFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 9.8, width: rect.width, height: 10.5), align: .center)

            let barW: CGFloat = 23.0
            let barH: CGFloat = 3.2
            let barX = rect.minX + (rect.width - barW) / 2.0
            let barY: CGFloat = 3.5
            trackColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: barX, y: barY, width: barW, height: barH),
                         xRadius: barH / 2.0, yRadius: barH / 2.0).fill()

            let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
            let fillW = min(barW, max(barH, barW * ratio))
            accentColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: barX, y: barY, width: fillW, height: barH),
                         xRadius: barH / 2.0, yRadius: barH / 2.0).fill()
        }
    }

    private static func bestWattFont(for text: String, maxWidth: CGFloat) -> NSFont {
        if text.unicodeScalars.contains(where: { !$0.isASCII }) {
            return cjkSubValueFont
        }
        for font in [subValueFont, subValueCompactFont, subValueTinyFont] {
            let width = (text as NSString).size(withAttributes: measureAttributes(font: font)).width
            if width <= maxWidth {
                return font
            }
        }
        return subValueTinyFont
    }

    private static func drawBatteryStateBadge(
        in areaX: CGFloat,
        width: CGFloat,
        isCharging: Bool,
        isExternal: Bool,
        captionColor: NSColor,
        accentColor: NSColor
    ) {
        if isCharging {
            let boltW: CGFloat = 5.5
            let boltH: CGFloat = 8.0
            drawLightningBolt(
                in: NSRect(x: areaX + (width - boltW) / 2.0, y: 11.8, width: boltW, height: boltH),
                color: accentColor
            )
        } else {
            drawLine(isExternal ? "AC" : "BAT", font: captionFont, color: captionColor,
                     in: NSRect(x: areaX, y: 11.4, width: width, height: 9.0), align: .center)
        }
    }

    static func drawBatteryBlock(
        in rect: NSRect,
        style: BatteryStyle,
        wattsText: String,
        percent: Int,
        isCharging: Bool,
        isExternal: Bool,
        isTemplate: Bool,
        alertTier: Int,
        isDark: Bool,
        primaryColor: NSColor,
        captionColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        let lowBattery = !isExternal && percent <= 30
        let useAccent = alertTier > 0 && (isCharging || lowBattery)
        let fillColor = useAccent ? accentColor : primaryColor

        let bodyW: CGFloat = 21.5
        let bodyH: CGFloat = 11.5
        let capGap: CGFloat = 0.8
        let capW: CGFloat = 1.4

        switch style {
        case .percentAndPower:
            let bodyRect = NSRect(x: rect.minX, y: (barHeight - bodyH) / 2.0, width: bodyW, height: bodyH)
            drawBatteryWithInnerPercent(
                in: bodyRect, capGap: capGap, capWidth: capW, percent: percent,
                isTemplate: isTemplate, useAccent: useAccent, alertTier: alertTier, isDark: isDark,
                outlineColor: captionColor, primaryColor: primaryColor, trackColor: trackColor, fillColor: fillColor
            )

            let rightX = bodyRect.maxX + capGap + capW + 1.3
            let rightW = rect.maxX - rightX
            drawBatteryStateBadge(
                in: rightX, width: rightW, isCharging: isCharging, isExternal: isExternal,
                captionColor: captionColor, accentColor: accentColor
            )
            let wattFont = bestWattFont(for: wattsText, maxWidth: rightW)
            drawLine(wattsText, font: wattFont,
                     color: useAccent ? accentColor : primaryColor,
                     in: NSRect(x: rightX, y: 1.0, width: rightW, height: 10.0), align: .center)

        case .iconAndPercent:
            if isCharging {
                let bodyRect = NSRect(x: rect.minX, y: (barHeight - bodyH) / 2.0, width: bodyW, height: bodyH)
                drawBatteryWithInnerPercent(
                    in: bodyRect, capGap: capGap, capWidth: capW, percent: percent,
                    isTemplate: isTemplate, useAccent: useAccent, alertTier: alertTier, isDark: isDark,
                    outlineColor: captionColor, primaryColor: primaryColor, trackColor: trackColor, fillColor: fillColor
                )
                drawLightningBolt(
                    in: NSRect(x: bodyRect.maxX + capGap + capW + 1.8, y: (barHeight - 9.2) / 2.0, width: 5.5, height: 9.2),
                    color: accentColor
                )
            } else {
                let totalW = bodyW + capGap + capW
                let bodyRect = NSRect(x: rect.minX + (rect.width - totalW) / 2.0, y: (barHeight - bodyH) / 2.0,
                                      width: bodyW, height: bodyH)
                drawBatteryWithInnerPercent(
                    in: bodyRect, capGap: capGap, capWidth: capW, percent: percent,
                    isTemplate: isTemplate, useAccent: useAccent, alertTier: alertTier, isDark: isDark,
                    outlineColor: captionColor, primaryColor: primaryColor, trackColor: trackColor, fillColor: fillColor
                )
            }

        case .powerOnly:
            drawBatteryStateBadge(
                in: rect.minX, width: rect.width, isCharging: isCharging, isExternal: isExternal,
                captionColor: captionColor, accentColor: accentColor
            )
            let wattFont = bestWattFont(for: wattsText, maxWidth: rect.width)
            drawLine(wattsText, font: wattFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.0), align: .center)
        }
    }

    private static func drawBatteryWithInnerPercent(
        in bodyRect: NSRect,
        capGap: CGFloat,
        capWidth: CGFloat,
        percent: Int,
        isTemplate: Bool,
        useAccent: Bool,
        alertTier: Int,
        isDark: Bool,
        outlineColor: NSColor,
        primaryColor: NSColor,
        trackColor: NSColor,
        fillColor: NSColor
    ) {
        // 使用独立透明图层隔离 .clear 镂空合成，避免直接挖穿菜单栏玻璃或预览背景
        let cgContext = NSGraphicsContext.current?.cgContext
        cgContext?.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { cgContext?.endTransparencyLayer() }

        let radius: CGFloat = 2.6
        let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: radius, yRadius: radius)

        // 1. 浅色底槽
        trackColor.setFill()
        bodyPath.fill()

        // 2. 比例进度填充
        let innerRect = bodyRect.insetBy(dx: 1.4, dy: 1.4)
        let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
        let fillW = ratio > 0 ? min(innerRect.width, max(2.0, innerRect.width * ratio)) : 0
        let fillRect = NSRect(x: innerRect.minX, y: innerRect.minY, width: fillW, height: innerRect.height)

        if fillW > 0 {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: innerRect, xRadius: 1.4, yRadius: 1.4).addClip()
            fillColor.setFill()
            NSBezierPath(rect: fillRect).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // 3. 电池内数字：按整体归属绘制；仅当底槽数字确实压到进度条边缘时才加细镂空描边
        let font = percent >= 100 ? innerBatterySmallFont : innerBatteryFont
        let text = "\(percent)" as NSString
        let textSize = text.size(withAttributes: measureAttributes(font: font))
        let origin = NSPoint(
            x: bodyRect.midX - textSize.width / 2.0,
            y: bodyRect.midY - textSize.height / 2.0 + 0.25
        )
        let chars = Array("\(percent)")
        let advance = textSize.width / CGFloat(max(1, chars.count))

        NSGraphicsContext.saveGraphicsState()
        bodyPath.addClip()
        for (index, ch) in chars.enumerated() {
            let glyph = String(ch) as NSString
            let glyphOrigin = NSPoint(x: origin.x + CGFloat(index) * advance, y: origin.y)
            let centerX = glyphOrigin.x + advance / 2.0
            let onFill = fillW > 0 && centerX <= fillRect.maxX

            if onFill {
                if isTemplate || !useAccent {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current?.compositingOperation = .clear
                    glyph.draw(at: glyphOrigin, withAttributes: textAttributes(font: font, color: templatePrimaryColor))
                    NSGraphicsContext.restoreGraphicsState()
                } else {
                    let digitColor: NSColor = (alertTier == 1 && isDark) ? darkBatteryYellowDigitColor : whiteDigitColor
                    glyph.draw(at: glyphOrigin, withAttributes: textAttributes(font: font, color: digitColor))
                }
            } else {
                let straddlesBoundary = fillW > 0
                    && glyphOrigin.x < fillRect.maxX + 1.0
                    && (glyphOrigin.x + advance) > fillRect.maxX - 1.0
                if straddlesBoundary {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current?.compositingOperation = .clear
                    glyph.draw(at: glyphOrigin, withAttributes: strokeAttributes(font: font))
                    NSGraphicsContext.restoreGraphicsState()
                }
                glyph.draw(at: glyphOrigin, withAttributes: textAttributes(font: font, color: primaryColor))
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        // 4. 外框与正极凸起
        bodyPath.lineWidth = 1.05
        outlineColor.setStroke()
        bodyPath.stroke()

        let capH: CGFloat = 4.2
        outlineColor.setFill()
        NSBezierPath(
            roundedRect: NSRect(x: bodyRect.maxX + capGap, y: bodyRect.midY - capH / 2.0, width: capWidth, height: capH),
            xRadius: 0.6, yRadius: 0.6
        ).fill()
    }

    private static func drawLightningBolt(in rect: NSRect, color: NSColor) {
        let path = NSBezierPath()
        let x0 = rect.minX
        let y0 = rect.minY
        let w = rect.width
        let h = rect.height

        path.move(to: NSPoint(x: x0 + w * 0.62, y: y0 + h))
        path.line(to: NSPoint(x: x0 + w * 0.12, y: y0 + h * 0.44))
        path.line(to: NSPoint(x: x0 + w * 0.48, y: y0 + h * 0.44))
        path.line(to: NSPoint(x: x0 + w * 0.34, y: y0))
        path.line(to: NSPoint(x: x0 + w * 0.88, y: y0 + h * 0.56))
        path.line(to: NSPoint(x: x0 + w * 0.52, y: y0 + h * 0.56))
        path.close()

        color.setFill()
        path.fill()
    }
}
