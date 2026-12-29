import Foundation
import CoreGraphics
import CoreVideo
import Vision

/// What kind of subjects the current artwork focuses on.
public enum SubjectFocusKind: Equatable, Sendable {
    case none
    case people
    case animals
    case peopleAndAnimals
}

public enum SubjectIsolationStatus: Equatable, Sendable {
    case notRequested
    case noSubjectsDetected
    case subjectsNotIsolated
    case isolated
    case analysisFailed
}

/// Result of the subject-isolation pass. `mask` has one float per working
/// pixel (row-major, top-left origin): 1 inside the allowed people/animal
/// region (already expanded slightly to keep fur, hair and outline edges) and
/// 0 everywhere else.
public struct SubjectAnalysis: Sendable {
    public let width: Int
    public let height: Int
    public let mask: [Float]
    public let hasPerson: Bool
    public let hasAnimal: Bool
    public let failed: Bool

    init(width: Int, height: Int, mask: [Float], hasPerson: Bool, hasAnimal: Bool, failed: Bool) {
        self.width = width
        self.height = height
        self.mask = mask
        self.hasPerson = hasPerson
        self.hasAnimal = hasAnimal
        self.failed = failed
    }

    public static func noSubjects(width: Int, height: Int) -> SubjectAnalysis {
        SubjectAnalysis(
            width: width,
            height: height,
            mask: [Float](repeating: 0, count: max(0, width * height)),
            hasPerson: false,
            hasAnimal: false,
            failed: false
        )
    }

    public static func failed(width: Int, height: Int) -> SubjectAnalysis {
        SubjectAnalysis(
            width: width,
            height: height,
            mask: [Float](repeating: 0, count: max(0, width * height)),
            hasPerson: false,
            hasAnimal: false,
            failed: true
        )
    }

    public var hasSubjects: Bool { hasPerson || hasAnimal }

    public var focusKind: SubjectFocusKind {
        guard !failed else { return .none }
        switch (hasPerson, hasAnimal) {
        case (true, true): return .peopleAndAnimals
        case (true, false): return .people
        case (false, true): return .animals
        case (false, false): return .none
        }
    }

    public var hasUsableMask: Bool {
        !failed && mask.contains { $0 > 0.5 }
    }

    public var status: SubjectIsolationStatus {
        if failed { return .analysisFailed }
        if !hasSubjects { return .noSubjectsDetected }
        return hasUsableMask ? .isolated : .subjectsNotIsolated
    }

    /// True when a pixel of the working raster is inside the allowed region.
    public func contains(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height else { return false }
        return mask[y * width + x] > 0.5
    }
}

/// Uses Apple's Vision framework to decide whether a photograph contains
/// people and/or animals, and to build a pixel mask limited to those subjects.
///
/// - Foreground instance masks give clean silhouettes of each salient subject.
/// - Animal recognition + image classification decide whether animals exist.
/// - Human-body detection + person segmentation decide whether people exist
///   and which foreground instances correspond to them.
/// - Only instances that belong to a person or an animal are kept, so a car,
///   a building or scenery next to the subject is dropped.
enum SubjectDetector {

    private struct NormRect {
        var x0: Double
        var y0: Double
        var x1: Double
        var y1: Double

        /// Vision boxes use a bottom-left origin; the mask uses top-left.
        init(visionBox: CGRect) {
            let minX = Double(visionBox.minX)
            let maxX = Double(visionBox.maxX)
            let minY = 1.0 - Double(visionBox.maxY)
            let maxY = 1.0 - Double(visionBox.minY)
            self.x0 = min(max(0, minX), 1)
            self.x1 = min(max(0, maxX), 1)
            self.y0 = min(max(0, minY), 1)
            self.y1 = min(max(0, maxY), 1)
        }

        func expanded(by amount: Double) -> NormRect {
            NormRect(
                x0: max(0, x0 - amount),
                y0: max(0, y0 - amount),
                x1: min(1, x1 + amount),
                y1: min(1, y1 + amount)
            )
        }

        init(x0: Double, y0: Double, x1: Double, y1: Double) {
            self.x0 = x0
            self.y0 = y0
            self.x1 = x1
            self.y1 = y1
        }
    }

    // MARK: Semantic lexicons

    private static let personLabels: Set<String> = [
        "people", "person", "adult", "man", "woman", "child", "boy", "girl",
        "baby", "toddler", "kid", "lady", "gentleman", "human", "human_face",
        "face", "portrait", "selfie", "crowd", "pedestrian", "bride", "groom",
        "family", "couple", "teenager", "youth", "athlete", "worker", "soldier",
        "student", "singer", "musician", "dancer", "chef"
    ]

