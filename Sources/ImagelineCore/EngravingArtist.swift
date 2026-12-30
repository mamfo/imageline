import Foundation
import CoreGraphics

/// Builds the black-and-white "gravura" variant: a filled relief print with
/// black masses taken from the dark tones of the subject (hair, dark clothing),
/// white carved lines where real contours/strands run through those masses,
/// bold black line work from the essential tracer, and a radial sunburst behind
/// the subject. The result is vectorised into closed contours filled with the
/// even-odd rule.
struct EngravingResult {
    let contours: [LinePath]
    let fillRatio: Double
}

enum EngravingArtist {

    // MARK: Entry point

    static func make(
        grayscale: [Float],
        width: Int,
        height: Int,
        workingLongSide: Double,
        analysis: SubjectAnalysis?,
        rawCannyMask: [UInt8],
        linePath: LinePath,
        settings: LineArtSettings
    ) -> EngravingResult? {
        let pixelCount = width * height
        guard width > 4, height > 4, grayscale.count == pixelCount, rawCannyMask.count == pixelCount else {
            return nil
        }
        let unit = max(0.25, workingLongSide / 640.0)
        let strokePx = max(2.0, settings.lineWidthMM / max(settings.widthMM, 1.0) * Double(width))
        let hasAnalysis = analysis.map { $0.width == width && $0.height == height } ?? false

        // Working silhouette and semantic face regions. With focus off the
        // whole photograph is the working area and no face regions exist.
        var inside = [UInt8](repeating: 1, count: pixelCount)
        var faceRegionMask = [UInt8](repeating: 0, count: pixelCount)
        if let analysis, hasAnalysis {
            let softMask = ImageProcessor.gaussianBlur(
                analysis.silhouetteMask,
                width: width,
                height: height,
                sigma: 4.0 * unit
            )
            inside = [UInt8](repeating: 0, count: pixelCount)
            for index in 0..<pixelCount where softMask[index] > 0.50 {
                inside[index] = 1
            }
            let pad = 2.0 * unit
            for region in analysis.featureRegions {
                fillRect(
                    &faceRegionMask,
                    width: width,
                    height: height,
                    x0: region.minX - pad,
                    y0: region.minY - pad,
                    x1: region.maxX + pad,
                    y1: region.maxY + pad
                )
            }
        }

        // ── 1. Black masses from the dark subject tones ────────────────────
        let blurredTone = ImageProcessor.gaussianBlur(grayscale, width: width, height: height, sigma: 1.1 * unit)
        let threshold = otsuThreshold(
            blurredTone,
            width: width,
            height: height,
            inside: inside,
            excluded: faceRegionMask,
            lowerBound: 0.26,
            upperBound: 0.37
        )

        var dark = [UInt8](repeating: 0, count: pixelCount)
        for index in 0..<pixelCount where inside[index] != 0 && blurredTone[index] < threshold {
            dark[index] = 1
        }
        // Clean silhouette specks and small pinholes while keeping bold shapes.
        let smoothRadius = max(1, Int((1.6 * unit).rounded()))
        dark = erodeBinary(dark, width: width, height: height, radius: smoothRadius)
        dark = dilateBinary(dark, width: width, height: height, radius: smoothRadius)
        dark = dilateBinary(dark, width: width, height: height, radius: smoothRadius)
        dark = erodeBinary(dark, width: width, height: height, radius: smoothRadius)
        removeSmallComponents(&dark, width: width, height: height, minArea: max(24, Int((160.0 * unit * unit).rounded())))
        removeWeakComponents(
            &dark,
            tone: blurredTone,
            width: width,
            height: height,
            threshold: threshold,
            margin: 0.026,
            maxAreaForWeak: Int((9000.0 * unit * unit).rounded())
        )
        fillSmallHoles(&dark, width: width, height: height, maxArea: max(8, Int((28.0 * unit * unit).rounded())))

        // ── 2. White carved lines inside the black masses ──────────────────
        // Real contours/strands (Canny) become thin white cuts, which is what
        // gives hair and dark fabric their engraved look. Keep them away from
        // the outer edge so each black shape retains a solid rim.
        let rim = max(2, Int((strokePx * 0.55).rounded()))
        let darkCore = erodeBinary(dark, width: width, height: height, radius: rim)
        var carve = [UInt8](repeating: 0, count: pixelCount)
        for index in 0..<pixelCount where rawCannyMask[index] != 0 && darkCore[index] != 0 {
            carve[index] = 1
        }
        removeSmallComponents(&carve, width: width, height: height, minArea: max(40, Int((70.0 * unit * unit).rounded())))
        // Uniform dark masses (a flat dark suit or smooth hair) have no
        // internal image edges to carve, so add hand-cut-style white hatching:
        // long wavy, broken diagonal strokes clipped to the interior of the
        // masses. They are added after noise removal so each cut stays whole.
        addHatching(
            into: &carve,
            darkCore: darkCore,
            width: width,
            height: height,
            unit: unit
        )

        // ── 3. Bold black line work (silhouette, face marks, defining lines) ─
        var lineInk = [UInt8](repeating: 0, count: pixelCount)
        rasterize(
            path: linePath,
            width: width,
            height: height,
            radius: max(1.2, strokePx * 0.5),
            into: &lineInk
        )

        // ── 4. Sunburst behind the subject ─────────────────────────────────
        var rays = [UInt8](repeating: 0, count: pixelCount)
        if hasAnalysis {
            drawSunburst(
                inside: inside,
                analysis: analysis,
                width: width,
                height: height,
                unit: unit,
                strokePx: strokePx,
                into: &rays
            )
        }

        // ── 5. Combine black, carve white, clean tiny noise ────────────────
        var ink = [UInt8](repeating: 0, count: pixelCount)
        for index in 0..<pixelCount {
            ink[index] = (dark[index] != 0 || lineInk[index] != 0 || rays[index] != 0) ? 1 : 0
        }

        let eraseRadius = max(1, Int((0.9 * unit).rounded()))
        if carve.contains(where: { $0 != 0 }) {
            for y in 0..<height {
                let row = y * width
                for x in 0..<width where carve[row + x] != 0 {
                    let x0 = max(0, x - eraseRadius)
                    let x1 = min(width - 1, x + eraseRadius)
                    let y0 = max(0, y - eraseRadius)
                    let y1 = min(height - 1, y + eraseRadius)
                    for yy in y0...y1 {
                        let base = yy * width
                        for xx in x0...x1 {
                            ink[base + xx] = 0
                        }
                    }
                }
            }
        }

        removeSmallComponents(&ink, width: width, height: height, minArea: max(6, Int((10.0 * unit * unit).rounded())))
        guard ink.contains(where: { $0 != 0 }) else { return nil }

        // ── 6. Vectorise the bitmap into closed even-odd contours ──────────
        let contours = vectorize(ink, width: width, height: height, unit: unit)
        guard !contours.isEmpty else { return nil }
        let inkCount = ink.reduce(0) { $0 + Int($1) }
        return EngravingResult(
            contours: contours,
            fillRatio: Double(inkCount) / Double(pixelCount)
        )
    }

