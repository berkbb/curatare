// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Bulunan Mole motoru hakkında bilgi.
public struct EngineInfo: Sendable, Equatable {
    public let url: URL
    public let version: String
    public let source: Source

    public enum Source: String, Sendable, Equatable {
        case bundled
        case userUpdated
        case homebrew
        case systemPath
        case custom
    }

    public init(url: URL, version: String, source: Source) {
        self.url = url
        self.version = version
        self.source = source
    }

    /// Mole'un kök klasörü (`mole`, `bin/analyze-go`, `bin/status-go`, `lib/` öğelerini barındıran dizin).
    public var rootDirectory: URL {
        let resolved = url.resolvingSymlinksInPath()
        return resolved.deletingLastPathComponent()
    }

    /// `bin/analyze-go` yardımcısının yolu (varsa).
    public var analyzeGoURL: URL? {
        let candidate = rootDirectory.appendingPathComponent("bin/analyze-go")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate : nil
    }

    /// `bin/status-go` yardımcısının yolu (varsa).
    public var statusGoURL: URL? {
        let candidate = rootDirectory.appendingPathComponent("bin/status-go")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate : nil
    }
}

/// Sistemde veya uygulama paketinde `mole` motorunu bulur.
///
/// Arama sırası:
/// 1. Kullanıcının seçtiği özel yol (yalnızca hata ayıklama derlemelerinde ayrıca `CURATARE_MOLE` ortam değişkeni)
/// 2. Kullanıcının uygulama içinden GitHub'dan güncellediği motor (`~/Library/Application Support/Curatare/engine/mole`)
///    ile uygulama paketinin içindeki motor (`Curatare.app/Contents/MacOS/mole` veya `Contents/Resources/mole/mole`;
///    geliştirmede `Vendor/mole/mole`): ikisi de varsa kullanıcı kopyası yalnızca paketteki motordan **kesinlikle
///    yeniyse** seçilir. Böylece uygulamanın yeni sürümüyle gelen motoru, önceki bir güncellemeden kalan eski kopya gölgelemez.
///
/// Homebrew veya başka bir dış kurulum kendiliğinden aranmaz ve çalıştırılmaz; böyle bir motor yalnızca kullanıcının
/// Ayarlar'da açıkça seçtiği özel yol olarak kullanılabilir.
public enum EngineLocator {
    public static var userEngineDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Curatare/engine", isDirectory: true)
    }

    public static var userEngineURL: URL {
        userEngineDirectory.appendingPathComponent("mole")
    }

    public static func locate(customPath: String? = nil, bundle: Bundle = .main) -> (url: URL, source: EngineInfo.Source)? {
        let fm = FileManager.default

        if let custom = customPath, !custom.isEmpty, fm.isExecutableFile(atPath: custom) {
            return (URL(fileURLWithPath: custom), .custom)
        }

        // Ortam değişkeni uygulamayı başlatan her süreçten gelebilir; dağıtım derlemesinde motor seçimini etkilemez.
        #if DEBUG
        if let env = ProcessInfo.processInfo.environment["CURATARE_MOLE"],
           !env.isEmpty, fm.isExecutableFile(atPath: env) {
            return (URL(fileURLWithPath: env), .custom)
        }
        #endif

        let userBin = fm.isExecutableFile(atPath: userEngineURL.path) ? userEngineURL : nil
        return preferredEngine(userURL: userBin, bundledURL: bundledEngineURL(bundle: bundle))
    }

    /// Uygulama paketindeki (geliştirmede `Vendor/mole/mole`) çalıştırılabilir motorun yolu.
    static func bundledEngineURL(bundle: Bundle) -> URL? {
        let fm = FileManager.default

        if let execDir = bundle.executableURL?.deletingLastPathComponent() {
            let bundled = execDir.appendingPathComponent("mole")
            if fm.isExecutableFile(atPath: bundled.path) {
                return bundled
            }
        }

        if let resURL = bundle.resourceURL?.appendingPathComponent("mole/mole"),
           fm.isExecutableFile(atPath: resURL.path) {
            return resURL
        }

        // Geliştirme sırasında (`swift test` / `swift run`) proje kökündeki `Vendor/mole/mole`
        let repoVendor = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Vendor/mole/mole")
        if fm.isExecutableFile(atPath: repoVendor.path) {
            return repoVendor
        }

        return nil
    }

    /// Kullanıcının güncellediği motor ile paketteki motor arasından kullanılacak olanı seçer.
    ///
    /// Kullanıcı kopyası yalnızca sürümü paketteki motordan kesinlikle yeniyse seçilir; eşit veya eski bir kopya
    /// silinmez, yalnızca atlanır. Paketteki motorun sürümü okunamazsa eski davranış korunur ve kullanıcı kopyası seçilir.
    public static func preferredEngine(userURL: URL?, bundledURL: URL?) -> (url: URL, source: EngineInfo.Source)? {
        switch (userURL, bundledURL) {
        case (nil, nil):
            return nil
        case (let user?, nil):
            return (user, .userUpdated)
        case (nil, let bundled?):
            return (bundled, .bundled)
        case (let user?, let bundled?):
            guard let bundledVersion = scriptVersion(at: bundled) else {
                return (user, .userUpdated)
            }
            if let userVersion = scriptVersion(at: user),
               AppUpdater.isNewer(userVersion, than: bundledVersion) {
                return (user, .userUpdated)
            }
            return (bundled, .bundled)
        }
    }

    /// `mole` betiğindeki `VERSION="1.70.0"` satırından sürümü okur; betiği çalıştırmaz (sembolik bağlantıları izler).
    public static func scriptVersion(at url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url.resolvingSymlinksInPath()) else { return nil }
        defer { try? handle.close() }
        // Betik ~15 KB; ikili bir dosyanın tamamını belleğe almamak için ilk 256 KB okunur.
        guard let data = try? handle.read(upToCount: 256 * 1024) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        let pattern = #"^VERSION="[vV]?([0-9]+(?:\.[0-9]+)+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }

    public static func inspect(customPath: String? = nil, bundle: Bundle = .main) async -> EngineInfo? {
        guard let found = locate(customPath: customPath, bundle: bundle) else { return nil }
        // Sürüm önce betikteki `VERSION="…"` satırından okunur; böylece açılışta motor çalıştırılmaz.
        if let version = scriptVersion(at: found.url) {
            return EngineInfo(url: found.url, version: version, source: found.source)
        }
        // Satırı olmayan (ör. sarmalayıcı) özel motor yalnızca ağa çıkamayan ve geçici bir çalışma klasörü dışında
        // hiçbir yere yazamayan korumalı alanda çalıştırılır.
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("CuratareEngine-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        let runner = CommandRunner(
            executableURL: found.url,
            sandbox: .forMole(writableDirectories: [scratch]),
            environmentOverrides: ["TMPDIR": scratch.path]
        )
        // `mole --version` boşta ~0,5 sn sürer; işlemci yükü altında (oturum açılışı, paralel testler) 7 sn'yi
        // geçebilir. Süre kısa olursa motor bulunduğu halde sürümü "bilinmiyor" görünür.
        let output = (try? await runner.run(["--version"], timeout: 20).stdout) ?? ""
        let version = parseVersion(from: output) ?? "unknown"
        return EngineInfo(url: found.url, version: version, source: found.source)
    }

    /// `mole --version` çıktısından sürüm numarasını (`"Mole version 1.67.0"` -> `"1.67.0"`) ayıklar.
    public static func parseVersion(from output: String) -> String? {
        let pattern = #"Mole\s+version\s+[vV]?([0-9]+(?:\.[0-9]+)+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              let range = Range(match.range(at: 1), in: output) else {
            return nil
        }
        return String(output[range])
    }
}