    private static let animalLabels: Set<String> = [
        "animal", "mammal", "vertebrate", "chordate", "carnivore", "herbivore",
        "omnivore", "primate", "rodent", "bird", "fish", "reptile", "amphibian",
        "invertebrate", "insect", "arachnid", "crustacean", "mollusk", "pet",
        "domestic_animal", "wildlife", "fauna",
        "dog", "canine", "puppy", "pup", "cat", "feline", "kitten", "kitty",
        "lion", "tiger", "leopard", "jaguar", "cheetah", "cougar", "panther",
        "bobcat", "lynx", "puma", "bear", "polar_bear", "panda", "wolf", "fox",
        "coyote", "jackal", "hyena", "elephant", "giraffe", "zebra", "horse",
        "pony", "donkey", "mule", "cow", "cattle", "bull", "ox", "sheep", "lamb",
        "goat", "pig", "hog", "boar", "rabbit", "bunny", "hare", "squirrel",
        "chipmunk", "raccoon", "skunk", "otter", "beaver", "badger", "weasel",
        "ferret", "mink", "hamster", "guinea_pig", "mouse", "rat", "mole",
        "hedgehog", "bat", "deer", "moose", "elk", "reindeer", "antelope",
        "gazelle", "bison", "buffalo", "camel", "llama", "alpaca", "kangaroo",
        "wallaby", "koala", "wombat", "monkey", "ape", "chimpanzee", "gorilla",
        "orangutan", "lemur", "baboon", "sloth", "armadillo", "anteater",
        "hippopotamus", "hippo", "rhinoceros", "rhino", "whale", "dolphin",
        "porpoise", "seal", "sea_lion", "walrus", "manatee", "dugong", "eagle",
        "hawk", "falcon", "owl", "crow", "raven", "parrot", "macaw", "cockatoo",
        "budgie", "canary", "sparrow", "robin", "pigeon", "dove", "duck", "goose",
        "swan", "pelican", "flamingo", "heron", "stork", "crane", "seagull",
        "gull", "penguin", "ostrich", "emu", "peacock", "turkey", "chicken",
        "rooster", "hen", "quail", "shark", "ray", "salmon", "trout", "tuna",
        "cod", "goldfish", "koi", "clownfish", "eel", "seahorse", "octopus",
        "squid", "jellyfish", "crab", "lobster", "shrimp", "starfish", "coral",
        "snail", "slug", "clam", "oyster", "mussel", "turtle", "tortoise",
        "terrapin", "snake", "cobra", "python", "viper", "rattlesnake", "lizard",
        "iguana", "gecko", "chameleon", "crocodile", "alligator", "caiman", "frog",
        "toad", "salamander", "newt", "spider", "tarantula", "scorpion", "ant",
        "bee", "wasp", "butterfly", "moth", "beetle", "ladybug", "dragonfly",
        "grasshopper", "cricket", "cockroach", "mosquito", "fly", "worm",
        "caterpillar", "dinosaur",
        "retriever", "labrador", "golden_retriever", "german_shepherd",
        "shepherd", "poodle", "bulldog", "pug", "beagle", "dachshund",
        "rottweiler", "husky", "malamute", "samoyed", "chihuahua", "terrier",
        "collie", "boxer", "doberman", "great_dane", "mastiff", "spaniel",
        "setter", "pointer", "hound", "corgi", "dalmatian", "shih_tzu",
        "pomeranian", "chow", "akita", "shiba_inu", "siamese", "persian", "tabby",
        "maine_coon", "ragdoll", "british_shorthair", "sphynx", "bengal"
    ]

    // MARK: Entry point

    static func analyze(image: CGImage, width: Int, height: Int) -> SubjectAnalysis {
        // Vision sees the full decoded photo (already EXIF-oriented and capped
        // at 2400 px by ImageLoader) so classification keeps its confidence.
        // Its mask buffers are then resampled to the working raster size.
        guard width > 1, height > 1 else {
            return .failed(width: width, height: height)
        }
        return analyze(sourceImage: image, width: width, height: height)
    }