    // MARK: Tone threshold

    private static func otsuThreshold(
        _ tone: [Float],
        width: Int,
        height: Int,
        inside: [UInt8],
        excluded: [UInt8],
        lowerBound: Double,
        upperBound: Double
    ) -> Float {
        let bins = 64
        var histogram = [Int](repeating: 0, count: bins)
        var total = 0
        for index in 0..<(width * height) where inside[index] != 0 && excluded[index] == 0 {
            let bin = min(bins - 1, max(0, Int(tone[index] * Float(bins))))
            histogram[bin] += 1
            total += 1
        }
        guard total > 32 else { return 0.45 }

        var sumAll = 0.0
        for bin in 0..<bins {
            sumAll += Double(bin) * Double(histogram[bin])
        }
        var sumBackground = 0.0
        var weightBackground = 0
        var bestVariance = -1.0
        var bestBin = bins / 2
        for bin in 0..<bins {
            weightBackground += histogram[bin]
            guard weightBackground > 0 else { continue }
            let weightForeground = total - weightBackground
            guard weightForeground > 0 else { break }
            sumBackground += Double(bin) * Double(histogram[bin])
            let meanBackground = sumBackground / Double(weightBackground)
            let meanForeground = (sumAll - sumBackground) / Double(weightForeground)
            let delta = meanBackground - meanForeground
            let variance = Double(weightBackground) * Double(weightForeground) * delta * delta
            if variance > bestVariance {
                bestVariance = variance
                bestBin = bin
            }
        }
        let value = Double(bestBin + 1) / Double(bins)
        return Float(min(max(value, lowerBound), upperBound))
    }

