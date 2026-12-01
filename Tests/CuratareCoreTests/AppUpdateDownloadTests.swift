// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Foundation
import Testing
@testable import CuratareCore

private let repository = "berkbb/curatare-mac-universal"

@Test func parseFindsTheSignatureAndChecksumAssets() throws {
    func json(_ assets: [String]) -> Data {
        let assetObjects = assets.map {
            ["name": $0, "browser_download_url": "https://github.com/\(repository)/releases/download/v9.9.0/\($0)"]
        }
        let object: [String: Any] = [
            "tag_name": "v9.9.0", "html_url": "https://github.com/\(repository)/releases/tag/v9.9.0", "assets": assetObjects,
        ]
        return try! JSONSerialization.data(withJSONObject: object)
    }
    let release = try AppUpdater.parseRelease(
        from: json(["Curatare-9.9.0.dmg", "Curatare-9.9.0.dmg.sig", "Curatare-9.9.0.dmg.relsig", "SHA256SUMS.txt"]),
        repository: repository
    )
    #expect(release.dmgURL?.lastPathComponent == "Curatare-9.9.0.dmg")
    #expect(release.signatureURL?.lastPathComponent == "Curatare-9.9.0.dmg.sig")
    #expect(release.releaseSignatureURL?.lastPathComponent == "Curatare-9.9.0.dmg.relsig")
    #expect(release.checksumsURL?.lastPathComponent == "SHA256SUMS.txt")
    #expect(release.canDownloadAndVerify)

    let bare = try AppUpdater.parseRelease(from: json(["Curatare-9.9.0.dmg"]), repository: repository)
    #expect(bare.signatureURL == nil && bare.releaseSignatureURL == nil && bare.checksumsURL == nil)
    #expect(!bare.canDownloadAndVerify)

    // Yalnızca SHA256SUMS taşıyan sürüm uygulama içinde indirilemez: Ed25519 imzası zorunludur.
    let checksumOnly = try AppUpdater.parseRelease(from: json(["Curatare-9.9.0.dmg", "SHA256SUMS.txt"]), repository: repository)
    #expect(checksumOnly.checksumsURL != nil && checksumOnly.signatureURL == nil)
    #expect(!checksumOnly.canDownloadAndVerify)

    // Yalnızca eski `.sig` taşıyan sürüm de indirilemez: sürüme bağlı `.relsig` zorunludur.
    let legacyOnly = try AppUpdater.parseRelease(
        from: json(["Curatare-9.9.0.dmg", "Curatare-9.9.0.dmg.sig", "SHA256SUMS.txt"]), repository: repository
    )
    #expect(legacyOnly.signatureURL != nil && legacyOnly.releaseSignatureURL == nil)
    #expect(!legacyOnly.canDownloadAndVerify)
    // Başka bir dosyanın `.relsig` imzası bu DMG'nin imzası sayılmaz.
    let foreign = try AppUpdater.parseRelease(from: json(["Curatare-9.9.0.dmg", "Other.dmg.relsig"]), repository: repository)
    #expect(foreign.releaseSignatureURL == nil)
}

@Test func releaseTagMustBePlainVersionText() {
    func json(_ tag: String) -> Data {
        let object: [String: Any] = [
            "tag_name": tag, "html_url": "https://github.com/\(repository)/releases/tag/v9.9.0", "assets": [[String: Any]](),
        ]
        return try! JSONSerialization.data(withJSONObject: object)
    }
    #expect((try? AppUpdater.parseRelease(from: json("v9.9.0"), repository: repository))?.version == "9.9.0")
    #expect((try? AppUpdater.parseRelease(from: json("1.2.3-beta+4"), repository: repository)) != nil)
    for tag in ["v9.9.0\n1.0.0", "release", "v", "9.9.0 x", "9.9.0/..", String(repeating: "1", count: 41)] {
        #expect(throws: AppUpdateError.invalidPayload) { try AppUpdater.parseRelease(from: json(tag), repository: repository) }
    }
}

@Test func releaseSignatureCoversTheVersionAndTheDigest() throws {
    let key = Curve25519.Signing.PrivateKey()
    let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
    let digest = String(repeating: "ab", count: 32)
    #expect(UpdateSignature.message(version: "9.9.0", sha256: digest.uppercased())
        == Data("curatare-update-v1\n9.9.0\n\(digest)\n".utf8))
    let signature = try key.signature(for: UpdateSignature.message(version: "9.9.0", sha256: digest)).base64EncodedString()
    #expect(UpdateSignature.isValid(version: "9.9.0", sha256: digest, signatureBase64: signature + "\n", publicKeyBase64: publicKey))
    #expect(!UpdateSignature.isValid(version: "9.9.1", sha256: digest, signatureBase64: signature, publicKeyBase64: publicKey))
    #expect(!UpdateSignature.isValid(
        version: "9.9.0", sha256: String(repeating: "cd", count: 32), signatureBase64: signature, publicKeyBase64: publicKey
    ))
}

