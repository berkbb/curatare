// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CuratareCore
import Foundation
import Observation

// MARK: - Mole Motoru ve GitHub Güncelleyicisi

extension AppModel {
    public func refreshEngine() async {
        let custom = settings.customEnginePath.isEmpty ? nil : settings.customEnginePath
        let info = await EngineLocator.inspect(customPath: custom)
        self.engineInfo = info
        if let info {
            log.info(.engine, "Mole engine ready (\(info.version))", detail: info.url.path)
        } else {
            log.warning(.engine, "Mole engine not found")
        }
    }

    /// Mole sürümünü denetler. `interactive` iken (menü ve ana penceredeki düğme) sonuç bir uyarıyla bildirilir: yeni
    /// sürümde kurma düğmesi ve Vazgeç, güncelse ya da denetim başarısızsa yalnızca Tamam. Sessiz denetim yalnızca durumu
    /// günceller. `check` testlerde ağa çıkmadan sonucu verir.
    public func checkMoleUpdate(
        interactive: Bool = false,
        using check: (String?) async throws -> EngineUpdateResult = { try await EngineUpdater.check(currentVersion: $0) }
    ) async {
        guard engineUpdateState != .checking else { return }
        engineUpdateState = .checking
        do {
            let res = try await check(engineInfo?.version)
            switch res {
            case .upToDate(let version):
                engineUpdateState = .upToDate(version)
                if interactive {
                    alertItem = AlertItem(title: L(.menuCheckMoleUpdates), message: LF(.moleUpdateAlertUpToDate, version))
                }
            case .updateAvailable(let current, let latest, _):
                engineUpdateState = .available(latest: latest)
                if interactive {
                    alertItem = AlertItem(
                        title: L(.menuCheckMoleUpdates),
                        message: LF(.moleUpdateAlertAvailable, latest, current ?? engineVersionText),
                        actionTitle: L(.updateInstall),
                        action: { [weak self] in
                            Task { @MainActor in
                                await self?.installMoleUpdate(force: true)
                            }
                        },
                        cancelTitle: L(.buttonCancel),
                        cancelAction: {}
                    )
                }
            case .installed(let version, _):
                engineUpdateState = .installed(version)
            }
        } catch {
            if let version = engineInfo?.version, !version.isEmpty {
                engineUpdateState = .upToDate(version)
                if interactive {
                    alertItem = AlertItem(title: L(.menuCheckMoleUpdates), message: LF(.moleUpdateAlertUpToDate, version))
                }
                log.info(.update, "Mole update check fallback, using current version", detail: version)
            } else {
                let msg = (error as? EngineError).map {
                    switch $0 {
                    case .failed(_, let m): return m
                    default: return "\($0)"
                    }
                } ?? error.localizedDescription
                engineUpdateState = .failed(msg)
                if interactive {
                    alertItem = AlertItem(title: L(.updateFailedTitle), message: LF(.moleUpdateAlertFailed, msg))
                }
                log.error(.update, "Mole update check failed", detail: msg)
            }
        }
    }

    /// Mole'u GitHub'dan kurar. Başarıda bildirim (toast), hatada nedeniyle bir uyarı gösterilir.
    /// `install` testlerde ağa ve kullanıcının Kitaplık klasörüne dokunmadan sonucu verir.
    public func installMoleUpdate(
        force: Bool = false,
        using install: (Bool) async throws -> EngineUpdateResult = { try await EngineUpdater.install(force: $0) }
    ) async {
        engineUpdateState = .installing
        do {
            let res = try await install(force)
            await refreshEngine()
            switch res {
            case .installed(let version, _):
                engineUpdateState = .installed(version)
                showToast(LF(.updateInstalled, version))
                log.info(.update, "Mole updated from GitHub", detail: version)
            case .upToDate(let version):
                engineUpdateState = .upToDate(version)
            case .updateAvailable(_, let latest, _):
                engineUpdateState = .available(latest: latest)
            }
        } catch {
            let msg = (error as? EngineError).map {
                switch $0 {
                case .failed(_, let m): return m
                default: return "\($0)"
                }
            } ?? error.localizedDescription
            engineUpdateState = .failed(msg)
            alertItem = AlertItem(title: L(.updateFailedTitle), message: msg)
            log.error(.update, "Mole update installation failed", detail: msg)
        }
    }

