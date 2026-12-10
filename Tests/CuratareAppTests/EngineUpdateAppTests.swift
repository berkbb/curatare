// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Curatare
@testable import CuratareCore

/// Mole denetimi ve kurulumu sahte sonuçlarla sınanır: ağa çıkılmaz, kullanıcının Kitaplık klasörüne yazılmaz.
@MainActor
@Suite("Mole and Curatare update feedback")
struct EngineUpdateAppTests {
    private func makeModel(_ defaults: UserDefaults, home: URL) -> AppModel {
        let settings = AppSettings(defaults: defaults)
        settings.language = .en
        return AppModel(settings: settings, log: AppLog(directory: nil), homeDirectoryURL: home, startBackgroundWatchers: false)
    }

    private func tempHome() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("curatare-engineupdate-\(UUID().uuidString)", isDirectory: true)
    }

    private func release(_ version: String) -> AppRelease {
        let page = URL(string: "https://github.com/berkbb/curatare/releases/tag/v\(version)")!
        return AppRelease(version: version, tag: "v\(version)", htmlURL: page, dmgURL: page, signatureURL: page, notes: "")
    }

    @Test("Interactive Mole check: a newer version offers Install and Cancel with both versions")
    func interactiveCheckOffersInstall() async {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let home = tempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let model = makeModel(defaults, home: home)

        await model.checkMoleUpdate(interactive: true) { _ in
            .updateAvailable(current: "1.0.0", latest: "1.2.0", source: nil)
        }
        #expect(model.engineUpdateState == .available(latest: "1.2.0"))
        let alert = model.alertItem
        #expect(alert?.title == model.L(.menuCheckMoleUpdates))
        #expect(alert?.message == model.LF(.moleUpdateAlertAvailable, "1.2.0", "1.0.0"))
        #expect(alert?.actionTitle == model.L(.updateInstall))
        #expect(alert?.action != nil)
        // Eylem gerçek kurulumu başlatacağı için burada çağrılmaz.
    }

    @Test("Interactive Mole check: up to date shows a single OK alert")
    func interactiveCheckUpToDate() async {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let home = tempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let model = makeModel(defaults, home: home)

        await model.checkMoleUpdate(interactive: true) { _ in .upToDate(version: "1.2.0") }
        #expect(model.engineUpdateState == .upToDate("1.2.0"))
        #expect(model.alertItem?.title == model.L(.menuCheckMoleUpdates))
        #expect(model.alertItem?.message == model.LF(.moleUpdateAlertUpToDate, "1.2.0"))
        #expect(model.alertItem?.actionTitle == nil)
        #expect(model.alertItem?.action == nil)
    }

    @Test("Interactive Mole check: a failure shows a single OK failure alert; a known engine version still falls back to up to date")
    func interactiveCheckFailure() async {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let home = tempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let model = makeModel(defaults, home: home)

        model.engineInfo = nil
        await model.checkMoleUpdate(interactive: true) { _ in
            throw EngineError.failed(code: 1, message: "offline")
        }
        #expect(model.engineUpdateState == .failed("offline"))
        #expect(model.alertItem?.title == model.L(.updateFailedTitle))
        #expect(model.alertItem?.message == model.LF(.moleUpdateAlertFailed, "offline"))
        #expect(model.alertItem?.action == nil)

        model.alertItem = nil
        model.engineInfo = EngineInfo(url: home.appendingPathComponent("mole"), version: "1.1.0", source: .bundled)
        await model.checkMoleUpdate(interactive: true) { _ in
            throw EngineError.failed(code: 1, message: "offline")
        }
        #expect(model.engineUpdateState == .upToDate("1.1.0"))
        #expect(model.alertItem?.message == model.LF(.moleUpdateAlertUpToDate, "1.1.0"))
    }

    @Test("Silent Mole check only updates state; a check already running is not started again")
    func silentCheckAndReentryGuard() async {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let home = tempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let model = makeModel(defaults, home: home)

        await model.checkMoleUpdate(interactive: false) { _ in
            .updateAvailable(current: "1.0.0", latest: "1.2.0", source: nil)
        }
        #expect(model.engineUpdateState == .available(latest: "1.2.0"))
        #expect(model.alertItem == nil)
        #expect(model.toastMessage == nil)

        model.engineUpdateState = .checking
        await model.checkMoleUpdate(interactive: true) { _ in
            Issue.record("a second check started while one was running")
            return .upToDate(version: "1.2.0")
        }
        #expect(model.engineUpdateState == .checking)
        #expect(model.alertItem == nil)
    }

    @Test("Mole install: success shows a toast, failure shows an alert with the reason")
    func installFeedback() async {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let home = tempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let model = makeModel(defaults, home: home)

        await model.installMoleUpdate(force: true) { force in
            #expect(force)
            return .installed(version: "1.2.0", path: home.path)
        }
        #expect(model.engineUpdateState == .installed("1.2.0"))
        #expect(model.toastMessage == model.LF(.updateInstalled, "1.2.0"))
        #expect(model.alertItem == nil)

        model.toastMessage = nil
        await model.installMoleUpdate(force: true) { _ in
            throw EngineError.failed(code: 2, message: "checksum mismatch")
        }
        #expect(model.engineUpdateState == .failed("checksum mismatch"))
        #expect(model.alertItem?.title == model.L(.updateFailedTitle))
        #expect(model.alertItem?.message == "checksum mismatch")
        #expect(model.alertItem?.action == nil)
        #expect(model.toastMessage == nil)
    }

    @Test("Update banners: none before a check, Later hides only that version, a newer one shows again")
    func bannerVisibility() async {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let home = tempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let model = makeModel(defaults, home: home)

        #expect(model.engineUpdateBannerVersion == nil)
        #expect(model.appUpdateBannerRelease == nil)

        await model.checkMoleUpdate { _ in .updateAvailable(current: "1.0.0", latest: "1.2.0", source: nil) }
        #expect(model.engineUpdateBannerVersion == "1.2.0")
        model.dismissEngineUpdateBanner("1.2.0")
        #expect(model.engineUpdateBannerVersion == nil)
        #expect(model.dismissedUpdateBanners == ["engine 1.2.0"])

        await model.checkMoleUpdate { _ in .updateAvailable(current: "1.0.0", latest: "1.3.0", source: nil) }
        #expect(model.engineUpdateBannerVersion == "1.3.0")

        model.appUpdateUIState = .available(latest: release("9.9.0"))
        #expect(model.appUpdateBannerRelease?.version == "9.9.0")
        model.dismissAppUpdateBanner(release("9.9.0"))
        #expect(model.appUpdateBannerRelease == nil)
        // Curatare şeridini kapatmak Mole şeridini etkilemez.
        #expect(model.engineUpdateBannerVersion == "1.3.0")

        model.appUpdateUIState = .available(latest: release("9.9.1"))
        #expect(model.appUpdateBannerRelease?.version == "9.9.1")
    }

    @Test("Update banners: the Curatare banner leaves once the download is verified")
    func appBannerLeavesWhenVerified() {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let home = tempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let model = makeModel(defaults, home: home)

        model.appUpdateUIState = .available(latest: release("9.9.0"))
        model.updateDownloadState = .downloading
        #expect(model.appUpdateBannerRelease?.version == "9.9.0")
        model.updateDownloadState = .verified(VerifiedUpdateResult(
            fileURL: home.appendingPathComponent("Curatare-9.9.0.dmg"),
            sha256: String(repeating: "0", count: 64),
            signatureVerified: true,
            checksumVerified: true
        ))
        #expect(model.appUpdateBannerRelease == nil)
    }

    @Test("Update wording: permanent consent refusal and check-then-offer menu items in all three languages")
    func updateWording() {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        let expected: [(AppLanguage, String, String, String)] = [
            (.en, "Don't Check", "Check for Mole Updates…", "Check for Curatare Updates…"),
            (.tr, "Denetleme", "Mole Güncellemelerini Denetle…", "Curatare Güncellemelerini Denetle…"),
            (.ro, "Nu verifica", "Caută actualizări Mole…", "Caută actualizări Curatare…")
        ]
        for (language, deny, mole, app) in expected {
            settings.language = language
            #expect(settings.L(.consentDeny) == deny)
            #expect(settings.L(.menuCheckMoleUpdates) == mole)
            #expect(settings.L(.menuCheckAppUpdates) == app)
        }
    }
}
