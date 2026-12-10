// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Curatare
@testable import CuratareCore

@MainActor
@Test func failedUpdateVerificationIsReportedAndNothingIsOpened() async throws {
    let (defaults, cleanup) = TestDefaults.make()
    defer { cleanup() }
    let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("curatare-appupdate-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }
    let model = AppModel(
        settings: AppSettings(defaults: defaults),
        log: AppLog(directory: nil),
        homeDirectoryURL: tempRoot,
        startBackgroundWatchers: false
    )
    let page = URL(string: "https://github.com/berkbb/curatare/releases/tag/v9.9.0")!
    let release = AppRelease(version: "9.9.0", tag: "v9.9.0", htmlURL: page, dmgURL: page, signatureURL: page, notes: "")

    await model.downloadAndVerifyAppUpdate(release: release) { _ in
        throw AppUpdater.VerifiedDownloadError.signatureInvalid
    }
    guard case .failed(let detail) = model.updateDownloadState else {
        Issue.record("expected a failed download state, got \(model.updateDownloadState)")
        return
    }
    #expect(detail == AppUpdater.VerifiedDownloadError.signatureInvalid.localizedDescription)
    #expect(model.alertItem?.message.contains(detail) == true)
    #expect(model.alertItem?.title == model.L(.updateFailedTitle))
    #expect(model.alertItem?.action == nil)

    // Sürüm bilinmiyorsa hiçbir şey indirilmez.
    model.updateDownloadState = .idle
    await model.downloadAndVerifyAppUpdate { _ in
        Issue.record("a download started without an available release")
        throw AppUpdater.VerifiedDownloadError.noDownloadURL
    }
    #expect(model.updateDownloadState == .idle)
}