    private static func analyze(sourceImage: CGImage, width: Int, height: Int) -> SubjectAnalysis {
        let handler = VNImageRequestHandler(cgImage: sourceImage, orientation: .up, options: [:])
        var anyRequestSucceeded = false

        // 1. Semantic requests.
        let classifyRequest = VNClassifyImageRequest()
        if (try? handler.perform([classifyRequest])) != nil {
            anyRequestSucceeded = true
        }

        let animalRequest = VNRecognizeAnimalsRequest()
        if (try? handler.perform([animalRequest])) != nil {
            anyRequestSucceeded = true
        }

        let humanRequest = VNDetectHumanRectanglesRequest()
        humanRequest.upperBodyOnly = false
        if (try? handler.perform([humanRequest])) != nil {
            anyRequestSucceeded = true
        }

        guard anyRequestSucceeded else {
            return .failed(width: width, height: height)
        }

        var personSignal = false
        var animalLabel: String?
        var animalSignal = false

        for observation in classifyRequest.results ?? [] {
            let identifier = observation.identifier.lowercased()
            if observation.confidence >= 0.18, personLabels.contains(identifier) {
                personSignal = true
            }
            if animalLabel == nil, observation.confidence >= 0.22, animalLabels.contains(identifier) {
                animalLabel = identifier
            }
        }
        if animalLabel != nil {
            animalSignal = true
        }

        let humanBoxes: [NormRect] = (humanRequest.results ?? []).compactMap { observation in
            guard observation.confidence >= 0.30 else { return nil }
            return NormRect(visionBox: observation.boundingBox)
        }
        if !humanBoxes.isEmpty {
            personSignal = true
        }

        var animalBoxes: [NormRect] = []
        var strongAnimalBox = false
        for observation in animalRequest.results ?? [] {
            guard let strongest = observation.labels.map({ $0.confidence }).max(), strongest >= 0.30 else { continue }
            animalBoxes.append(NormRect(visionBox: observation.boundingBox))
            if strongest >= 0.75 {
                strongAnimalBox = true
            }
        }
        // A low-confidence animal box alone can be a false positive (for
        // example, a seated person holding a guitar labelled "Dog" at 0.57).
        // Require either classifier support or a high-confidence box.
        if animalLabel != nil || strongAnimalBox {
            animalSignal = true
        }

        // Nothing that looks like a person or an animal: do not draw anything.
        guard personSignal || animalSignal else {
            return .noSubjects(width: width, height: height)
        }

        // 2. Pixel masks. Person segmentation is only requested when there is
        //    a semantic reason to believe a person is present.
        var personMask: [Float]?
        if personSignal {
            let segmentationRequest = VNGeneratePersonSegmentationRequest()
            segmentationRequest.qualityLevel = .accurate
            segmentationRequest.outputPixelFormat = kCVPixelFormatType_OneComponent32Float
            if (try? handler.perform([segmentationRequest])) != nil,
               let buffer = segmentationRequest.results?.first?.pixelBuffer {
                personMask = resampleMask(pixelBuffer: buffer, width: width, height: height)
            }
        }

        // 3. Foreground instance masks: one clean silhouette per salient subject.
        let foregroundRequest = VNGenerateForegroundInstanceMaskRequest()
        var instances: [[Float]] = []
        if (try? handler.perform([foregroundRequest])) != nil,
           let observation = foregroundRequest.results?.first {
            for index in observation.allInstances {
                guard let buffer = try? observation.generateScaledMaskForImage(
                    forInstances: IndexSet(integer: index),
                    from: handler
                ) else { continue }
                let mask = resampleMask(pixelBuffer: buffer, width: width, height: height)
                if mask.contains(where: { $0 > 0.35 }) {
                    instances.append(mask)
                }
            }
        }

        // 4. Keep only people/animal instances.
        let pixelCount = width * height
        var combined = [Float](repeating: 0, count: pixelCount)
        let bothSignals = personSignal && animalSignal
        let personMaskUsable = personMask?.contains(where: { $0 > 0.5 }) ?? false

        func merge(_ mask: [Float]) {
            for index in 0..<pixelCount where mask[index] > combined[index] {
                combined[index] = mask[index]
            }
        }

        func fillBoxes(_ boxes: [NormRect]) {
            for box in boxes {
                fill(box.expanded(by: 0.045), into: &combined, width: width, height: height)
            }
        }

        func mergeFallback() {
            if let personMask, personSignal {
                merge(personMask)
            }
            fillBoxes(animalBoxes)
            fillBoxes(humanBoxes)
        }

        if !instances.isEmpty {
            let animalMembership = boxMembership(boxes: animalBoxes, width: width, height: height)
            let humanMembership = boxMembership(boxes: humanBoxes, width: width, height: height)
            var allowedAny = false

            for instance in instances {
                let animalHit = overlap(instance, membership: animalMembership)
                let humanHit = overlap(instance, membership: humanMembership)
                let personHit: Float = {
                    guard let personMask else { return 0 }
                    var inside: Float = 0
                    var total: Float = 0
                    for index in 0..<pixelCount where instance[index] > 0.35 {
                        total += 1
                        if personMask[index] > 0.5 { inside += 1 }
                    }
                    return total > 0 ? inside / total : 0
                }()

                let allowed: Bool
                if bothSignals {
                    if animalBoxes.isEmpty {
                        // An animal is present but the recognizer did not give
                        // a box (common for wild animals). Every salient
                        // foreground instance is kept.
                        allowed = true
                    } else {
                        allowed = animalHit >= 0.06 || humanHit >= 0.06 || personHit >= 0.12
                    }
                } else if animalSignal {
                    // Only animals were detected: every foreground instance is
                    // an allowed subject (e.g. two dogs, or a lion).
                    allowed = true
                } else {
                    // People only: keep instances that overlap a human body or
                    // the person-segmentation mask; drop cars, bikes, etc.
                    if humanBoxes.isEmpty && !personMaskUsable {
                        allowed = true
                    } else {
                        allowed = humanHit >= 0.06 || personHit >= 0.12
                    }
                }

                if allowed {
                    allowedAny = true
                    merge(instance)
                }
            }

            if !allowedAny {
                mergeFallback()
            }
        } else {
            // No foreground masks available (e.g. tiny or unusual subjects):
            // fall back to person mask + detection boxes.
            mergeFallback()
        }

        // If masks failed to produce anything, try every detected box as a
        // last resort so a detected subject still yields some line work.
        if !combined.contains(where: { $0 > 0.35 }) {
            mergeFallback()
            if !combined.contains(where: { $0 > 0.35 }), !instances.isEmpty {
                for instance in instances {
                    merge(instance)
                }
            }
        }

        // 5. Expand the mask a little so fur, hair and contour edges that sit a
        //    few pixels outside Vision's silhouette are still included.
        let binary = combined.map { $0 > 0.35 ? Float(1) : Float(0) }
        let radius = max(3, Int((Double(max(width, height)) * 0.016).rounded()))
        let expanded = dilate(binary, width: width, height: height, radius: radius)

        return SubjectAnalysis(
            width: width,
            height: height,
            mask: expanded,
            hasPerson: personSignal,
            hasAnimal: animalSignal,
            failed: false
        )
    }

