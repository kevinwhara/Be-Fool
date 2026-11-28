import Foundation

/// DTO for GitHub Release API response.
public struct GitHubRelease: Codable, Sendable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlUrl: String?
    public let assets: [GitHubAsset]

    public init(
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        htmlUrl: String? = nil,
        assets: [GitHubAsset] = []
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlUrl = htmlUrl
        self.assets = assets
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlUrl = "html_url"
        case assets
    }
}

/// DTO for GitHub Release Assets (e.g. .dmg or .zip files).
public struct GitHubAsset: Codable, Sendable {
    public let name: String
    public let browserDownloadUrl: String

    public init(name: String, browserDownloadUrl: String) {
        self.name = name
        self.browserDownloadUrl = browserDownloadUrl
    }

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadUrl = "browser_download_url"
    }
}

/// Result of checking for updates against remote GitHub releases.
public enum UpdateCheckResult: Equatable, Sendable {
    case idle
    case checking
    case upToDate
    case updateAvailable(version: String, releaseNotes: String, downloadURL: URL?)
    case failed(reason: String)

    public var displayText: String {
        switch self {
        case .idle:
            return "Check for Updates"
        case .checking:
            return "Checking for updates..."
        case .upToDate:
            return "You are on the latest version."
        case .updateAvailable(let version, _, _):
            return "Update Available: \(version)"
        case .failed(let reason):
            return "Update check failed: \(reason)"
        }
    }
}
