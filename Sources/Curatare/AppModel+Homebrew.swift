// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CuratareCore
import Foundation
import Observation

// MARK: - Homebrew Paket Yöneticisi & Master-Detail

extension AppModel {
    /// `brew` yürütülebilir dosyası var mı (iki dosya varlık denetimi; tarama gerektirmez).
    public var isHomebrewAvailable: Bool { homebrewStatus.isInstalled || HomebrewScanner.locateBrew() != nil }

    public var selectedHomebrewPackage: HomebrewPackage? {
        if let id = selectedHomebrewPackageID {
            return homebrewPackages.first { $0.id == id }
        }
        return filteredHomebrewPackages.first
    }

    public var filteredHomebrewPackages: [HomebrewPackage] {
        var list = homebrewPackages
        switch homebrewPackageFilter {
        case .all:
            break
        case .formulae:
            list = list.filter { $0.kind == .formula }
        case .casks:
            list = list.filter { $0.kind == .cask }
        case .orphans:
            list = list.filter { $0.isDependency }
        }

        if !homebrewPackageSearchText.isEmpty {
            let query = homebrewPackageSearchText.trimmingCharacters(in: .whitespaces).lowercased()
            list = list.filter {
                $0.name.lowercased().contains(query) ||
                $0.id.lowercased().contains(query) ||
                $0.description.lowercased().contains(query) ||
                $0.version.lowercased().contains(query)
            }
        }
        return list
    }

    public var selectedHomebrewPackagesCount: Int {
        homebrewPackages.filter(\.isSelected).count
    }

    public var selectedHomebrewPackagesTotalBytes: Int64 {
        homebrewPackages.filter(\.isSelected).map(\.sizeBytes).reduce(0, +)
    }

    public func selectHomebrewPackage(_ package: HomebrewPackage) {
        selectedHomebrewPackageID = package.id
    }

    public func toggleSelectAllHomebrewPackages() {
        let allSelected = filteredHomebrewPackages.allSatisfy(\.isSelected)
        let filteredIDs = Set(filteredHomebrewPackages.map(\.id))
        for i in homebrewPackages.indices {
            if filteredIDs.contains(homebrewPackages[i].id) {
                homebrewPackages[i].isSelected = !allSelected
            }
        }
    }

    public func scanHomebrewStudio() async {
        let scanner = HomebrewScanner()
        guard scanner.brewPath != nil else {
            self.homebrewStatus = .notInstalled
            self.homebrewPackages = []
            self.hasScannedHomebrew = true
            return
        }

        await performCancellableOperation(
            inline: true,
            operation: { token in
                async let pkgsTask = scanner.scanPackages(isCancelled: { token.isCancelled })
                async let statusTask = scanner.scan(isCancelled: { token.isCancelled })
                let (packages, status) = await (pkgsTask, statusTask)
                return (status, packages)
            },
            onComplete: { (res: (HomebrewStatus, [HomebrewPackage])) in
                self.homebrewStatus = res.0
                self.homebrewPackages = res.1
                self.hasScannedHomebrew = true
                if self.selectedHomebrewPackageID == nil || !res.1.contains(where: { $0.id == self.selectedHomebrewPackageID }) {
                    self.selectedHomebrewPackageID = res.1.first?.id
                }
                self.log.info(.audit, "Homebrew studio scanned: installed=\(res.0.isInstalled), \(res.1.count) packages")
            }
        )
    }

    public func scanHomebrewPackages() async {
        await scanHomebrewStudio()
    }

    /// Homebrew komutu çalıştırılamadıysa veya sıfır dışı kodla bittiyse kullanıcıya gösterilecek kısa ayrıntıyı döndürür.
    nonisolated static func homebrewFailureDetail(_ results: [ProcessResult]?) -> String? {
        guard let results else { return "brew" }
        guard let failed = results.first(where: { $0.exitCode != 0 }) else { return nil }
        let text = failed.stderr.isEmpty ? failed.stdout : failed.stderr
        let tail = text.split(whereSeparator: \.isNewline).suffix(3).joined(separator: "\n")
        return tail.isEmpty ? "exit \(failed.exitCode)" : tail
    }

    func reportHomebrewFailure(_ detail: String) {
        activeErrorMessage = LF(.errorHomebrewCommandFailed, detail)
        log.error(.engine, "Homebrew command failed", detail: detail)
    }

