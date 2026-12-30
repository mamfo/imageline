import Foundation

enum AppVersion {
    /// Marketing version shown in the sidebar and the About panel.
    static var current: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    static var build: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }
}

struct ReleaseInfo {
    let version: String
    let tag: String
    let htmlURL: URL
    let downloadURL: URL?
    /// Optional SHA-256 digest published by the GitHub Releases API, in the
    /// form `sha256:<hex>`.
    let digest: String?
    let notes: String
}

enum UpdateCheckError: LocalizedError {
    case network
    case noRelease
    case http(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .network:
            return "Não foi possível contactar o GitHub. Verifique a ligação à Internet e tente novamente."
        case .noRelease:
            return "Ainda não há versões publicadas no GitHub."
        case .http(let status):
            return "O GitHub respondeu com o código \(status). Tente novamente mais tarde."
        case .invalidResponse:
            return "A resposta do GitHub não pôde ser interpretada."
        }
    }
}

/// Checks the public GitHub Releases feed for a newer version.
///
/// The request is made with the system `curl` tool. That keeps the app free of
/// third-party dependencies and works consistently in the unsigned, locally
/// built app on every macOS version, without App Transport Security surprises.
enum UpdateChecker {
    static let repositorySlug = "mamfo/imageline"
    static let releasesPageURL = URL(string: "https://github.com/\(repositorySlug)/releases/latest")!

    private static var latestReleaseAPI: URL {
        URL(string: "https://api.github.com/repos/\(repositorySlug)/releases/latest")!
    }

    static func check(completion: @escaping (Result<ReleaseInfo, Error>) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = [
            "-sS",
            "--max-time", "15",
            "-H", "Accept: application/vnd.github+json",
            "-H", "User-Agent: Imageline/\(AppVersion.current) (macOS)",
            "-H", "X-GitHub-Api-Version: 2022-11-28",
            "-w", "\n%{http_code}",
            latestReleaseAPI.absoluteString
        ]

        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()

        process.terminationHandler = { finished in
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let outcome = interpretResponse(data: data, terminationStatus: finished.terminationStatus)
            DispatchQueue.main.async {
                completion(outcome)
            }
        }

        do {
            try process.run()
        } catch {
            DispatchQueue.main.async {
                completion(.failure(UpdateCheckError.network))
            }
        }
    }

    /// Splits curl's `-w "\n%{http_code}"` trailer from the JSON body and maps
    /// the response to a `ReleaseInfo` or a friendly error.
    private static func interpretResponse(data: Data, terminationStatus: Int32) -> Result<ReleaseInfo, Error> {
        guard terminationStatus == 0 else {
            return .failure(UpdateCheckError.network)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return .failure(UpdateCheckError.invalidResponse)
        }
        var lines = text.components(separatedBy: "\n")
        guard let statusLine = lines.popLast(), let status = Int(statusLine.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return .failure(UpdateCheckError.invalidResponse)
        }
        if status == 404 {
            return .failure(UpdateCheckError.noRelease)
        }
        guard (200...299).contains(status) else {
            return .failure(UpdateCheckError.http(status))
        }
        let body = Data(lines.joined(separator: "\n").utf8)
        guard let release = parseRelease(body) else {
            return .failure(UpdateCheckError.invalidResponse)
        }
        return .success(release)
    }

    static func parseRelease(_ data: Data) -> ReleaseInfo? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let json = object as? [String: Any],
            let tag = json["tag_name"] as? String,
            let htmlString = json["html_url"] as? String,
            let htmlURL = URL(string: htmlString)
        else {
            return nil
        }

        let version = normalizedVersion(tag)
        let assets = json["assets"] as? [[String: Any]] ?? []
        let zipAssets = assets.filter { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.hasSuffix(".zip")
        }
        let preferred = zipAssets.first(where: { asset in
            (asset["name"] as? String ?? "").lowercased().contains("macos")
        }) ?? zipAssets.first
        let downloadURL = (preferred?["browser_download_url"] as? String).flatMap(URL.init(string:))
        let digest = preferred?["digest"] as? String

        return ReleaseInfo(
            version: version,
            tag: tag,
            htmlURL: htmlURL,
            downloadURL: downloadURL,
            digest: digest,
            notes: json["body"] as? String ?? ""
        )
    }

    static func normalizedVersion(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.lowercased().hasPrefix("v") {
            value.removeFirst()
        }
        return value
    }

    private static func numericComponents(_ version: String) -> [Int] {
        normalizedVersion(version)
            .split(separator: "-", maxSplits: 1, omittingEmptySubsequences: true)
            .first
            .map(String.init)?
            .split(separator: ".")
            .map { Int($0) ?? 0 } ?? []
    }

    /// Semantic-ish comparison: missing components count as zero, and any
    /// pre-release suffix is ignored for the purpose of offering an update.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let lhs = numericComponents(candidate)
        let rhs = numericComponents(current)
        let count = max(lhs.count, rhs.count, 3)
        for index in 0..<count {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right {
                return left > right
            }
        }
        return false
    }
}
