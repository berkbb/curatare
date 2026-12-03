// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation
import os

private let trackedCuratareDefaults = OSAllocatedUnfairLock(initialState: [(suite: String, folder: URL)]())
private let installCuratareDefaultsCleanup: Void = {
    atexit {
        for entry in trackedCuratareDefaults.withLock({ $0 }) {
            guard FileManager.default.fileExists(atPath: entry.folder.path) else { continue }
            CFPreferencesAppSynchronize(entry.suite as CFString)
            try? FileManager.default.removeItem(at: entry.folder)
        }
    }
}()

/// Testlerin `~/Library/Preferences` içinde hiçbir `.plist` bırakmaması için geçici klasörde `UserDefaults` oluşturur.
enum TestDefaults {
    static func make() -> (defaults: UserDefaults, cleanup: () -> Void) {
        let entry = makeWithSuite()
        return (entry.defaults, entry.cleanup)
    }

    static func makeWithSuite() -> (defaults: UserDefaults, suitePath: String, folder: URL, cleanup: () -> Void) {
        _ = installCuratareDefaultsCleanup
        let id = UUID().uuidString
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("curatare-defaults-\(id)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suitePath = dir.appendingPathComponent("CuratareTests-\(id)").path
        let defaults = UserDefaults(suiteName: suitePath)!
        trackedCuratareDefaults.withLock { $0.append((suitePath, dir)) }
        return (defaults, suitePath, dir, {
            defaults.removePersistentDomain(forName: suitePath)
            // cfprefsd zaman uyumsuz yazar: eşzamanlanmazsa sonradan gelen yazma silinen klasörü yeniden açar.
            CFPreferencesAppSynchronize(suitePath as CFString)
            try? FileManager.default.removeItem(at: dir)
        })
    }
}
