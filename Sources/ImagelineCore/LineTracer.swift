import Foundation

/// Turns a one-pixel skeleton into one unbroken, smoothed vector stroke.
///
/// The tracer builds a pixel graph, extracts branches, removes short spurs and
/// tiny islands, connects every remaining component with a minimum spanning
/// tree of nearest-point bridges, and finally computes an Euler trail over the
/// resulting connected multigraph. The trail is the single SVG path.
enum LineTracer {

    struct TraceResult {
        let path: LinePath
        let baseEdgeCount: Int
        let trailEdgeCount: Int
        let bridgeCount: Int
        let duplicateEdgeCount: Int
        let uniqueLength: Double
        let closedTrail: Bool
    }

    private struct RawChain {
        var u: Int
        var v: Int
        var pixels: [Int]
        var closed: Bool

        var graphLength: Double {
            Double(max(0, pixels.count - 1))
        }
    }

    private struct PixelLocation {
        let chain: Int
        let index: Int
    }

    private struct GraphEdge {
        var a: Int
        var b: Int
        var geometry: LineEdge
        var isBridge: Bool
        var isDuplicate: Bool = false
    }

    private struct TrailStep {
        let edge: Int
        let forward: Bool
    }

    private static func debugLog(_ message: @autoclosure () -> String) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["IMAGELINE_DEBUG"] != nil {
            FileHandle.standardError.write(Data(("[trace] " + message() + "\n").utf8))
        }
        #endif
    }

    // MARK: Entry point

    static func trace(
        skeleton: ImageProcessor.Skeleton,
        detail: Double,
        smoothness: Double,
        cleanup: Double,
        workingLongSide: Double,
        protectedMask: [Bool]? = nil,
        interiorComponentLimit: Int? = nil,
        minimumInteriorLength: Double? = nil
    ) -> TraceResult? {
        let unit = max(0.25, workingLongSide / 640.0)

        guard let pixelGraph = buildPixelGraph(skeleton) else { return nil }
        let n = pixelGraph.xs.count
        let minLoop = max(5, Int(((10.0 + 14.0 * cleanup) * unit).rounded()))
        var protectedPixels: [Bool]?
        if let protectedMask {
            let gridWidth = skeleton.width
            var flags = [Bool](repeating: false, count: n)
            for pixel in 0..<n {
                let gridIndex = pixelGraph.ys[pixel] * gridWidth + pixelGraph.xs[pixel]
                if gridIndex >= 0, gridIndex < protectedMask.count, protectedMask[gridIndex] {
                    flags[pixel] = true
                }
            }
            protectedPixels = flags
        }
        let rawChains = traceRawChains(
            xs: pixelGraph.xs,
            ys: pixelGraph.ys,
            adj: pixelGraph.adj,
            minLoop: minLoop,
            protectedPixels: protectedPixels
        )
        debugLog("pixels=\(n) rawChains=\(rawChains.count)")
        guard !rawChains.isEmpty else { return nil }

        let pruneLength = (12.0 + 26.0 * cleanup) * unit
        let minComponent = (14.0 + 50.0 * cleanup) * unit
        let chains = pruneChains(
            rawChains,
            pixelCount: n,
            pruneLength: pruneLength,
            minComponent: minComponent,
            protectedPixels: protectedPixels
        )
        debugLog("pruned=\(chains.count) pruneLength=\(pruneLength) minComponent=\(minComponent)")
        guard !chains.isEmpty else { return nil }

        // Connected components of the raw pixel graph. Pixels with a single
        // skeleton neighbour are free line ends; bridges prefer joining ends,
        // where a connector reads as a continuation of the stroke.
        let leafPixels = (0..<n).filter { pixelGraph.adj[$0].count == 1 }
        var componentsInfo = buildComponents(chains: chains, pixelCount: n, endpoints: leafPixels)
        guard !componentsInfo.components.isEmpty else { return nil }

        // Essential-contour selection: components touching the protected mask
        // (the clean subject silhouette) are always kept. From the remaining
        // interior components only the largest, widest-spanning "defining"
        // strokes are kept, capped by `interiorComponentLimit`.
        var tracingChains = chains
        if let protectedMask, let interiorLimit = interiorComponentLimit {
            let gridWidth = skeleton.width
            let minimumLength = minimumInteriorLength ?? (30.0 * unit)
            var keepComponent = [Bool](repeating: false, count: componentsInfo.components.count)
            var protectedFound = 0
            var candidates: [(index: Int, score: Double)] = []

            for (componentIndex, component) in componentsInfo.components.enumerated() {
                var isProtected = false
                for pixel in component {
                    let gridIndex = pixelGraph.ys[pixel] * gridWidth + pixelGraph.xs[pixel]
                    if gridIndex >= 0, gridIndex < protectedMask.count, protectedMask[gridIndex] {
                        isProtected = true
                        break
                    }
                }
                if isProtected {
                    keepComponent[componentIndex] = true
                    protectedFound += 1
                    continue
                }

                let length = componentsInfo.componentLengths[componentIndex]
                guard length >= minimumLength else { continue }

                var minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
                for pixel in component {
                    let x = pixelGraph.xs[pixel], y = pixelGraph.ys[pixel]
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
                let span = hypot(Double(maxX - minX + 1), Double(maxY - minY + 1)) / max(workingLongSide, 1)
                let score = length * (0.55 + 0.9 * span)
                candidates.append((componentIndex, score))
            }

            candidates.sort { $0.score > $1.score }
            if interiorLimit > 0 {
                for candidate in candidates.prefix(interiorLimit) {
                    keepComponent[candidate.index] = true
                }
            }

            if protectedFound > 0 {
                var keepPixel = [Bool](repeating: false, count: n)
                for componentIndex in 0..<componentsInfo.components.count where keepComponent[componentIndex] {
                    for pixel in componentsInfo.components[componentIndex] {
                        keepPixel[pixel] = true
                    }
                }
                let filtered = chains.filter { chain in
                    guard let first = chain.pixels.first else { return false }
                    return keepPixel[first]
                }
                if !filtered.isEmpty {
                    tracingChains = filtered
                }
            }

            if tracingChains.count != chains.count {
                componentsInfo = buildComponents(chains: tracingChains, pixelCount: n, endpoints: leafPixels)
                guard !componentsInfo.components.isEmpty else { return nil }
            }
        }

        // Prim's algorithm over the complete graph of components, where the
        // weight between two components is the distance between their closest
        // skeleton pixels. The result is a set of short, minimal bridges.
        let bridges = buildBridges(
            components: componentsInfo.components,
            componentLengths: componentsInfo.componentLengths,
            componentEndpoints: componentsInfo.componentEndpoints,
            xs: pixelGraph.xs,
            ys: pixelGraph.ys,
            unit: unit
        )

        let smoothing = min(1, max(0, smoothness))
        let smoothingIterations = 2 + Int((smoothing * 3.0).rounded())
        let epsilon = (0.85 + 0.85 * smoothing) * unit
        debugLog("components=\(componentsInfo.components.count) bridges=\(bridges.count)")
        let attachmentResult = splitChains(
            chains: tracingChains,
            pixelCount: n,
            xs: pixelGraph.xs,
            ys: pixelGraph.ys,
            bridges: bridges,
            smoothingIterations: smoothingIterations,
            epsilon: epsilon,
            unit: unit
        )
        guard let attachmentResult, !attachmentResult.edges.isEmpty else { debugLog("split produced no edges"); return nil }
        debugLog("split edges=\(attachmentResult.edges.count) nodes=\(attachmentResult.nodeCount)")

        guard let euler = eulerTrail(
            inputEdges: attachmentResult.edges,
            nodeCount: attachmentResult.nodeCount
        ) else { debugLog("euler failed"); return nil }
        debugLog("euler trail=\(euler.trail.count) edges=\(euler.edges.count)")

        let path = assemblePath(edges: euler.edges, trail: euler.trail)
        guard !path.path.isEmpty else { return nil }

        var uniqueLength = 0.0
        var duplicates = 0
        for edge in euler.edges {
            if edge.isDuplicate {
                duplicates += 1
            } else {
                uniqueLength += edge.geometry.length
            }
        }

        return TraceResult(
            path: path.path,
            baseEdgeCount: attachmentResult.edges.count,
            trailEdgeCount: euler.trail.count,
            bridgeCount: attachmentResult.bridgeCount,
            duplicateEdgeCount: duplicates,
            uniqueLength: uniqueLength,
            closedTrail: path.closed
        )
    }

    // MARK: Pixel graph

    private struct PixelGraph {
        let xs: [Int]
        let ys: [Int]
        let adj: [[Int]]
    }

    private static func buildPixelGraph(_ skeleton: ImageProcessor.Skeleton) -> PixelGraph? {
        let width = skeleton.width
        let height = skeleton.height
        var pixelID = [Int32](repeating: -1, count: width * height)
        var xs: [Int] = []
        var ys: [Int] = []
        xs.reserveCapacity(16_000)
        ys.reserveCapacity(16_000)

        var id: Int32 = 0
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where skeleton.mask[row + x] != 0 {
                pixelID[row + x] = id
                id += 1
                xs.append(x)
                ys.append(y)
            }
        }
        let count = xs.count
        guard count > 0 else { return nil }

        var adj = [[Int]](repeating: [], count: count)
        let mask = skeleton.mask

        func connect(_ a: Int, _ b: Int) {
            adj[a].append(b)
            adj[b].append(a)
        }

        for pixel in 0..<count {
            let x = xs[pixel]
            let y = ys[pixel]
            let index = y * width + x

            // Orthogonal neighbours: east and south (the rest are added when
            // those pixels are visited).
            if x + 1 < width {
                let right = Int(pixelID[index + 1])
                if right >= 0 { connect(pixel, right) }
            }
            if y + 1 < height {
                let down = Int(pixelID[index + width])
                if down >= 0 { connect(pixel, down) }
            }

            // Diagonal neighbours are only connected when neither of the two
            // orthogonal "corner" pixels exists. This avoids fake triangles in
            // 8-connected skeletons and keeps junction degrees meaningful.
            if y + 1 < height {
                if x + 1 < width {
                    let diagonal = Int(pixelID[index + width + 1])
                    if diagonal >= 0, mask[index + 1] == 0, mask[index + width] == 0 {
                        connect(pixel, diagonal)
                    }
                }
                if x - 1 >= 0 {
                    let diagonal = Int(pixelID[index + width - 1])
                    if diagonal >= 0, mask[index + width] == 0, mask[index - 1] == 0 {
                        connect(pixel, diagonal)
                    }
                }
            }
        }

        return PixelGraph(xs: xs, ys: ys, adj: adj)
    }

    // MARK: Chain extraction

    private static func traceRawChains(
        xs: [Int],
        ys: [Int],
        adj: [[Int]],
        minLoop: Int,
        protectedPixels: [Bool]?
    ) -> [RawChain] {
        let n = adj.count
        let isKey = adj.map { $0.count != 2 }
        var used = Set<Int64>()
        used.reserveCapacity(n * 2)

        @inline(__always)
        func edgeKey(_ a: Int, _ b: Int) -> Int64 {
            let low = Int64(min(a, b))
            let high = Int64(max(a, b))
            return low * Int64(n) + high
        }

        var chains: [RawChain] = []
        chains.reserveCapacity(max(16, n / 16))

        // Chains starting and ending at endpoints or junctions.
        for start in 0..<n where isKey[start] {
            for neighbour in adj[start] {
                let firstKey = edgeKey(start, neighbour)
                if used.contains(firstKey) { continue }
                used.insert(firstKey)
                var pixels = [start, neighbour]
                var previous = start
                var current = neighbour

                while !isKey[current] {
                    guard let next = adj[current].first(where: { $0 != previous }) else { break }
                    let key = edgeKey(current, next)
                    if used.contains(key) { break }
                    used.insert(key)
                    pixels.append(next)
                    previous = current
                    current = next
                }
                chains.append(RawChain(u: start, v: current, pixels: pixels, closed: false))
            }
        }

        // Pure loops: every pixel has degree two and no junction anchors them.
        for start in 0..<n where !isKey[start] {
            for neighbour in adj[start] {
                let firstKey = edgeKey(start, neighbour)
                if used.contains(firstKey) { continue }
                used.insert(firstKey)
                var pixels = [start, neighbour]
                var previous = start
                var current = neighbour

                while true {
                    guard let next = adj[current].first(where: { $0 != previous }) else { break }
                    let key = edgeKey(current, next)
                    if used.contains(key) { break }
                    used.insert(key)
                    pixels.append(next)
                    previous = current
                    current = next
                }

                let hasProtected = protectedPixels.map { flags in pixels.contains { flags[$0] } } ?? false
                if pixels.count >= minLoop || hasProtected {
                    chains.append(RawChain(u: start, v: start, pixels: pixels, closed: true))
                }
            }
        }

        return chains
    }

    // MARK: Pruning

    private static func pruneChains(
        _ input: [RawChain],
        pixelCount: Int,
        pruneLength: Double,
        minComponent: Double,
        protectedPixels: [Bool]?
    ) -> [RawChain] {
        let chains = input
        func isProtected(_ chain: RawChain) -> Bool {
            guard let protectedPixels else { return false }
            return chain.pixels.contains { protectedPixels[$0] }
        }
        var alive = [Bool](repeating: true, count: chains.count)
        var nodeEdges = [[Int]](repeating: [], count: pixelCount)

        func rebuildAdjacency() {
            for index in 0..<pixelCount {
                nodeEdges[index].removeAll(keepingCapacity: true)
            }
            for index in 0..<chains.count where alive[index] {
                let chain = chains[index]
                nodeEdges[chain.u].append(index)
                if chain.v != chain.u {
                    nodeEdges[chain.v].append(index)
                }
            }
        }

        // Iteratively remove short spurs that hang off a junction or endpoint.
        var changed = true
        var guardCounter = 0
        while changed, guardCounter < 200 {
            changed = false
            guardCounter += 1
            rebuildAdjacency()
            for index in 0..<chains.count where alive[index] {
                let chain = chains[index]
                if isProtected(chain) { continue }
                if chain.closed {
                    // Tiny self-loops hanging off a junction read as bubbles
                    // or ticks rather than useful detail.
                    if nodeEdges[chain.u].count > 1, chain.graphLength < pruneLength * 1.1 {
                        alive[index] = false
                        changed = true
                    }
                    continue
                }
                let degreeU = nodeEdges[chain.u].count
                let degreeV = nodeEdges[chain.v].count
                if (degreeU == 1 || degreeV == 1), chain.graphLength < pruneLength {
                    alive[index] = false
                    changed = true
                }
            }
        }
        rebuildAdjacency()

        // Drop complete connected components that are too small to matter.
        var visited = [Bool](repeating: false, count: pixelCount)
        var included = [Bool](repeating: false, count: chains.count)
        var keep = [Bool](repeating: false, count: chains.count)

        for seedIndex in 0..<chains.count where alive[seedIndex] {
            let seed = chains[seedIndex].u
            if visited[seed] { continue }

            var stack = [seed]
            visited[seed] = true
            var componentEdges: [Int] = []
            var totalLength = 0.0
            var componentHasProtected = false

            while let node = stack.popLast() {
                for edgeIndex in nodeEdges[node] where alive[edgeIndex] {
                    if !included[edgeIndex] {
                        included[edgeIndex] = true
                        componentEdges.append(edgeIndex)
                        let chain = chains[edgeIndex]
                        totalLength += chain.closed ? Double(chain.pixels.count) : chain.graphLength
                        if isProtected(chain) { componentHasProtected = true }
                    }
                    let chain = chains[edgeIndex]
                    let other = chain.u == node ? chain.v : chain.u
                    if !visited[other] {
                        visited[other] = true
                        stack.append(other)
                    }
                }
            }

            if totalLength >= minComponent || componentHasProtected {
                for edgeIndex in componentEdges {
                    keep[edgeIndex] = true
                    included[edgeIndex] = false
                }
            } else {
                for edgeIndex in componentEdges {
                    included[edgeIndex] = false
                }
            }
        }

        var result: [RawChain] = []
        result.reserveCapacity(chains.count)
        for index in 0..<chains.count where alive[index] && keep[index] {
            result.append(chains[index])
        }
        return result
    }

    // MARK: Components and bridges

    private struct ComponentsInfo {
        let components: [[Int]]
        let componentLengths: [Double]
        let componentEndpoints: [[Int]]
    }

    private static func buildComponents(chains: [RawChain], pixelCount: Int, endpoints: [Int]) -> ComponentsInfo {
        var parent = [Int](repeating: 0, count: pixelCount)
        for index in 0..<pixelCount { parent[index] = index }
        var rank = [UInt8](repeating: 0, count: pixelCount)

        func find(_ value: Int) -> Int {
            var root = value
            while parent[root] != root {
                root = parent[root]
            }
            var current = value
            while parent[current] != root {
                let next = parent[current]
                parent[current] = root
                current = next
            }
            return root
        }

        func union(_ a: Int, _ b: Int) {
            let rootA = find(a)
            let rootB = find(b)
            if rootA == rootB { return }
            if rank[rootA] < rank[rootB] {
                parent[rootA] = rootB
            } else if rank[rootA] > rank[rootB] {
                parent[rootB] = rootA
            } else {
                parent[rootB] = rootA
                rank[rootA] += 1
            }
        }

        var usedPixels = [Bool](repeating: false, count: pixelCount)
        for chain in chains {
            for pixel in chain.pixels {
                usedPixels[pixel] = true
            }
            if chain.pixels.count >= 2 {
                for index in 0..<(chain.pixels.count - 1) {
                    union(chain.pixels[index], chain.pixels[index + 1])
                }
            }
        }

        var rootToComponent: [Int: Int] = [:]
        var components: [[Int]] = []
        var pixelComponent = [Int](repeating: -1, count: pixelCount)
        for pixel in 0..<pixelCount where usedPixels[pixel] {
            let root = find(pixel)
            let component: Int
            if let existing = rootToComponent[root] {
                component = existing
            } else {
                component = components.count
                rootToComponent[root] = component
                components.append([])
            }
            pixelComponent[pixel] = component
            components[component].append(pixel)
        }

        var lengths = [Double](repeating: 0, count: components.count)
        for chain in chains {
            guard let first = chain.pixels.first else { continue }
            let component = pixelComponent[first]
            if component >= 0 {
                lengths[component] += chain.closed ? Double(chain.pixels.count) : chain.graphLength
            }
        }
        var endpointLists = [[Int]](repeating: [], count: components.count)
        for pixel in endpoints {
            let component = pixelComponent[pixel]
            if component >= 0 {
                endpointLists[component].append(pixel)
            }
        }
        return ComponentsInfo(components: components, componentLengths: lengths, componentEndpoints: endpointLists)
    }

    private struct Bridge {
        let pixelA: Int
        let pixelB: Int
    }

    /// Minimum spanning tree over components. Distances are computed exactly
    /// between skeleton pixels; for a 640 px working image this is a few
    /// million cheap operations.
    private static func buildBridges(
        components: [[Int]],
        componentLengths: [Double],
        componentEndpoints: [[Int]],
        xs: [Int],
        ys: [Int],
        unit: Double
    ) -> [Bridge] {
        let count = components.count
        guard count > 1 else { return [] }

        var distance = [Double](repeating: .infinity, count: count * count)
        var localA = [Int](repeating: 0, count: count * count)
        var localB = [Int](repeating: 0, count: count * count)

        @inline(__always)
        func squaredDistance(_ pixelA: Int, _ pixelB: Int) -> Double {
            let dx = Double(xs[pixelA]) - Double(xs[pixelB])
            let dy = Double(ys[pixelA]) - Double(ys[pixelB])
            return dx * dx + dy * dy
        }

        for i in 0..<count {
            for j in (i + 1)..<count {
                let componentA = components[i]
                let componentB = components[j]
                var best = Double.greatestFiniteMagnitude
                var bestA = componentA[0]
                var bestB = componentB[0]

                for pixelA in componentA {
                    let ax = Double(xs[pixelA])
                    let ay = Double(ys[pixelA])
                    for pixelB in componentB {
                        let dx = ax - Double(xs[pixelB])
                        let dy = ay - Double(ys[pixelB])
                        let squared = dx * dx + dy * dy
                        if squared < best {
                            best = squared
                            bestA = pixelA
                            bestB = pixelB
                        }
                    }
                }
                let nearest = sqrt(best)
                var chosenA = bestA
                var chosenB = bestB
                let chosenDistance: Double

                // Prefer joining two free line ends when that does not add
                // much distance: a curved continuation looks natural, while a
                // chord between two interior points reads as a stray branch.
                let endsA = componentEndpoints[i]
                let endsB = componentEndpoints[j]
                if !endsA.isEmpty, !endsB.isEmpty {
                    var bestEnd = Double.greatestFiniteMagnitude
                    var endA = endsA[0]
                    var endB = endsB[0]
                    for pixelA in endsA {
                        for pixelB in endsB {
                            let squared = squaredDistance(pixelA, pixelB)
                            if squared < bestEnd {
                                bestEnd = squared
                                endA = pixelA
                                endB = pixelB
                            }
                        }
                    }
                    let endDistance = sqrt(bestEnd)
                    if endDistance <= nearest + 7.0 * unit {
                        chosenA = endA
                        chosenB = endB
                        chosenDistance = endDistance
                    } else {
                        chosenDistance = nearest
                    }
                } else {
                    chosenDistance = nearest
                }

                distance[i * count + j] = chosenDistance
                distance[j * count + i] = chosenDistance
                localA[i * count + j] = chosenA
                localB[i * count + j] = chosenB
                localA[j * count + i] = chosenB
                localB[j * count + i] = chosenA
            }
        }

        var start = 0
        for index in 1..<count where componentLengths[index] > componentLengths[start] {
            start = index
        }

        var inTree = [Bool](repeating: false, count: count)
        inTree[start] = true
        var bridges: [Bridge] = []
        bridges.reserveCapacity(count - 1)

        for _ in 0..<(count - 1) {
            var bestDistance = Double.infinity
            var newComponent = -1
            var treeComponent = -1
            for i in 0..<count where !inTree[i] {
                for j in 0..<count where inTree[j] {
                    let value = distance[i * count + j]
                    if value < bestDistance {
                        bestDistance = value
                        newComponent = i
                        treeComponent = j
                    }
                }
            }
            guard newComponent >= 0, treeComponent >= 0 else { break }
            inTree[newComponent] = true

            let pixelInNew = localA[newComponent * count + treeComponent]
            let pixelInTree = localB[newComponent * count + treeComponent]
            bridges.append(Bridge(pixelA: pixelInTree, pixelB: pixelInNew))
        }

        return bridges
    }

    // MARK: Splitting at bridge attachments

    private struct AttachmentResult {
        let edges: [GraphEdge]
        let nodeCount: Int
        let bridgeCount: Int
    }

    private static func splitChains(
        chains: [RawChain],
        pixelCount: Int,
        xs: [Int],
        ys: [Int],
        bridges: [Bridge],
        smoothingIterations: Int,
        epsilon: Double,
        unit: Double
    ) -> AttachmentResult? {
        var pixelLocation = [PixelLocation?](repeating: nil, count: pixelCount)
        for chainIndex in 0..<chains.count {
            let chain = chains[chainIndex]
            for rawIndex in 0..<chain.pixels.count {
                let pixel = chain.pixels[rawIndex]
                if pixelLocation[pixel] == nil {
                    pixelLocation[pixel] = PixelLocation(chain: chainIndex, index: rawIndex)
                }
            }
        }

        var nextNode = pixelCount
        // chain index -> (raw pixel index -> graph node)
        var attachments: [Int: [Int: Int]] = [:]

        func attachmentNode(chainIndex: Int, rawIndex: Int) -> Int {
            let chain = chains[chainIndex]
            let length = chain.pixels.count

            if !chain.closed, rawIndex == 0 || rawIndex == length - 1 {
                return chain.pixels[rawIndex]
            }
            if chain.closed, rawIndex == 0 {
                // A bridge attached to the first pixel of a loop must split the
                // loop at that pixel. Without the attachment record the loop
                // would keep its smoothed start and lose exact contact.
                if attachments[chainIndex] == nil { attachments[chainIndex] = [:] }
                if attachments[chainIndex]![0] == nil {
                    attachments[chainIndex]![0] = chain.pixels[0]
                }
                return chain.pixels[0]
            }
            if attachments[chainIndex] == nil { attachments[chainIndex] = [:] }
            if let existing = attachments[chainIndex]![rawIndex] {
                return existing
            }
            let node = nextNode
            nextNode += 1
            attachments[chainIndex]![rawIndex] = node
            return node
        }

        struct BridgeTangent {
            let vector: Vec2
            let isOutwardEndpoint: Bool
        }

        struct ResolvedBridge {
            let nodeA: Int
            let nodeB: Int
            let pointA: Vec2
            let pointB: Vec2
            let tangentA: BridgeTangent?
            let tangentB: BridgeTangent?
        }

        func contourTangent(chainIndex: Int, rawIndex: Int) -> BridgeTangent? {
            let chain = chains[chainIndex]
            let pixels = chain.pixels
            let length = pixels.count
            guard length >= 2 else { return nil }

            func coordinate(_ index: Int) -> Vec2 {
                point(pixels[index])
            }

            let vector: Vec2
            let isOutward: Bool
            if chain.closed {
                let next = coordinate((rawIndex + 1) % length)
                let previous = coordinate((rawIndex - 1 + length) % length)
                vector = next - previous
                isOutward = false
            } else if rawIndex == 0 {
                // At a free start, "outward" continues away from the stroke.
                vector = coordinate(0) - coordinate(1)
                isOutward = true
            } else if rawIndex == length - 1 {
                vector = coordinate(length - 1) - coordinate(length - 2)
                isOutward = true
            } else {
                vector = coordinate(rawIndex + 1) - coordinate(rawIndex - 1)
                isOutward = false
            }

            let magnitude = hypot(vector.x, vector.y)
            guard magnitude > 1e-6 else { return nil }
            return BridgeTangent(vector: Vec2(x: vector.x / magnitude, y: vector.y / magnitude), isOutwardEndpoint: isOutward)
        }

        @inline(__always)
        func point(_ pixel: Int) -> Vec2 {
            Vec2(x: Double(xs[pixel]), y: Double(ys[pixel]))
        }

        var resolvedBridges: [ResolvedBridge] = []
        resolvedBridges.reserveCapacity(bridges.count)
        for bridge in bridges {
            guard let locationA = pixelLocation[bridge.pixelA],
                  let locationB = pixelLocation[bridge.pixelB] else { continue }
            let nodeA = attachmentNode(chainIndex: locationA.chain, rawIndex: locationA.index)
            let nodeB = attachmentNode(chainIndex: locationB.chain, rawIndex: locationB.index)
            if nodeA == nodeB { continue }
            resolvedBridges.append(
                ResolvedBridge(
                    nodeA: nodeA,
                    nodeB: nodeB,
                    pointA: point(bridge.pixelA),
                    pointB: point(bridge.pixelB),
                    tangentA: contourTangent(chainIndex: locationA.chain, rawIndex: locationA.index),
                    tangentB: contourTangent(chainIndex: locationB.chain, rawIndex: locationB.index)
                )
            )
        }

        var edges: [GraphEdge] = []
        edges.reserveCapacity(chains.count + resolvedBridges.count + attachments.count)

        func appendCurvedEdge(a: Int, b: Int, rawPoints: [Vec2], closed: Bool) {
            guard let geometry = CurveFitting.curveEdge(
                rawPoints: rawPoints,
                closed: closed,
                smoothingIterations: smoothingIterations,
                epsilon: epsilon
            ) else { return }
            if closed, geometry.length < max(2.0, 3.0 * unit) { return }
            edges.append(GraphEdge(a: a, b: b, geometry: geometry, isBridge: false))
        }

        for chainIndex in 0..<chains.count {
            let chain = chains[chainIndex]
            let rawCoordinates = chain.pixels.map(point)
            let rawCount = rawCoordinates.count
            let attachedIndices = attachments[chainIndex]?.keys.sorted() ?? []

            if attachedIndices.isEmpty {
                if rawCount < 2 { continue }
                if chain.closed {
                    // A self-loop: both graph endpoints are the same pixel.
                    appendCurvedEdge(a: chain.u, b: chain.u, rawPoints: rawCoordinates, closed: true)
                } else {
                    appendCurvedEdge(a: chain.pixels[0], b: chain.pixels[rawCount - 1], rawPoints: rawCoordinates, closed: false)
                }
                continue
            }

            if chain.closed {
                let total = rawCount
                for position in 0..<attachedIndices.count {
                    let start = attachedIndices[position]
                    var end = attachedIndices[(position + 1) % attachedIndices.count]
                    if end <= start { end += total }
                    let span = end - start
                    guard span >= 1 else { continue }
                    var subPoints: [Vec2] = []
                    subPoints.reserveCapacity(span + 1)
                    for offset in 0...span {
                        subPoints.append(rawCoordinates[(start + offset) % total])
                    }
                    let nodeA = attachments[chainIndex]![start]!
                    let nodeB = attachments[chainIndex]![end % total]!
                    appendCurvedEdge(a: nodeA, b: nodeB, rawPoints: subPoints, closed: false)
                }
            } else {
                var cuts = attachedIndices
                cuts.append(0)
                cuts.append(rawCount - 1)
                cuts.sort()
                var uniqueCuts: [Int] = []
                uniqueCuts.reserveCapacity(cuts.count)
                for value in cuts where uniqueCuts.last != value {
                    uniqueCuts.append(value)
                }

                for position in 0..<(uniqueCuts.count - 1) {
                    let start = uniqueCuts[position]
                    let end = uniqueCuts[position + 1]
                    guard end > start else { continue }
                    let subPoints = Array(rawCoordinates[start...end])
                    let nodeA: Int
                    if let attached = attachments[chainIndex]?[start] {
                        nodeA = attached
                    } else {
                        nodeA = chain.pixels[start]
                    }
                    let nodeB: Int
                    if let attached = attachments[chainIndex]?[end] {
                        nodeB = attached
                    } else {
                        nodeB = chain.pixels[end]
                    }
                    appendCurvedEdge(a: nodeA, b: nodeB, rawPoints: subPoints, closed: false)
                }
            }
        }

        for bridge in resolvedBridges {
            let chord = bridge.pointA.distance(to: bridge.pointB)
            guard chord > 1e-6 else { continue }

            let segment: PathSegment
            if chord <= 1.6 * unit {
                // Tiny gaps: a straight join is indistinguishable from contact.
                segment = .line(to: bridge.pointB)
            } else {
                let direction = bridge.pointB - bridge.pointA
                let unitChord = direction / chord

                var leaveDirection = Vec2(x: 0, y: 0)
                if let tangentA = bridge.tangentA {
                    if tangentA.isOutwardEndpoint {
                        leaveDirection = tangentA.vector
                    } else {
                        let dot = tangentA.vector.x * unitChord.x + tangentA.vector.y * unitChord.y
                        leaveDirection = dot >= 0 ? tangentA.vector : tangentA.vector * -1
                    }
                }

                var arriveDirection = unitChord
                if let tangentB = bridge.tangentB {
                    if tangentB.isOutwardEndpoint {
                        // Arriving at a free end means travelling into the
                        // stroke, opposite to its outward tangent.
                        arriveDirection = tangentB.vector * -1
                    } else {
                        let dot = tangentB.vector.x * unitChord.x + tangentB.vector.y * unitChord.y
                        arriveDirection = dot >= 0 ? tangentB.vector : tangentB.vector * -1
                    }
                }

                let handle = chord * 0.36
                let control1 = bridge.pointA + leaveDirection * handle
                let control2 = bridge.pointB - arriveDirection * handle
                if leaveDirection.x == 0 && leaveDirection.y == 0 {
                    segment = .line(to: bridge.pointB)
                } else {
                    segment = .cubic(to: bridge.pointB, c1: control1, c2: control2)
                }
            }

            let geometry = LineEdge(start: bridge.pointA, segments: [segment])
            if geometry.length <= 1e-9 { continue }
            edges.append(GraphEdge(a: bridge.nodeA, b: bridge.nodeB, geometry: geometry, isBridge: true))
        }

        return AttachmentResult(
            edges: edges,
            nodeCount: nextNode,
            bridgeCount: resolvedBridges.count
        )
    }

    // MARK: Euler trail

    private struct MinHeap {
        private var distances: [Double] = []
        private var nodes: [Int] = []

        var isEmpty: Bool { distances.isEmpty }

        mutating func push(distance: Double, node: Int) {
            distances.append(distance)
            nodes.append(node)
            var child = distances.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                if distances[child] >= distances[parent] { break }
                distances.swapAt(child, parent)
                nodes.swapAt(child, parent)
                child = parent
            }
        }

        mutating func pop() -> (distance: Double, node: Int)? {
            guard !distances.isEmpty else { return nil }
            let result = (distances[0], nodes[0])
            let lastDistance = distances.removeLast()
            let lastNode = nodes.removeLast()
            if !distances.isEmpty {
                distances[0] = lastDistance
                nodes[0] = lastNode
                var parent = 0
                let count = distances.count
                while true {
                    let left = parent * 2 + 1
                    let right = left + 1
                    var smallest = parent
                    if left < count, distances[left] < distances[smallest] { smallest = left }
                    if right < count, distances[right] < distances[smallest] { smallest = right }
                    if smallest == parent { break }
                    distances.swapAt(parent, smallest)
                    nodes.swapAt(parent, smallest)
                    parent = smallest
                }
            }
            return result
        }
    }

    private struct EulerResult {
        let edges: [GraphEdge]
        let trail: [TrailStep]
    }

    private static func eulerTrail(inputEdges: [GraphEdge], nodeCount: Int) -> EulerResult? {
        guard nodeCount > 0, !inputEdges.isEmpty else { return nil }
        var edges = inputEdges
        var adj = [[Int]](repeating: [], count: nodeCount)
        var degree = [Int](repeating: 0, count: nodeCount)

        func register(_ edgeID: Int) {
            let edge = edges[edgeID]
            adj[edge.a].append(edgeID)
            if edge.b != edge.a {
                adj[edge.b].append(edgeID)
            }
            degree[edge.a] += 1
            degree[edge.b] += 1
        }

        for edgeID in 0..<edges.count {
            register(edgeID)
        }

        // Pair odd-degree nodes by duplicating shortest paths. Duplicated
        // geometry overlaps existing strokes, so this never adds a visible
        // line — it only lets one continuous stroke traverse every branch.
        var unpaired = [Bool](repeating: false, count: nodeCount)
        var unpairedCount = 0
        for node in 0..<nodeCount where degree[node] % 2 == 1 {
            unpaired[node] = true
            unpairedCount += 1
        }

        var iterationGuard = 0
        while unpairedCount > 2, iterationGuard < 10_000 {
            iterationGuard += 1
            guard let source = (0..<nodeCount).first(where: { unpaired[$0] }) else { break }

            var distance = [Double](repeating: .infinity, count: nodeCount)
            var previousNode = [Int](repeating: -1, count: nodeCount)
            var previousEdge = [Int](repeating: -1, count: nodeCount)
            var heap = MinHeap()
            distance[source] = 0
            heap.push(distance: 0, node: source)
            var target = -1

            while let top = heap.pop() {
                let node = top.node
                if top.distance > distance[node] + 1e-9 { continue }
                if node != source, unpaired[node] {
                    target = node
                    break
                }
                for edgeID in adj[node] {
                    let edge = edges[edgeID]
                    let other = edge.a == node ? edge.b : edge.a
                    let candidate = top.distance + max(edge.geometry.length, 1e-4)
                    if candidate < distance[other] {
                        distance[other] = candidate
                        previousNode[other] = node
                        previousEdge[other] = edgeID
                        heap.push(distance: candidate, node: other)
                    }
                }
            }

            guard target >= 0 else { break }

            var cursor = target
            var safety = 0
            while cursor != source, safety <= nodeCount {
                safety += 1
                let edgeID = previousEdge[cursor]
                let previous = previousNode[cursor]
                if edgeID < 0 || previous < 0 { break }
                var duplicate = edges[edgeID]
                duplicate.isDuplicate = true
                let newID = edges.count
                edges.append(duplicate)
                adj[duplicate.a].append(newID)
                if duplicate.b != duplicate.a {
                    adj[duplicate.b].append(newID)
                }
                degree[duplicate.a] += 1
                degree[duplicate.b] += 1
                cursor = previous
            }

            unpaired[source] = false
            unpaired[target] = false
            unpairedCount -= 2
        }

        let oddRemaining = (0..<nodeCount).filter { degree[$0] % 2 == 1 }
        let start: Int
        if oddRemaining.count == 2 {
            start = oddRemaining[0]
        } else if let anyNode = (0..<nodeCount).first(where: { degree[$0] > 0 }) {
            start = anyNode
        } else {
            return nil
        }

        // Hierholzer's algorithm. Each stack step remembers which direction an
        // edge was travelled so reversed geometry can be reconstructed later.
        var used = [Bool](repeating: false, count: edges.count)
        var vertexStack = [start]
        var stepStack: [TrailStep] = []
        var circuit: [TrailStep] = []

        while let node = vertexStack.last {
            while let edgeID = adj[node].last, used[edgeID] {
                adj[node].removeLast()
            }
            if let edgeID = adj[node].popLast() {
                if used[edgeID] { continue }
                used[edgeID] = true
                let edge = edges[edgeID]
                let forward = node == edge.a
                let other = forward ? edge.b : edge.a
                stepStack.append(TrailStep(edge: edgeID, forward: forward))
                vertexStack.append(other)
            } else {
                vertexStack.removeLast()
                if let step = stepStack.popLast() {
                    circuit.append(step)
                }
            }
        }

        guard circuit.count == edges.count else { return nil }
        circuit.reverse()

        // Sanity check: consecutive edges must meet at the same graph node.
        // (A failure here would indicate a logic error rather than user input.)
        if let firstStep = circuit.first {
            var node = edges[firstStep.edge].a
            node = firstStep.forward ? edges[firstStep.edge].b : edges[firstStep.edge].a
            for step in circuit.dropFirst() {
                let edge = edges[step.edge]
                let expectedStart = step.forward ? edge.a : edge.b
                if expectedStart != node { return nil }
                node = step.forward ? edge.b : edge.a
            }
        }

        return EulerResult(edges: edges, trail: circuit)
    }

    private static func assemblePath(edges: [GraphEdge], trail: [TrailStep]) -> (path: LinePath, closed: Bool) {
        var start = Vec2.zero
        var hasStart = false
        var cursor = Vec2.zero
        var segments: [PathSegment] = []
        segments.reserveCapacity(trail.count * 2)

        for step in trail {
            let edge = edges[step.edge]
            let geometry = step.forward ? edge.geometry : edge.geometry.reversed
            if !hasStart {
                start = geometry.start
                cursor = geometry.start
                hasStart = true
            } else if cursor.distance(to: geometry.start) > 1e-7 {
                // Numerical safety net: bridge sub-micron mismatches so the
                // result is always literally one continuous path.
                segments.append(.line(to: geometry.start))
                cursor = geometry.start
            }
            segments.append(contentsOf: geometry.segments)
            cursor = geometry.end
        }

        let path = hasStart ? LinePath(start: start, segments: segments) : LinePath(start: .zero, segments: [])
        return (path, hasStart && path.start.distance(to: path.end) < 1e-5)
    }
}
