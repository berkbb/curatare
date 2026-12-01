// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// `library_clean.md` Kural 1: **Yalnızca Çöp'e taşı, kalıcı silme yapma.**
///
/// Her temizlik ve kaldırma turu için `~/.Trash/Curatare-YYYY-MM-DD-HHmmss/` altında tarihli bir klasör açılır,
/// taşınan her öğenin göreli yolu (`user/Library/...` veya `system/Library/...`) korunur ve `manifest.json` ile
/// kayıt altına alınır. Kullanıcı dilediği turu **Geri Yükle (`restoreBatch`)** ile tek tıkla eski yerine döndürebilir.
public struct TrashedItemRecord: Sendable, Codable, Equatable, Identifiable {
    public let id: UUID
    public let originalPath: String
    public let trashedRelativePath: String
    public let sizeBytes: Int64
    public let category: String
    public let bundleID: String?

    public init(
        id: UUID = UUID(),
        originalPath: String,
        trashedRelativePath: String,
        sizeBytes: Int64,
        category: String,
        bundleID: String? = nil
    ) {
        self.id = id
        self.originalPath = originalPath
        self.trashedRelativePath = trashedRelativePath
        self.sizeBytes = sizeBytes
        self.category = category
        self.bundleID = bundleID
    }
}

public struct TrashBatchManifest: Sendable, Codable, Equatable, Identifiable {
    public let id: String
    public let createdAt: Date
    public let title: String
    public let batchDirectoryPath: String
    public let items: [TrashedItemRecord]
    public let totalBytes: Int64
    public var isRestored: Bool

    public init(
        id: String,
        createdAt: Date,
        title: String,
        batchDirectoryPath: String,
        items: [TrashedItemRecord],
        totalBytes: Int64,
        isRestored: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.title = title
        self.batchDirectoryPath = batchDirectoryPath
        self.items = items
        self.totalBytes = totalBytes
        self.isRestored = isRestored
    }
}

public enum DatedTrashError: Error, Sendable, Equatable {
    case protectedTarget(path: String, reason: String)
    case processRunning(name: String, path: String)
    case batchNotFound(String)
    case moveFailed(path: String, reason: String)
    case restoreConflict(path: String)
    case cannotPurgeInvalidLocation(String)
}

/// Tarihli Çöp geçmişi filtre seçenekleri.
public enum TrashHistoryFilterKind: String, Sendable, Codable, CaseIterable {
    case all
    case pendingRestore
    case restored
}

public struct DatedTrashMoveCandidate: Sendable, Equatable {
    public let url: URL
    public let category: String
    public let bundleID: String?
    public let processName: String?
    public let precomputedSize: Int64?

    public init(
        url: URL,
        category: String,
        bundleID: String? = nil,
        processName: String? = nil,
        precomputedSize: Int64? = nil
    ) {
        self.url = url
        self.category = category
        self.bundleID = bundleID
        self.processName = processName
        self.precomputedSize = precomputedSize
    }
}

public struct DatedTrashService: Sendable {
    public let trashRootURL: URL
    public let homeDirectoryURL: URL
    public let registryFileURL: URL

    public init(
        trashRootURL: URL? = nil,
        homeDirectoryURL: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
        registryFileURL: URL? = nil
    ) {
        self.homeDirectoryURL = homeDirectoryURL
        self.trashRootURL = trashRootURL ?? homeDirectoryURL.appendingPathComponent(".Trash", isDirectory: true)
        self.registryFileURL = registryFileURL ?? homeDirectoryURL
            .appendingPathComponent("Library/Application Support/Curatare/trash-batches.json")
    }