/// `Scripts/update-mole.sh` betiğini çalıştırarak `tw93/Mole` GitHub sürümlerinden Mole'u denetler ve günceller.
public enum EngineUpdateResult: Sendable, Equatable {
    case upToDate(version: String)
    case updateAvailable(current: String?, latest: String, source: String?)
    case installed(version: String, path: String)
}

public enum EngineUpdater {
    public static func locateScript(bundle: Bundle = .main) -> URL? {
        let fm = FileManager.default
        if let res = bundle.resourceURL?.appendingPathComponent("Scripts/update-mole.sh"),
           fm.isExecutableFile(atPath: res.path) {
            return res
        }
        let devScript = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Scripts/update-mole.sh")
        if fm.isExecutableFile(atPath: devScript.path) {
            return devScript
        }
        return nil
    }

    public static func check(currentVersion: String?, scriptURL: URL? = locateScript()) async throws -> EngineUpdateResult {
        guard let script = scriptURL else {
            throw EngineError.failed(code: -1, message: "update-mole.sh not found")
        }
        var args = ["check", "--dest", EngineLocator.userEngineDirectory.path]
        if let currentVersion { args += ["--current", currentVersion] }
        return try await runScript(script, arguments: args)
    }

    public static func install(
        force: Bool = false,
        localSeed: Bool = false,
        destination: URL = EngineLocator.userEngineDirectory,
        scriptURL: URL? = locateScript(),
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> EngineUpdateResult {
        guard let script = scriptURL else {
            throw EngineError.failed(code: -1, message: "update-mole.sh not found")
        }
        var args = ["install", "--dest", destination.path]
        if force { args.append("--force") }
        if localSeed { args.append("--local-seed") }
        return try await runScript(script, arguments: args, onLog: onLog)
    }

    private static func runScript(
        _ script: URL,
        arguments: [String],
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> EngineUpdateResult {
        let runner = CommandRunner(executableURL: script)
        let result = try await runner.run(arguments, timeout: 600, onRecord: onLog)
        if !result.stderr.isEmpty { onLog?(result.stderr) }
        guard result.exitCode == 0 else {
            throw EngineError.failed(
                code: result.exitCode,
                message: EngineError.diagnostic(from: result.stderr + "\n" + result.stdout)
            )
        }
        return try parseScriptOutput(result.stdout)
    }

    public static func parseScriptOutput(_ stdout: String) throws -> EngineUpdateResult {
        var kv: [String: String] = [:]
        for line in stdout.split(whereSeparator: \.isNewline) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            kv[key] = value
        }
        let latest = kv["LATEST"] ?? "unknown"
        let current = kv["CURRENT"].flatMap { $0 == "none" || $0.isEmpty ? nil : $0 }
        switch kv["STATUS"] {
        case "up-to-date":
            return .upToDate(version: current ?? latest)
        case "update-available":
            return .updateAvailable(current: current, latest: latest, source: kv["SOURCE"])
        case "installed":
            return .installed(version: latest, path: kv["INSTALLED"] ?? "")
        default:
            throw EngineError.failed(code: -1, message: stdout)
        }
    }
}
