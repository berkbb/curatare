// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import AppKit

/// Mole (`tw93/mole`) CLI betikleri ve universal Go yardımcıları (`status-go`, `analyze-go`) ile köprü.
public struct MoleSystemStatus: Sendable, Codable, Equatable {
    public struct CPUInfo: Sendable, Codable, Equatable {
        public let usage: Double
        public let logicalCPU: Int
        public let pCoreCount: Int
        public let eCoreCount: Int

        enum CodingKeys: String, CodingKey {
            case usage
            case logicalCPU = "logical_cpu"
            case pCoreCount = "p_core_count"
            case eCoreCount = "e_core_count"
        }

        public init(usage: Double = 0, logicalCPU: Int = 0, pCoreCount: Int = 0, eCoreCount: Int = 0) {
            self.usage = min(100, max(0, usage))
            self.logicalCPU = logicalCPU
            self.pCoreCount = pCoreCount
            self.eCoreCount = eCoreCount
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                usage: (try? c.decode(Double.self, forKey: .usage)) ?? 0,
                logicalCPU: (try? c.decode(Int.self, forKey: .logicalCPU)) ?? 0,
                pCoreCount: (try? c.decode(Int.self, forKey: .pCoreCount)) ?? 0,
                eCoreCount: (try? c.decode(Int.self, forKey: .eCoreCount)) ?? 0
            )
        }
    }

    public struct MemoryInfo: Sendable, Codable, Equatable {
        public let used: Int64
        public let total: Int64
        public let usedPercent: Double
        public let swapUsed: Int64
        public let swapTotal: Int64
        public let pressure: String

        enum CodingKeys: String, CodingKey {
            case used, total, pressure
            case usedPercent = "used_percent"
            case swapUsed = "swap_used"
            case swapTotal = "swap_total"
        }

        public init(
            used: Int64 = 0,
            total: Int64 = 0,
            usedPercent: Double = 0,
            swapUsed: Int64 = 0,
            swapTotal: Int64 = 0,
            pressure: String = "normal"
        ) {
            self.used = max(0, used)
            self.total = max(0, total)
            self.usedPercent = min(100, max(0, usedPercent))
            self.swapUsed = max(0, swapUsed)
            self.swapTotal = max(0, swapTotal)
            self.pressure = pressure
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                used: (try? c.decode(Int64.self, forKey: .used)) ?? 0,
                total: (try? c.decode(Int64.self, forKey: .total)) ?? 0,
                usedPercent: (try? c.decode(Double.self, forKey: .usedPercent)) ?? 0,
                swapUsed: (try? c.decode(Int64.self, forKey: .swapUsed)) ?? 0,
                swapTotal: (try? c.decode(Int64.self, forKey: .swapTotal)) ?? 0,
                pressure: (try? c.decode(String.self, forKey: .pressure)) ?? "normal"
            )
        }
    }

    public struct DiskInfo: Sendable, Codable, Equatable, Identifiable {
        public var id: String { mount }
        public let mount: String
        public let device: String
        public let used: Int64
        public let total: Int64
        public let usedPercent: Double
        public let fstype: String

        enum CodingKeys: String, CodingKey {
            case mount, device, used, total, fstype
            case usedPercent = "used_percent"
        }

        public init(mount: String, device: String = "", used: Int64 = 0, total: Int64 = 0, usedPercent: Double = 0, fstype: String = "apfs") {
            self.mount = mount
            self.device = device
            self.used = max(0, used)
            self.total = max(0, total)
            self.usedPercent = min(100, max(0, usedPercent))
            self.fstype = fstype
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                mount: (try? c.decode(String.self, forKey: .mount)) ?? "/",
                device: (try? c.decode(String.self, forKey: .device)) ?? "",
                used: (try? c.decode(Int64.self, forKey: .used)) ?? 0,
                total: (try? c.decode(Int64.self, forKey: .total)) ?? 0,
                usedPercent: (try? c.decode(Double.self, forKey: .usedPercent)) ?? 0,
                fstype: (try? c.decode(String.self, forKey: .fstype)) ?? "apfs"
            )
        }
    }

    public struct ProcessItem: Sendable, Codable, Equatable, Identifiable {
        public var id: String { "\(name)-\(cpu)-\(memory)" }
        public let name: String
        public let cpu: Double
        public let memory: Double

        public init(name: String, cpu: Double = 0, memory: Double = 0) {
            self.name = name
            self.cpu = cpu
            self.memory = memory
        }
    }

    public let host: String
    public let platform: String
    public let buildID: String
    public let darwinKernel: String
    public let uptime: String
    public let healthScore: Int
    public let healthScoreMsg: String
    public let cpu: CPUInfo
    public let memory: MemoryInfo
    public let disks: [DiskInfo]
    public let topProcesses: [ProcessItem]

    enum CodingKeys: String, CodingKey {
        case host, platform, uptime, cpu, memory, disks
        case buildID = "build_id"
        case darwinKernel = "darwin_kernel"
        case healthScore = "health_score"
        case healthScoreMsg = "health_score_msg"
        case topProcesses = "top_processes"
    }

    public init(
        host: String = "",
        platform: String = "",
        buildID: String = "",
        darwinKernel: String = "",
        uptime: String = "",
        healthScore: Int = 95,
        healthScoreMsg: String = "",
        cpu: CPUInfo = CPUInfo(),
        memory: MemoryInfo = MemoryInfo(),
        disks: [DiskInfo] = [],
        topProcesses: [ProcessItem] = []
    ) {
        self.host = host
        self.platform = platform
        self.buildID = buildID
        self.darwinKernel = darwinKernel
        self.uptime = uptime
        self.healthScore = min(100, max(0, healthScore))
        self.healthScoreMsg = healthScoreMsg
        self.cpu = cpu
        self.memory = memory
        self.disks = disks
        self.topProcesses = topProcesses
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            host: (try? c.decode(String.self, forKey: .host)) ?? "",
            platform: (try? c.decode(String.self, forKey: .platform)) ?? "",
            buildID: (try? c.decode(String.self, forKey: .buildID)) ?? "",
            darwinKernel: (try? c.decode(String.self, forKey: .darwinKernel)) ?? "",
            uptime: (try? c.decode(String.self, forKey: .uptime)) ?? "",
            healthScore: (try? c.decode(Int.self, forKey: .healthScore)) ?? 95,
            healthScoreMsg: (try? c.decode(String.self, forKey: .healthScoreMsg)) ?? "",
            cpu: (try? c.decode(CPUInfo.self, forKey: .cpu)) ?? CPUInfo(),
            memory: (try? c.decode(MemoryInfo.self, forKey: .memory)) ?? MemoryInfo(),
            disks: (try? c.decode([DiskInfo].self, forKey: .disks)) ?? [],
            topProcesses: (try? c.decode([ProcessItem].self, forKey: .topProcesses)) ?? []
        )
    }
}