    private static let folderFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f
    }()

    /// Yeni bir tarihli Çöp klasörü adı üretir (`Curatare-YYYY-MM-DD-HHmmss`).
    public func makeBatchDirectoryURL(date: Date = Date(), prefix: String = "Curatare") -> (id: String, url: URL) {
        let stamp = Self.folderFormatter.string(from: date)
        var baseName = "\(prefix)-\(stamp)"
        var candidate = trashRootURL.appendingPathComponent(baseName, isDirectory: true)
        var counter = 2
        let fm = FileManager.default
        while fm.fileExists(atPath: candidate.path) {
            baseName = "\(prefix)-\(stamp)-\(counter)"
            candidate = trashRootURL.appendingPathComponent(baseName, isDirectory: true)
            counter += 1
        }
        return (baseName, candidate)
    }

    /// Seçilen öğeleri koruma ve çalışan süreç denetiminden geçirerek tarihli `~/.Trash/Curatare-...` klasörüne taşır.
    public func moveToDatedTrash(
        candidates: [DatedTrashMoveCandidate],
        title: String,
        protectionRules: ProtectionRules = ProtectionRules(),
        verifyRunningProcess: Bool = true,
        runningProcessCheck: ((String?, String?, String?) -> Bool)? = nil,
        date: Date = Date()
    ) throws -> TrashBatchManifest {
        let fm = FileManager.default
        // Süreç listesi (NSWorkspace + sysctl) her aday için değil, tur başına bir kez okunur.
        let isRunning: (String?, String?, String?) -> Bool
        if let runningProcessCheck {
            isRunning = runningProcessCheck
        } else if verifyRunningProcess {
            let snapshot = ProtectionRules.RunningProcessSnapshot()
            isRunning = { bundleID, procName, execPath in
                snapshot.isRunning(bundleID: bundleID, processName: procName, executablePath: execPath)
            }
        } else {
            isRunning = { _, _, _ in false }
        }

        // 1. Ön denetim: koruma listesi ve çalışan süreç kontrolü
        for item in candidates {
            let path = item.url.path
            let decision = protectionRules.evaluate(path: path, candidateIdentifier: item.bundleID)
            if decision.isProtected {
                throw DatedTrashError.protectedTarget(path: path, reason: decision.reason ?? "Protected item")
            }
            if verifyRunningProcess,
               isRunning(item.bundleID, item.processName, path.hasSuffix(".app") ? path : nil) {
                let owner = item.processName ?? item.bundleID ?? item.url.lastPathComponent
                throw DatedTrashError.processRunning(name: owner, path: path)
            }
        }

        let (batchID, batchURL) = makeBatchDirectoryURL(date: date)
        try fm.createDirectory(at: batchURL, withIntermediateDirectories: true)

        var records: [TrashedItemRecord] = []
        var totalBytes: Int64 = 0

        func makeManifest() -> TrashBatchManifest {
            TrashBatchManifest(
                id: batchID,
                createdAt: date,
                title: title,
                batchDirectoryPath: batchURL.path,
                items: records,
                totalBytes: totalBytes,
                isRestored: false
            )
        }

        for item in candidates {
            let sourcePath = item.url.path
            guard fm.fileExists(atPath: sourcePath) else { continue }
            let size = item.precomputedSize ?? DiskSpace.size(of: item.url)
            let relPath = relativeStagingPath(for: sourcePath)
            let destURL = batchURL.appendingPathComponent(relPath)

            do {
                try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: destURL.path) {
                    try fm.removeItem(at: destURL)
                }
                try fm.moveItem(at: item.url, to: destURL)
            } catch {
                // Tur yarıda kesilse bile o ana kadar taşınanlar kayda geçer; aksi halde Çöp Geçmişi'nde
                // görünmez, geri yüklenemez ve "tümünü temizle" ile yetim klasör olarak silinirdi.
                if !records.isEmpty {
                    try? saveManifest(makeManifest(), inBatchDirectory: batchURL)
                }
                throw DatedTrashError.moveFailed(path: sourcePath, reason: error.localizedDescription)
            }

            records.append(TrashedItemRecord(
                originalPath: sourcePath,
                trashedRelativePath: relPath,
                sizeBytes: size,
                category: item.category,
                bundleID: item.bundleID
            ))
            totalBytes = totalBytes.saturatingAdding(size)
        }

        let manifest = makeManifest()

        try saveManifest(manifest, inBatchDirectory: batchURL)
        return manifest
    }

    /// Tarihli Çöp klasöründeki öğeleri orijinal konumlarına geri yükler (`Geri Yükle`).
    ///
    /// `overwriteExisting` açıkken hedefte duran (daha yeni) öğe kalıcı silinmez ve kayıtsız bırakılmaz: kendi tarihli
    /// turuna taşınır ve Çöp Geçmişi'nde `displacedTitle` başlığıyla (verilmezse geri yüklenen turun başlığıyla) görünür.
    public func restoreBatch(id: String, overwriteExisting: Bool = false, displacedTitle: String? = nil) throws -> Int {
        var batches = listBatches()
        guard let index = batches.firstIndex(where: { $0.id == id }) else {
            throw DatedTrashError.batchNotFound(id)
        }
        let manifest = batches[index]
        let batchURL = try validatedBatchURL(for: manifest)
        let fm = FileManager.default
        var restoredCount = 0

        // Geri yüklemenin yerinden ettiği öğeler için gerektiğinde açılan ayrı tur.
        var displacedBatch: (id: String, url: URL)?
        var displacedRecords: [TrashedItemRecord] = []
        let displacedDate = Date()
        func registerDisplaced() {
            guard let displacedBatch, !displacedRecords.isEmpty else { return }
            let displaced = TrashBatchManifest(
                id: displacedBatch.id,
                createdAt: displacedDate,
                title: displacedTitle ?? manifest.title,
                batchDirectoryPath: displacedBatch.url.path,
                items: displacedRecords,
                totalBytes: displacedRecords.map(\.sizeBytes).saturatingSum()
            )
            if let data = try? Self.encoder.encode(displaced) {
                try? data.write(to: displacedBatch.url.appendingPathComponent("manifest.json"), options: .atomic)
            }
            batches.insert(displaced, at: 0)
        }

        do {
            for record in manifest.items {
                // Güvenlik: kayıttaki göreli yol tur klasörünün dışına çıkıyorsa öğe atlanır.
                guard let trashedURL = containedURL(relativePath: record.trashedRelativePath, in: batchURL),
                      fm.fileExists(atPath: trashedURL.path) else { continue }
                let originalURL = URL(fileURLWithPath: record.originalPath)
                if fm.fileExists(atPath: originalURL.path) {
                    guard overwriteExisting else {
                        throw DatedTrashError.restoreConflict(path: record.originalPath)
                    }
                    // Çakışan öğe kalıcı silinmez; kayıtlı ve geri yüklenebilir kalması için kendi turuna taşınır.
                    let target = displacedBatch ?? makeBatchDirectoryURL(date: displacedDate)
                    displacedBatch = target
                    let relPath = relativeStagingPath(for: originalURL.path)
                    let backupURL = target.url.appendingPathComponent(relPath)
                    let size = DiskSpace.size(of: originalURL)
                    do {
                        try fm.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.moveItem(at: originalURL, to: backupURL)
                    } catch {
                        throw DatedTrashError.restoreConflict(path: record.originalPath)
                    }
                    displacedRecords.append(TrashedItemRecord(
                        originalPath: originalURL.path,
                        trashedRelativePath: relPath,
                        sizeBytes: size,
                        category: record.category,
                        bundleID: record.bundleID
                    ))
                }
                try fm.createDirectory(at: originalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: trashedURL, to: originalURL)
                restoredCount += 1

                // launchd Servis Yönetimi: Geri yüklenen dosya LaunchAgent ise launchd'ye tekrar yükle (bootstrap)
                if originalURL.pathExtension.lowercased() == "plist" && originalURL.path.contains("/LaunchAgents/") {
                    LaunchdManager.loadJob(at: originalURL, isUserAgent: true)
                }
            }

            // Çöp Finder'dan boşaltıldıysa geri yüklenecek bir şey kalmamıştır; turu "geri yüklendi" diye işaretleme.
            if restoredCount == 0 && !manifest.items.isEmpty {
                throw DatedTrashError.batchNotFound(id)
            }
        } catch {
            // Tur yarıda kesilse bile yerinden edilen öğeler kayda geçer.
            if !displacedRecords.isEmpty {
                registerDisplaced()
                try? writeRegistry(batches)
            }
            throw error
        }

        // `registerDisplaced` başa bir tur ekleyebilir; geri yüklenen tur kimliğiyle yeniden bulunur.
        registerDisplaced()
        guard let restoredIndex = batches.firstIndex(where: { $0.id == id }) else {
            throw DatedTrashError.batchNotFound(id)
        }
        batches[restoredIndex].isRestored = true
        try writeRegistry(batches)
        let manifestFile = batchURL.appendingPathComponent("manifest.json")
        if let data = try? Self.encoder.encode(batches[restoredIndex]) {
            try? data.write(to: manifestFile, options: .atomic)
        }
        return restoredCount
    }

    /// Belirtilen Tarihli Çöp turunu `~/.Trash` içerisinden kalıcı olarak temizler ve kayıttan siler.
    @discardableResult
    public func purgeBatch(id: String) throws -> TrashBatchManifest {
        var batches = listBatches()
        guard let index = batches.firstIndex(where: { $0.id == id }) else {
            throw DatedTrashError.batchNotFound(id)
        }
        let manifest = batches[index]
        // Güvenlik: Yalnızca Çöp kökünün doğrudan altındaki, Curatare- ile başlayan gerçek dizinler temizlenebilir
        let batchURL = try validatedBatchURL(for: manifest)

        let fm = FileManager.default
        let rescued = rescueLegacyConflicts(of: manifest.items, title: manifest.title, in: batchURL)
        if fm.fileExists(atPath: batchURL.path) {
            try fm.removeItem(at: batchURL)
        }

        batches.remove(at: index)
        if let rescued { batches.insert(rescued, at: 0) }
        try writeRegistry(batches)
        return manifest
    }

    /// Belirtilen Tarihli Çöp turundaki belirli öğeleri `~/.Trash` içerisinden kalıcı olarak siler ve kaydı günceller.
    @discardableResult
    public func purgeTrashedItems(batchID: String, itemIDs: Set<UUID>) throws -> TrashBatchManifest? {
        guard !itemIDs.isEmpty else { return nil }
        var batches = listBatches()
        guard let index = batches.firstIndex(where: { $0.id == batchID }) else {
            throw DatedTrashError.batchNotFound(batchID)
        }
        let manifest = batches[index]
        let batchURL = try validatedBatchURL(for: manifest)

        let fm = FileManager.default
        var remainingItems: [TrashedItemRecord] = []
        var freedBytes: Int64 = 0

        let rescued = rescueLegacyConflicts(
            of: manifest.items.filter { itemIDs.contains($0.id) },
            title: manifest.title,
            in: batchURL
        )
        if let rescued { batches.insert(rescued, at: 0) }

        for item in manifest.items {
            if itemIDs.contains(item.id) {
                // Güvenlik doğrulaması: Hedef dosya gerçekten batchURL içinde mi?
                if let targetURL = containedURL(relativePath: item.trashedRelativePath, in: batchURL),
                   fm.fileExists(atPath: targetURL.path) {
                    try? fm.removeItem(at: targetURL)
                }
                freedBytes += item.sizeBytes
            } else {
                remainingItems.append(item)
            }
        }

        if remainingItems.isEmpty {
            // Turdaki tüm dosyalar silindiyse tüm tur klasörünü sil
            if fm.fileExists(atPath: batchURL.path) {
                try? fm.removeItem(at: batchURL)
            }
            batches.removeAll { $0.id == manifest.id }
            try writeRegistry(batches)
            return nil
        } else {
            let updatedManifest = TrashBatchManifest(
                id: manifest.id,
                createdAt: manifest.createdAt,
                title: manifest.title,
                batchDirectoryPath: manifest.batchDirectoryPath,
                items: remainingItems,
                totalBytes: max(0, manifest.totalBytes - freedBytes),
                isRestored: manifest.isRestored
            )
            if let current = batches.firstIndex(where: { $0.id == manifest.id }) {
                batches[current] = updatedManifest
            }
            try writeRegistry(batches)
            let manifestFile = batchURL.appendingPathComponent("manifest.json")
            if let data = try? Self.encoder.encode(updatedManifest) {
                try? data.write(to: manifestFile, options: .atomic)
            }
            return updatedManifest
        }
    }

    /// Belirtilen Tarihli Çöp turundaki tek bir öğeyi kalıcı olarak siler.
    @discardableResult
    public func purgeTrashedItem(batchID: String, itemID: UUID) throws -> TrashBatchManifest? {
        try purgeTrashedItems(batchID: batchID, itemIDs: [itemID])
    }

    /// Tüm `~/.Trash/Curatare-*` turlarını kalıcı olarak temizler ve kayıt defterini sıfırlar.
    @discardableResult
    public func purgeAllBatches() throws -> (purgedCount: Int, totalBytes: Int64) {
        let batches = listBatches()
        let fm = FileManager.default
        var count = 0
        var totalBytes: Int64 = 0

        // Eski sürümlerin tur içine bıraktığı kayıtsız `.conflict` öğeleri silinmez; kendi turlarında kayıtlı kalır.
        var rescuedBatches: [TrashBatchManifest] = []

        for manifest in batches {
            // Güvenlik: kaydı Çöp kökünün doğrudan altındaki bir Curatare- klasörünü göstermeyen tur silinmez.
            if let batchURL = try? validatedBatchURL(for: manifest), fm.fileExists(atPath: batchURL.path) {
                if let rescued = rescueLegacyConflicts(of: manifest.items, title: manifest.title, in: batchURL) {
                    rescuedBatches.append(rescued)
                }
                try? fm.removeItem(at: batchURL)
            }
            count += 1
            totalBytes += manifest.totalBytes
        }

        // Çöp dizininde kayıtlı olmayan yetim Curatare-* dizinlerini de temizle
        let rescuedIDs = Set(rescuedBatches.map(\.id))
        if let entries = try? fm.contentsOfDirectory(at: trashRootURL, includingPropertiesForKeys: nil) {
            for entry in entries where entry.lastPathComponent.hasPrefix("Curatare-")
                && !rescuedIDs.contains(entry.lastPathComponent) {
                try? fm.removeItem(at: entry)
            }
        }

        try writeRegistry(rescuedBatches)
        return (count, totalBytes)
    }

    /// Curatare'nin kendi kayıt defterindeki tüm `Curatare-*` turlarını yeniden eskiye sıralı döndürür.
    ///
    /// Güvenlik: Çöp'teki `Curatare-*/manifest.json` dosyaları okunmaz. O klasörü herkes (ör. açılıp Çöp'e atılan bir
    /// arşiv) oluşturabilir; içindeki manifest silinecek klasörü ve geri yükleme hedeflerini belirleyemez. Tek kaynak
    /// uygulamanın `Application Support` altındaki kayıt defteridir.
    public func listBatches() -> [TrashBatchManifest] {
        var byID: [String: TrashBatchManifest] = [:]
        if let data = try? Data(contentsOf: registryFileURL),
           let decoded = try? Self.decoder.decode([TrashBatchManifest].self, from: data) {
            for b in decoded { byID[b.id] = b }
        }
        return byID.values.sorted { $0.createdAt > $1.createdAt }
    }

    /// Güvenlik: bir turun klasörü yalnızca Çöp kökünün doğrudan altındaki, `Curatare-` ile başlayan gerçek bir klasör
    /// olabilir. Kayıttaki yol `..` içeriyorsa, başka bir yeri gösteriyorsa ya da klasör sembolik bağlantıysa reddedilir.
    private func validatedBatchURL(for manifest: TrashBatchManifest) throws -> URL {
        let invalid = DatedTrashError.cannotPurgeInvalidLocation(manifest.batchDirectoryPath)
        let recorded = URL(fileURLWithPath: manifest.batchDirectoryPath, isDirectory: true)
        let name = recorded.lastPathComponent
        guard name.hasPrefix("Curatare-"),
              !manifest.batchDirectoryPath.split(separator: "/").contains(".."),
              recorded.deletingLastPathComponent().standardizedFileURL.path == trashRootURL.standardizedFileURL.path else {
            throw invalid
        }
        let batchURL = trashRootURL.appendingPathComponent(name, isDirectory: true)
        if let type = try? FileManager.default.attributesOfItem(atPath: batchURL.path)[.type] as? FileAttributeType,
           type != .typeDirectory {
            throw invalid
        }
        return batchURL
    }

    /// Güvenlik: tur içindeki bir öğenin yolunu yalnızca tur klasörünün içinde kalıyorsa döndürür. Mutlak yollar, `..`
    /// bileşenleri ve tur dışına çıkan sembolik bağlantılı üst klasörler reddedilir (öğenin kendisi bağlantı olabilir).
    private func containedURL(relativePath: String, in batchURL: URL) -> URL? {
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard !relativePath.isEmpty, !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            return nil
        }
        let target = batchURL.appendingPathComponent(relativePath)
        let resolvedBatch = batchURL.resolvingSymlinksInPath().path
        let resolvedParent = target.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard resolvedParent == resolvedBatch || resolvedParent.hasPrefix(resolvedBatch + "/") else { return nil }
        return target
    }

    /// Eski sürümler geri yüklemede yerinden ettikleri öğeyi tur içinde kayıtsız bir `<yol>.conflict` olarak bırakırdı.
    /// Tur klasörü silinmeden önce bu öğeler kendi turlarına taşınır ve kayda geçecek manifest döndürülür; böylece hiç
    /// listelenmemiş veri kalıcı silinmez. Kayıt defterine yazmak çağıranın işidir.
    private func rescueLegacyConflicts(of items: [TrashedItemRecord], title: String, in batchURL: URL) -> TrashBatchManifest? {
        let fm = FileManager.default
        let date = Date()
        var target: (id: String, url: URL)?
        var records: [TrashedItemRecord] = []
        for item in items {
            guard let conflictURL = containedURL(relativePath: item.trashedRelativePath + ".conflict", in: batchURL),
                  fm.fileExists(atPath: conflictURL.path) else { continue }
            let batch = target ?? makeBatchDirectoryURL(date: date)
            let destURL = batch.url.appendingPathComponent(item.trashedRelativePath)
            let size = DiskSpace.size(of: conflictURL)
            guard (try? fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)) != nil,
                  (try? fm.moveItem(at: conflictURL, to: destURL)) != nil else { continue }
            target = batch
            records.append(TrashedItemRecord(
                originalPath: item.originalPath,
                trashedRelativePath: item.trashedRelativePath,
                sizeBytes: size,
                category: item.category,
                bundleID: item.bundleID
            ))
        }
        guard let target, !records.isEmpty else { return nil }
        let rescued = TrashBatchManifest(
            id: target.id,
            createdAt: date,
            title: title,
            batchDirectoryPath: target.url.path,
            items: records,
            totalBytes: records.map(\.sizeBytes).saturatingSum()
        )
        if let data = try? Self.encoder.encode(rescued) {
            try? data.write(to: target.url.appendingPathComponent("manifest.json"), options: .atomic)
        }
        return rescued
    }

    /// Kaynağın göreli yolunu (`user/...` veya `system/...`) üretir.
    public func relativeStagingPath(for absolutePath: String) -> String {
        let stdHome = homeDirectoryURL.resolvingSymlinksInPath().standardizedFileURL.path
        let stdPath = URL(fileURLWithPath: absolutePath).resolvingSymlinksInPath().standardizedFileURL.path
        if stdPath.hasPrefix(stdHome + "/") {
            let suffix = String(stdPath.dropFirst(stdHome.count + 1))
            return "user/" + suffix
        }
        let trimmed = stdPath.hasPrefix("/") ? String(stdPath.dropFirst()) : stdPath
        return "system/" + trimmed
    }

    private func saveManifest(_ manifest: TrashBatchManifest, inBatchDirectory batchURL: URL) throws {
        let manifestFile = batchURL.appendingPathComponent("manifest.json")
        let data = try Self.encoder.encode(manifest)
        try data.write(to: manifestFile, options: .atomic)

        var existing = listBatches().filter { $0.id != manifest.id }
        existing.insert(manifest, at: 0)
        try writeRegistry(existing)
    }

    private func writeRegistry(_ batches: [TrashBatchManifest]) throws {
        let dir = registryFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try Self.encoder.encode(batches)
        try data.write(to: registryFileURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
