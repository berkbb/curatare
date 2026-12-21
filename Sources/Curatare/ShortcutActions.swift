// SPDX-License-Identifier: GPL-3.0-or-later
import AppIntents
import CuratareCore
import Foundation

// Kestirmeler eylemleri: "Kitaplık Kalıntılarını Tara" ve "Depolama Özetini Al". Kestirmeler eylemleri
// `Contents/Resources/Metadata.appintents`'ten tanır; bu klasörü `Scripts/build_app.sh` derleyicinin çıkardığı sabit
// değerlerden `appintentsmetadataprocessor` ile üretir. Başlıklar, açıklamalar ve parametre adları düz dizgelerdir: her biri
// `Localizable.strings`'teki bir LKey anahtarıdır (Kestirmeler onu uygulamanın dil tablosunda arar).
// Eylemler salt okunurdur: hiçbir öğe taşınmaz, silinmez ya da Çöp'e gönderilmez; ayar değişmez, yetki istenmez.
// Tarama, Kitaplık Kalıntıları bölümünün çekirdek yoludur (`LibraryScanner.scanAll`, koruma kuralları ve kullanıcının
// beyaz listesiyle). Okunamayan klasör atlanır, izin sorulmaz. İletiler grup adı ve boyut taşır, dosya yolu taşımaz.

/// Eylemlerin test edilebilir gövdesi.
@MainActor
enum ShortcutActions {
    /// Kestirmeden başlatılan taramanın üst süresi (dakika); dolunca tarama durdurulur ve ileti verilir.
    static let scanTimeLimitMinutes = 5

    /// Kestirmenin göstereceği hata; ileti dosya yolu içermez.
    struct Failure: Error, Equatable {
        let message: String
    }

    /// Kitaplık Kalıntıları taraması: toplam açılabilecek alan (bayt) ve grup grup özet. `group` verilirse yalnızca o grup.
    static func scan(
        group: AuditGroup?,
        scanner: LibraryScanner,
        settings: AppSettings,
        timeLimit: Duration = .seconds(scanTimeLimitMinutes * 60),
        log: AppLog = .shared
    ) async throws -> (bytes: Int64, message: String) {
        let localized = scanner.localized(to: settings.resolvedLanguageCode)
        let whitelist = settings.customWhitelistPaths
        let work: @Sendable (ScanCancellationToken) -> LibraryAuditReport = { token in
            localized.scanAll(customWhitelist: whitelist, isCancelled: { token.isCancelled })
        }
        guard let report = try await runScan(work, timeLimit: timeLimit) else {
            log.info(.audit, "Shortcuts library scan stopped at the time limit")
            throw Failure(message: settings.LF(.intentErrorScanTimeout, scanTimeLimitMinutes))
        }
        let findings = group.map { report.findings(for: $0) } ?? report.findings
        let total = findings.map(\.sizeBytes).saturatingSum()
        log.info(.audit, "Shortcuts library scan completed: \(findings.count) findings (\(DiskSpace.formatBytes(total)))")

        let title = settings.L(group.map(groupTitleKey) ?? .navLibraryAudit)
        var lines = [settings.LF(.intentResultScan, title, findings.count, DiskSpace.formatBytes(total))]
        if group == nil {
            for item in AuditGroup.allCases {
                let inGroup = findings.filter { $0.group == item }
                guard !inGroup.isEmpty else { continue }
                let bytes = inGroup.map(\.sizeBytes).saturatingSum()
                lines.append(settings.LF(.intentResultScan, settings.L(groupTitleKey(item)), inGroup.count, DiskSpace.formatBytes(bytes)))
            }
        }
        return (total, lines.joined(separator: "\n"))
    }

    /// Taramayı ayrı bir görevde çalıştırır. Süre dolarsa nil; Kestirmeler eylemi iptal ederse `CancellationError`.
    /// İki durumda da tarayıcı iptal belirteciyle durdurulur.
    static func runScan(
        _ work: @escaping @Sendable (ScanCancellationToken) -> LibraryAuditReport,
        timeLimit: Duration
    ) async throws -> LibraryAuditReport? {
        let token = ScanCancellationToken()
        let report = try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: LibraryAuditReport?.self) { group in
                group.addTask {
                    await Task.detached(priority: .userInitiated) {
                        work(token)
                    }.value
                }
                group.addTask {
                    try await Task.sleep(for: timeLimit)
                    return nil
                }
                let first = try await group.next() ?? nil
                token.cancel()
                group.cancelAll()
                return first
            }
        } onCancel: {
            token.cancel()
        }
        try Task.checkCancellation()
        return report
    }

    /// Başlangıç diskinin boş, kullanılan ve toplam alanı (`DiskSpace`'in hesapladığı gibi).
    static func storage(total: Int64?, available: Int64?, settings: AppSettings) throws -> (available: Int64, message: String) {
        guard let total, let available, total > 0 else {
            throw Failure(message: settings.L(.intentErrorStorageUnavailable))
        }
        let free = min(max(0, available), total)
        let used = total - free
        let message = settings.LF(
            .intentResultStorage, DiskSpace.formatBytes(free), DiskSpace.formatBytes(used), DiskSpace.formatBytes(total)
        )
        return (free, message)
    }

    static func groupTitleKey(_ group: AuditGroup) -> LKey {
        switch group {
        case .groupA: .auditGroupFullA
        case .groupB: .auditGroupFullB
        case .groupC: .auditGroupFullC
        case .groupD: .auditGroupFullD
        case .groupE: .auditGroupFullE
        }
    }
}

/// Kestirmenin gösterdiği hata: uygulamanın dilindeki ileti, dosya yolu içermez.
struct ShortcutIntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { LocalizedStringResource("\(message)") }
}

/// Kestirmeler'de seçilebilen kalıntı grubu (Kitaplık Kalıntıları bölümündeki A–E grupları).
enum ShortcutAuditGroup: String, AppEnum {
    case groupA
    case groupB
    case groupC
    case groupD
    case groupE

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "intentGroupType")
    static let caseDisplayRepresentations: [ShortcutAuditGroup: DisplayRepresentation] = [
        .groupA: "auditGroupFullA",
        .groupB: "auditGroupFullB",
        .groupC: "auditGroupFullC",
        .groupD: "auditGroupFullD",
        .groupE: "auditGroupFullE",
    ]

    var group: AuditGroup {
        switch self {
        case .groupA: .groupA
        case .groupB: .groupB
        case .groupC: .groupC
        case .groupD: .groupD
        case .groupE: .groupE
        }
    }
}

struct ScanLibraryLeftoversIntent: AppIntent {
    static let title: LocalizedStringResource = "intentScanTitle"
    static let description = IntentDescription("intentScanDescription")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "intentGroupParameter")
    var group: ShortcutAuditGroup?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        do {
            let result = try await ShortcutActions.scan(group: group?.group, scanner: LibraryScanner(), settings: AppSettings())
            return .result(value: Int(result.bytes), dialog: IntentDialog(LocalizedStringResource("\(result.message)")))
        } catch let failure as ShortcutActions.Failure {
            throw ShortcutIntentError(message: failure.message)
        }
    }
}

struct GetStorageSummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "intentStorageTitle"
    static let description = IntentDescription("intentStorageDescription")
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        do {
            let result = try ShortcutActions.storage(
                total: DiskSpace.totalCapacity(), available: DiskSpace.availableCapacity(), settings: AppSettings()
            )
            return .result(value: Int(result.available), dialog: IntentDialog(LocalizedStringResource("\(result.message)")))
        } catch let failure as ShortcutActions.Failure {
            throw ShortcutIntentError(message: failure.message)
        }
    }
}
