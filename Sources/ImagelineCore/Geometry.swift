import Foundation
import CoreGraphics

// MARK: - Points and segments

/// A point in artwork space. Coordinates are in working pixels until an
/// exporter or a preview maps them to millimetres / view points.
public struct Vec2: Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(x: 0, y: 0)

    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    public func distance(to other: Vec2) -> Double {
        hypot(x - other.x, y - other.y)
    }

    public func distanceSquared(to other: Vec2) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return dx * dx + dy * dy
    }

    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    public static func * (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    public static func / (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(x: lhs.x / rhs, y: lhs.y / rhs)
    }
}

/// A single SVG-compatible path segment. The end point is stored in every
/// case so that geometry can be reversed or transformed without context.
public enum PathSegment: Equatable, Sendable {
    case line(to: Vec2)
    case cubic(to: Vec2, c1: Vec2, c2: Vec2)

    public var end: Vec2 {
        switch self {
        case .line(let to):
            return to
        case .cubic(let to, _, _):
            return to
        }
    }

    public func approximateLength(from start: Vec2) -> Double {
        switch self {
        case .line(let to):
            return start.distance(to: to)
        case .cubic(let to, let c1, let c2):
            // A close approximation is enough for graph weights. The polygon
            // through the control points is slightly longer than the curve.
            let span = start.distance(to: c1) + c1.distance(to: c2) + c2.distance(to: to)
            return span / 1.6
        }
    }

    public func mapped(_ transform: (Vec2) -> Vec2) -> PathSegment {
        switch self {
        case .line(let to):
            return .line(to: transform(to))
        case .cubic(let to, let c1, let c2):
            return .cubic(to: transform(to), c1: transform(c1), c2: transform(c2))
        }
    }
}

// MARK: - Edges and paths

/// A contiguous piece of geometry between two graph nodes.
public struct LineEdge: Equatable, Sendable {
    public var start: Vec2
    public var segments: [PathSegment]
    public let length: Double

    public init(start: Vec2, segments: [PathSegment]) {
        self.start = start
        self.segments = segments
        var total = 0.0
        var cursor = start
        for segment in segments {
            total += segment.approximateLength(from: cursor)
            cursor = segment.end
        }
        self.length = total
    }

    public var end: Vec2 {
        segments.last?.end ?? start
    }

    /// The same geometry travelled in the opposite direction.
    public var reversed: LineEdge {
        guard !segments.isEmpty else { return self }
        var points: [Vec2] = []
        points.reserveCapacity(segments.count + 1)
        points.append(start)
        for segment in segments {
            points.append(segment.end)
        }
        var reversedSegments: [PathSegment] = []
        reversedSegments.reserveCapacity(segments.count)
        for index in stride(from: segments.count - 1, through: 0, by: -1) {
            let previous = points[index]
            switch segments[index] {
            case .line:
                reversedSegments.append(.line(to: previous))
            case .cubic(_, let c1, let c2):
                reversedSegments.append(.cubic(to: previous, c1: c2, c2: c1))
            }
        }
        return LineEdge(start: points[points.count - 1], segments: reversedSegments)
    }

    public func mapped(_ transform: (Vec2) -> Vec2) -> LineEdge {
        LineEdge(start: transform(start), segments: segments.map { $0.mapped(transform) })
    }
}

/// One unbroken stroke: a start point followed by line / cubic segments.
/// There is deliberately no representation for a second sub-path.
public struct LinePath: Equatable, Sendable {
    public var start: Vec2
    public var segments: [PathSegment]
    public let length: Double

    public init(start: Vec2, segments: [PathSegment]) {
        self.start = start
        self.segments = segments
        var total = 0.0
        var cursor = start
        for segment in segments {
            total += segment.approximateLength(from: cursor)
            cursor = segment.end
        }
        self.length = total
    }

    public var end: Vec2 {
        segments.last?.end ?? start
    }

    public var isEmpty: Bool { segments.isEmpty }

    public func mapped(_ transform: (Vec2) -> Vec2) -> LinePath {
        LinePath(start: transform(start), segments: segments.map { $0.mapped(transform) })
    }

    public func cgPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: start.cgPoint)
        for segment in segments {
            switch segment {
            case .line(let to):
                path.addLine(to: to.cgPoint)
            case .cubic(let to, let c1, let c2):
                path.addCurve(to: to.cgPoint, control1: c1.cgPoint, control2: c2.cgPoint)
            }
        }
        return path
    }
}

// MARK: - Curve fitting helpers

