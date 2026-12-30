import Foundation
import CryptoKit

enum UpdateInstallError: LocalizedError {
    case noDownload
    case downloadFailed
    case invalidAsset
    case digestMismatch
    case extractionFailed
    case invalidBundle
    case signatureInvalid
    case notWritable
    case installFailed

    var errorDescription: String? {
        switch self {
        case .noDownload:
            return "A versão publicada não tem um ficheiro ZIP para macOS."
        case .downloadFailed:
            return "Não foi possível transferir a atualização. Verifique a ligação à Internet e tente novamente."
        case .invalidAsset:
            return "O ficheiro de atualização não parece ser uma versão válida do Imageline."
        case .digestMismatch:
            return "O ficheiro transferido não corresponde ao publicado no GitHub. A atualização foi cancelada."
        case .extractionFailed:
            return "Não foi possível descomprimir a atualização."
        case .invalidBundle:
            return "A atualização não contém uma aplicação Imageline válida."
        case .signatureInvalid:
            return "A assinatura da nova versão não é válida. A atualização foi cancelada."
        case .notWritable:
            return "A pasta onde a app está instalada não permite substituição automática. Transfira a versão nova em github.com/mamfo/imageline/releases/latest e substitua a app manualmente."
        case .installFailed:
            return "Não foi possível substituir a aplicação pela versão nova. Tente novamente ou transfira o ZIP do GitHub."
        }
    }
}

/// Downloads a GitHub release ZIP, verifies it and replaces the running app
/// bundle atomically. The actual swap happens in the background; callers
/// receive the installed bundle URL on the main thread.
enum UpdateInstaller {

    static func downloadAndInstall(
        release: ReleaseInfo,
        destination: URL = Bundle.main.bundleURL,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = performInstall(release: release, destination: destination)
            DispatchQueue.main.async {
                completion(outcome)
            }
        }
    }

    // MARK: Pipeline

    private static func performInstall(release: ReleaseInfo, destination: URL) -> Result<URL, Error> {
        guard let downloadURL = release.downloadURL,
              downloadURL.scheme?.lowercased() == "https" else {
            return .failure(UpdateInstallError.noDownload)
        }
        guard let host = downloadURL.host?.lowercased(),
              host == "github.com" || host.hasSuffix(".github.com") || host.hasSuffix("githubusercontent.com") else {
            return .failure(UpdateInstallError.invalidAsset)
        }

        let fileManager = FileManager.default
        let destinationParent = destination.deletingLastPathComponent()
        guard destination.pathExtension.lowercased() == "app",
              fileManager.fileExists(atPath: destination.path),
              fileManager.isWritableFile(atPath: destinationParent.path) else {
            return .failure(UpdateInstallError.notWritable)
        }

        let workDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("imageline-update-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: workDirectory) }

        do {
            try fileManager.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        } catch {
            return .failure(UpdateInstallError.installFailed)
        }

        let zipURL = workDirectory.appendingPathComponent("update.zip")
        guard download(from: downloadURL, to: zipURL) else {
            return .failure(UpdateInstallError.downloadFailed)
        }
        guard let zipSize = try? fileManager.attributesOfItem(atPath: zipURL.path)[.size] as? NSNumber,
              zipSize.intValue > 1024 else {
            return .failure(UpdateInstallError.invalidAsset)
        }
        if let digest = release.digest, !digest.isEmpty {
            guard verifyDigest(expected: digest, fileURL: zipURL) else {
                return .failure(UpdateInstallError.digestMismatch)
            }
        }

        // Extract on the same volume as the destination so the final swap is
        // an atomic rename. This keeps the old app intact if anything fails.
        let stagingRoot = destinationParent.appendingPathComponent(".imageline-stage-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: stagingRoot) }
        do {
            try fileManager.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        } catch {
            return .failure(UpdateInstallError.notWritable)
        }

        guard extract(zipURL: zipURL, to: stagingRoot) else {
            return .failure(UpdateInstallError.extractionFailed)
        }
        guard let stagedApp = findAppBundle(in: stagingRoot) else {
            return .failure(UpdateInstallError.extractionFailed)
        }
        guard validateBundle(at: stagedApp, release: release) else {
            return .failure(UpdateInstallError.invalidBundle)
        }
        guard verifyCodeSignature(at: stagedApp) else {
            return .failure(UpdateInstallError.signatureInvalid)
        }

        // Atomic-ish swap: move old app aside, put new app in place, roll back
        // on failure, and only then delete the backup.
        let backup = destinationParent.appendingPathComponent(".imageline-old-\(UUID().uuidString)")
        do {
            try fileManager.moveItem(at: destination, to: backup)
        } catch {
            return .failure(UpdateInstallError.installFailed)
        }
        do {
            try fileManager.moveItem(at: stagedApp, to: destination)
        } catch {
            try? fileManager.moveItem(at: backup, to: destination)
            return .failure(UpdateInstallError.installFailed)
        }
        try? fileManager.removeItem(at: backup)
        return .success(destination)
    }

    // MARK: Download and verify

    private static func download(from url: URL, to destination: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = [
            "-fsSL",
            "--max-time", "180",
            "-H", "User-Agent: Imageline/\(AppVersion.current) (macOS)",
            "-o", destination.path,
            url.absoluteString
        ]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0 && FileManager.default.fileExists(atPath: destination.path)
        } catch {
            return false
        }
    }

    static func verifyDigest(expected: String, fileURL: URL) -> Bool {
        guard let data = try? Data(contentsOf: fileURL) else { return false }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let normalized = expected.lowercased().hasPrefix("sha256:")
            ? String(expected.dropFirst("sha256:".count)).lowercased()
            : expected.lowercased()
        return digest == normalized
    }

    private static func extract(zipURL: URL, to directory: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zipURL.path, directory.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func findAppBundle(in directory: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        var shallowest: (url: URL, depth: Int)?
        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "app" else { continue }
            let depth = url.pathComponents.count
            if shallowest == nil || depth < shallowest!.depth {
                shallowest = (url, depth)
            }
            enumerator.skipDescendants()
        }
        return shallowest?.url
    }

    private static func validateBundle(at appURL: URL, release: ReleaseInfo) -> Bool {
        guard let bundle = Bundle(url: appURL),
              let identifier = bundle.bundleIdentifier,
              identifier == Bundle.main.bundleIdentifier,
              let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let executable = bundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String,
              FileManager.default.isExecutableFile(atPath: appURL.appendingPathComponent("Contents/MacOS/\(executable)").path) else {
            return false
        }
        let normalized = UpdateChecker.normalizedVersion(version)
        guard normalized == UpdateChecker.normalizedVersion(release.version),
              UpdateChecker.isNewer(normalized, than: AppVersion.current) else {
            return false
        }
        return true
    }

    private static func verifyCodeSignature(at appURL: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["--verify", "--deep", "--strict", appURL.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