    public func uninstallHomebrewPackage(_ package: HomebrewPackage, zap: Bool = false) async {
        guard homebrewStatus.isInstalled else { return }
        await performCancellableOperation(
            operation: { _ in
                let scanner = HomebrewScanner()
                let result = try? await scanner.uninstallPackage(id: package.id, isCask: package.kind == .cask, zap: zap)
                let failure = Self.homebrewFailureDetail(result.map { [$0] })
                async let remainingTask = scanner.scanPackages()
                async let statusTask = scanner.scan()
                let (remaining, status) = await (remainingTask, statusTask)
                return (remaining, status, failure)
            },
            onComplete: { (res: ([HomebrewPackage], HomebrewStatus, String?)) in
                self.homebrewPackages = res.0
                self.homebrewStatus = res.1
                if self.selectedHomebrewPackageID == package.id,
                   !self.homebrewPackages.contains(where: { $0.id == package.id }) {
                    self.selectedHomebrewPackageID = self.homebrewPackages.first?.id
                }
                if let failure = res.2 {
                    self.reportHomebrewFailure(failure)
                    return
                }
                if self.settings.playSoundEffects {
                    AppSoundEffects.playTrashSound()
                }
                self.log.info(.uninstall, "Uninstalled Homebrew package: \(package.id)")
            }
        )
    }

    public func uninstallSelectedHomebrewPackages() async {
        let selected = homebrewPackages.filter(\.isSelected)
        guard !selected.isEmpty, homebrewStatus.isInstalled else { return }
        await performCancellableOperation(
            operation: { _ in
                let scanner = HomebrewScanner()
                let results = try? await scanner.uninstallPackages(packages: selected, zapCasks: self.homebrewZapCasks)
                let failure = Self.homebrewFailureDetail(results)
                async let remainingTask = scanner.scanPackages()
                async let statusTask = scanner.scan()
                let (remaining, status) = await (remainingTask, statusTask)
                return (remaining, status, failure)
            },
            onComplete: { (res: ([HomebrewPackage], HomebrewStatus, String?)) in
                self.homebrewPackages = res.0
                self.homebrewStatus = res.1
                self.selectedHomebrewPackageID = self.homebrewPackages.first?.id
                if let failure = res.2 {
                    self.reportHomebrewFailure(failure)
                    return
                }
                if self.settings.playSoundEffects {
                    AppSoundEffects.playTrashSound()
                }
                self.log.info(.uninstall, "Uninstalled \(selected.count) selected Homebrew packages")
            }
        )
    }

    /// Verilen ekranda görünen ve seçili olan, taşınabilir Dev/YZ öğeleri. Süzgecin gizlediği öğeler dahil edilmez.
    func devAndAIMoveCandidates(scope: DevAIMoveScope) -> [DatedTrashMoveCandidate] {
        var candidates: [DatedTrashMoveCandidate] = []
        let ecosystemItems: [LanguageEcosystemItem]
        switch scope {
        case .overview:
            for repo in repoArtifacts where repo.isSelected && !repo.containsTrackedFiles {
                candidates.append(DatedTrashMoveCandidate(
                    url: repo.artifactURL,
                    category: "GitHubBuild:\(repo.repoName)",
                    precomputedSize: repo.sizeBytes
                ))
            }
            for ai in aiFootprintItems where ai.isSelected && !ai.isCloudOnly {
                if let url = ai.url {
                    candidates.append(DatedTrashMoveCandidate(
                        url: url,
                        category: "AIFootprint:\(ai.kind.rawValue)",
                        precomputedSize: ai.sizeBytes
                    ))
                }
            }
            ecosystemItems = filteredCleanableEcosystemItems
        case .ecosystemsList:
            ecosystemItems = filteredLanguageEcosystemItems
        }
        for eco in ecosystemItems where eco.isSelected && !eco.isSystemProtected {
            candidates.append(DatedTrashMoveCandidate(
                url: eco.url,
                category: "Ecosystem:\(eco.ecosystem.rawValue):\(eco.toolName)",
                precomputedSize: eco.sizeBytes
            ))
        }
        return candidates
    }