    // MARK: Mask helpers

    private static func boxMembership(boxes: [NormRect], width: Int, height: Int) -> [Bool] {
        var membership = [Bool](repeating: false, count: width * height)
        let pixelCount = width * height
        for box in boxes {
            let expanded = box.expanded(by: 0.02)
            let x0 = max(0, Int(floor(expanded.x0 * Double(width))))
            let x1 = min(width - 1, Int(ceil(expanded.x1 * Double(width)) - 1))
            let y0 = max(0, Int(floor(expanded.y0 * Double(height))))
            let y1 = min(height - 1, Int(ceil(expanded.y1 * Double(height)) - 1))
            guard x0 <= x1, y0 <= y1 else { continue }
            for y in y0...y1 {
                let row = y * width
                for x in x0...x1 {
                    membership[row + x] = true
                }
            }
        }
        _ = pixelCount
        return membership
    }

    private static func overlap(_ instance: [Float], membership: [Bool]) -> Float {
        var inside: Float = 0
        var total: Float = 0
        for index in 0..<instance.count where instance[index] > 0.35 {
            total += 1
            if membership[index] {
                inside += 1
            }
        }
        return total > 0 ? inside / total : 0
    }

    private static func fill(_ box: NormRect, into mask: inout [Float], width: Int, height: Int) {
        let x0 = max(0, Int(floor(box.x0 * Double(width))))
        let x1 = min(width - 1, Int(ceil(box.x1 * Double(width)) - 1))
        let y0 = max(0, Int(floor(box.y0 * Double(height))))
        let y1 = min(height - 1, Int(ceil(box.y1 * Double(height)) - 1))
        guard x0 <= x1, y0 <= y1 else { return }
        for y in y0...y1 {
            let row = y * width
            for x in x0...x1 {
                mask[row + x] = 1
            }
        }
    }