    // MARK: Hand-cut hatching

    private static func deterministicRandom(_ value: Double) -> Double {
        let raw = abs(sin(value * 12.9898 + 4.1414) * 43758.5453)
        return raw - floor(raw)
    }

    private static func addHatching(
        into carve: inout [UInt8],
        darkCore: [UInt8],
        width: Int,
        height: Int,
        unit: Double
    ) {
        let spacing = max(12.0, 21.0 * unit)
        let angle = -0.68
        let dx = cos(angle)
        let dy = sin(angle)
        let nx = -dy
        let ny = dx
        let diagonal = hypot(Double(width), Double(height))
        let centerX = Double(width) * 0.5
        let centerY = Double(height) * 0.5
        let lines = Int(ceil(diagonal / spacing)) + 2

        for lineIndex in -lines...lines {
            let offset = Double(lineIndex) * spacing
            let baseHash = Double(lineIndex * 37 + 11)
            // Leave some diagonals empty so the cut pattern feels hand-made
            // and irregular rather than like ruled wallpaper.
            if deterministicRandom(baseHash + 6.0) > 0.72 { continue }
            let phase = deterministicRandom(baseHash) * 2.0 * Double.pi
            let amplitude = (1.5 + 2.2 * deterministicRandom(baseHash + 1.0)) * unit
            let wavelength = (64.0 + 42.0 * deterministicRandom(baseHash + 2.0)) * unit
            let tStart = -diagonal * 0.5
            let tEnd = diagonal * 0.5
            var t = tStart + deterministicRandom(baseHash + 3.0) * 24.0 * unit
            var piece = 0
            while t < tEnd {
                let pieceHash = baseHash + Double(piece) * 7.0
                let length = (66.0 + 86.0 * deterministicRandom(pieceHash + 4.0)) * unit
                let gap = (10.0 + 16.0 * deterministicRandom(pieceHash + 5.0)) * unit
                let end = min(t + length, tEnd)
                var u = t
                while u <= end {
                    let wobble = amplitude * sin(u / wavelength * 2.0 * Double.pi + phase)
                    let alongX = dx * u
                    let alongY = dy * u
                    let px = centerX + nx * (offset + wobble) + alongX
                    let py = centerY + ny * (offset + wobble) + alongY
                    let x = Int(px.rounded())
                    let y = Int(py.rounded())
                    if x >= 0, y >= 0, x < width, y < height {
                        let index = y * width + x
                        if darkCore[index] != 0 {
                            carve[index] = 1
                        }
                    }
                    u += max(0.35, 0.4 * unit)
                }
                t = end + gap
                piece += 1
            }
        }
    }

    // MARK: Sunburst

