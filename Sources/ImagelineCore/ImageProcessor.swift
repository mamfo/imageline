import Foundation
import CoreGraphics

/// Raster-to-skeleton front end of the pipeline.
///
/// 1. Convert the photograph to a local-contrast grayscale image.
/// 2. Detect ridges with a Scharr gradient, bilinear non-maximum suppression
///    and hysteresis thresholding (a Canny-style detector).
/// 3. Thin the binary edges with Zhang–Suen so the tracer receives a clean
///    one-pixel skeleton.
enum ImageProcessor {

    struct Skeleton {
        let width: Int
        let height: Int
        /// One byte per pixel, 1 where the pixel belongs to the skeleton.
        var mask: [UInt8]

        var pixelCount: Int {
            var count = 0
            for value in mask where value != 0 { count += 1 }
            return count
        }
    }

    struct Parameters {
        let detail: Double
        let smoothness: Double
        let contrast: Double = 0.9

        init(detail: Double, smoothness: Double) {
            self.detail = min(1, max(0, detail))
            self.smoothness = min(1, max(0, smoothness))
        }
    }

    // MARK: Grayscale

    /// Draws the image into an 8-bit grayscale buffer at the working size.
    /// Transparent pixels are composited over white. Row 0 is the top row,
    /// matching both CGImage and SVG coordinates.
    static func grayscale(from image: CGImage, width: Int, height: Int) -> [Float]? {
        guard width > 1, height > 1 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceGray()
        var bytes = [UInt8](repeating: 255, count: width * height)
        var drew = false

        bytes.withUnsafeMutableBytes { raw in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            drew = true
        }

        guard drew else { return nil }
        var output = [Float](repeating: 0, count: width * height)
        let scale = 1.0 / 255.0
        for index in 0..<output.count {
            output[index] = Float(bytes[index]) * Float(scale)
        }
        return output
    }

    // MARK: Edge extraction

    static func extractSkeleton(grayscale input: [Float], width: Int, height: Int, parameters: Parameters) -> Skeleton? {
        guard input.count == width * height, width > 2, height > 2 else { return nil }
        let longSide = Double(max(width, height))
        let unit = longSide / 640.0

        // Local contrast: an unsharp mask with a wide radius opens shadows and
        // lifts facial features without flattening the overall tone.
        let localRadius = 0.022 * longSide
        let base = gaussianBlur(input, width: width, height: height, sigma: localRadius)
        var tone = [Float](repeating: 0, count: input.count)
        for index in 0..<input.count {
            let boosted = input[index] + Float(parameters.contrast) * (input[index] - base[index])
            tone[index] = min(1, max(0, boosted))
        }

        let blurSigma = (0.75 + parameters.smoothness * 1.9) * unit
        let blurred = gaussianBlur(tone, width: width, height: height, sigma: blurSigma)

        let (gx, gy) = scharrGradient(blurred, width: width, height: height)
        var magnitude = [Float](repeating: 0, count: input.count)
        for index in 0..<input.count {
            magnitude[index] = hypot(gx[index], gy[index])
        }

        let suppressed = nonMaximumSuppression(magnitude: magnitude, gx: gx, gy: gy, width: width, height: height)

        // Thresholds adapt to the photograph's own gradient distribution. This
        // keeps washed-out and high-contrast photos behaving consistently.
        var nonzero: [Float] = []
        nonzero.reserveCapacity(input.count / 4)
        for value in suppressed where value > 0 {
            nonzero.append(value)
        }
        guard !nonzero.isEmpty else { return nil }
        nonzero.sort()

        let detail = parameters.detail
        let percentile = 0.92 - 0.17 * detail
        let multiplier = 1.35 - 0.45 * detail
        let lowRatio = 0.48 - 0.10 * detail
        let multiplied = Double(percentileValue(nonzero, fraction: percentile)) * multiplier
        // Crisp synthetic images (and flat graphics) can have almost all of
        // their non-zero NMS values sitting on a thick ridge, which pushes a
        // high percentile right up to the maximum. Never let the strong
        // threshold rise above a usable fraction of the ridge peak.
        let ceiling = Double(nonzero[nonzero.count - 1]) * 0.72
        let high = max(min(multiplied, ceiling), 1e-5)
        let low = high * lowRatio

        #if DEBUG
        if ProcessInfo.processInfo.environment["IMAGELINE_DEBUG"] != nil {
            let minV = input.min() ?? 0, maxV = input.max() ?? 0
            let nzCount = nonzero.count
            let strong = suppressed.filter { $0 >= Float(high) }.count
            let weak = suppressed.filter { $0 >= Float(low) }.count
            FileHandle.standardError.write(Data("[edges] gray=\(minV)...\(maxV) nonzeroNMS=\(nzCount) hi=\(high) lo=\(low) strong=\(strong) weak=\(weak) sortedMax=\(nonzero.last ?? 0)\n".utf8))
        }
        #endif
        let edges = hysteresis(suppressed, width: width, height: height, low: Float(low), high: Float(high))
        let thinned = zhangSuenThin(edges, width: width, height: height)
        #if DEBUG
        if ProcessInfo.processInfo.environment["IMAGELINE_DEBUG"] != nil {
            FileHandle.standardError.write(Data("[edges] mask=\(edges.reduce(0) { $0 + Int($1) }) thinned=\(thinned.reduce(0) { $0 + Int($1) })\n".utf8))
        }
        #endif
        return Skeleton(width: width, height: height, mask: thinned)
    }

