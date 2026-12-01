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
        from: json(["Curatare-9.9.0.dmg", "Curatare-9.9.0.dmg.sig", "SHA256SUMS.txt"]), repository: repository
    )
    #expect(release.dmgURL?.lastPathComponent == "Curatare-9.9.0.dmg")
    #expect(release.signatureURL?.lastPathComponent == "Curatare-9.9.0.dmg.sig")
    #expect(release.checksumsURL?.lastPathComponent == "SHA256SUMS.txt")
    #expect(release.canDownloadAndVerify)

    let bare = try AppUpdater.parseRelease(from: json(["Curatare-9.9.0.dmg"]), repository: repository)
    #expect(bare.signatureURL == nil && bare.checksumsURL == nil)
    #expect(!bare.canDownloadAndVerify)

    // Yalnızca SHA256SUMS taşıyan sürüm uygulama içinde indirilemez: Ed25519 imzası zorunludur.
    let checksumOnly = try AppUpdater.parseRelease(from: json(["Curatare-9.9.0.dmg", "SHA256SUMS.txt"]), repository: repository)
    #expect(checksumOnly.checksumsURL != nil && checksumOnly.signatureURL == nil)
    #expect(!checksumOnly.canDownloadAndVerify)
}

/// Ağ yerine sabit yanıtlar döndürür; yalnızca `updateDownloadIsVerifiedBeforeItReachesTheDestination` kullanır.
private final class MockUpdateURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responses: [URL: (status: Int, body: Data)] = [:]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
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
    let signature = Data(try key.signature(for: payload).base64EncodedString().utf8)
    let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    let checksums = Data("\(digest)  Curatare-9.9.0.dmg\n".utf8)

    let base = "https://github.com/\(repository)/releases/download/v9.9.0/"
    let dmgURL = URL(string: base + "Curatare-9.9.0.dmg")!
    let sigURL = URL(string: base + "Curatare-9.9.0.dmg.sig")!
    let sumURL = URL(string: base + "SHA256SUMS.txt")!
    func release(dmg: URL? = dmgURL, sig: URL? = sigURL, sums: URL? = sumURL) -> AppRelease {
        AppRelease(version: "9.9.0", tag: "v9.9.0", htmlURL: dmgURL, dmgURL: dmg, signatureURL: sig, checksumsURL: sums, notes: "")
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

    // İmzasız sürüm: arşiv ve SHA256SUMS tutarlı olsa bile (ikisini de sürümü yayımlayan üretebilir) reddedilir.
    MockUpdateURLProtocol.responses = [dmgURL: (200, payload), sumURL: (200, checksums)]
    await expectRejected(.missingVerificationMetadata, release(sig: nil))
    await expectRejected(.noDownloadURL, release(dmg: nil))
}