    private static func drawSunburst(
        inside: [UInt8],
        analysis: SubjectAnalysis?,
        width: Int,
        height: Int,
        unit: Double,
        strokePx: Double,
        into mask: inout [UInt8]
    ) {
        // Centre the burst behind the face(s), or at the upper third of the
        // subject when no face was detected.
        let regions = analysis?.featureRegions ?? []
        var centerX = Double(width) * 0.5
        var centerY = Double(height) * 0.35
        if !regions.isEmpty {
            let sumX = regions.reduce(0.0) { $0 + ($1.minX + $1.maxX) * 0.5 }
            let sumY = regions.reduce(0.0) { $0 + ($1.minY + $1.maxY) * 0.5 }
            centerX = sumX / Double(regions.count)
            centerY = sumY / Double(regions.count)
        } else if let box = opaqueBounds(inside, width: width, height: height) {
            centerX = Double(box.x0 + box.x1) * 0.5
            centerY = Double(box.y0) + Double(box.y1 - box.y0) * 0.30
        }

        let gap = max(5, Int((9.0 * unit).rounded()))
        let expanded = dilateBinary(inside, width: width, height: height, radius: gap)
        let margin = max(8.0, 0.03 * Double(max(width, height)))
        let rayRadius = max(0.8, strokePx * 0.22)
        let rayCount = 84

        func isInsideExpanded(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y >= 0, x < width, y < height else { return false }
            return expanded[y * width + x] != 0
        }

        for index in 0..<rayCount {
            let angle = (Double(index) + 0.5) / Double(rayCount) * 2.0 * Double.pi
            let dx = cos(angle)
            let dy = sin(angle)
            let limit = rayLimit(
                centerX: centerX,
                centerY: centerY,
                dx: dx,
                dy: dy,
                width: width,
                height: height,
                margin: margin
            )
            guard limit > 4.0 * unit else { continue }

            // Start after the last silhouette pixel along this ray, so a ray
            // can never cut through a head or shoulder even when the burst
            // centre falls in the gap between two subjects.
            var lastInside = -1.0
            var t = 0.0
            while t <= limit {
                let x = Int((centerX + dx * t).rounded())
                let y = Int((centerY + dy * t).rounded())
                if isInsideExpanded(x, y) {
                    lastInside = t
                }
                t += 0.5
            }
            // A ray that never meets the expanded silhouette would radiate
            // from an empty gap between subjects (a dark fan in the middle of
            // the picture). Skip those; only a halo around the subject remains.
            guard lastInside >= 0 else { continue }
            let start = lastInside + 0.5
            guard limit - start > 4.0 * unit else { continue }

            // Deterministic varied ray lengths (long/short clusters).
            let hash = abs(sin(Double(index) * 12.9898 + 4.1414) * 43758.5453)
            let fraction = hash - floor(hash)
            let angleBias = 0.86 + 0.14 * cos(angle * 2.0 + 0.7)
            let length = (limit - start) * (0.42 + 0.55 * fraction) * angleBias
            guard length > 3.0 * unit else { continue }
            rasterizeLine(
                from: Vec2(x: centerX + dx * start, y: centerY + dy * start),
                to: Vec2(x: centerX + dx * (start + length), y: centerY + dy * (start + length)),
                radius: rayRadius,
                width: width,
                height: height,
                into: &mask
            )
        }
    }

    private static func rayLimit(
        centerX: Double,
        centerY: Double,
        dx: Double,
        dy: Double,
        width: Int,
        height: Int,
        margin: Double
    ) -> Double {
        var limit = Double.infinity
        if dx > 1e-9 {
            limit = min(limit, (Double(width) - margin - centerX) / dx)
        } else if dx < -1e-9 {
            limit = min(limit, (margin - centerX) / dx)
        }
        if dy > 1e-9 {
            limit = min(limit, (Double(height) - margin - centerY) / dy)
        } else if dy < -1e-9 {
            limit = min(limit, (margin - centerY) / dy)
        }
        return max(0, limit)
    }

    // MARK: Rasterising vector line work

    static func rasterize(path: LinePath, width: Int, height: Int, radius: Double, into mask: inout [UInt8]) {
        let points = flatten(path)
        guard points.count >= 2 else { return }
        let step = max(0.35, radius * 0.35)
        for index in 0..<(points.count - 1) {
            let a = points[index]
            let b = points[index + 1]
            let distance = a.distance(to: b)
            guard distance > 1e-6 else { continue }
            let samples = max(1, Int(ceil(distance / step)))
            for sample in 0...samples {
                let t = Double(sample) / Double(samples)
                stampDisk(
                    cx: a.x + (b.x - a.x) * t,
                    cy: a.y + (b.y - a.y) * t,
                    radius: radius,
                    width: width,
                    height: height,
                    into: &mask
                )
            }
        }
    }

    private static func rasterizeLine(
        from a: Vec2,
        to b: Vec2,
        radius: Double,
        width: Int,
        height: Int,
        into mask: inout [UInt8]
    ) {
        let distance = a.distance(to: b)
        guard distance > 1e-6 else { return }
        let step = max(0.35, radius * 0.35)
        let samples = max(1, Int(ceil(distance / step)))
        for sample in 0...samples {
            let t = Double(sample) / Double(samples)
            stampDisk(
                cx: a.x + (b.x - a.x) * t,
                cy: a.y + (b.y - a.y) * t,
                radius: radius,
                width: width,
                height: height,
                into: &mask
            )
        }
    }