/// Paketleme ve yayım betikleri iki imzayı da üretir ve yükler; betiğin imzaladığı ileti uygulamanınkiyle aynıdır.
@Test func releaseScriptsProduceBothSignatures() throws {
    let scripts = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Scripts")
    func text(_ name: String) throws -> String { try String(contentsOf: scripts.appendingPathComponent(name), encoding: .utf8) }

    let signing = try text("update_signing.swift")
    #expect(signing.contains("Data(\"\(UpdateSignature.messagePrefix)\\n\\(version)\\n\\(digest)\\n\".utf8)"))
    #expect(signing.contains("case (\"sign-release\", let args) where args.count == 2:"))
    #expect(signing.contains("case (\"verify-release\", let args) where args.count == 4:"))
    #expect(signing.contains("case (\"sign\", let args) where args.count == 1:"))
    #expect(signing.contains("case (\"verify\", let args) where args.count == 3:"))

    let package = try text("package.sh")
    #expect(package.contains("sign \"$DMG_PATH\" > \"$DMG_PATH.sig\""))
    #expect(package.contains("verify \"$DMG_PATH\" \"$(cat \"$DMG_PATH.sig\")\" \"$APP_PUBLIC_KEY\""))
    #expect(package.contains("sign-release \"$VERSION\" \"$DMG_PATH\" > \"$DMG_PATH.relsig\""))
    #expect(package.contains("verify-release \"$VERSION\" \"$DMG_PATH\" \"$(cat \"$DMG_PATH.relsig\")\" \"$APP_PUBLIC_KEY\""))
    #expect(package.contains("(cd \"$DIST\" && shasum -a 256 \"$NAME.dmg\" > SHA256SUMS.txt)"))

    let release = try text("release.sh")
    #expect(release.contains("ASSETS=(\"dist/$NAME.dmg\" \"dist/SHA256SUMS.txt\" \"dist/$NAME.dmg.sig\" \"dist/$NAME.dmg.relsig\")"))
    #expect(release.contains("for asset in \"${ASSETS[@]}\"; do [ -f \"$asset\" ] || fail \"$asset oluşmadı\"; done"))
    // Uzun sürüm notu: etiketten önce kısaltılır ve CHANGELOG.md'nin o etiketteki hâline bağlanır.
    let limit = try #require(release.range(of: "if [ \"$(wc -c < \"$NOTES\")\" -gt 120000 ]; then"))
    let footer = try #require(release.range(of: "cat >> \"$NOTES\" <<'EOF'"))
    let tagging = try #require(release.range(of: "run git tag -a"))
    #expect(limit.lowerBound < footer.lowerBound && footer.lowerBound < tagging.lowerBound)
    #expect(release.contains("https://github.com/%s/blob/%s/CHANGELOG.md"))
    #expect(release.contains("\"$VERSION\" \"$VERSION\" \"$REPO\" \"$TAG\" > \"$NOTES\""))
}