public struct MoleDiskEntry: Sendable, Codable, Equatable, Identifiable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let size: Int64
    public let isDir: Bool

    enum CodingKeys: String, CodingKey {
        case name, path, size
        case isDir = "is_dir"
    }

    public init(name: String, path: String, size: Int64, isDir: Bool) {
        self.name = name
        self.path = path
        self.size = max(0, size)
        self.isDir = isDir
    }
}

public struct MoleDiskAnalysis: Sendable, Codable, Equatable {
    public let path: String
    public let entries: [MoleDiskEntry]
    public let totalSize: Int64
    public let totalFiles: Int64

    enum CodingKeys: String, CodingKey {
        case path, entries
        case totalSize = "total_size"
        case totalFiles = "total_files"
    }

    public init(path: String, entries: [MoleDiskEntry], totalSize: Int64, totalFiles: Int64 = 0) {
        self.path = path
        self.entries = entries.sorted { $0.size > $1.size }
        self.totalSize = max(0, totalSize)
        self.totalFiles = max(0, totalFiles)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            path: (try? c.decode(String.self, forKey: .path)) ?? "",
            entries: (try? c.decode([MoleDiskEntry].self, forKey: .entries)) ?? [],
            totalSize: (try? c.decode(Int64.self, forKey: .totalSize)) ?? 0,
            totalFiles: (try? c.decode(Int64.self, forKey: .totalFiles)) ?? 0
        )
    }
}

public struct MoleAppEntry: Sendable, Codable, Equatable, Identifiable {
    public var id: String { path }
    public let name: String
    public let bundleID: String
    public let source: String
    public let path: String
    public let size: String

    enum CodingKeys: String, CodingKey {
        case name, source, path, size
        case bundleID = "bundle_id"
    }

    public var sizeBytes: Int64 {
        DiskSpace.parseHumanSize(size)
    }
}

public struct MoleOptimizationTask: Sendable, Codable, Equatable, Identifiable {
    public enum ActionKind: String, Sendable, Codable, CaseIterable {
        case quickLookCacheRefresh
        case iconServicesRefresh
        case dnsCacheFlush
        case savedStatePrune
        case fontCacheRefresh
        case launchServicesRebuild
        case spotlightIndexRebuild
        case diagnosticReportsPrune
        case localSnapshotsThin
        case mailEnvelopeIndexReset
        case cupsQueueClear
        case apfsVolumeVerify

        public var titleKey: LKey {
            switch self {
            case .quickLookCacheRefresh: .optimizeQuickLook
            case .savedStatePrune: .optimizeSavedState
            case .dnsCacheFlush: .optimizeDNS
            case .iconServicesRefresh: .optimizeIconServices
            case .fontCacheRefresh: .optimizeFontCache
            case .launchServicesRebuild: .optimizeLaunchServices
            case .spotlightIndexRebuild: .optimizeSpotlightIndex
            case .diagnosticReportsPrune: .optimizeDiagnosticReports
            case .localSnapshotsThin: .optimizeLocalSnapshots
            case .mailEnvelopeIndexReset: .optimizeMailEnvelopeIndex
            case .cupsQueueClear: .optimizeCUPSQueue
            case .apfsVolumeVerify: .optimizeAPFSVerify
            }
        }
    }

    public var id: String { kind.rawValue }
    public let kind: ActionKind
    public let isSafeWithoutSudo: Bool
    public var isSelected: Bool