    // MARK: Gaussian blur

    static func gaussianBlur(_ input: [Float], width: Int, height: Int, sigma: Double) -> [Float] {
        guard sigma > 0.05, width > 1, height > 1 else { return input }
        let radius = max(1, Int(ceil(sigma * 3.0)))
        var kernel = [Float](repeating: 0, count: radius * 2 + 1)
        let denominator = 2.0 * sigma * sigma
        var sum = 0.0
        for offset in -radius...radius {
            let value = exp(-Double(offset * offset) / denominator)
            kernel[offset + radius] = Float(value)
            sum += value
        }
        for index in 0..<kernel.count {
            kernel[index] /= Float(sum)
        }

        var horizontal = [Float](repeating: 0, count: input.count)
        input.withUnsafeBufferPointer { source in
            horizontal.withUnsafeMutableBufferPointer { destination in
                for y in 0..<height {
                    let row = y * width
                    for x in 0..<width {
                        var accumulated: Float = 0
                        for offset in -radius...radius {
                            let sampleX = min(max(x + offset, 0), width - 1)
                            accumulated += source[row + sampleX] * kernel[offset + radius]
                        }
                        destination[row + x] = accumulated
                    }
                }
            }
        }

        var vertical = [Float](repeating: 0, count: input.count)
        horizontal.withUnsafeBufferPointer { source in
            vertical.withUnsafeMutableBufferPointer { destination in
                for y in 0..<height {
                    let row = y * width
                    for x in 0..<width {
                        var accumulated: Float = 0
                        for offset in -radius...radius {
                            let sampleY = min(max(y + offset, 0), height - 1)
                            accumulated += source[sampleY * width + x] * kernel[offset + radius]
                        }
                        destination[row + x] = accumulated
                    }
                }
            }
        }
        return vertical
    }

    // MARK: Gradient and non-maximum suppression

    static func scharrGradient(_ image: [Float], width: Int, height: Int) -> ([Float], [Float]) {
        var gx = [Float](repeating: 0, count: image.count)
        var gy = [Float](repeating: 0, count: image.count)
        let scale: Float = 1.0 / 32.0

        image.withUnsafeBufferPointer { source in
            gx.withUnsafeMutableBufferPointer { outX in
                gy.withUnsafeMutableBufferPointer { outY in
                    for y in 0..<height {
                        let yUp = max(y - 1, 0) * width
                        let yMid = y * width
                        let yDown = min(y + 1, height - 1) * width
                        for x in 0..<width {
                            let xLeft = max(x - 1, 0)
                            let xRight = min(x + 1, width - 1)

                            let topLeft = source[yUp + xLeft]
                            let top = source[yUp + x]
                            let topRight = source[yUp + xRight]
                            let left = source[yMid + xLeft]
                            let right = source[yMid + xRight]
                            let bottomLeft = source[yDown + xLeft]
                            let bottom = source[yDown + x]
                            let bottomRight = source[yDown + xRight]

                            let sx = (3 * topRight + 10 * right + 3 * bottomRight)
                                - (3 * topLeft + 10 * left + 3 * bottomLeft)
                            let sy = (3 * bottomLeft + 10 * bottom + 3 * bottomRight)
                                - (3 * topLeft + 10 * top + 3 * topRight)

                            outX[yMid + x] = sx * scale
                            outY[yMid + x] = sy * scale
                        }
                    }
                }
            }
        }
        return (gx, gy)
    }

    private static func bilinear(_ image: [Float], width: Int, height: Int, x: Float, y: Float) -> Float {
        let maxX = width - 1
        let maxY = height - 1
        let clampedX = min(max(x, 0), Float(maxX))
        let clampedY = min(max(y, 0), Float(maxY))
        let x0 = min(Int(floor(clampedX)), max(maxX - 1, 0))
        let y0 = min(Int(floor(clampedY)), max(maxY - 1, 0))
        let x1 = min(x0 + 1, maxX)
        let y1 = min(y0 + 1, maxY)
        let fx = clampedX - Float(x0)
        let fy = clampedY - Float(y0)
        let top = image[y0 * width + x0] * (1 - fx) + image[y0 * width + x1] * fx
        let bottom = image[y1 * width + x0] * (1 - fx) + image[y1 * width + x1] * fx
        return top * (1 - fy) + bottom * fy
    }

