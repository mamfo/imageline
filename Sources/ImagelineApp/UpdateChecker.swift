import AppKit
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
    let notes: String
}

enum UpdateCheckError: LocalizedError {
    case noRelease
    case http(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .noRelease:
            return "Ainda não há versões publicadas no GitHub."
        case .http(let status):
            return "O GitHub respondeu com o código \(status). Tente novamente mais tarde."
        case .invalidResponse:
            return "A resposta do GitHub não pôde ser interpretada."
        }
    }
}

/// Checks the public GitHub Releases feed for a newer version. No third-party
/// framework is needed: GitHub's "latest release" endpoint returns everything
/// required (version tag, release page, ZIP asset and release notes).
enum UpdateChecker {
    static let repositorySlug = "mamfo/imageline"
    static let releasesPageURL = URL(string: "https://github.com/\(repositorySlug)/releases/latest")!

    private static var latestReleaseAPI: URL {
        URL(string: "https://api.github.com/repos/\(repositorySlug)/releases/latest")!
    }

    static func check(completion: @escaping (Result<ReleaseInfo, Error>) -> Void) {
        var request = URLRequest(url: latestReleaseAPI)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Imageline/\(AppVersion.current) (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        URLSession.shared.dataTask(with: request) { data, response, error in
            let outcome: Result<ReleaseInfo, Error>

            if let error {
                outcome = .failure(error)
            } else if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                outcome = .failure(UpdateCheckError.noRelease)
            } else if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                outcome = .failure(UpdateCheckError.http(http.statusCode))
            } else if let data, let release = parseRelease(data) {
                outcome = .success(release)
            } else {
                outcome = .failure(UpdateCheckError.invalidResponse)
            }

            DispatchQueue.main.async {
                completion(outcome)
            }
        }.resume()
    }

    private static func parseRelease(_ data: Data) -> ReleaseInfo? {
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

        return ReleaseInfo(
            version: version,
            tag: tag,
            htmlURL: htmlURL,
            downloadURL: downloadURL,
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
