import Foundation

/// Service for checking and comparing application versions against GitHub Releases.
public final class UpdateChecker: Sendable {
    public let repo: String
    public let currentVersion: String

    public init(repo: String = CBTAppInfo.githubRepo, currentVersion: String = CBTAppInfo.version) {
        self.repo = repo
        self.currentVersion = currentVersion
    }

    /// Queries GitHub Releases API for the latest release and compares versions.
    public func checkForUpdates(session: URLSession = .shared) async -> UpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            return .failed(reason: "Invalid update check URL")
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("BeFool-App/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10.0

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return .failed(reason: "Invalid server response")
            }

            // If 404, no release exists yet on GitHub
            if httpResponse.statusCode == 404 {
                return .upToDate
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                return .failed(reason: "Server status \(httpResponse.statusCode)")
            }

            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let remoteClean = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))

            if Self.isVersion(remoteClean, greaterThan: currentVersion) {
                let download = release.assets.first(where: {
                    $0.name.hasSuffix(".dmg") || $0.name.hasSuffix(".zip")
                })?.browserDownloadUrl
                let downloadUrl = download.flatMap { URL(string: $0) } ?? release.htmlUrl.flatMap { URL(string: $0) }

                return .updateAvailable(
                    version: release.tagName,
                    releaseNotes: release.body ?? "No release notes provided.",
                    downloadURL: downloadUrl
                )
            } else {
                return .upToDate
            }
        } catch {
            return .failed(reason: error.localizedDescription)
        }
    }

    /// Compares two semantic version strings (e.g. "1.0.1" vs "1.0.0").
    public static func isVersion(_ v1: String, greaterThan v2: String) -> Bool {
        let clean1 = v1.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let clean2 = v2.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))

        let parts1 = clean1.split(separator: ".").compactMap { Int($0) }
        let parts2 = clean2.split(separator: ".").compactMap { Int($0) }

        let count = max(parts1.count, parts2.count)
        for i in 0..<count {
            let p1 = i < parts1.count ? parts1[i] : 0
            let p2 = i < parts2.count ? parts2[i] : 0
            if p1 > p2 { return true }
            if p1 < p2 { return false }
        }
        return false
    }
}