    public func moveSelectedDevAndAIToDatedTrash(scope: DevAIMoveScope = .overview) {
        let candidates = devAndAIMoveCandidates(scope: scope)
        guard !candidates.isEmpty else { return }

        do {
            let protection = ProtectionRules(
                userWhitelistPatterns: settings.customWhitelistPaths,
                allowUninstallingProtectedApps: settings.allowUninstallingProtectedApps,
                allowDeveloperCacheCleaning: true
            ).localized(to: settings.resolvedLanguageCode)
            let manifest = try trashService.moveToDatedTrash(
                candidates: candidates,
                title: L(.trashTitleDevAI),
                protectionRules: protection,
                verifyRunningProcess: settings.protectRunningApps
            )
            let moved = Set(manifest.items.map(\.originalPath))
            repoArtifacts.removeAll { moved.contains($0.artifactURL.path) }
            aiFootprintItems.removeAll { item in item.url.map { moved.contains($0.path) } ?? false }
            languageEcosystemItems.removeAll { item in moved.contains(item.url.path) }
            trashBatches = trashService.listBatches()
            if settings.playSoundEffects {
                AppSoundEffects.playTrashSound()
            }
            showToast(LF(.toastMovedToDatedTrash, Int64(manifest.items.count), DiskSpace.formatBytes(manifest.totalBytes), manifest.id))
            log.info(.trash, "Moved \(manifest.items.count) Dev/AI items to dated Trash", detail: manifest.id)
        } catch {
            presentError(error)
        }
    }

    /// Genel bakışta görünen ve seçilebilen ekosistem önbelleklerinin kimlikleri.
    private var overviewSelectableEcosystemIDs: Set<LanguageEcosystemItem.ID> {
        Set(filteredCleanableEcosystemItems.map(\.id))
    }

    public var hasDevAndAIOverviewSelectables: Bool {
        repoArtifacts.contains { !$0.containsTrackedFiles }
            || aiFootprintItems.contains { !$0.isCloudOnly && $0.url != nil }
            || !filteredCleanableEcosystemItems.isEmpty
    }

    public var isDevAndAIOverviewAllSelected: Bool {
        repoArtifacts.filter { !$0.containsTrackedFiles }.allSatisfy(\.isSelected)
            && aiFootprintItems.filter { !$0.isCloudOnly && $0.url != nil }.allSatisfy(\.isSelected)
            && filteredCleanableEcosystemItems.allSatisfy(\.isSelected)
    }

    public func toggleSelectAllDevAndAIOverview() {
        guard hasDevAndAIOverviewSelectables else { return }
        let target = !isDevAndAIOverviewAllSelected
        let ecosystemIDs = overviewSelectableEcosystemIDs
        for i in repoArtifacts.indices where !repoArtifacts[i].containsTrackedFiles {
            repoArtifacts[i].isSelected = target
        }
        for i in aiFootprintItems.indices where !aiFootprintItems[i].isCloudOnly && aiFootprintItems[i].url != nil {
            aiFootprintItems[i].isSelected = target
        }
        for i in languageEcosystemItems.indices where ecosystemIDs.contains(languageEcosystemItems[i].id) {
            languageEcosystemItems[i].isSelected = target
        }
    }

    public func requestMoveDevAndAIToDatedTrash(scope: DevAIMoveScope = .overview) {
        let candidates = devAndAIMoveCandidates(scope: scope)
        guard !candidates.isEmpty else { return }
        if settings.confirmBeforeTrashMove {
            let bytes = candidates.compactMap(\.precomputedSize).saturatingSum()
            pendingTrashConfirmation = .devAI(count: candidates.count, bytes: bytes, scope: scope)
        } else {
            moveSelectedDevAndAIToDatedTrash(scope: scope)
        }
    }

    public func executePendingTrashMove() {
        guard let pending = pendingTrashConfirmation else { return }
        pendingTrashConfirmation = nil
        switch pending {
        case .auditFindings:
            moveSelectedAuditFindingsToDatedTrash()
        case .uninstall:
            uninstallSelectedBundleToDatedTrash()
        case .devAI(_, _, let scope):
            moveSelectedDevAndAIToDatedTrash(scope: scope)
        case .duplicateDownloads:
            moveSelectedDuplicatesToDatedTrash()
        }
    }

    public func cancelPendingTrashMove() {
        pendingTrashConfirmation = nil
    }

    public func confirmationMessage(for pending: PendingTrashConfirmation) -> String {
        switch pending {
        case .auditFindings(let count, let bytes):
            return LF(.confirmTrashMessage, Int64(count), DiskSpace.formatBytes(bytes))
        case .uninstall(let bundle, let count, let bytes):
            return LF(.confirmUninstallMessage, bundle.name, Int64(count), DiskSpace.formatBytes(bytes))
        case .devAI(let count, let bytes, _), .duplicateDownloads(let count, let bytes):
            return LF(.confirmTrashMessage, Int64(count), DiskSpace.formatBytes(bytes))
        }
    }
}
