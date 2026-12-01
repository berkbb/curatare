// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Foundation

/// Curatare uygulama güncellemelerinin kontrolü ve Ed25519 imza doğrulaması.
public struct AppRelease: Sendable, Equatable {
    public let version: String
    public let tag: String
    public let htmlURL: URL
    public let dmgURL: URL?
    public let dmgDigest: String?
    public let signatureURL: URL?
    /// Sürüm numarasını da kapsayan Ed25519 imzası (`.dmg.relsig`); uygulama içi indirme bunu zorunlu tutar. `signatureURL`
    /// (`.dmg.sig`) yalnızca dosyayı kapsayan eski imzadır ve tek başına yetmez.
    public let releaseSignatureURL: URL?
    /// `SHA256SUMS.txt`; uygulama içi indirme bununla ve Ed25519 imzasıyla doğrulanır.
    public let checksumsURL: URL?
    public let notes: String

    public init(
        version: String,
        tag: String,
        htmlURL: URL,
        dmgURL: URL?,
        dmgDigest: String? = nil,
        signatureURL: URL? = nil,
        releaseSignatureURL: URL? = nil,
        checksumsURL: URL? = nil,
        notes: String
    ) {
        self.version = version
        self.tag = tag
        self.htmlURL = htmlURL
        self.dmgURL = dmgURL
        self.dmgDigest = dmgDigest
        self.signatureURL = signatureURL
        self.releaseSignatureURL = releaseSignatureURL
        self.checksumsURL = checksumsURL
        self.notes = notes
    }

    /// Sürüm uygulama içinde indirilip doğrulanabilir mi? (indirme adresi ve sürüme bağlı Ed25519 imza dosyası
    /// `.dmg.relsig`; `SHA256SUMS.txt` tek başına yetmez, çünkü onu sürümü yayımlayan herkes üretebilir; eski `.dmg.sig`
    /// de yetmez, çünkü sürüm numarasını kapsamaz)
    public var canDownloadAndVerify: Bool {
        dmgURL != nil && releaseSignatureURL != nil
    }
}

/// Uygulamanın kendi indirdiği ve doğruladığı sürüm dosyası.
public struct VerifiedUpdateResult: Sendable, Equatable {
    public let fileURL: URL
    public let sha256: String
    public let signatureVerified: Bool
    public let checksumVerified: Bool

    public init(fileURL: URL, sha256: String, signatureVerified: Bool, checksumVerified: Bool) {
        self.fileURL = fileURL
        self.sha256 = sha256
        self.signatureVerified = signatureVerified
        self.checksumVerified = checksumVerified
    }
}

public enum AppUpdateResult: Sendable, Equatable {
    case upToDate(current: String)
    case updateAvailable(current: String, latest: AppRelease)
    case noReleases(repo: String)
    case unconfigured
}

public enum AppUpdateError: Error, Sendable, Equatable {
    case badResponse(Int)
    case invalidPayload
    case noDownloadAsset
    case downloadFailed
    case checksumMismatch
    case missingSignature
    case invalidSignature
    case mountFailed
    case appNotFoundInImage
    case codeSignatureInvalid
    case installFailed(String)
}

// MARK: - Ed25519 Update Signatures

public enum UpdateSignature {
    public static let publicKeyInfoKey = "CuratareUpdatePublicEDKey"

    /// The base64 Ed25519 public key that release DMGs must be signed with.
    public static var bundledPublicKey: String? {
        Bundle.main.object(forInfoDictionaryKey: publicKeyInfoKey) as? String
    }