    /// Separable square dilation (Chebyshev distance). Radius is in pixels of
    /// the working raster.
    private static func dilate(_ mask: [Float], width: Int, height: Int, radius: Int) -> [Float] {
        guard radius > 0 else { return mask }
        var horizontal = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let low = max(0, x - radius)
                let high = min(width - 1, x + radius)
                for xx in low...high where mask[row + xx] > 0.5 {
                    horizontal[row + x] = 1
                    break
                }
            }
        }

        var output = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let low = max(0, y - radius)
            let high = min(height - 1, y + radius)
            for x in 0..<width {
                for yy in low...high where horizontal[yy * width + x] > 0.5 {
                    output[y * width + x] = 1
                    break
                }
            }
        }
        return output
    }

    /// Reads a Vision pixel buffer (float32, 8-bit or float16 masks) and
    /// bilinearly resamples it to the working raster size if necessary.
    private static func resampleMask(pixelBuffer: CVPixelBuffer, width: Int, height: Int) -> [Float] {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let sourceWidth = CVPixelBufferGetWidth(pixelBuffer)
        let sourceHeight = CVPixelBufferGetHeight(pixelBuffer)
        guard sourceWidth > 0, sourceHeight > 0,
              let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return [Float](repeating: 0, count: width * height)
        }

        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        var source = [Float](repeating: 0, count: sourceWidth * sourceHeight)

        switch format {
        case kCVPixelFormatType_OneComponent32Float:
            let pointer = base.assumingMemoryBound(to: Float.self)
            let stride = bytesPerRow / MemoryLayout<Float>.stride
            for y in 0..<sourceHeight {
                let row = y * stride
                for x in 0..<sourceWidth {
                    source[y * sourceWidth + x] = min(1, max(0, pointer[row + x]))
                }
            }
        case kCVPixelFormatType_OneComponent8:
            let pointer = base.assumingMemoryBound(to: UInt8.self)
            let scale = 1.0 / 255.0
            for y in 0..<sourceHeight {
                let row = y * bytesPerRow
                for x in 0..<sourceWidth {
                    source[y * sourceWidth + x] = Float(pointer[row + x]) * Float(scale)
                }
            }
        case kCVPixelFormatType_OneComponent16Half:
            let pointer = base.assumingMemoryBound(to: UInt16.self)
            let stride = bytesPerRow / MemoryLayout<UInt16>.stride
            for y in 0..<sourceHeight {
                let row = y * stride
                for x in 0..<sourceWidth {
                    source[y * sourceWidth + x] = min(1, max(0, Float(float16Bits: pointer[row + x])))
                }
            }
        default:
            return [Float](repeating: 0, count: width * height)
        }

        if sourceWidth == width, sourceHeight == height {
            return source
        }

        var output = [Float](repeating: 0, count: width * height)
        let scaleX = Float(sourceWidth) / Float(width)
        let scaleY = Float(sourceHeight) / Float(height)
        for y in 0..<height {
            let sampleY = min(max((Float(y) + 0.5) * scaleY - 0.5, 0), Float(sourceHeight - 1))
            let y0 = Int(floor(sampleY))
            let y1 = min(y0 + 1, sourceHeight - 1)
            let fy = sampleY - Float(y0)
            for x in 0..<width {
                let sampleX = min(max((Float(x) + 0.5) * scaleX - 0.5, 0), Float(sourceWidth - 1))
                let x0 = Int(floor(sampleX))
                let x1 = min(x0 + 1, sourceWidth - 1)
                let fx = sampleX - Float(x0)
                let top = source[y0 * sourceWidth + x0] * (1 - fx) + source[y0 * sourceWidth + x1] * fx
                let bottom = source[y1 * sourceWidth + x0] * (1 - fx) + source[y1 * sourceWidth + x1] * fx
                output[y * width + x] = top * (1 - fy) + bottom * fy
            }
        }
        return output
    }
}

private extension Float {
    /// Converts an IEEE 754 binary16 bit pattern to Float.
    init(float16Bits bits: UInt16) {
        let sign = (bits & 0x8000) != 0 ? -1.0 : 1.0
        let exponent = Int((bits >> 10) & 0x1F)
        let mantissa = Int(bits & 0x03FF)
        if exponent == 0 {
            if mantissa == 0 {
                self = Float(sign * 0.0)
            } else {
                self = Float(sign * Double(mantissa) * pow(2.0, -24.0))
            }
        } else if exponent == 31 {
            self = mantissa == 0 ? Float(sign * .infinity) : Float.nan
        } else {
            self = Float(sign * Double(1024 + mantissa) * pow(2.0, Double(exponent - 25)))
        }
    }
}