public enum CurveFitting {
    /// Laplacian smoothing along the pixel chain. End points stay pinned for
    /// open chains so that graph nodes never move.
    public static func smoothPolyline(_ points: [Vec2], iterations: Int, closed: Bool) -> [Vec2] {
        guard points.count >= 3, iterations > 0 else { return points }
        var current = points
        var next = points
        let count = points.count
        for _ in 0..<iterations {
            if closed {
                for index in 0..<count {
                    let previous = current[(index - 1 + count) % count]
                    let following = current[(index + 1) % count]
                    next[index] = Vec2(
                        x: 0.25 * previous.x + 0.5 * current[index].x + 0.25 * following.x,
                        y: 0.25 * previous.y + 0.5 * current[index].y + 0.25 * following.y
                    )
                }
            } else {
                next[0] = current[0]
                next[count - 1] = current[count - 1]
                for index in 1..<(count - 1) {
                    let previous = current[index - 1]
                    let following = current[index + 1]
                    next[index] = Vec2(
                        x: 0.25 * previous.x + 0.5 * current[index].x + 0.25 * following.x,
                        y: 0.25 * previous.y + 0.5 * current[index].y + 0.25 * following.y
                    )
                }
            }
            swap(&current, &next)
        }
        return current
    }

    /// Ramer–Douglas–Peucker polyline simplification (iterative, so long
    /// chains cannot exhaust the call stack).
    public static func simplify(_ points: [Vec2], epsilon: Double) -> [Vec2] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack: [(Int, Int)] = [(0, points.count - 1)]

        while let (low, high) = stack.popLast() {
            guard high > low + 1 else { continue }
            let a = points[low]
            let b = points[high]
            var maximum = -1.0
            var farthest = -1
            for index in (low + 1)..<high {
                let distance = perpendicularDistance(points[index], a, b)
                if distance > maximum {
                    maximum = distance
                    farthest = index
                }
            }
            if maximum > epsilon, farthest > low, farthest < high {
                keep[farthest] = true
                stack.append((low, farthest))
                stack.append((farthest, high))
            }
        }

        var result: [Vec2] = []
        result.reserveCapacity(points.count)
        for index in 0..<points.count where keep[index] {
            result.append(points[index])
        }
        return result
    }

    private static func perpendicularDistance(_ point: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let denominator = dx * dx + dy * dy
        if denominator <= 1e-12 {
            return point.distance(to: a)
        }
        var t = ((point.x - a.x) * dx + (point.y - a.y) * dy) / denominator
        t = min(1, max(0, t))
        let projected = Vec2(x: a.x + t * dx, y: a.y + t * dy)
        return point.distance(to: projected)
    }

    /// Converts simplified points into cubic Catmull-Rom segments. Every
    /// segment ends at the next point, including the closing segment for
    /// closed shapes.
    public static func catmullRomSegments(_ points: [Vec2], closed: Bool, tension: Double = 1.0) -> [PathSegment] {
        let count = points.count
        guard count >= 2 else { return [] }
        let segmentCount = closed ? count : count - 1
        var segments: [PathSegment] = []
        segments.reserveCapacity(segmentCount)
        let scale = tension / 6.0

        func point(_ index: Int) -> Vec2 {
            if closed {
                return points[((index % count) + count) % count]
            }
            return points[min(max(index, 0), count - 1)]
        }

        for index in 0..<segmentCount {
            let p0 = point(index - 1)
            let p1 = point(index)
            let p2 = point(index + 1)
            let p3 = point(index + 2)
            let c1 = Vec2(x: p1.x + (p2.x - p0.x) * scale, y: p1.y + (p2.y - p0.y) * scale)
            let c2 = Vec2(x: p2.x - (p3.x - p1.x) * scale, y: p2.y - (p3.y - p1.y) * scale)
            segments.append(.cubic(to: p2, c1: c1, c2: c2))
        }
        return segments
    }

    /// Fits a smooth, compact curve through a raw skeleton chain.
    public static func curveEdge(
        rawPoints: [Vec2],
        closed: Bool,
        smoothingIterations: Int,
        epsilon: Double,
        tension: Double = 1.0
    ) -> LineEdge? {
        guard rawPoints.count >= 2 else { return nil }
        let smoothed = smoothPolyline(rawPoints, iterations: smoothingIterations, closed: closed)

        if closed {
            guard smoothed.count >= 3 else { return nil }
            var loop = smoothed
            loop.append(smoothed[0])
            var simplified = simplify(loop, epsilon: epsilon)
            if simplified.count > 1, simplified.last == simplified.first {
                simplified.removeLast()
            }
            if simplified.count < 2 {
                // Degenerate after simplification: keep four points around the
                // loop so a small round mark still survives as a closed curve.
                let step = max(1, smoothed.count / 4)
                simplified = Swift.stride(from: 0, to: smoothed.count, by: step).map { smoothed[$0] }
                if simplified.count < 2 { return nil }
            }
            let segments = catmullRomSegments(simplified, closed: true, tension: tension)
            return LineEdge(start: simplified[0], segments: segments)
        }

        var simplified = simplify(smoothed, epsilon: epsilon)
        if simplified.count < 2 {
            simplified = [smoothed[0], smoothed[smoothed.count - 1]]
        }
        if simplified.count == 2 {
            return LineEdge(start: simplified[0], segments: [.line(to: simplified[1])])
        }
        let segments = catmullRomSegments(simplified, closed: false, tension: tension)
        return LineEdge(start: simplified[0], segments: segments)
    }
}
