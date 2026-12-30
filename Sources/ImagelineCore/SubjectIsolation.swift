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

/// A clean defining stroke detected semantically (for example a face contour,
/// eyebrow, eye or lip line from Vision face landmarks), in working pixels.
public struct FeatureStroke: Sendable {
    public let points: [Vec2]
    public let closed: Bool

    init(points: [Vec2], closed: Bool) {
        self.points = points
        self.closed = closed
    }
}

/// A rectangle in working pixels where semantic face marks are drawn. Canny
/// interior strokes are suppressed there so lens edges, eye shadows or fur
/// texture never compete with the clean semantic face.
struct FeatureRegion: Sendable {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double
}

/// Result of the subject-isolation pass. `mask` has one float per working
/// pixel (row-major, top-left origin): 1 inside the allowed people/animal
/// region (already expanded slightly to keep fur, hair and outline edges) and
/// 0 everywhere else.
public struct SubjectAnalysis: Sendable {
    public let width: Int
    public let height: Int
    /// Expanded mask used to filter edge pixels (keeps fur/hair margins).
    public let mask: [Float]
    /// Un-expanded foreground probability/union before dilation. Its 0.5
    /// level set is used to draw the clean outer silhouette.
    let silhouetteMask: [Float]
    /// Semantic defining strokes (face contour, brows, eyes, nose, lips).
    let featureStrokes: [FeatureStroke]
    /// Face/snout regions whose interior edges must stay free of Canny marks.
    let featureRegions: [FeatureRegion]
    public let hasPerson: Bool
    public let hasAnimal: Bool
    public let failed: Bool

    init(
        width: Int,
        height: Int,
        mask: [Float],
        silhouetteMask: [Float]? = nil,
        featureStrokes: [FeatureStroke] = [],
        featureRegions: [FeatureRegion] = [],
        hasPerson: Bool,
        hasAnimal: Bool,
        failed: Bool
    ) {
        self.width = width
        self.height = height
        self.mask = mask
        self.silhouetteMask = silhouetteMask ?? mask
        self.featureStrokes = featureStrokes
        self.featureRegions = featureRegions
        self.hasPerson = hasPerson
        self.hasAnimal = hasAnimal
        self.failed = failed
    }