/// Ağ yerine sabit yanıtlar döndürür; yalnızca `updateDownloadIsVerifiedBeforeItReachesTheDestination` kullanır.
private final class MockUpdateURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responses: [URL: (status: Int, body: Data)] = [:]
    nonisolated(unsafe) static var requested: [URL] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        Self.requested.append(url)
        let entry = Self.responses[url] ?? (404, Data())
        let response = HTTPURLResponse(url: url, statusCode: entry.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: entry.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Test func updateDownloadIsVerifiedBeforeItReachesTheDestination() async throws {
    let key = Curve25519.Signing.PrivateKey()
    let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
    let payload = Data("curatare-verified-dmg-payload".utf8)
    let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    func releaseSignature(_ version: String) throws -> Data {
        Data(try key.signature(for: UpdateSignature.message(version: version, sha256: digest)).base64EncodedString().utf8)
    }
    let signature = try releaseSignature("9.9.0")
    // Yalnızca dosyayı kapsayan eski tür imza (`.dmg.sig`).
    let legacySignature = Data(try key.signature(for: payload).base64EncodedString().utf8)
    let checksums = Data("\(digest)  Curatare-9.9.0.dmg\n".utf8)

    let base = "https://github.com/\(repository)/releases/download/v9.9.0/"
    let dmgURL = URL(string: base + "Curatare-9.9.0.dmg")!
    let sigURL = URL(string: base + "Curatare-9.9.0.dmg.relsig")!
    let legacySigURL = URL(string: base + "Curatare-9.9.0.dmg.sig")!
    let sumURL = URL(string: base + "SHA256SUMS.txt")!
    func release(
        version: String = "9.9.0", dmg: URL? = dmgURL, legacySig: URL? = legacySigURL, sig: URL? = sigURL, sums: URL? = sumURL
    ) -> AppRelease {
        AppRelease(
            version: version, tag: "v\(version)", htmlURL: dmgURL, dmgURL: dmg, signatureURL: legacySig,
            releaseSignatureURL: sig, checksumsURL: sums, notes: ""
        )
    }
    let full = release()

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockUpdateURLProtocol.self]
    let session = URLSession(configuration: configuration)
    let destination = FileManager.default.temporaryDirectory.appendingPathComponent("curatare-update-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: destination) }
    let finalPath = destination.appendingPathComponent("Curatare-9.9.0.dmg").path

    func verify(_ release: AppRelease, key: String? = publicKey) async throws -> VerifiedUpdateResult {
        try await AppUpdater.downloadAndVerify(
            release: release, destinationDirectory: destination, publicKeyOverride: key, session: session
        )
    }
    func expectRejected(_ expected: AppUpdater.VerifiedDownloadError?, _ release: AppRelease, key: String? = publicKey) async {
        try? FileManager.default.removeItem(at: destination)
        do {
            _ = try await verify(release, key: key)
            Issue.record("the download was accepted")
        } catch let error as AppUpdater.VerifiedDownloadError {
            if let expected { #expect(error == expected) }
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        // Doğrulanmayan dosya hedef klasöre hiç ulaşmamalı.
        #expect(!FileManager.default.fileExists(atPath: finalPath))
    }

    // Geçerli SHA-256 + Ed25519
    MockUpdateURLProtocol.responses = [dmgURL: (200, payload), sigURL: (200, signature), sumURL: (200, checksums)]
    let verified = try await verify(full)
    #expect(verified.signatureVerified && verified.checksumVerified)
    #expect(verified.sha256 == digest)
    #expect(try Data(contentsOf: verified.fileURL) == payload)

    // Sürüme bağlılık: 1.0.0 için imzalanmış aynı dosya 9.9.9 diye sunulursa reddedilir; 9.9.9 için imzalanınca kabul edilir.
    MockUpdateURLProtocol.responses[sigURL] = (200, try releaseSignature("1.0.0"))
    await expectRejected(.signatureInvalid, release(version: "9.9.9"))
    await expectRejected(.signatureInvalid, full)
    MockUpdateURLProtocol.responses[sigURL] = (200, try releaseSignature("9.9.9"))
    #expect(try await verify(release(version: "9.9.9")).signatureVerified)
    // Eski tür imza `.relsig` adıyla sunulsa da geçmez; düz sürüm metni olmayan sürüm hiç indirilmez.
    MockUpdateURLProtocol.responses[sigURL] = (200, legacySignature)
    await expectRejected(.signatureInvalid, full)
    MockUpdateURLProtocol.responses[sigURL] = (200, signature)
    await expectRejected(.signatureInvalid, release(version: "9.9.0\n1.0.0"))

    // Değiştirilmiş arşiv: özet tutmaz.
    MockUpdateURLProtocol.responses[dmgURL] = (200, Data("tampered".utf8))
    await expectRejected(nil, full)
    // Özet dosyası da saldırganın elindeyse imza yine reddeder.
    let tamperedDigest = SHA256.hash(data: Data("tampered".utf8)).map { String(format: "%02x", $0) }.joined()
    MockUpdateURLProtocol.responses[sumURL] = (200, Data("\(tamperedDigest)  Curatare-9.9.0.dmg\n".utf8))
    await expectRejected(.signatureInvalid, full)

    // Başka bir anahtarla atılmış imza ve gömülü anahtarın eksikliği.
    MockUpdateURLProtocol.responses = [dmgURL: (200, payload), sigURL: (200, signature), sumURL: (200, checksums)]
    await expectRejected(.signatureInvalid, full, key: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString())
    await expectRejected(.missingPublicKey, full, key: "")

    // Özet tablosunda dosya yoksa, HTTP hatasında ve doğrulama dosyası hiç yoksa indirme reddedilir.
    MockUpdateURLProtocol.responses[sumURL] = (200, Data("\(digest)  Other.dmg\n".utf8))
    await expectRejected(.checksumMismatch(expected: "missing", actual: digest), full)
    MockUpdateURLProtocol.responses[sumURL] = (200, checksums)
    MockUpdateURLProtocol.responses[sigURL] = (500, Data())
    await expectRejected(.downloadFailed(500), full)
    MockUpdateURLProtocol.responses[dmgURL] = (404, Data())
    await expectRejected(.downloadFailed(404), full)
    await expectRejected(.missingVerificationMetadata, release(sig: nil, sums: nil))
    // Adresin son bileşeni klasör dışını gösteren bir ad veriyorsa hiçbir istek yapılmadan reddedilir.
    await expectRejected(.noDownloadURL, release(dmg: URL(string: base + "..%2F..%2Fx.dmg")!))

    // İmzasız sürüm: arşiv ve SHA256SUMS tutarlı olsa bile (ikisini de sürümü yayımlayan üretebilir) reddedilir.
    MockUpdateURLProtocol.responses = [dmgURL: (200, payload), sumURL: (200, checksums)]
    await expectRejected(.missingVerificationMetadata, release(sig: nil))

    // Yalnızca eski `.sig` taşıyan sürüm: imza geçerli olsa bile hiçbir şey indirilmeden reddedilir.
    MockUpdateURLProtocol.requested = []
    MockUpdateURLProtocol.responses = [dmgURL: (200, payload), legacySigURL: (200, legacySignature), sumURL: (200, checksums)]
    await expectRejected(.missingVerificationMetadata, release(sig: nil))
    #expect(MockUpdateURLProtocol.requested.isEmpty)
    await expectRejected(.noDownloadURL, release(dmg: nil))
}
