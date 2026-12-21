// SPDX-License-Identifier: GPL-3.0-or-later
@testable import Curatare
import CuratareCore
import Foundation
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// A fake home with one uninstalled-app leftover in ~/Library/Preferences and empty app, system and GitHub folders.
private struct ScanFixture {
    let home: URL
    let leftover: URL
    let scanner: LibraryScanner

    init() throws {
        let fm = FileManager.default
        home = fm.temporaryDirectory.appendingPathComponent("curatare-shortcuts-\(UUID().uuidString)", isDirectory: true)
        let apps = home.appendingPathComponent("FakeApplications", isDirectory: true)
        let systemLibrary = home.appendingPathComponent("FakeSystemLibrary", isDirectory: true)
        let github = home.appendingPathComponent("Documents/GitHub", isDirectory: true)
        for folder in [apps, systemLibrary, github] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        leftover = home.appendingPathComponent("Library/Preferences/com.removedvendor.oldapp.plist")
        try fm.createDirectory(at: leftover.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: 4096).write(to: leftover)
        scanner = LibraryScanner(homeDirectoryURL: home, systemLibraryURL: systemLibrary, applicationDirectories: [apps], githubDirectoryURL: github)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

@Suite("Shortcuts actions")
@MainActor
struct ShortcutActionsTests {
    @Test("Scan reports the leftover with its size and group, and moves nothing")
    func scanReportsAndKeepsFiles() async throws {
        let fixture = try ScanFixture()
        defer { fixture.remove() }
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.language = .en

        let result = try await ShortcutActions.scan(group: nil, scanner: fixture.scanner, settings: settings, log: AppLog(directory: nil))
        let report = fixture.scanner.localized(to: "en").scanAll()
        let finding = try #require(report.findings.first)
        #expect(report.findings.count == 1)
        #expect(result.bytes == finding.sizeBytes)
        #expect(result.bytes > 0)
        // The summary names the section and the group, never the file.
        #expect(result.message.hasPrefix(settings.L(.navLibraryAudit)))
        #expect(result.message.contains(settings.L(ShortcutActions.groupTitleKey(finding.group))))
        #expect(!result.message.contains("oldapp"))
        #expect(!result.message.contains(fixture.home.path))
        // Read-only: the leftover is still in place and no Trash folder was created.
        #expect(FileManager.default.fileExists(atPath: fixture.leftover.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.home.appendingPathComponent(".Trash").path))
    }

    @Test("A group filter counts only that group")
    func scanFiltersByGroup() async throws {
        let fixture = try ScanFixture()
        defer { fixture.remove() }
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.language = .tr

        let finding = try #require(fixture.scanner.scanAll().findings.first)
        let other = try #require(AuditGroup.allCases.first { $0 != finding.group })
        let same = try await ShortcutActions.scan(group: finding.group, scanner: fixture.scanner, settings: settings, log: AppLog(directory: nil))
        let empty = try await ShortcutActions.scan(group: other, scanner: fixture.scanner, settings: settings, log: AppLog(directory: nil))
        #expect(same.bytes == finding.sizeBytes)
        #expect(empty.bytes == 0)
        #expect(empty.message == settings.LF(.intentResultScan, settings.L(ShortcutActions.groupTitleKey(other)), 0, DiskSpace.formatBytes(0)))
    }

    @Test("The user's keep-safe list is honoured")
    func scanHonoursWhitelist() async throws {
        let fixture = try ScanFixture()
        defer { fixture.remove() }
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.addWhitelistPath(fixture.leftover.path)

        let result = try await ShortcutActions.scan(group: nil, scanner: fixture.scanner, settings: settings, log: AppLog(directory: nil))
        #expect(result.bytes == 0)
    }

    @Test("Reaching the time limit stops the scan through its cancellation token")
    func scanTimeLimit() async throws {
        // The work only ends when its token is cancelled, so only the time limit can end it.
        let report = try await ShortcutActions.runScan({ token in
            while !token.isCancelled {}
            return LibraryAuditReport(installedCount: 0, findings: [])
        }, timeLimit: .milliseconds(1))
        #expect(report == nil)

        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.language = .ro
        #expect(settings.LF(.intentErrorScanTimeout, ShortcutActions.scanTimeLimitMinutes).contains("\(ShortcutActions.scanTimeLimitMinutes)"))
    }

    @Test("Storage summary reports free, used and total space")
    func storageSummary() throws {
        let (defaults, cleanup) = TestDefaults.make()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.language = .en
        let total: Int64 = 500_000_000_000
        let free: Int64 = 120_000_000_000

        let result = try ShortcutActions.storage(total: total, available: free, settings: settings)
        #expect(result.available == free)
        #expect(result.message == settings.LF(
            .intentResultStorage, DiskSpace.formatBytes(free), DiskSpace.formatBytes(total - free), DiskSpace.formatBytes(total)
        ))
        #expect(throws: ShortcutActions.Failure(message: settings.L(.intentErrorStorageUnavailable))) {
            _ = try ShortcutActions.storage(total: nil, available: free, settings: settings)
        }
    }
}

/// Every title, description, parameter and value name of the actions is a key in all three tables, translated.
@Test("Shortcuts strings exist in tr, en and ro with the same format specifiers")
func shortcutStringsAreLocalizationKeys() throws {
    let source = try String(contentsOf: packageRoot.appendingPathComponent("Sources/Curatare/ShortcutActions.swift"), encoding: .utf8)
    let literalKeys = Set(source.matches(of: /"((?:intent|auditGroupFull)[A-Za-z]+)"/).map { String($0.output.1) })
    let newKeys = LKey.allCases.map(\.rawValue).filter { $0.hasPrefix("intent") }
    #expect(newKeys.count == 10)
    var tables: [String: [String: String]] = [:]
    for code in AppLanguage.supportedCodes {
        tables[code] = try #require(StringTable.load(contentsOf: packageRoot.appendingPathComponent("Resources/\(code).lproj/Localizable.strings")))
    }
    func specifiers(_ text: String) -> [String] { text.matches(of: /%(?:\d+\$)?[@a-z]+/).map { String($0.output) } }
    for key in literalKeys.union(newKeys) {
        for code in AppLanguage.supportedCodes { #expect(tables[code]?[key]?.isEmpty == false, "\(code): \(key)") }
        let english = try #require(tables["en"]?[key])
        #expect(specifiers(tables["tr"]?[key] ?? "") == specifiers(english), "tr: \(key)")
        #expect(specifiers(tables["ro"]?[key] ?? "") == specifiers(english), "ro: \(key)")
        #expect(tables["tr"]?[key] != english, "tr: \(key)")
        #expect(tables["ro"]?[key] != english, "ro: \(key)")
    }
}