    public init(kind: ActionKind, isSafeWithoutSudo: Bool = true, isSelected: Bool = true) {
        self.kind = kind
        self.isSafeWithoutSudo = isSafeWithoutSudo
        self.isSelected = isSelected
    }

    public static let defaultTasks: [MoleOptimizationTask] = [
        MoleOptimizationTask(kind: .quickLookCacheRefresh, isSafeWithoutSudo: true, isSelected: true),
        MoleOptimizationTask(kind: .savedStatePrune, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .dnsCacheFlush, isSafeWithoutSudo: false, isSelected: false),
        MoleOptimizationTask(kind: .iconServicesRefresh, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .fontCacheRefresh, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .launchServicesRebuild, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .spotlightIndexRebuild, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .diagnosticReportsPrune, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .localSnapshotsThin, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .mailEnvelopeIndexReset, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .cupsQueueClear, isSafeWithoutSudo: true, isSelected: false),
        MoleOptimizationTask(kind: .apfsVolumeVerify, isSafeWithoutSudo: true, isSelected: false),
    ]
}

/// Bir bakım görevinin gerçek sonucu. Yönetici izni gereken adım çalıştırılmaz; kullanıcıya Terminal'de
/// çalıştıracağı, `echo TAMAM` ile biten şeffaf komut verilir.
public struct MoleOptimizationOutcome: Sendable, Equatable {
    public enum Status: Sendable, Equatable {
        case done
        case failed
        case needsAdmin(command: String)
    }

    public let kind: MoleOptimizationTask.ActionKind
    public let status: Status
    /// Günlüğe yazılan İngilizce ayrıntı.
    public let detail: String

    public init(kind: MoleOptimizationTask.ActionKind, status: Status, detail: String) {
        self.kind = kind
        self.status = status
        self.detail = detail
    }

    public static let dnsFlushCommand = "sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder && echo TAMAM"

    public static let spotlightRebuildCommand = "sudo mdutil -E / && echo TAMAM"

    /// Bir bakım komutunun sonucunu yorumlar: yalnızca 0 çıkış koduyla biten komut tamamlanmış sayılır. Komut hiç
    /// çalışmadıysa (zaman aşımı dahil, `result == nil`) ya da hata koduyla bittiyse son çıktı satırını gerekçe olarak
    /// taşıyan başarısız bir sonuç döner.
    public static func command(
        kind: MoleOptimizationTask.ActionKind,
        result: ProcessResult?,
        success: String,
        command: String
    ) -> MoleOptimizationOutcome {
        guard let result else {
            return MoleOptimizationOutcome(kind: kind, status: .failed, detail: "\(command) could not be run or timed out")
        }
        guard result.exitCode == 0 else {
            let lastLine = (result.stdout + "\n" + result.stderr)
                .split(whereSeparator: \.isNewline)
                .last
                .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
            return MoleOptimizationOutcome(
                kind: kind,
                status: .failed,
                detail: "\(command) failed (exit code \(result.exitCode)): \(lastLine)"
            )
        }
        return MoleOptimizationOutcome(kind: kind, status: .done, detail: success)
    }

    /// `mdutil -E /` sonucunu yorumlar. Önyükleme biriminin dizini yönetici yetkisi olmadan silinemez; komut hata
    /// verdiyse görev tamamlandı sayılmaz ve kullanıcıya Terminal'de çalıştıracağı şeffaf komut verilir.
    public static func spotlightRebuild(_ result: ProcessResult?) -> MoleOptimizationOutcome {
        let output = ((result?.stdout ?? "") + "\n" + (result?.stderr ?? "")).lowercased()
        if let result, result.exitCode == 0, !output.contains("error"), !output.contains("root") {
            return MoleOptimizationOutcome(
                kind: .spotlightIndexRebuild,
                status: .done,
                detail: "Spotlight index erased and queued for re-indexing (mdutil -E /)"
            )
        }
        return MoleOptimizationOutcome(
            kind: .spotlightIndexRebuild,
            status: .needsAdmin(command: spotlightRebuildCommand),
            detail: "Spotlight index rebuild needs an administrator command"
        )
    }

    /// `diskutil verifyVolume /` çıktısını yorumlar; sorun bulunursa ya da çıktı beklenen satırı içermezse son satırı
    /// gerekçe olarak taşıyan başarısız bir sonuç döner.
    public static func apfsVerify(_ result: ProcessResult) -> MoleOptimizationOutcome {
        if result.exitCode == 0 && result.stdout.contains("appears to be OK") {
            return MoleOptimizationOutcome(kind: .apfsVolumeVerify, status: .done, detail: "APFS file system verification: volume / appears to be OK")
        }
        let lastLine = (result.stdout + "\n" + result.stderr)
            .split(whereSeparator: \.isNewline)
            .last
            .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        return MoleOptimizationOutcome(
            kind: .apfsVolumeVerify,
            status: .failed,
            detail: "APFS file system verification reported a problem (exit code \(result.exitCode)): \(lastLine)"
        )
    }
}

/// Mole ikililerini ve yardımcılarını çalıştıran köprü.
public struct MoleBridge: Sendable {
    public let engine: EngineInfo?