    public static func noSubjects(width: Int, height: Int) -> SubjectAnalysis {
        SubjectAnalysis(
            width: width,
            height: height,
            mask: [Float](repeating: 0, count: max(0, width * height)),
            silhouetteMask: [Float](repeating: 0, count: max(0, width * height)),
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
            silhouetteMask: [Float](repeating: 0, count: max(0, width * height)),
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

        // 3b. Human face landmarks: clean, semantic defining strokes for
        //     frontal faces (jaw line, brows, eyes, nose and lips).
        var faceFeatureCandidates: [(stroke: FeatureStroke, center: Vec2)] = []
        var featureRegions: [FeatureRegion] = []
        if personSignal {
            let faceRequest = VNDetectFaceLandmarksRequest()
            if (try? handler.perform([faceRequest])) != nil {
                let wearsOpaqueGlasses = (classifyRequest.results ?? []).contains { observation in
                    let identifier = observation.identifier.lowercased()
                    return observation.confidence >= 0.30
                        && (identifier.contains("sunglass") || identifier.contains("eyeglass"))
                }

                for face in faceRequest.results ?? [] {
                    guard face.confidence >= 0.60, let landmarks = face.landmarks else { continue }
                    let box = face.boundingBox
                    // Size filter in working pixels rather than fractions of the
                    // whole photo: in tall full-body shots a perfectly usable
                    // face is only ~9% of the image height.
                    let faceWidthPx = Double(box.width) * Double(width)
                    let faceHeightPx = Double(box.height) * Double(height)
                    guard faceWidthPx >= 18, faceHeightPx >= 18,
                          box.width <= 0.98, box.height <= 0.98 else { continue }

                    func workingPoint(_ point: CGPoint) -> Vec2 {
                        let normalizedX = Double(box.minX + point.x * box.width)
                        let normalizedY = Double(box.minY + point.y * box.height)
                        return Vec2(x: normalizedX * Double(width), y: (1.0 - normalizedY) * Double(height))
                    }

                    let faceCenter = Vec2(x: Double(box.midX) * Double(width), y: (1.0 - Double(box.midY)) * Double(height))
                    let unit = Double(max(width, height)) / 640.0
                    let regionPad = 2.0 * unit
                    featureRegions.append(
                        FeatureRegion(
                            minX: Double(box.minX) * Double(width) - regionPad,
                            minY: (1.0 - Double(box.maxY)) * Double(height) - regionPad,
                            maxX: Double(box.maxX) * Double(width) + regionPad,
                            maxY: (1.0 - Double(box.minY)) * Double(height) + regionPad
                        )
                    )

                    func rawWorking(_ region: VNFaceLandmarkRegion2D) -> [Vec2] {
                        region.normalizedPoints.map(workingPoint)
                    }

                    func addOpen(_ region: VNFaceLandmarkRegion2D?, smooth: Int = 1) {
                        guard let region, region.pointCount >= 3 else { return }
                        let rawPoints = rawWorking(region)
                        let points = CurveFitting.smoothPolyline(rawPoints, iterations: smooth, closed: false)
                        faceFeatureCandidates.append((FeatureStroke(points: points, closed: false), center: faceCenter))
                    }

                    /// Adds an open stroke through selected landmark indices.
                    /// Vision returns some regions as thin closed loops (brows,
                    /// eyes, lips, nose ring). Drawn at print-line thickness those
                    /// loops collapse into solid blobs, so use the single outer
                    /// edge that still reads as the feature.
                    func addArc(_ region: VNFaceLandmarkRegion2D?, indices: [Int], smooth: Int = 1) {
                        guard let region else { return }
                        let rawPoints = rawWorking(region)
                        let selected = indices.compactMap { index in
                            index >= 0 && index < rawPoints.count ? rawPoints[index] : nil
                        }
                        guard selected.count >= 2 else { return }
                        let points = CurveFitting.smoothPolyline(selected, iterations: smooth, closed: false)
                        faceFeatureCandidates.append((FeatureStroke(points: points, closed: false), center: faceCenter))
                    }

                    // Face outline: cheek, jaw and chin (open).
                    addOpen(landmarks.faceContour, smooth: 1)

                    // Eyebrows: only the clean upper arch. The region's last
                    // three points retrace the lower edge and would fuse with
                    // the eye arc at print thickness.
                    addArc(landmarks.leftEyebrow, indices: [0, 1, 2], smooth: 1)
                    addArc(landmarks.rightEyebrow, indices: [0, 1, 2], smooth: 1)

                    if !wearsOpaqueGlasses {
                        // Eyes: a single upper-eyelid arc instead of a closed
                        // almond, which becomes a black lens when printed with
                        // a thick line.
                        addArc(landmarks.leftEye, indices: [0, 1, 2, 3], smooth: 1)
                        addArc(landmarks.rightEye, indices: [0, 1, 2, 3], smooth: 1)
                    }

                    // Nose: one continuous line down the bridge, around the
                    // nostril and across the base. Skip the first point (between
                    // the eyes) and the last (back up the other side) so it
                    // stays an open, light stroke.
                    addArc(landmarks.nose, indices: [1, 2, 3, 4, 5, 6], smooth: 1)

                    // Mouth: the lower lip arc from corner to corner. A closed
                    // lip outline would fill in at print thickness.
                    addArc(landmarks.outerLips, indices: [7, 8, 9, 10, 11, 12, 13], smooth: 1)
                }
            }
        }

        // 3c. Animal defining marks from body pose (eyes, nose, inner ears).
        //     VNDetectAnimalBodyPoseRequest works for dogs, cats, lions,
        //     leopards and similar quadrupeds.
        var animalFeatureCandidates: [(stroke: FeatureStroke, center: Vec2)] = []
        if animalSignal {
            let poseRequest = VNDetectAnimalBodyPoseRequest()
            if (try? handler.perform([poseRequest])) != nil {
                let unit = Double(max(width, height)) / 640.0

                for observation in poseRequest.results ?? [] {
                    let recognized = (try? observation.recognizedPoints(.all)) ?? [:]
                    var byName: [String: VNRecognizedPoint] = [:]
                    for (key, value) in recognized {
                        byName[key.rawValue.rawValue] = value
                    }
                    func joint(_ name: String, minimumConfidence: Float = 0.5) -> CGPoint? {
                        guard let point = byName[name], point.confidence >= minimumConfidence else { return nil }
                        return point.location
                    }
                    guard let nose = joint("animal_joint_nose") else { continue }
                    let leftEye = joint("animal_joint_left_eye", minimumConfidence: 0.55)
                    let rightEye = joint("animal_joint_right_eye", minimumConfidence: 0.55)
                    guard leftEye != nil || rightEye != nil else { continue }

                    func workingPoint(_ point: CGPoint) -> Vec2 {
                        Vec2(x: Double(point.x) * Double(width), y: (1.0 - Double(point.y)) * Double(height))
                    }
                    func pixelDistance(_ a: CGPoint, _ b: CGPoint) -> Double {
                        hypot(Double(a.x - b.x) * Double(width), Double(a.y - b.y) * Double(height))
                    }

                    var scale: Double
                    if let leftEye, let rightEye {
                        scale = pixelDistance(leftEye, rightEye)
                    } else if let eye = leftEye ?? rightEye {
                        scale = 2.0 * pixelDistance(eye, nose)
                    } else {
                        scale = 30.0 * unit
                    }
                    scale = max(scale, 12.0 * unit)
                    // Tiny faces would turn into unreadable blobs once the
                    // stroke is printed; leave them to the silhouette and
                    // salient interior contours instead.
                    guard scale >= 55.0 * unit else { continue }

                    let eyeRadius = min(max(scale * 0.075, 7.5 * unit), 12.5 * unit)
                    let noseRadius = min(max(scale * 0.070, 7.5 * unit), 12.5 * unit)
                    let noseCenter = workingPoint(nose)

                    // Suppress Canny texture inside the snout/eye area so only
                    // the semantic animal marks define the face.
                    var animalRegionPoints: [Vec2] = [noseCenter]
                    for eye in [leftEye, rightEye].compactMap({ $0 }) {
                        animalRegionPoints.append(workingPoint(eye))
                    }
                    for side in ["left", "right"] {
                        for part in ["ear_bottom", "ear_middle", "ear_top"] {
                            if let point = joint("animal_joint_\(side)_\(part)", minimumConfidence: 0.35) {
                                animalRegionPoints.append(workingPoint(point))
                            }
                        }
                    }
                    if let minX = animalRegionPoints.map({ $0.x }).min(),
                       let maxX = animalRegionPoints.map({ $0.x }).max(),
                       let minY = animalRegionPoints.map({ $0.y }).min(),
                       let maxY = animalRegionPoints.map({ $0.y }).max() {
                        let pad = noseRadius * 1.8
                        featureRegions.append(
                            FeatureRegion(minX: minX - pad, minY: minY - pad, maxX: maxX + pad, maxY: maxY + pad)
                        )
                    }

                    for eye in [leftEye, rightEye].compactMap({ $0 }) {
                        let center = workingPoint(eye)
                        var ring: [Vec2] = []
                        for sample in 0..<8 {
                            let angle = Double(sample) / 8.0 * 2.0 * Double.pi
                            ring.append(
                                Vec2(
                                    x: center.x + cos(angle) * eyeRadius * 1.15,
                                    y: center.y + sin(angle) * eyeRadius * 0.85
                                )
                            )
                        }
                        let smooth = CurveFitting.smoothPolyline(ring, iterations: 1, closed: true)
                        animalFeatureCandidates.append((FeatureStroke(points: smooth, closed: true), center: noseCenter))
                    }

                    let noseShape: [(Double, Double)] = [
                        (-1.0, -0.55), (-0.55, -0.85), (0.55, -0.85), (1.0, -0.55),
                        (0.72, 0.35), (0.0, 0.82), (-0.72, 0.35)
                    ]
                    let nosePoints = noseShape.map { shape in
                        Vec2(
                            x: noseCenter.x + shape.0 * noseRadius,
                            y: noseCenter.y + shape.1 * noseRadius * 0.8
                        )
                    }
                    let smoothNose = CurveFitting.smoothPolyline(nosePoints, iterations: 2, closed: true)
                    animalFeatureCandidates.append((FeatureStroke(points: smoothNose, closed: true), center: noseCenter))

                    // Small mouth arc beneath the nose helps the animal face read.
                    let mouthShape: [(Double, Double)] = [
                        (-1.0, 0.95), (-0.55, 1.38), (0.0, 1.12), (0.55, 1.38), (1.0, 0.95)
                    ]
                    let mouthPoints = mouthShape.map { shape in
                        Vec2(
                            x: noseCenter.x + shape.0 * noseRadius * 1.25,
                            y: noseCenter.y + shape.1 * noseRadius
                        )
                    }
                    let smoothMouth = CurveFitting.smoothPolyline(mouthPoints, iterations: 1, closed: false)
                    animalFeatureCandidates.append((FeatureStroke(points: smoothMouth, closed: false), center: noseCenter))

                    for side in ["left", "right"] {
                        guard let bottom = joint("animal_joint_\(side)_ear_bottom", minimumConfidence: 0.45),
                              let middle = joint("animal_joint_\(side)_ear_middle", minimumConfidence: 0.42),
                              let top = joint("animal_joint_\(side)_ear_top", minimumConfidence: 0.45) else { continue }
                        let points = [workingPoint(bottom), workingPoint(middle), workingPoint(top)]
                        let span = points[0].distance(to: points[2])
                        if span >= 9.0 * unit {
                            animalFeatureCandidates.append((FeatureStroke(points: points, closed: false), center: noseCenter))
                        }
                    }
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

        var featureStrokes: [FeatureStroke] = []
        for candidate in faceFeatureCandidates + animalFeatureCandidates {
            let cx = Int(candidate.center.x.rounded())
            let cy = Int(candidate.center.y.rounded())
            if cx >= 0, cy >= 0, cx < width, cy < height, combined[cy * width + cx] > 0.35 {
                featureStrokes.append(candidate.stroke)
            }
        }
        var keptRegions: [FeatureRegion] = []
        for region in featureRegions {
            let cx = Int(((region.minX + region.maxX) / 2.0).rounded())
            let cy = Int(((region.minY + region.maxY) / 2.0).rounded())
            if cx >= 0, cy >= 0, cx < width, cy < height, combined[cy * width + cx] > 0.35 {
                keptRegions.append(region)
            }
        }

        return SubjectAnalysis(
            width: width,
            height: height,
            mask: expanded,
            silhouetteMask: combined,
            featureStrokes: featureStrokes,
            featureRegions: keptRegions,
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