    private static func stampDisk(
        cx: Double,
        cy: Double,
        radius: Double,
        width: Int,
        height: Int,
        into mask: inout [UInt8]
    ) {
        let x0 = max(0, Int(floor(cx - radius)))
        let x1 = min(width - 1, Int(ceil(cx + radius)))
        let y0 = max(0, Int(floor(cy - radius)))
        let y1 = min(height - 1, Int(ceil(cy + radius)))
        guard x0 <= x1, y0 <= y1 else { return }
        let r2 = radius * radius
        for y in y0...y1 {
            let dy = Double(y) - cy
            let row = y * width
            for x in x0...x1 {
                let dx = Double(x) - cx
                if dx * dx + dy * dy <= r2 {
                    mask[row + x] = 1
                }
            }
        }
    }

    private static func flatten(_ path: LinePath) -> [Vec2] {
        var points: [Vec2] = [path.start]
        var current = path.start
        for segment in path.segments {
            switch segment {
            case .line(let to):
                points.append(to)
                current = to
            case .cubic(let to, let c1, let c2):
                let hull = current.distance(to: c1) + c1.distance(to: c2) + c2.distance(to: to)
                let steps = max(2, Int(ceil(hull * 1.15)))
                for step in 1...steps {
                    let t = Double(step) / Double(steps)
                    let u = 1.0 - t
                    let x = u * u * u * current.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * to.x
                    let y = u * u * u * current.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * to.y
                    points.append(Vec2(x: x, y: y))
                }
                current = to
            }
        }
        return points
    }

    // MARK: Binary morphology

    private static func fillRect(
        _ mask: inout [UInt8],
        width: Int,
        height: Int,
        x0: Double,
        y0: Double,
        x1: Double,
        y1: Double
    ) {
        let ix0 = max(0, Int(floor(x0)))
        let ix1 = min(width - 1, Int(ceil(x1)))
        let iy0 = max(0, Int(floor(y0)))
        let iy1 = min(height - 1, Int(ceil(y1)))
        guard ix0 <= ix1, iy0 <= iy1 else { return }
        for y in iy0...iy1 {
            let row = y * width
            for x in ix0...ix1 {
                mask[row + x] = 1
            }
        }
    }