    public func checkAppUpdate(interactive: Bool = false) async {
        guard appUpdateUIState != .checking else { return }
        appUpdateUIState = .checking
        guard let repo = AppUpdater.configuredRepository() else {
            appUpdateUIState = .unconfigured
            let msg = L(.appUpdateAlertUnconfigured)
            if interactive {
                showToast(msg)
                alertItem = AlertItem(
                    title: L(.menuCheckAppUpdates),
                    message: msg
                )
            }
            return
        }
        do {
            let result = try await AppUpdater.check(repository: repo)
            appUpdateState = result
            switch result {
            case .upToDate(let v):
                appUpdateUIState = .upToDate(v)
                if interactive {
                    let msg = LF(.appUpdateAlertUpToDate, v)
                    showToast(msg)
                    alertItem = AlertItem(
                        title: L(.menuCheckAppUpdates),
                        message: msg
                    )
                }
            case .updateAvailable(_, let release):
                appUpdateUIState = .available(latest: release)
                if interactive {
                    let msg = LF(.appUpdateAlertAvailable, release.version)
                    showToast(msg)
                    alertItem = AlertItem(
                        title: L(.menuCheckAppUpdates),
                        message: msg,
                        actionTitle: L(release.canDownloadAndVerify ? .appUpdateDownloadAndVerify : .appUpdateDownload),
                        action: { [weak self] in
                            Task { @MainActor in
                                if release.canDownloadAndVerify {
                                    await self?.downloadAndVerifyAppUpdate(release: release)
                                } else {
                                    self?.openAppDownload()
                                }
                            }
                        },
                        cancelTitle: L(.buttonCancel),
                        cancelAction: {}
                    )
                }
            case .noReleases(let r):
                appUpdateUIState = .noReleases(repo: r)
                let msg = L(.appUpdateNoReleases)
                if interactive {
                    showToast(msg)
                    alertItem = AlertItem(
                        title: L(.menuCheckAppUpdates),
                        message: msg
                    )
                }
                log.warning(.update, "Curatare update check: no public release found on GitHub yet", detail: r)
            case .unconfigured:
                appUpdateUIState = .unconfigured
                let msg = L(.appUpdateAlertUnconfigured)
                if interactive {
                    showToast(msg)
                    alertItem = AlertItem(
                        title: L(.menuCheckAppUpdates),
                        message: msg
                    )
                }
            }
        } catch {
            let msg = error.localizedDescription
            appUpdateUIState = .failed(msg)
            if interactive {
                let alertMsg = LF(.appUpdateAlertFailed, msg)
                showToast(alertMsg)
                alertItem = AlertItem(
                    title: L(.menuCheckAppUpdates),
                    message: alertMsg
                )
            }
            log.warning(.update, "Curatare update check failed: \(AppLog.describe(error).kind)", detail: msg)
        }
    }

    public func openAppDownload() {
        guard case .available(let release) = appUpdateUIState else {
            NSWorkspace.shared.open(AppLinks.repository.appendingPathComponent("releases"))
            return
        }
        NSWorkspace.shared.open(release.dmgURL ?? release.htmlURL)
    }

    /// Sürümü uygulamanın kendisi indirir; SHA-256 ve Ed25519 doğrulanmadan dosya İndirilenler'e taşınmaz.
    public func downloadAndVerifyAppUpdate(
        release: AppRelease? = nil,
        using download: (AppRelease) async throws -> VerifiedUpdateResult = { try await AppUpdater.downloadAndVerify(release: $0) }
    ) async {
        let target: AppRelease?
        if let release {
            target = release
        } else if case .available(let available) = appUpdateUIState {
            target = available
        } else {
            target = nil
        }
        guard let target, updateDownloadState != .downloading else { return }
        updateDownloadState = .downloading
        do {
            let result = try await download(target)
            updateDownloadState = .verified(result)
            revealVerifiedUpdate(result.fileURL)
        } catch {
            let detail = error.localizedDescription
            updateDownloadState = .failed(detail)
            log.error(.update, "Update download or cryptographic verification failed", detail: detail)
            alertItem = AlertItem(title: L(.updateFailedTitle), message: LF(.appUpdateVerifyFailed, detail))
        }
    }

    // MARK: - Güncelleme Şeridi

    /// Ana pencerenin üstündeki şeritte gösterilecek Curatare sürümü: "Sonra" denmemiş ve henüz indirilip doğrulanmamış.
    public var appUpdateBannerRelease: AppRelease? {
        guard case .available(let release) = appUpdateUIState,
              !dismissedUpdateBanners.contains(appUpdateBannerKey(release)) else { return nil }
        if case .verified = updateDownloadState { return nil }
        return release
    }

    /// Ana pencerenin üstündeki şeritte gösterilecek yeni Mole sürümü ("Sonra" denmemişse).
    public var engineUpdateBannerVersion: String? {
        guard case .available(let latest) = engineUpdateState,
              !dismissedUpdateBanners.contains(engineUpdateBannerKey(latest)) else { return nil }
        return latest
    }

    /// "Sonra": bu Curatare sürümü bu oturumda yeniden gösterilmez; daha yeni bir sürüm şeridi yeniden açar.
    public func dismissAppUpdateBanner(_ release: AppRelease) {
        dismissedUpdateBanners.insert(appUpdateBannerKey(release))
    }

    /// "Sonra": bu Mole sürümü bu oturumda yeniden gösterilmez; daha yeni bir sürüm şeridi yeniden açar.
    public func dismissEngineUpdateBanner(_ latest: String) {
        dismissedUpdateBanners.insert(engineUpdateBannerKey(latest))
    }

    private func appUpdateBannerKey(_ release: AppRelease) -> String { "app \(release.version)" }

    private func engineUpdateBannerKey(_ latest: String) -> String { "engine \(latest)" }

    public func openVerifiedUpdate(_ fileURL: URL) {
        NSWorkspace.shared.open(fileURL)
    }

    public func revealVerifiedUpdate(_ fileURL: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    public func presentPendingConsentIfIdle() {
        guard consentPending, !isBusy, alertItem == nil, pendingTrashConfirmation == nil else { return }
        consentPending = false
        askUpdateConsent()
    }

    public func askUpdateConsent() {
        alertItem = AlertItem(
            title: L(.consentTitle),
            message: L(.consentMessage),
            actionTitle: L(.consentAllow),
            action: { [weak self] in
                Task { @MainActor in
                    self?.respondToUpdateConsent(true)
                }
            },
            cancelTitle: L(.consentDeny),
            cancelAction: { [weak self] in
                Task { @MainActor in
                    self?.respondToUpdateConsent(false)
                }
            }
        )
    }

    public func respondToUpdateConsent(_ allow: Bool) {
        settings.updateConsentAsked = true
        settings.checkUpdatesAtLaunch = allow
        guard allow else { return }
        Task {
            await checkMoleUpdate(interactive: false)
            await checkAppUpdate(interactive: false)
        }
    }
}