    static func nonMaximumSuppression(magnitude: [Float], gx: [Float], gy: [Float], width: Int, height: Int) -> [Float] {
        var output = [Float](repeating: 0, count: magnitude.count)
        for y in 0..<height {
            for x in 0..<width {
                let index = y * width + x
                let value = magnitude[index]
                guard value > 1e-8 else { continue }
                let dx = gx[index] / value
                let dy = gy[index] / value
                let fx = Float(x)
                let fy = Float(y)
                let forward = bilinear(magnitude, width: width, height: height, x: fx + dx, y: fy + dy)
                let backward = bilinear(magnitude, width: width, height: height, x: fx - dx, y: fy - dy)
                if value >= forward, value >= backward {
                    output[index] = value
                }
            }
        }
        return output
    }

    private static func percentileValue(_ sorted: [Float], fraction: Double) -> Float {
        guard !sorted.isEmpty else { return 0 }
        let position = min(max(fraction, 0), 1) * Double(sorted.count - 1)
        let lower = Int(floor(position))
        let upper = min(lower + 1, sorted.count - 1)
        let weight = Float(position - Double(lower))
        return sorted[lower] * (1 - weight) + sorted[upper] * weight
    }

    // MARK: Hysteresis thresholding

    static func hysteresis(_ suppressed: [Float], width: Int, height: Int, low: Float, high: Float) -> [UInt8] {
        var mask = [UInt8](repeating: 0, count: suppressed.count)
        var queue: [Int] = []
        queue.reserveCapacity(suppressed.count / 8)

        for index in 0..<suppressed.count where suppressed[index] >= high {
            mask[index] = 1
            queue.append(index)
        }
        guard !queue.isEmpty else { return mask }

        var head = 0
        while head < queue.count {
            let index = queue[head]
            head += 1
            let x = index % width
            let y = index / width
            for dy in -1...1 {
                let ny = y + dy
                guard ny >= 0, ny < height else { continue }
                for dx in -1...1 {
                    if dx == 0 && dy == 0 { continue }
                    let nx = x + dx
                    guard nx >= 0, nx < width else { continue }
                    let neighbour = ny * width + nx
                    if mask[neighbour] == 0, suppressed[neighbour] >= low {
                        mask[neighbour] = 1
                        queue.append(neighbour)
                    }
                }
            }
        }
        return mask
    }

    // MARK: Zhang–Suen thinning

    static func zhangSuenThin(_ input: [UInt8], width: Int, height: Int) -> [UInt8] {
        guard width > 2, height > 2 else { return input }
        var image = input
        var removals: [Int] = []
        var changed = true
        var iteration = 0

        while changed, iteration < 200 {
            changed = false
            iteration += 1
            for step in 0..<2 {
                removals.removeAll(keepingCapacity: true)
                for y in 1..<(height - 1) {
                    let row = y * width
                    for x in 1..<(width - 1) {
                        let index = row + x
                        guard image[index] == 1 else { continue }
                        let p2 = image[index - width]
                        let p3 = image[index - width + 1]
                        let p4 = image[index + 1]
                        let p5 = image[index + width + 1]
                        let p6 = image[index + width]
                        let p7 = image[index + width - 1]
                        let p8 = image[index - 1]
                        let p9 = image[index - width - 1]
                        let neighbours = Int(p2) + Int(p3) + Int(p4) + Int(p5) + Int(p6) + Int(p7) + Int(p8) + Int(p9)
                        guard neighbours >= 2, neighbours <= 6 else { continue }

                        let transitions = (p2 == 0 && p3 == 1 ? 1 : 0)
                            + (p3 == 0 && p4 == 1 ? 1 : 0)
                            + (p4 == 0 && p5 == 1 ? 1 : 0)
                            + (p5 == 0 && p6 == 1 ? 1 : 0)
                            + (p6 == 0 && p7 == 1 ? 1 : 0)
                            + (p7 == 0 && p8 == 1 ? 1 : 0)
                            + (p8 == 0 && p9 == 1 ? 1 : 0)
                            + (p9 == 0 && p2 == 1 ? 1 : 0)
                        guard transitions == 1 else { continue }

                        if step == 0 {
                            guard p2 * p4 * p6 == 0, p4 * p6 * p8 == 0 else { continue }
                        } else {
                            guard p2 * p4 * p8 == 0, p2 * p6 * p8 == 0 else { continue }
                        }
                        removals.append(index)
                    }
                }
                if !removals.isEmpty {
                    changed = true
                    for index in removals {
                        image[index] = 0
                    }
                }
            }
        }
        return image
    }
}