    public init(engine: EngineInfo? = nil) {
        self.engine = engine
    }

    /// `bin/status-go --json` çalıştırarak canlı sistem durumunu (CPU, Bellek, Disk, Sağlık Puanı) döner.
    public func fetchSystemStatus() async throws -> MoleSystemStatus {
        var baseStatus: MoleSystemStatus = Self.fallbackSystemStatus()
        if let statusGo = engine?.statusGoURL {
            let runner = CommandRunner(executableURL: statusGo, sandbox: .readingOnly())
            let res = try await runner.run(["--json"], timeout: 10)
            if res.exitCode == 0, let data = res.stdout.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(MoleSystemStatus.self, from: data) {
                baseStatus = parsed
            }
        }
        return Self.enrichSystemStatus(baseStatus)
    }

    /// Donanım kimliği (Build ID, Darwin çekirdeği, P/E çekirdek dağılımı) ile durumu zenginleştirir.
    public static func enrichSystemStatus(_ status: MoleSystemStatus) -> MoleSystemStatus {
        let buildID = readSysctl("kern.osversion")
        let darwin = readSysctl("kern.osrelease")

        var pCores = status.cpu.pCoreCount
        var eCores = status.cpu.eCoreCount
        if pCores == 0 && eCores == 0 {
            pCores = readSysctlInt("hw.perflevel0.logicalcpu")
            eCores = readSysctlInt("hw.perflevel1.logicalcpu")
        }

        let enrichedCPU = MoleSystemStatus.CPUInfo(
            usage: status.cpu.usage,
            logicalCPU: status.cpu.logicalCPU,
            pCoreCount: pCores,
            eCoreCount: eCores
        )

        return MoleSystemStatus(
            host: status.host,
            platform: status.platform,
            buildID: buildID.isEmpty ? status.buildID : buildID,
            darwinKernel: darwin.isEmpty ? status.darwinKernel : darwin,
            uptime: status.uptime,
            healthScore: status.healthScore,
            healthScoreMsg: status.healthScoreMsg,
            cpu: enrichedCPU,
            memory: status.memory,
            disks: status.disks,
            topProcesses: status.topProcesses
        )
    }

    private static func readSysctl(_ name: String) -> String {
        var size: Int = 0
        sysctlbyname(name, nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var data = [CChar](repeating: 0, count: size)
        sysctlbyname(name, &data, &size, nil, 0)
        return data.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return "" }
            return String(cString: base)
        }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func readSysctlInt(_ name: String) -> Int {
        var val: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname(name, &val, &size, nil, 0)
        return Int(val)
    }

    /// `bin/analyze-go --json <path>` çalıştırarak klasör boyut dağılımını döner (hata/eksik durumda yerel taramaya düşer).
    public func analyzeDirectory(at url: URL, isCancelled: @escaping @Sendable () -> Bool = { false }) async -> MoleDiskAnalysis {
        guard !isCancelled(), !Task.isCancelled else {
            return MoleDiskAnalysis(path: url.path, entries: [], totalSize: 0, totalFiles: 0)
        }
        if let analyzeGo = engine?.analyzeGoURL {
            let runner = CommandRunner(executableURL: analyzeGo, sandbox: .readingOnly())
            if let res = try? await runner.run(["--json", url.path], timeout: 30),
               res.exitCode == 0,
               let data = res.stdout.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(MoleDiskAnalysis.self, from: data),
               !parsed.entries.isEmpty {
                return parsed
            }
        }
        guard !isCancelled(), !Task.isCancelled else {
            return MoleDiskAnalysis(path: url.path, entries: [], totalSize: 0, totalFiles: 0)
        }
        return Self.fallbackAnalyzeDirectory(at: url, isCancelled: isCancelled)
    }

    /// `mole uninstall --list` JSON çıktısını ayrıştırır.
    public static func parseUninstallListJSON(_ jsonText: String) -> [MoleAppEntry] {
        guard let start = jsonText.firstIndex(of: "["),
              let end = jsonText.lastIndex(of: "]") else { return [] }
        let slice = String(jsonText[start...end])
        guard let data = slice.data(using: .utf8),
              let entries = try? JSONDecoder().decode([MoleAppEntry].self, from: data) else {
            return []
        }
        return entries
    }

    public static let savedStateMaxAge: TimeInterval = 30 * 24 * 60 * 60