    public static func configuredPublicKey(in bundle: Bundle = .main) -> String? {
        if let env = ProcessInfo.processInfo.environment["CURATARE_UPDATE_PUBLIC_KEY"]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !env.isEmpty {
            return env
        }
        if let key = (bundle.object(forInfoDictionaryKey: publicKeyInfoKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            return key
        }
        return nil
    }

    /// Sürüm imzasının kapsadığı ileti: sabit bir önek, sürüm numarası ve dosyanın SHA-256 özeti. `Scripts/update_signing.swift`
    /// (`sign-release`) aynı iletiyi imzalar; biri değişirse öbürü de değişmelidir.
    public static let messagePrefix = "curatare-update-v1"

    public static func message(version: String, sha256: String) -> Data {
        Data("\(messagePrefix)\n\(version)\n\(sha256.lowercased())\n".utf8)
    }

    /// İmza, bu sürüm numarası ve bu özet için geçerli mi.
    public static func isValid(version: String, sha256: String, signatureBase64: String, publicKeyBase64: String) -> Bool {
        verify(data: message(version: version, sha256: sha256), signatureBase64: signatureBase64, publicKeyBase64: publicKeyBase64)
    }

    /// Returns true when `signatureBase64` is a valid Ed25519 signature of the file for `publicKeyBase64`.
    public static func isValid(fileURL: URL, signatureBase64: String, publicKeyBase64: String) throws -> Bool {
        guard
            let signature = Data(base64Encoded: signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
            let publicKeyData = Data(base64Encoded: publicKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
            let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
        else {
            return false
        }
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        return publicKey.isValidSignature(signature, for: data)
    }

    public static func verify(file: URL, signatureBase64: String, publicKeyBase64: String) -> Bool {
        (try? isValid(fileURL: file, signatureBase64: signatureBase64, publicKeyBase64: publicKeyBase64)) ?? false
    }

    public static func verify(data: Data, signatureBase64: String, publicKeyBase64: String) -> Bool {
        guard let rawKey = Data(base64Encoded: publicKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              let sig = Data(base64Encoded: signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey) else {
            return false
        }
        return publicKey.isValidSignature(sig, for: data)
    }
}

// MARK: - SHA-256 Checksums

public enum UpdateChecksums {
    /// Parses `shasum -a 256` output into a file name → lowercase hex digest map.
    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let digest = parts[0].lowercased()
            guard digest.count == 64, digest.allSatisfy(\.isHexDigit) else { continue }
            var fileName = parts[1].trimmingCharacters(in: .whitespaces)
            if fileName.hasPrefix("*") {
                fileName.removeFirst()
            }
            result[fileName] = digest
        }
        return result
    }

    /// Streams the file through SHA-256 and returns the lowercase hex digest.
    public static func sha256(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

public enum AppUpdater {
    public static func currentVersion(in bundle: Bundle = .main) -> String {
        (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    public static func configuredRepository(in bundle: Bundle = .main) -> String? {
        if let env = ProcessInfo.processInfo.environment["CURATARE_GITHUB_REPO"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           Self.isValidRepository(env) {
            return env
        }
        if let repo = (bundle.object(forInfoDictionaryKey: "CuratareRepository") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           Self.isValidRepository(repo) {
            return repo
        }
        return "berkbb/curatare-mac-universal"
    }

    static func isValidRepository(_ repo: String) -> Bool {
        let parts = repo.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return parts.allSatisfy { $0.unicodeScalars.allSatisfy { allowed.contains($0) } }
    }

    /// Sürüm numarası düz bir sürüm metni mi (rakamla başlar; ASCII harf, rakam, nokta, tire, artı). İmzalanan iletiye
    /// girdiği için satır sonu ya da başka bir ayırıcı taşıyan metin kabul edilmez.
    static func isVersionText(_ text: String) -> Bool {
        guard (1...40).contains(text.count), text.first?.isASCII == true, text.first?.isNumber == true else { return false }
        return text.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" || $0 == "+") }
    }

    public static func isReleaseURL(_ url: URL, repository: String, download: Bool) -> Bool {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        let prefix = "/" + repository.lowercased() + (download ? "/releases/download/" : "/releases/")
        return url.standardized.path.lowercased().hasPrefix(prefix)
    }

    public static func check(
        repository: String? = configuredRepository(),
        currentVersion: String = currentVersion(),
        session: URLSession = .shared
    ) async throws -> AppUpdateResult {
        guard let repo = repository, isValidRepository(repo) else { return .unconfigured }
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Curatare-Mac/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 404 {
                return .noReleases(repo: repo)
            }
            if !(200..<300).contains(http.statusCode) {
                throw AppUpdateError.badResponse(http.statusCode)
            }
        }
        let release = try parseRelease(from: data, repository: repo)
        if isNewer(release.version, than: currentVersion) {
            return .updateAvailable(current: currentVersion, latest: release)
        }
        return .upToDate(current: currentVersion)
    }

    public static func parseRelease(from data: Data, repository: String? = nil) throws -> AppRelease {
        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: String
                let digest: String?
            }
            let tag_name: String
            let html_url: String
            let body: String?
            let assets: [Asset]?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let htmlURL = URL(string: payload.html_url) else {
            throw AppUpdateError.invalidPayload
        }
        if let repo = repository, !isReleaseURL(htmlURL, repository: repo, download: false) {
            throw AppUpdateError.invalidPayload
        }
        let tag = payload.tag_name
        guard !tag.isEmpty else { throw AppUpdateError.invalidPayload }
        let version = normalizeVersion(tag)
        guard isVersionText(version) else { throw AppUpdateError.invalidPayload }
        let dmgAsset = payload.assets?.first { $0.name.lowercased().hasSuffix(".dmg") }
        let rawDmgURL = dmgAsset.flatMap { URL(string: $0.browser_download_url) }
        let dmgURL: URL? = {
            guard let url = rawDmgURL else { return nil }
            if let repo = repository, !isReleaseURL(url, repository: repo, download: true) {
                return nil
            }
            return url
        }()
        let sigAsset = dmgAsset.flatMap { dmg in
            payload.assets?.first { $0.name == dmg.name + ".sig" }
        }
        let rawSigURL = sigAsset.flatMap { URL(string: $0.browser_download_url) }
        let sigURL: URL? = {
            guard let url = rawSigURL else { return nil }
            if let repo = repository, !isReleaseURL(url, repository: repo, download: true) {
                return nil
            }
            return url
        }()
        let releaseSigURL: URL? = {
            let asset = dmgAsset.flatMap { dmg in payload.assets?.first { $0.name == dmg.name + ".relsig" } }
            guard let url = asset.flatMap({ URL(string: $0.browser_download_url) }) else { return nil }
            if let repo = repository, !isReleaseURL(url, repository: repo, download: true) {
                return nil
            }
            return url
        }()
        let checksumsURL: URL? = {
            let asset = payload.assets?.first { ["sha256sums.txt", "sha256sums"].contains($0.name.lowercased()) }
            guard let url = asset.flatMap({ URL(string: $0.browser_download_url) }) else { return nil }
            if let repo = repository, !isReleaseURL(url, repository: repo, download: true) {
                return nil
            }
            return url
        }()
        return AppRelease(
            version: version,
            tag: tag,
            htmlURL: htmlURL,
            dmgURL: dmgURL,
            dmgDigest: dmgAsset?.digest,
            signatureURL: sigURL,
            releaseSignatureURL: releaseSigURL,
            checksumsURL: checksumsURL,
            notes: payload.body ?? ""
        )
    }

    public enum VerifiedDownloadError: Error, Equatable, Sendable, LocalizedError {
        case noDownloadURL
        case downloadFailed(Int)
        case missingPublicKey
        case missingVerificationMetadata
        case checksumMismatch(expected: String, actual: String)
        case signatureInvalid

        public var errorDescription: String? {
            switch self {
            case .noDownloadURL:
                return "No verified download asset URL found."
            case .downloadFailed(let status):
                return "HTTP \(status)"
            case .missingPublicKey:
                return "Embedded Ed25519 public key (\(UpdateSignature.publicKeyInfoKey)) is missing."
            case .missingVerificationMetadata:
                return "Release does not include .sig or SHA256SUMS verification metadata."
            case .checksumMismatch(let expected, let actual):
                return "SHA-256 mismatch (expected \(expected.prefix(12))..., got \(actual.prefix(12))...)."
            case .signatureInvalid:
                return "Ed25519 signature verification failed."
            }
        }
    }

    /// Sürüm arşivini geçici bir dosyaya indirir; Ed25519 `.relsig` imzasını (zorunlu) ve varsa SHA-256 özetini (ek denetim)
    /// doğruladıktan sonra hedef klasöre taşır. İmza dosyanın özetiyle birlikte sürüm numarasını da kapsar
    /// (`UpdateSignature.message`): eski bir sürümün imzalı dosyası yeni sürüm diye kabul edilmez. `.relsig` dosyası olmayan
    /// sürüm (yalnızca eski `.sig` taşısa bile) reddedilir.
    /// Dosyayı uygulama kendisi indirdiği için karantina özniteliği taşımaz; bütünlük denetimi yalnızca bu doğrulamadır.
    public static func downloadAndVerify(
        release: AppRelease,
        destinationDirectory: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory,
        publicKeyOverride: String? = nil,
        session: URLSession = .shared
    ) async throws -> VerifiedUpdateResult {
        guard let downloadURL = release.dmgURL else {
            throw VerifiedDownloadError.noDownloadURL
        }
        // Sürüme bağlı Ed25519 imzası zorunludur; yalnızca `SHA256SUMS.txt` ya da eski `.sig` taşıyan sürüm indirilmeden reddedilir.
        guard let signatureURL = release.releaseSignatureURL else {
            throw VerifiedDownloadError.missingVerificationMetadata
        }
        // Dosya adı adresin son bileşenidir ve yanıttan gelir: "..", "." ya da "/" (%2F) içeren bir ad geçici klasörün ya da
        // hedef klasörün dışını gösterebilirdi; hiçbir istek yapılmadan reddedilir.
        if let name = release.dmgURL?.lastPathComponent, name.isEmpty || name == "." || name == ".." || name.contains("/") {
            throw VerifiedDownloadError.noDownloadURL
        }
        guard isVersionText(release.version) else {
            throw VerifiedDownloadError.signatureInvalid
        }
        guard let publicKey = publicKeyOverride ?? UpdateSignature.bundledPublicKey, !publicKey.isEmpty else {
            throw VerifiedDownloadError.missingPublicKey
        }

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("CuratareUpdate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let (archiveTempURL, archiveResponse) = try await session.download(from: downloadURL)
        let archiveStatus = (archiveResponse as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(archiveStatus) else {
            try? fm.removeItem(at: archiveTempURL)
            throw VerifiedDownloadError.downloadFailed(archiveStatus)
        }

        let fileName = downloadURL.lastPathComponent
        let stagedFileURL = stagingDir.appendingPathComponent(fileName)
        if fm.fileExists(atPath: stagedFileURL.path) {
            try fm.removeItem(at: stagedFileURL)
        }
        try fm.moveItem(at: archiveTempURL, to: stagedFileURL)

        let actualSHA = try UpdateChecksums.sha256(of: stagedFileURL)
        var checksumVerified = false
        var signatureVerified = false

        if let checksumsURL = release.checksumsURL {
            let (sumData, sumResponse) = try await session.data(from: checksumsURL)
            let sumStatus = (sumResponse as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(sumStatus) else {
                throw VerifiedDownloadError.downloadFailed(sumStatus)
            }
            let table = UpdateChecksums.parse(String(decoding: sumData, as: UTF8.self))
            guard let expectedSHA = table[fileName] ?? table["./\(fileName)"] else {
                throw VerifiedDownloadError.checksumMismatch(expected: "missing", actual: actualSHA)
            }
            guard expectedSHA.caseInsensitiveCompare(actualSHA) == .orderedSame else {
                throw VerifiedDownloadError.checksumMismatch(expected: expectedSHA, actual: actualSHA)
            }
            checksumVerified = true
        }

        let (sigData, sigResponse) = try await session.data(from: signatureURL)
        let sigStatus = (sigResponse as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(sigStatus) else {
            throw VerifiedDownloadError.downloadFailed(sigStatus)
        }
        let sigText = String(decoding: sigData, as: UTF8.self)
        let isValid = UpdateSignature.isValid(
            version: release.version, sha256: actualSHA, signatureBase64: sigText, publicKeyBase64: publicKey
        )
        guard isValid else {
            throw VerifiedDownloadError.signatureInvalid
        }
        signatureVerified = true

        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let finalURL = destinationDirectory.appendingPathComponent(fileName)
        if fm.fileExists(atPath: finalURL.path) {
            try fm.removeItem(at: finalURL)
        }
        try fm.moveItem(at: stagedFileURL, to: finalURL)

        AppLog.shared.info(.update, "Verified update downloaded to \(finalURL.path)", detail: "SHA-256: \(actualSHA), Ed25519: \(signatureVerified)")
        return VerifiedUpdateResult(
            fileURL: finalURL,
            sha256: actualSHA,
            signatureVerified: signatureVerified,
            checksumVerified: checksumVerified
        )
    }

    public static func normalizeVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        return s
    }

    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = normalizeVersion(candidate).split(separator: ".").map { Int($0) ?? 0 }
        let b = normalizeVersion(current).split(separator: ".").map { Int($0) ?? 0 }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