    private static func dilateBinary(_ mask: [UInt8], width: Int, height: Int, radius: Int) -> [UInt8] {
        guard radius > 0 else { return mask }
        var horizontal = [UInt8](repeating: 0, count: mask.count)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let low = max(0, x - radius)
                let high = min(width - 1, x + radius)
                var on = false
                for xx in low...high where mask[row + xx] != 0 {
                    on = true
                    break
                }
                horizontal[row + x] = on ? 1 : 0
            }
        }
        var output = [UInt8](repeating: 0, count: mask.count)
        for y in 0..<height {
            let low = max(0, y - radius)
            let high = min(height - 1, y + radius)
            for x in 0..<width {
                var on = false
                for yy in low...high where horizontal[yy * width + x] != 0 {
                    on = true
                    break
                }
                output[y * width + x] = on ? 1 : 0
            }
        }
        return output
    }

    private static func erodeBinary(_ mask: [UInt8], width: Int, height: Int, radius: Int) -> [UInt8] {
        guard radius > 0 else { return mask }
        var horizontal = [UInt8](repeating: 0, count: mask.count)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                guard mask[row + x] != 0 else { continue }
                let low = max(0, x - radius)
                let high = min(width - 1, x + radius)
                var allOn = true
                for xx in low...high where mask[row + xx] == 0 {
                    allOn = false
                    break
                }
                horizontal[row + x] = allOn ? 1 : 0
            }
        }
        var output = [UInt8](repeating: 0, count: mask.count)
        for y in 0..<height {
            let low = max(0, y - radius)
            let high = min(height - 1, y + radius)
            for x in 0..<width {
                guard horizontal[y * width + x] != 0 else { continue }
                var allOn = true
                for yy in low...high where horizontal[yy * width + x] == 0 {
                    allOn = false
                    break
                }
                output[y * width + x] = allOn ? 1 : 0
            }
        }
        return output
    }

    private static func opaqueBounds(_ mask: [UInt8], width: Int, height: Int) -> (x0: Int, y0: Int, x1: Int, y1: Int)? {
        var x0 = width, y0 = height, x1 = -1, y1 = -1
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where mask[row + x] != 0 {
                if x < x0 { x0 = x }
                if x > x1 { x1 = x }
                if y < y0 { y0 = y }
                if y > y1 { y1 = y }
            }
        }
        guard x1 >= x0, y1 >= y0 else { return nil }
        return (x0, y0, x1, y1)
    }

    private static func removeSmallComponents(_ mask: inout [UInt8], width: Int, height: Int, minArea: Int) {
        guard minArea > 1 else { return }
        var visited = [Bool](repeating: false, count: mask.count)
        var stack: [Int] = []
        var component: [Int] = []
        for start in 0..<mask.count where mask[start] != 0 && !visited[start] {
            stack.removeAll(keepingCapacity: true)
            component.removeAll(keepingCapacity: true)
            stack.append(start)
            visited[start] = true
            while let index = stack.popLast() {
                component.append(index)
                let x = index % width
                let y = index / width
                if x > 0 {
                    let n = index - 1
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if x + 1 < width {
                    let n = index + 1
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if y > 0 {
                    let n = index - width
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if y + 1 < height {
                    let n = index + width
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
            }
            if component.count < minArea {
                for index in component { mask[index] = 0 }
            }
        }
    }

    private static func removeWeakComponents(
        _ mask: inout [UInt8],
        tone: [Float],
        width: Int,
        height: Int,
        threshold: Float,
        margin: Float,
        maxAreaForWeak: Int
    ) {
        var visited = [Bool](repeating: false, count: mask.count)
        var stack: [Int] = []
        var component: [Int] = []
        let cutoff = threshold - margin
        for start in 0..<mask.count where mask[start] != 0 && !visited[start] {
            stack.removeAll(keepingCapacity: true)
            component.removeAll(keepingCapacity: true)
            stack.append(start)
            visited[start] = true
            var sum: Float = 0
            while let index = stack.popLast() {
                component.append(index)
                sum += tone[index]
                let x = index % width
                let y = index / width
                if x > 0 {
                    let n = index - 1
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if x + 1 < width {
                    let n = index + 1
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if y > 0 {
                    let n = index - width
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if y + 1 < height {
                    let n = index + width
                    if mask[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
            }
            if component.count <= maxAreaForWeak {
                let mean = sum / Float(component.count)
                if mean > cutoff {
                    for index in component { mask[index] = 0 }
                }
            }
        }
    }

    private static func fillSmallHoles(_ mask: inout [UInt8], width: Int, height: Int, maxArea: Int) {
        guard maxArea > 0 else { return }
        let total = width * height
        var visited = [Bool](repeating: false, count: total)
        var stack: [Int] = []
        var component: [Int] = []
        // Only interior white components can be holes; seed from every white
        // component but skip the ones touching the canvas border.
        for start in 0..<total where mask[start] == 0 && !visited[start] {
            stack.removeAll(keepingCapacity: true)
            component.removeAll(keepingCapacity: true)
            stack.append(start)
            visited[start] = true
            var touchesBorder = false
            while let index = stack.popLast() {
                component.append(index)
                let x = index % width
                let y = index / width
                if x == 0 || y == 0 || x == width - 1 || y == height - 1 { touchesBorder = true }
                if x > 0 {
                    let n = index - 1
                    if mask[n] == 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if x + 1 < width {
                    let n = index + 1
                    if mask[n] == 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if y > 0 {
                    let n = index - width
                    if mask[n] == 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
                if y + 1 < height {
                    let n = index + width
                    if mask[n] == 0 && !visited[n] { visited[n] = true; stack.append(n) }
                }
            }
            if !touchesBorder && component.count <= maxArea {
                for index in component { mask[index] = 1 }
            }
        }
    }

    // MARK: Vectorisation

    private struct BoundaryEdge {
        let fromX: Int
        let fromY: Int
        let toX: Int
        let toY: Int
        let dirX: Int
        let dirY: Int
    }

    /// Traces every black/white boundary of the bitmap as closed loops. All
    /// loops (outer boundaries and holes) are returned; even-odd filling then
    /// turns the white carve lines into real holes in the black ink.
    private static func vectorize(_ mask: [UInt8], width: Int, height: Int, unit: Double) -> [LinePath] {
        let gridWidth = width + 1
        var edges: [BoundaryEdge] = []
        edges.reserveCapacity(1024)
        var adjacency: [Int: [Int]] = [:]

        func vertex(_ x: Int, _ y: Int) -> Int { y * gridWidth + x }
        func addEdge(_ fx: Int, _ fy: Int, _ tx: Int, _ ty: Int) {
            let index = edges.count
            edges.append(
                BoundaryEdge(
                    fromX: fx,
                    fromY: fy,
                    toX: tx,
                    toY: ty,
                    dirX: tx - fx,
                    dirY: ty - fy
                )
            )
            adjacency[vertex(fx, fy), default: []].append(index)
        }

        for y in 0..<height {
            let row = y * width
            for x in 0..<width where mask[row + x] != 0 {
                let above = y == 0 || mask[row + x - width] == 0
                let right = x + 1 == width || mask[row + x + 1] == 0
                let below = y + 1 == height || mask[row + x + width] == 0
                let left = x == 0 || mask[row + x - 1] == 0
                if above { addEdge(x + 1, y, x, y) }
                if right { addEdge(x + 1, y + 1, x + 1, y) }
                if below { addEdge(x, y + 1, x + 1, y + 1) }
                if left { addEdge(x, y, x, y + 1) }
            }
        }

        var used = [Bool](repeating: false, count: edges.count)
        var loops: [[Vec2]] = []

        for startIndex in edges.indices where !used[startIndex] {
            var points: [Vec2] = []
            let startVertex = vertex(edges[startIndex].fromX, edges[startIndex].fromY)
            var currentEdge = startIndex
            var guardCounter = 0
            while guardCounter < edges.count + 4 {
                guardCounter += 1
                used[currentEdge] = true
                let edge = edges[currentEdge]
                points.append(Vec2(x: Double(edge.fromX), y: Double(edge.fromY)))
                let nextVertex = vertex(edge.toX, edge.toY)
                if nextVertex == startVertex { break }
                guard let candidates = adjacency[nextVertex] else { break }
                let available = candidates.filter { !used[$0] }
                guard !available.isEmpty else { break }
                if available.count == 1 {
                    currentEdge = available[0]
                    continue
                }
                // Diagonal contact: keep the two pixels as separate loops by
                // preferring the tightest left turn relative to the incoming
                // direction (y grows downwards).
                let preferred = [
                    (edge.dirY, -edge.dirX),
                    (edge.dirX, edge.dirY),
                    (-edge.dirY, edge.dirX),
                    (-edge.dirX, -edge.dirY)
                ]
                var chosen = available[0]
                outer: for direction in preferred {
                    for candidate in available
                    where edges[candidate].dirX == direction.0 && edges[candidate].dirY == direction.1 {
                        chosen = candidate
                        break outer
                    }
                }
                currentEdge = chosen
            }
            if points.count >= 4 {
                loops.append(points)
            }
        }

        var result: [LinePath] = []
        result.reserveCapacity(loops.count)
        let epsilon = max(0.55, 0.72 * unit)
        for loop in loops {
            let smoothed = CurveFitting.smoothPolyline(loop, iterations: 2, closed: true)
            var closed = smoothed
            closed.append(smoothed[0])
            var simplified = CurveFitting.simplify(closed, epsilon: epsilon)
            if simplified.count > 1, simplified.last == simplified.first {
                simplified.removeLast()
            }
            if simplified.count < 3 {
                // Keep tiny but valid marks as small polygons.
                simplified = smoothed
                if simplified.count < 3 { continue }
            }
            let segments = CurveFitting.catmullRomSegments(simplified, closed: true, tension: 1.0)
            guard !segments.isEmpty else { continue }
            result.append(LinePath(start: simplified[0], segments: segments))
        }
        return result
    }
}