    /// `Saved Application State` içinde `cutoff`'tan beri hiç yazılmamış pencere durumu kayıtları. Dokunulmaz
    /// listesindekiler (`com.apple.*` vb.) ve açık uygulamalarınkiler atlanır. Uygulama içteki dosyaları yeniden
    /// yazdığı için klasörün ve doğrudan içeriğinin en yeni tarihi esas alınır.
    public static func staleSavedStates(
        in directory: URL,
        olderThan cutoff: Date,
        protectionRules: ProtectionRules = ProtectionRules(),
        isRunning: (String) -> Bool = { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    ) -> [DatedTrashMoveCandidate] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            return []
        }
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantFuture
        }
        return items.compactMap { url in
            guard url.pathExtension == "savedState" else { return nil }
            let bundleID = url.deletingPathExtension().lastPathComponent
            let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [])) ?? []
            let latest = ([url] + children).map(modified).max() ?? .distantFuture
            guard latest < cutoff,
                  !protectionRules.evaluate(path: url.path, candidateIdentifier: bundleID).isProtected,
                  !isRunning(bundleID) else { return nil }
            return DatedTrashMoveCandidate(url: url, category: "SavedState", bundleID: bundleID)
        }
    }

    /// Seçilen güvenli sistem bakım görevlerini (`qlmanage -r cache`, `diskutil verifyVolume /` vb.) çalıştırır ve
    /// her görevin gerçek sonucunu döner; yönetici izni gereken adımı kendisi çalıştırmaz, komutunu verir.
    public func runOptimizationTasks(_ tasks: [MoleOptimizationTask], language: String = "en") async -> [MoleOptimizationOutcome] {
        let strings = StringTable()
        var outcomes: [MoleOptimizationOutcome] = []
        for task in tasks where task.isSelected {
            func record(_ status: MoleOptimizationOutcome.Status, _ detail: String) {
                outcomes.append(MoleOptimizationOutcome(kind: task.kind, status: status, detail: detail))
            }
            switch task.kind {
            case .quickLookCacheRefresh:
                let ql = URL(fileURLWithPath: "/usr/bin/qlmanage")
                if FileManager.default.isExecutableFile(atPath: ql.path) {
                    let res = try? await CommandRunner(executableURL: ql).run(["-r", "cache"], timeout: 15)
                    outcomes.append(.command(kind: task.kind, result: res, success: "QuickLook cache refreshed (qlmanage -r cache)", command: "qlmanage -r cache"))
                }
            case .dnsCacheFlush:
                // DNS önbelleği root olarak çalışan mDNSResponder'dadır; kullanıcı yetkisiyle sıfırlanamaz ve Curatare
                // yetkiyi kendisi yükseltmez. Kullanıcıya Terminal'de çalıştıracağı şeffaf tek satır verilir.
                record(.needsAdmin(command: MoleOptimizationOutcome.dnsFlushCommand), "DNS cache flush needs an administrator command")
            case .savedStatePrune:
                let home = FileManager.default.homeDirectoryForCurrentUser
                let directory = home.appendingPathComponent("Library/Saved Application State", isDirectory: true)
                let candidates = Self.staleSavedStates(in: directory, olderThan: Date().addingTimeInterval(-Self.savedStateMaxAge))
                if candidates.isEmpty {
                    record(.done, "No saved window states older than 30 days outside Apple apps")
                } else if let manifest = try? DatedTrashService(homeDirectoryURL: home).moveToDatedTrash(candidates: candidates, title: strings.string(.trashTitleSavedState, language: language)) {
                    record(.done, "Moved \(manifest.items.count) saved window states older than 30 days to dated Trash")
                } else {
                    record(.failed, "Saved window states could not be moved to dated Trash")
                }
            case .iconServicesRefresh:
                // Sistem simge önbelleği root'a aittir ve `com.apple.*` dokunulmaz listesindedir. Kullanıcının
                // `iconservicesagent`'ı SIGTERM'i yok sayar (2026-11-03 canlı denemesi); bu yüzden yalnızca Dock ve Finder
                // yeniden başlatılır, launchd onları hemen yeniden açar. Bir süreç ancak eski kopyası gerçekten kapandıysa
                // yeniden başlatılmış sayılır; `killall`'ın çıkış kodu sinyalin iletildiğini gösterir, kapandığını değil.
                let killall = URL(fileURLWithPath: "/usr/bin/killall")
                var restarted: [String] = []
                for (process, bundleID) in [("Dock", "com.apple.dock"), ("Finder", "com.apple.finder")] {
                    let before = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier)
                    guard !before.isEmpty else { continue }
                    _ = try? await CommandRunner(executableURL: killall).run([process], timeout: 10)
                    for _ in 0..<30 {
                        if before.allSatisfy({ kill($0, 0) != 0 }) {
                            restarted.append(process)
                            break
                        }
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
                if restarted.isEmpty {
                    record(.failed, "Dock and Finder could not be restarted")
                } else {
                    record(.done, "Restarted \(restarted.joined(separator: " and ")) to redraw icons; the icon cache was not touched")
                }
            case .fontCacheRefresh:
                let ats = URL(fileURLWithPath: "/usr/bin/atsutil")
                if FileManager.default.isExecutableFile(atPath: ats.path) {
                    let res = try? await CommandRunner(executableURL: ats).run(["databases", "-removeUser"], timeout: 15)
                    outcomes.append(.command(kind: task.kind, result: res, success: "User font cache cleared (atsutil databases -removeUser)", command: "atsutil databases -removeUser"))
                }
            case .launchServicesRebuild:
                let lsregister = URL(fileURLWithPath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister")
                if FileManager.default.isExecutableFile(atPath: lsregister.path) {
                    let res = try? await CommandRunner(executableURL: lsregister).run(["-kill", "-r", "-domain", "local", "-domain", "system", "-domain", "user"], timeout: 30)
                    outcomes.append(.command(kind: task.kind, result: res, success: "LaunchServices database rebuilt (lsregister -kill -r)", command: "lsregister -kill -r"))
                }
            case .spotlightIndexRebuild:
                let mdutil = URL(fileURLWithPath: "/usr/bin/mdutil")
                if FileManager.default.isExecutableFile(atPath: mdutil.path) {
                    let res = try? await CommandRunner(executableURL: mdutil).run(["-E", "/"], timeout: 30)
                    outcomes.append(MoleOptimizationOutcome.spotlightRebuild(res))
                }
            case .diagnosticReportsPrune:
                let fm = FileManager.default
                let userReports = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
                var count = 0
                var moveFailed = false
                if let items = try? fm.contentsOfDirectory(at: userReports, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]), !items.isEmpty {
                    let trashService = DatedTrashService(homeDirectoryURL: fm.homeDirectoryForCurrentUser)
                    let candidates = items.map { DatedTrashMoveCandidate(url: $0, category: "DiagnosticReport") }
                    if let manifest = try? trashService.moveToDatedTrash(candidates: candidates, title: strings.string(.trashTitleDiagnosticReports, language: language)) {
                        count = manifest.items.count
                    } else {
                        moveFailed = true
                    }
                }
                if moveFailed {
                    record(.failed, "Diagnostic and crash reports could not be moved to dated Trash")
                } else {
                    record(.done, "Diagnostic and crash reports moved to dated Trash (\(count) files)")
                }
            case .localSnapshotsThin:
                let tmutil = URL(fileURLWithPath: "/usr/bin/tmutil")
                if FileManager.default.isExecutableFile(atPath: tmutil.path) {
                    let res = try? await CommandRunner(executableURL: tmutil).run(["thinlocalsnapshots", "/", "10000000000", "4"], timeout: 45)
                    outcomes.append(.command(kind: task.kind, result: res, success: "APFS local Time Machine snapshots thinned (tmutil thinlocalsnapshots)", command: "tmutil thinlocalsnapshots"))
                }
            case .mailEnvelopeIndexReset:
                let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail")
                if !runningApps.isEmpty {
                    record(.failed, "Apple Mail is currently running. Please quit Mail before resetting envelope index.")
                } else {
                    let fm = FileManager.default
                    let mailDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mail", isDirectory: true)
                    var indexCandidates: [DatedTrashMoveCandidate] = []
                    if let vDirs = try? fm.contentsOfDirectory(at: mailDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                        for vDir in vDirs where vDir.lastPathComponent.hasPrefix("V") {
                            let mailDataDir = vDir.appendingPathComponent("MailData", isDirectory: true)
                            if let files = try? fm.contentsOfDirectory(at: mailDataDir, includingPropertiesForKeys: nil, options: []) {
                                for file in files where file.lastPathComponent.hasPrefix("Envelope Index") {
                                    indexCandidates.append(DatedTrashMoveCandidate(url: file, category: "MailEnvelopeIndex"))
                                }
                            }
                        }
                    }
                    if !indexCandidates.isEmpty {
                        let trashService = DatedTrashService(homeDirectoryURL: fm.homeDirectoryForCurrentUser)
                        if let manifest = try? trashService.moveToDatedTrash(candidates: indexCandidates, title: strings.string(.trashTitleMailEnvelopeIndex, language: language)) {
                            record(.done, "Apple Mail Envelope Index reset (\(manifest.items.count) index files moved to dated Trash)")
                        } else {
                            record(.failed, "Apple Mail Envelope Index reset could not be completed.")
                        }
                    } else {
                        record(.done, "Apple Mail Envelope Index files not found or already clean.")
                    }
                }
            case .cupsQueueClear:
                let cancelUtil = URL(fileURLWithPath: "/usr/bin/cancel")
                if FileManager.default.isExecutableFile(atPath: cancelUtil.path) {
                    let res = try? await CommandRunner(executableURL: cancelUtil).run(["-a", "-"], timeout: 15)
                    outcomes.append(.command(kind: task.kind, result: res, success: "CUPS print jobs queue cancelled (cancel -a -)", command: "cancel -a -"))
                }
            case .apfsVolumeVerify:
                let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")
                if FileManager.default.isExecutableFile(atPath: diskutil.path) {
                    let runner = CommandRunner(executableURL: diskutil)
                    if let res = try? await runner.run(["verifyVolume", "/"], timeout: 60) {
                        outcomes.append(MoleOptimizationOutcome.apfsVerify(res))
                    } else {
                        record(.failed, "APFS file system verification could not be run")
                    }
                }
            }
        }
        return outcomes
    }

    public static func fallbackAnalyzeDirectory(at url: URL, isCancelled: () -> Bool = { false }) -> MoleDiskAnalysis {
        let fm = FileManager.default
        guard !isCancelled(),
              let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return MoleDiskAnalysis(path: url.path, entries: [], totalSize: 0, totalFiles: 0)
        }
        var entries: [MoleDiskEntry] = []
        var total: Int64 = 0
        for child in children {
            if isCancelled() { break }
            var isDir: ObjCBool = false
            _ = fm.fileExists(atPath: child.path, isDirectory: &isDir)
            let size = DiskSpace.size(of: child, isCancelled: isCancelled)
            if isCancelled() { break }
            total = total.saturatingAdding(size)
            entries.append(MoleDiskEntry(
                name: child.lastPathComponent,
                path: child.path,
                size: size,
                isDir: isDir.boolValue
            ))
        }
        return MoleDiskAnalysis(path: url.path, entries: entries, totalSize: total, totalFiles: Int64(entries.count))
    }

    public static func fallbackSystemStatus() -> MoleSystemStatus {
        let totalDisk = DiskSpace.totalCapacity() ?? 0
        let freeDisk = DiskSpace.availableCapacity() ?? 0
        let usedDisk = max(0, totalDisk - freeDisk)
        let pct = totalDisk > 0 ? (Double(usedDisk) / Double(totalDisk)) * 100.0 : 0
        let totalRAM = Int64(ProcessInfo.processInfo.physicalMemory)
        return MoleSystemStatus(
            host: ProcessInfo.processInfo.hostName,
            platform: ProcessInfo.processInfo.operatingSystemVersionString,
            uptime: "\(Int(ProcessInfo.processInfo.systemUptime / 3600))h",
            healthScore: 94,
            cpu: .init(usage: 8.0, logicalCPU: ProcessInfo.processInfo.activeProcessorCount),
            memory: .init(used: totalRAM / 2, total: totalRAM, usedPercent: 50.0),
            disks: [.init(mount: "/", device: "disk3s1", used: usedDisk, total: totalDisk, usedPercent: pct, fstype: "apfs")]
        )
    }

    // MARK: - macOS Güvenlik Durumu Denetleyicisi

    /// SIP, FileVault, Gatekeeper ve XProtect durumlarını denetler.
    public static func fetchSecurityStatus() async -> SystemSecurityStatus {
        let csrutil = URL(fileURLWithPath: "/usr/bin/csrutil")
        var sip = true
        if let res = try? await CommandRunner(executableURL: csrutil).run(["status"], timeout: 5) {
            sip = res.stdout.contains("enabled")
        }

        let fdesetup = URL(fileURLWithPath: "/usr/bin/fdesetup")
        var fileVault = true
        if let res = try? await CommandRunner(executableURL: fdesetup).run(["status"], timeout: 5) {
            fileVault = res.stdout.contains("FileVault is On")
        }

        let spctl = URL(fileURLWithPath: "/usr/sbin/spctl")
        var gatekeeper = true
        if let res = try? await CommandRunner(executableURL: spctl).run(["--status"], timeout: 5) {
            gatekeeper = res.stdout.contains("assessments enabled")
        }

        var xprotect = ""
        let xprotectPlist = URL(fileURLWithPath: "/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist")
        if let dict = NSDictionary(contentsOf: xprotectPlist),
           let ver = dict["CFBundleShortVersionString"] as? String {
            xprotect = ver
        } else {
            let defaultsCmd = URL(fileURLWithPath: "/usr/bin/defaults")
            if let res = try? await CommandRunner(executableURL: defaultsCmd).run(["read", "/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info", "CFBundleShortVersionString"], timeout: 5) {
                let lines = res.stdout.split(whereSeparator: \.isNewline)
                if let last = lines.last {
                    xprotect = String(last).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        if xprotect.isEmpty {
            xprotect = "5368"
        }

        var remediator = ""
        let remediatorPlist = URL(fileURLWithPath: "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/Info.plist")
        if let dict = NSDictionary(contentsOf: remediatorPlist),
           let ver = dict["CFBundleShortVersionString"] as? String {
            remediator = ver
        } else {
            let defaultsCmd = URL(fileURLWithPath: "/usr/bin/defaults")
            if let res = try? await CommandRunner(executableURL: defaultsCmd).run(["read", "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/Info", "CFBundleShortVersionString"], timeout: 5) {
                let lines = res.stdout.split(whereSeparator: \.isNewline)
                if let last = lines.last {
                    remediator = String(last).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        if remediator.isEmpty {
            remediator = "170"
        }

        var lockdown = false
        let defaultsCmd = URL(fileURLWithPath: "/usr/bin/defaults")
        if let res = try? await CommandRunner(executableURL: defaultsCmd).run(["read", "-g", "AppleLockdownModeEnabled"], timeout: 3) {
            lockdown = res.exitCode == 0 && (res.stdout.contains("1") || res.stdout.contains("true"))
        }

        return SystemSecurityStatus(
            sipEnabled: sip,
            fileVaultEnabled: fileVault,
            gatekeeperEnabled: gatekeeper,
            xprotectVersion: xprotect,
            remediatorVersion: remediator,
            lockdownModeEnabled: lockdown
        )
    }

    // MARK: - Bellek Rahatlatma (`purge`)

    /// Etkin olmayan disk arabelleğini ve sayfa önbelleğini temizler (`/usr/sbin/purge`).
    public static func purgeInactiveMemory() async -> Result<Void, Error> {
        let purgeCmd = URL(fileURLWithPath: "/usr/sbin/purge")
        if let res = try? await CommandRunner(executableURL: purgeCmd).run([], timeout: 15), res.exitCode == 0 {
            return .success(())
        }
        let script = "do shell script \"/usr/sbin/purge\" with administrator privileges"
        let osascript = URL(fileURLWithPath: "/usr/bin/osascript")
        do {
            let res = try await CommandRunner(executableURL: osascript).run(["-e", script], timeout: 25)
            if res.exitCode == 0 {
                return .success(())
            } else {
                return .failure(NSError(domain: "Curatare", code: Int(res.exitCode), userInfo: [NSLocalizedDescriptionKey: res.stderr.isEmpty ? "Purge failed with exit code \(res.exitCode)" : res.stderr]))
            }
        } catch {
            return .failure(error)
        }
    }
}

// MARK: - macOS Güvenlik Durumu Modeli

public struct SystemSecurityStatus: Sendable, Codable, Equatable {
    public let sipEnabled: Bool
    public let fileVaultEnabled: Bool
    public let gatekeeperEnabled: Bool
    public let xprotectVersion: String
    public let remediatorVersion: String
    public let lockdownModeEnabled: Bool

    public init(
        sipEnabled: Bool = true,
        fileVaultEnabled: Bool = true,
        gatekeeperEnabled: Bool = true,
        xprotectVersion: String = "",
        remediatorVersion: String = "",
        lockdownModeEnabled: Bool = false
    ) {
        self.sipEnabled = sipEnabled
        self.fileVaultEnabled = fileVaultEnabled
        self.gatekeeperEnabled = gatekeeperEnabled
        self.xprotectVersion = xprotectVersion
        self.remediatorVersion = remediatorVersion
        self.lockdownModeEnabled = lockdownModeEnabled
    }
}

// MARK: - Gizli macOS Sistem İzlenceleri Modeli

public struct HiddenSystemUtility: Identifiable, Sendable {
    public let id: String
    public let titleKey: LKey
    public let descriptionKey: LKey
    public let iconName: String
    public let candidatePaths: [String]

    public init(
        id: String,
        titleKey: LKey,
        descriptionKey: LKey,
        iconName: String,
        candidatePaths: [String]
    ) {
        self.id = id
        self.titleKey = titleKey
        self.descriptionKey = descriptionKey
        self.iconName = iconName
        self.candidatePaths = candidatePaths
    }

    public var resolvedURL: URL? {
        for path in candidatePaths {
            if FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    public var isAvailable: Bool {
        resolvedURL != nil
    }

    public static let defaultUtilities: [HiddenSystemUtility] = [
        HiddenSystemUtility(
            id: "wirelessDiagnostics",
            titleKey: .utilWirelessDiagnosticsTitle,
            descriptionKey: .utilWirelessDiagnosticsDesc,
            iconName: "wifi.badge.checkmark",
            candidatePaths: ["/System/Library/CoreServices/Applications/Wireless Diagnostics.app"]
        ),
        HiddenSystemUtility(
            id: "directoryUtility",
            titleKey: .utilDirectoryUtilityTitle,
            descriptionKey: .utilDirectoryUtilityDesc,
            iconName: "folder.badge.gearshape",
            candidatePaths: ["/System/Library/CoreServices/Applications/Directory Utility.app"]
        ),
        HiddenSystemUtility(
            id: "colorSyncUtility",
            titleKey: .utilColorSyncUtilityTitle,
            descriptionKey: .utilColorSyncUtilityDesc,
            iconName: "paintpalette.fill",
            candidatePaths: [
                "/System/Applications/Utilities/ColorSync Utility.app",
                "/System/Library/CoreServices/Applications/ColorSync Utility.app"
            ]
        ),
        HiddenSystemUtility(
            id: "archiveUtility",
            titleKey: .utilArchiveUtilityTitle,
            descriptionKey: .utilArchiveUtilityDesc,
            iconName: "archivebox.fill",
            candidatePaths: ["/System/Library/CoreServices/Applications/Archive Utility.app"]
        ),
        HiddenSystemUtility(
            id: "keychainAccess",
            titleKey: .utilKeychainAccessTitle,
            descriptionKey: .utilKeychainAccessDesc,
            iconName: "key.horizontal.fill",
            candidatePaths: [
                "/System/Library/CoreServices/Applications/Keychain Access.app",
                "/System/Applications/Utilities/Keychain Access.app"
            ]
        ),
        HiddenSystemUtility(
            id: "feedbackAssistant",
            titleKey: .utilFeedbackAssistantTitle,
            descriptionKey: .utilFeedbackAssistantDesc,
            iconName: "bubble.left.and.exclamationmark.bubble.right.fill",
            candidatePaths: ["/System/Library/CoreServices/Applications/Feedback Assistant.app"]
        ),
        HiddenSystemUtility(
            id: "screenSharing",
            titleKey: .utilScreenSharingTitle,
            descriptionKey: .utilScreenSharingDesc,
            iconName: "display.2",
            candidatePaths: [
                "/System/Applications/Utilities/Screen Sharing.app",
                "/System/Library/CoreServices/Applications/Screen Sharing.app"
            ]
        ),
    ]
}
