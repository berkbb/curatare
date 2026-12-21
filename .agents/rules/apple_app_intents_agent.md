# Apple App Intents & Native macOS Integration Standard (`apple_app_intents_agent.md`)

> **Upstream Source:** <https://developer.apple.com/documentation/appintents> & <https://security.apple.com/documentation/private-cloud-compute>
> **Version / Date:** macOS 26 (Tahoe) / 2026
> **Last Reviewed:** 2026-12-21
> **Change Summary:** 2026-12-21: requirement 3 records the two read-only Shortcuts actions added on the owner's decision; no upstream fetch. 2026-10-31: Standardized native macOS system integration (`NSServices` Finder integration, `NSWorkspace`, `NSRunningApplication`, and local on-device privacy).

---

## Core Requirements

1. **100% Local On-Device Execution:** All library audits, app uninstall inspections, SmartDelete (`TrashWatcher`) monitoring, and disk analysis (`analyze-go`, `status-go`) execute strictly on-device with zero telemetry or cloud uploads.
2. **Safe Finder Service (`NSServices`):** `FinderService` (`cleanUninstallService`) validates incoming `.app` bundle URLs through `OpenSafety` before inspecting related `~/Library` paths.
3. **Read-Only Shortcuts Actions Only As Decided:** On the owner's decision of 2026-12-21 ("Bir kere hepsine kestirme ekle", granted for read-only actions only), Curatare declares two `AppIntent` types in `Sources/Curatare/ShortcutActions.swift`: **Scan Library Leftovers** (optional `A`–`E` group; runs `LibraryScanner.scanAll` with `ProtectionRules` and the user's keep-safe list, stops through `ScanCancellationToken` on Shortcuts cancellation or after 5 minutes) and **Get Storage Summary** (`DiskSpace.totalCapacity` / `availableCapacity` of `/`). They run in the background (`supportedModes = .background`), never move, trash or delete anything, change no setting, ask for no permission or elevated rights, and their results carry group names and sizes, never file paths. Titles, descriptions and parameter names are `LKey` keys in all three tables; `Scripts/build_app.sh` generates `Contents/Resources/Metadata.appintents` with `appintentsmetadataprocessor`. Any action that cleans, uninstalls or changes state, and any further App Intents or MCP surface, needs an explicit user decision first.
