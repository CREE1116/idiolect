import Foundation

struct AppUpdateInfo: Equatable, Sendable {
    let latestVersion: String
    let tagName: String
    let releaseURL: URL
    let dmgDownloadURL: URL?
    let notes: String
}

enum AppUpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case available(AppUpdateInfo)
    case failed(String)
}

enum AppUpdateChecker {
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/CREE1116/idiolect/releases/latest")!
    static let fallbackReleasesPage = URL(string: "https://github.com/CREE1116/idiolect/releases/latest")!

    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.2.0"
    }

    private struct GitHubReleaseResponse: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadUrl = "browser_download_url"
            }
        }

        let tagName: String
        let htmlUrl: String
        let body: String?
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlUrl = "html_url"
            case body
            case assets
        }
    }

    static func checkLatestRelease() async -> AppUpdateState {
        var req = URLRequest(url: latestReleaseAPI)
        req.timeoutInterval = 10
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Idiolect/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return .failed("GitHub 릴리즈 정보를 불러오지 못했습니다.")
            }

            let decoded = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
            let latest = normalizedVersion(decoded.tagName)
            let current = normalizedVersion(currentVersion)

            if isNewer(latest, than: current) {
                let dmgAsset = decoded.assets.first { $0.name.hasSuffix(".dmg") }
                let info = AppUpdateInfo(
                    latestVersion: latest,
                    tagName: decoded.tagName,
                    releaseURL: URL(string: decoded.htmlUrl) ?? fallbackReleasesPage,
                    dmgDownloadURL: dmgAsset.flatMap { URL(string: $0.browserDownloadUrl) },
                    notes: decoded.body ?? ""
                )
                return .available(info)
            } else {
                return .upToDate(currentVersion: current)
            }
        } catch {
            return .failed("네트워크 연결을 확인해 주세요.")
        }
    }

    static func normalizedVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let b = current.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv {
                return av > bv
            }
        }
        return false
    }
}
