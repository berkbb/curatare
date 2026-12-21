# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.4.0] - 2026-12-21

### Added

- **Shortcuts actions (read-only):** **Scan Library Leftovers** (`Kitaplık Kalıntılarını Tara`, `Scanează Reziduurile din Bibliotecă`) runs the Library Leftovers scan with the same protection rules and keep-safe list, optionally for one group (`A`–`E`), and returns the reclaimable size in bytes with a per-group summary; it stops after 5 minutes with a clear message. **Get Storage Summary** (`Depolama Özetini Al`, `Obține Rezumatul Stocării`) returns the startup disk's available space in bytes with available, used and total space. Neither action moves, deletes or trashes anything; cleaning stays in the app with its own confirmations. `Scripts/build_app.sh` now generates `Contents/Resources/Metadata.appintents`.

### Changed

- **Shortcuts actions are left out of ad-hoc signed builds (2026-12-21, the owner's decision):** macOS 27 refuses the action connection of an app whose signature has no Team ID, so the actions were listed in the Shortcuts app and never finished. `Scripts/build_app.sh` now puts the Shortcuts metadata (`Metadata.appintents`) into the bundle only when `SIGN_IDENTITY` names a signing identity, and `Scripts/verify_bundle.sh` fails an ad-hoc bundle that carries it. The action code and its tests stay. `Scripts/build_app.sh` now reads `SIGN_IDENTITY` (default `-`, ad-hoc) for its signatures. Not verified: that a build signed with a Team ID runs the actions.

## [1.3.1] - 2026-12-10

### Changed

- **Bundled Mole engine 1.76.0:** the embedded scripts and the `analyze-go` / `status-go` helpers were updated from 1.75.0 with `Scripts/update-mole.sh`.
- **Mole updates: check first, then offer:** the app menu's **Update Mole Engine** installed straight away without checking and gave no feedback. It is now **Check for Mole Updates…** (`Mole Güncellemelerini Denetle…`, `Caută actualizări Mole…`): a newer release opens an alert with the new and the installed version, **Install** and **Cancel**; an up-to-date engine or a failed check opens a single-**OK** alert. A check that is already running is not started again. The same alert follows the check button in the main window, as in Arhivar, Copiator and Descarcator.
- **Mole install feedback:** a successful install shows the "Updated Mole to …" notice; a failed install opens an alert with the reason (it was visible only in Settings before).
- **Update band "Later" per version:** **Later** hides only that version for the current session; a newer version or the next launch shows it again. The Curatare row gets its own **Later** button and leaves once the downloaded update is verified.
- **Settings check buttons are silent:** the **Check for Updates** buttons in **Settings › Advanced** show their result only in the status row next to them, without an extra alert.
- **Informational update alerts have one button:** up to date, no releases, not configured, check failed and verification failed show only **OK** (they showed **OK** and **Cancel**); the verification failure alert is titled **Update Failed**.
- **Wording:** the first-launch consent's deny button reads **Don't Check** (`Denetleme`, `Nu verifica`) because the answer is not asked again, and **Check for Curatare Updates…** ends with an ellipsis in all three languages.

## [1.3.0] - 2026-12-02

### Changed

- **Apple Silicon (`arm64`) only:** Dropped Intel (`x86_64`) support; `Scripts/build_app.sh`, `Scripts/package.sh`, `Scripts/verify_bundle.sh`, and `Scripts/update-mole.sh` now build, package, and verify `arm64`-only binaries.
- **Vendored Mole Go helpers updated to `arm64`-only:** Replaced the universal `Vendor/mole/bin/analyze-go` and `Vendor/mole/bin/status-go` helpers with `arm64`-only binaries.
- **Repository renamed to `berkbb/curatare`:** Updated `CuratareRepository` in `Support/Info.plist`, `AppUpdater` fallback, `AppSettings`, tests, and documentation from `berkbb/curatare-mac-universal` to `berkbb/curatare`.

## [1.2.3] - 2026-12-01

### Security
- **Update signature is bound to the release version:** the Ed25519 signature covered only the bytes of the `.dmg`, so an older, validly signed disk image could be offered again as a newer release. The in-app update now requires a second asset, `<name>.dmg.relsig`, whose signature covers `curatare-update-v1`, the release version and the SHA-256 of the file (`UpdateSignature.message(version:sha256:)`); a file signed for another version is refused, and a release tag that is not plain version text is rejected. A release without `.dmg.relsig` is not downloaded and offers only **Open Release Page**. `Scripts/package.sh` writes and verifies both signatures and `Scripts/release.sh` uploads both: `.dmg.sig` keeps its old meaning because the versions up to 1.2.3 require it. `Scripts/update_signing.swift` gains `sign-release` and `verify-release`. Tests: `AppUpdateDownloadTests`.

### Fixed
- **Release notes longer than GitHub allows:** GitHub rejects a release body over 125,000 characters, which would stop `Scripts/release.sh` after the tag was pushed. When the changelog section is larger than 120,000 bytes the script now publishes a short note that links to the `## [<version>]` section of `CHANGELOG.md` at the release tag, followed by the usual installation text.

### Security
- **Trash History trusts only Curatare's own registry:** a `Curatare-*` folder in the Trash that carries its own `manifest.json` (for example from an unpacked archive) was listed as a batch and could name any folder to purge and any path to restore into. Manifests found in the Trash are no longer read; batches come only from `trash-batches.json`. A batch folder must be a real folder directly inside the Trash with a `Curatare-` name, and item paths that are absolute, contain `..` or pass through a symbolic link out of the batch are skipped. Batches that exist only as a folder in the Trash (registry lost) are no longer listed. Tests: `DatedTrashTests`.
- **In-app update requires the Ed25519 signature:** a release without a `.dmg.sig` was accepted when `SHA256SUMS.txt` matched, although that file comes from the same release. The signature is now mandatory and the checksum is an additional check; a release without a signature offers only **Open Release Page**. `Scripts/package.sh` and `Scripts/release.sh` stop when the `.sig` cannot be produced. Tests: `AppUpdateDownloadTests`.
- **Engine lookup and hardened runtime:** Mole is no longer taken from Homebrew paths automatically (bundled engine by default, the in-app updated copy when newer, or the custom path chosen in Settings), the `CURATARE_MOLE` environment override works only in debug builds, and the engine version is read from the script's `VERSION` line instead of running `mole --version` at launch. `Scripts/build_app.sh` signs with the hardened runtime (`--options runtime`, no entitlements) and `Scripts/verify_bundle.sh` checks it. Tests: `EngineLocatorPreferenceTests`.
- **Mole updater fails closed on helper digests:** `Scripts/update-mole.sh` refuses an `analyze-go` / `status-go` download whose SHA-256 digest is missing from the release data (it was skipped before), checks that the downloaded script's `VERSION` matches the release tag, and no longer runs the downloaded script during installation. Upstream publishes no signature or digest for the source archive, so that archive still rests on HTTPS to `github.com` and on the `tw93/Mole` repository.
- **Build-artifact scan no longer runs a repository's own commands:** `git ls-files` honoured `core.fsmonitor` from each repository's `.git/config`. Git now runs with that setting disabled, without system or user configuration, in a sandbox without network or write access. Tests: `ExtendedAndMoleTests`.

### Fixed
- **SmartDelete protects apps that are still installed:** leftovers were collected without knowing the installed apps, so the data of a sibling edition (for example a "Dev" or "Canary" build) was offered and moved in one click. Installed apps are now scanned for every event, nothing is offered while an app with the same bundle identifier is still installed (an updater trashing the old copy), the button opens a list with checkboxes before anything moves, and the running-process check stays on. Tests: `LaunchdAndDiagnosticsTests`, `CuratareAppTests`.
- **Maintenance tasks report their real result:** QuickLook, font cache, LaunchServices, snapshot thinning and print queue tasks were shown as completed whatever the command returned; they now fail on a non-zero exit code or a timeout. A Spotlight rebuild that `mdutil` refuses hands over the `sudo mdutil -E /` command, and a diagnostic report prune that could not move its files is reported as failed. Tests: `SystemTweaksTests`.
- **Restoring over newer data keeps that data listed:** the item displaced by a restore was parked as an unlisted `.conflict` entry inside the restored batch and was deleted with it on purge. It now goes to its own batch ("Items Replaced by a Restore") that can be restored or purged separately; `.conflict` entries left by earlier versions are moved to a listed batch before their batch is purged. Localized in English, Turkish and Romanian. Tests: `DatedTrashTests`.

## [1.2.2] - 2026-11-28

### Changed
- **In-app verified update download:** when a newer release is found, Curatare now downloads the `.dmg` itself (`AppUpdater.downloadAndVerify(release:)`) instead of only opening the release page. The file is moved to the Downloads folder only after its SHA-256 matches `SHA256SUMS.txt` and its Ed25519 signature (`.dmg.sig`) verifies against the `CuratareUpdatePublicEDKey` embedded in `Info.plist`; a mismatch, a missing embedded key, an HTTP error or a release without verification files rejects the download. Settings shows the progress, the verified digest, **Open Downloaded Disk Image** and **Show in Finder**; **Open Release Page** remains available. Because Curatare downloads the file itself, the disk image carries no `com.apple.quarantine` attribute, so this verification is the integrity check. Localized in English, Turkish and Romanian. Tests: `AppUpdateDownloadTests`, `AppUpdateDownloadAppTests`.

### Fixed
- **The Finder service works when Curatare is not running:** the service provider was registered only when the main window appeared. A service request that started Curatare in the background never saw that window, so macOS gave up after 30 seconds ("never opened its Services port") and the request was lost. The provider is now registered in `applicationDidFinishLaunching`, and a selection that arrives before the window exists waits in `AppDelegate.pendingURLs`.
- **The Finder service brings Curatare to the front on macOS 14 and later:** macOS may decline `activate(ignoringOtherApps:)` while Finder is the frontmost app. The service now also re-opens Curatare's own bundle through Launch Services with `activates = true`, and `MainWindowPresenter.bringToFront` retries for about two seconds while SwiftUI is still creating the window.

## [1.2.1] - 2026-11-28

### Fixed
- **"Allow uninstalling protected apps" now unlocks every protected application bundle, not only Apple apps:** an app whose path matched an active-AI data marker (UPDF, through the `/updf` marker meant for its OCR models), a shared-framework token or a virtualization rule (VMware Fusion, Parallels Desktop) stayed locked whatever the setting said. With the setting on, the `.app` bundle itself is no longer held by these three rules; data folders (`~/Library/Caches/UPDF`, `~/.codex`, `com.vmware.*` containers), sibling apps, `/System`, credential folders and the custom whitelist stay protected. Tests: `ProtectionRulesTests`.
- **The Finder service "Clean Uninstall with Curatare" brings the main window to the front:** the service ran while Finder stayed active, so macOS could ignore the activation request and the window stayed behind. `MainWindowPresenter` now reopens the main window if it was closed, restores it from the Dock and orders it front; opening a bundle with Curatare uses the same path.
- **Master-detail pane widths are remembered:** the uninstaller kept its list width in view state and the Dated Trash, Homebrew and Language Ecosystems screens used `HSplitView`, which does not restore a saved width, so every launch started from the default. All four screens now share `MasterPaneDivider`, which writes the width to `AppSettings` (`masterPaneWidth`, `trashMasterPaneWidth`, new `devMasterPaneWidth`); a double click on the divider restores the default.
- **A cleanup round that fails halfway is no longer lost:** when one item could not be moved, the items already moved into `~/.Trash/Curatare-…` were left without a manifest, so the round was missing from Trash History, could not be restored and was removed as an orphan folder by "purge all". The partial round is now recorded before the error is shown. Move and restore errors are shown in the app language (`errorMoveFailed`, `errorBatchNotFound`) instead of a generic system message. Tests: `DatedTrashTests`.
- **Restoring a round whose folder was emptied in Finder** no longer reports "restored 0 items" and marks the round as restored; it now says that the round is no longer in the Trash.
- **Safari's cache can be moved from Browser & Caches again:** the sandbox container cache (`Containers/com.apple.Safari/Data/Library/Caches`) and `Library/WebKit/com.apple.Safari` were offered by the scanner but refused by the protection rules, which made the whole "move selected" round fail. `~/Library/Caches` itself and Safari's preferences stay protected.
- **Homebrew failures are reported:** an uninstall, cleanup, autoremove or services cleanup that `brew` refused (dependents, a cask that needs `sudo`, a timeout) ended with the success sound and a success log line. The last lines of the `brew` error are now shown and the sound is skipped.
- **The uninstaller only accepts real bundles:** dropping or choosing a plain folder or file (for example `~/Documents`) loaded it as a "plugin" with the folder itself pre-selected for the Trash. Anything that is not an application, widget or plugin bundle is now refused with a notice.
- **Shared data of other installed apps is no longer listed when one app is uninstalled:** the uninstaller now tells the protection rules which other apps are installed, so shared groups (Office, Google, VMware and Parallels helpers) stay out of the related-files list.
- **Dev & AI "move selected" takes only what the screen shows:** selected ecosystem caches hidden by the overview's ecosystem filter were moved as well, and the Language Ecosystems button also moved every selected repository artifact and AI item. The move, its confirmation count and "select all" now follow the items visible on the screen that started it (`DevAIMoveScope`). Tests: `CuratareAppTests`.
- **Data of a similarly named installed app is not offered for removal:** uninstalling an app listed files whose names extend its own (for example the data of a "Dev", "Beta" or "Canary" edition, or `Notion Calendar` for `Notion`). When that other app is installed, its files are left out of the related-files list. Tests: `AppUninstallerTests`.
- **The uninstall button no longer stays locked after an app was quit outside Curatare:** the "running" state was read only at scan time. It is refreshed when the window becomes active and again before an uninstall, and "Quit" now waits for the app to exit instead of a fixed delay.
- **Opening a bundle with Curatare while the app is not running** no longer drops the request: it is kept until the main window is ready.
- **Menu shortcuts no longer cancel a running blocking operation** (for example a Homebrew uninstall) without notice; they are ignored until it finishes or is cancelled.
- System daemons that were listed with a leading space or capital letters in the do-not-touch list (`remindd`, `timed`, `symptomsd`, `ControlCenter` and others) are now matched, and the `pro` domain is recognized in bundle identifiers.
- Two Library Audit explanations and two Language Ecosystems labels that were hardcoded in one language are now translated (`tr`, `en`, `ro`).
- Test stability: the Dock tile pixel test compared green pixel counts and failed depending on test order (the test runner's default icon contains green); it now compares the render with and without the bar.

### Performance
- The process list (`NSWorkspace` plus `sysctl`) is read once per cleanup round instead of once per item before moving to the dated Trash.
- Language Ecosystems: the sizes of a selected cache's subdirectories were measured inside the view body on the main thread at every redraw; they are now measured once per selection in the background.
- Dropping an app on the uninstaller no longer measures the whole bundle on the main thread.

### Removed
- **Settings → "Run the Mole engine in a sandbox":** the switch was never read. The `status-go` and `analyze-go` helpers always run in the read-only sandbox, and that does not change; only the switch without effect and its note are gone (`sandboxEngine`, `settingsSandbox`, `settingsSandboxNote`).

### Changed
- **Bundled Mole engine 1.75.0:** the embedded scripts and the universal `analyze-go` / `status-go` helpers were updated from 1.70.0 with `Scripts/update-mole.sh` (release archive and both helper binaries checked by SHA-256). The `status-go --json` key set and the `analyze-go --json` shape are unchanged.

## [1.2.0] - 2026-11-14

### Added
- **Dock icon progress bar:** long-running operations and sustained inline scans (after a 350 ms debounce) now display a progress bar at the bottom of the Curatare Dock icon (`DockProgress`), synchronized live with Settings → Show progress on Dock icon (`showDockProgress`) and cleared on completion, cancellation, or quit. Tests: `DockProgressTests`.
- **Quit protection while busy (`applicationShouldTerminate`):** quitting while a scan, cleanup, or restore operation is active now prompts for confirmation (`AppDelegate.terminationReply`).
- **`Delete` (`⌫`) key support:** added keyboard delete support to the Settings custom whitelist path removal button and `.onDeleteCommand` (opening the existing purge confirmation dialog) on the Dated Trash batch list.
- **4-arrow keyboard navigation in Disk Analyzer:** `DiskAnalyzerView` now supports row selection (`↑`/`↓`), drilling into a selected directory (`→` / `Return`), and navigating up to the parent folder with `←` (stopping at `/` and restoring child selection on return). Tests: `CuratareAppTests`.

### Fixed
- `cancelActiveOperation()` now resets `isBusyInline` alongside `isBusy` and refreshes Dock progress and pending consent prompts.
- `LaunchdManager` now routes `launchctl` invocations through `runLaunchctl(_:executableURL:)` and catches `Process.run()` failures safely instead of reading `terminationStatus` on an unstarted process. Tests: `LaunchdAndDiagnosticsTests`.

## [1.1.1] - 2026-11-08

### Added
- On the first launch of a new build, Curatare re-registers its bundle with Launch Services by itself (`LSRegisterURL`), so Finder picks up the application-bundle type claim, the Finder service and the app icon after an upgrade without a manual `lsregister`. Tests: `LaunchServicesRegistrationTests`.

### Fixed
- **A newer bundled Mole is no longer hidden by an older in-app update:** a Mole copy updated from Settings (`~/Library/Application Support/Curatare/engine`) used to win over the engine inside the app in every case. After an app upgrade, an older copy updated under the previous version kept running, so the first 1.1.1 build (build 3) offered Mole 1.70.0 although it ships it. The engine locator now reads the `VERSION` line of both scripts and uses the updated copy only when it is strictly newer; an equal or older copy is skipped, not deleted. The 1.1.1 package was rebuilt with this fix as build 4. Tests: `EngineLocatorPreferenceTests`.
- The Mole updater (`Scripts/update-mole.sh`, also inside the app) no longer gives up when GitHub's `github.com/…` download endpoints answer with a server error: the source archive is retried from `api.github.com/repos/tw93/Mole/tarball/<tag>` and each `analyze-go` / `status-go` binary from the GitHub API asset URL that the release listing names (`Accept: application/octet-stream`), with the usual SHA-256 checks. All download addresses are now accepted only under the `tw93/Mole` repository prefixes. On 2026-11-08 GitHub's Frankfurt edge answered 504 for every release download while the API still worked.

### Changed
- **Bundled Mole engine 1.70.0:** the embedded scripts and the universal `analyze-go` / `status-go` helpers were updated from 1.68.0 (release archive and both helper binaries checked by SHA-256). Mole 1.70.0 keeps the Cypress and Camoufox downloads, Chrome's cache and the caches of running Electron apps during a clean, refuses an unreadable or broken `purge_paths` file instead of overwriting it, adds `~/Developer` and T3 Code worktrees to `mo purge`, and ignores a selected remote Docker context. The JSON that Curatare reads from both helpers is unchanged (checked key by key against 1.68.0).
- Developer tooling: the test `UserDefaults` helper synchronizes the domain (`CFPreferencesAppSynchronize`) before deleting its folder, so cfprefsd's delayed write cannot recreate it.
- **Code layout (no behavior change):** `AppModel` (2,356 lines) is split into per-feature extension files, and the two largest view files into one file per screen, with System Status and the uninstaller further split by sub-tab and panel. The largest app source file is now about 1,100 lines.
- **Agent governance:** A2UI v1.0 recorded as current and the Mistral standard updated to the Agents SDK and Managed Agents in `.agents/rules` (index: `.agents/rules/about_rules.md`).

## [1.1.0] - 2026-11-04

### Added
- **Portable protection rules** in Settings → Protection:
  - **Export** writes the custom whitelist and the Mole purge paths (`~/.config/mole/purge_paths`) to a versioned JSON file. Paths inside the home folder are written as `~/`, so they open correctly on a Mac with another user name.
  - **Import** shows a preview of what will be added and removed before anything changes. **Merge** (the default) only adds new entries; **Replace** also drops entries that are not in the file, and only for lists the file contains.
  - **Validation:** entries on the do-not-touch list (`com.apple.*`, credential folders, shared frameworks, active AI state, sibling apps) are rejected, and so are purge paths that are too broad or unsafe (the home folder, system folders, applications, Library, Trash, wildcards). Each rejected entry is listed with its reason in the user's language.
  - **Compatibility:** unknown fields from newer versions are ignored and missing fields get defaults. Import changes only Curatare's whitelist and the purge paths file, keeps the file's comment lines and symbolic link, and never moves or deletes any other file.
- **Disk health (S.M.A.R.T.) status** in System Center → Hardware, read from the same `diskutil info disk0` call already used for the disk name: green when verified, red with a back-up warning when failing.
- **Screenshot format tweak** (PNG, JPG, HEIC, PDF) in System Tweaks → Screenshot; choosing PNG restores the macOS default, and **Reset All** returns it to PNG.
- **Eight more system tweaks:** Finder path bar from the home folder; Dock icon and size locks and stack grid highlight; screenshot floating thumbnail and mouse pointer; always-expanded Save dialogs; App Nap off. All are user-level, reversible and restored by **Reset All**.
- **Multi-value tweaks:**
  - **Dock:** window minimize effect (Genie, Scale and the hidden Suck), number of recent apps.
  - **Finder:** column auto-sizing, hiding Quick Look when Finder is in the background.
  - **System:** number of recent documents in File menus, number of recent places in Save dialogs.
  - A **macOS default** choice removes the key, so the tweak never assumes a default it cannot verify.
- **New toggles:**
  - **Screenshot file name prefix**, set from a text field.
  - Dock show and hide without animation.
  - Suggested and recent apps in the Dock.
  - Quick Look without animation.
- **Remaining user-level tweaks from the reference system maintenance tool:**
  - **Toggles:** Finder windows and Get Info sections without animation; title bar document icon without the hover delay.
  - **Choices:** tooltip delay (macOS default, 100, 500 or 2000 ms) and whether the power button puts the Mac to sleep.
- **Duplicate Downloads** in Disk Analyzer: a new sub-tab finds files of 1 MB or more with identical content in `~/Downloads`.
  - **Read-only scan:** Files are grouped by size first, and only same-size files are read and confirmed with SHA-256. Hidden files, unfinished downloads, files still in iCloud and package contents are skipped.
  - **APFS clones and hard links:** Paths that share the same APFS clone ID (`getattrlist` `ATTR_CMNEXT_CLONEID`) or the same inode count as one copy, because trashing one of them frees no space.
  - **One action:** Selected extra copies move to the dated `~/.Trash/Curatare-YYYY-MM-DD-HHmmss` folder and can be restored from Trash History. At least one copy of each file always stays, and files that changed after the scan are left in place.
  - **Permission on demand:** The Downloads folder is read only when you open the sub-tab or press **Scan Now**, never at launch, so the macOS Downloads prompt appears only then.

### Changed
- **Screenshot save folder:**
  - A folder picker replaces the "Save Screenshots to Downloads" toggle. **Use Default** returns new screenshots to the Desktop, and so does **Reset All**.
  - A folder set by the old toggle is kept and shown.
- **Inline loading for read-only scans:** Library audit, uninstaller, Homebrew, developer & AI, language ecosystem, browser cache and disk analyzer scans now show a thin in-tab progress strip instead of dimming the whole content area; the full-screen overlay is reserved for cleanup, uninstall and maintenance operations. A scan keeps running when you switch tabs, and a tab opened while another scan runs loads as soon as it finishes.
- **System Status loads once:** The tab no longer re-runs `status-go`, `system_profiler` and `diskutil` on every visit; data is cached until **Refresh**. Live CPU, memory and disk metrics refresh every 15 seconds while the Live Status dashboard is visible. App launch now fetches only the light `status-go` metrics.

- **Permissions after the window appears:**
  - **Launch:** The app reads only its own settings before the window appears. Tweak preferences, Dated Trash batches, the SmartDelete watcher, the Mole engine and the update consent start once the window is on screen, so a macOS permission prompt or a slow read can no longer hold the window back.
  - **Full Disk Access banner:** When Full Disk Access is missing, a banner on every tab says what cannot work and opens the right System Settings pane. **Later** hides it for the session, and it updates by itself when you come back from System Settings. Accessibility access is not needed and is not asked for.
  - **Prompt-free check:** The access check no longer looks inside Mail's container, which could raise the "access data from other apps" prompt.

- **Bundled Mole engine 1.68.0:** The embedded engine scripts and the universal `analyze-go` / `status-go` helpers were updated from 1.67.0, with the release archive checked by SHA-256.

- **Faster scans:** The language ecosystem scan is about 5× faster (11.6–13.5 s → 2.3–2.7 s) and the Homebrew package list about 2× faster (4.0 s → 1.8 s) thanks to a parallel folder size walk (`DiskSpace.sizes(of:)`); the Homebrew status scan runs its `brew` calls concurrently (brew's own ~7 s `cleanup --dry-run` remains the floor). The Dev & AI tab no longer runs the Homebrew status scan it never displayed (about 10 s → 4 s on a warm cache), and the uninstaller's Homebrew shortcut no longer waits for a scan to appear.

### Fixed
- **No more launch freeze from an Apple Music permission prompt:**
  - **Cause:** The Apple Music half-stars toggle read `com.apple.Music` at launch, so macOS asked for Media & Apple Music access and the app waited without showing a window.
  - **Removed:** That toggle and the TextEdit blank-document toggle. Both apps keep their preferences in protected containers, and these toggles could not reliably read or change them.
- **Dock spacers without prompts:**
  - **Remove Spacers** asked for permission to control System Events and ran `python3`, which on a Mac without the command line developer tools opened the tools installer.
  - Adding and removing spacers now edits the Dock preferences directly, so no permission prompt or installer appears.
  - Spacers are removed from both sides of the Dock and other tiles are kept.
  - When there is nothing to remove, or the Dock preferences cannot be read, a message says so and nothing is written.
- **Small localization fixes:**
  - An unknown Mole version now shows a translated "unknown" instead of a hardcoded version number.
  - Trailing "…" was removed from interface texts.
  - Trash batches saved before this release show their titles in the user's language.
  - iOS backup names are no longer cut to 12 characters.
- **Every user-facing text comes from `Localizable.strings`:** Text that was hardcoded in Turkish or English now comes from each language's table:
  - 128 scan explanations, protection reasons and audit findings produced by the core.
  - Trash batch titles.
  - Cache scan names.
  - The trash and Homebrew counters.
  - The menu bar metric labels.

  Supporting changes:
  - The scanners, protection rules, uninstaller and maintenance tasks take the user's language (`localized(to:)`).
  - A duplicate `settingsEngine` key was removed.
  - Three untranslated values were translated.
  - All three tables hold 911 keys in identical order.
  - Batches created before this change keep their stored titles.
- **No truncated or cramped text in the interface:** Checked screen by screen in `tr`, `en` and `ro`.
  - **Window size:** The main window's minimum size is now 1180×700 (default 1280×800). Below that, the uninstaller's list and detail panes overflowed the window.
  - **Scrolling instead of squeezing:** The welcome screen and the Library audit intro scroll instead of squeezing their text.
  - **Wrapping text:** Shortcut cards, descriptions, app names, file paths, log lines and trash batch titles wrap instead of ending in "…".
  - **Buttons and badges keep their full width:** Tweak category picker, update banner, trash batch buttons and file kind badges. The uninstaller's action bar splits into two rows when it does not fit.
  - **Localized labels:** The trash batch stats, the trash file filter and the Homebrew "Caveats" heading were hardcoded in Turkish or English; they now come from each language's `Localizable.strings`.
- **Global tweaks had no effect:** Tweaks in the global domain (show all extensions, Ctrl+⌘ window drag, key repeat, window animations) were written to a separate `NSGlobalDomain.plist` instead of the real global preferences, so the switch moved but macOS ignored it. They now write to the global domain.
- **Safari Develop menu is now a read-only status card:**
  - **Problem 1, wrong state:** The `com.apple.Safari` domain resolves to Safari's protected container. Without Full Disk Access it reads as empty, so the switch showed off even when the menu was on.
  - **Problem 2, Safari ignores an outside "on":** Turning the setting off from outside hides the menu at Safari's next launch. Turning it back on does not bring the menu back. This was tested live.
  - **Now:**
    - The card shows the state that Safari's own setting writes (`com.apple.Safari.SandboxBroker` `ShowDevelopMenu`). It refreshes when the window becomes active again.
    - An **Open Safari** button opens Safari; the card names the setting in Safari › Settings › Advanced.
    - **Reset All** no longer touches it.
- **Maintenance tasks report their real outcome:**
  - The completion toast counts only completed tasks, and it is skipped when no task was completed.
  - Failed tasks, and steps that need administrator rights, appear together in one alert.
  - **DNS flush:**
    - **Before:** It only ran `dscacheutil -flushcache` as the user and reported success.
    - **Now:** It hands over a transparent one-line command, `sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder && echo TAMAM`, with a **Copy Command** button. The task is no longer selected by default.
  - **Icon services:**
    - **Before:** The task did nothing but log "marked for refresh".
    - **Now:** It restarts Dock and Finder to redraw icons. A process counts as restarted only after its old copy has actually exited.
    - **Left alone:** The user's `iconservicesagent` ignores the termination signal, so it is not touched. The root-owned system icon cache is not touched either.
  - **APFS verification:** It succeeds only when `diskutil verifyVolume /` reports the volume as OK. A failure, or a check that could not run, is now reported instead of "verified".
  - **Apple Mail envelope index reset:** When Mail is running or the reset fails, it is reported as not completed.
  - **Saved window states:**
    - **Before:** The task did nothing but log "verified".
    - **Now:** It moves saved states not written for 30 days to the Dated Trash. Apple apps on the do-not-touch list and open apps are skipped. The task is no longer selected by default.
- **Dock auto-hide delay** is now written as a number (`-float 0`) instead of the string `"0"`. Values written by earlier versions are still read as on.
- **Uninstaller leftover labels** (Caches, Preferences, Launch Agent and the rest) moved from code into each language's own `Localizable.strings`.
- **Uninstaller app list ~300× faster:** The list no longer walks every bundle to compute sizes it never displays (32 s → 0.1 s for 92 apps); the selected app is still sized during inspection.
- **System Status header:** The four-tab picker no longer overlaps the subtitle or hides behind the Refresh button; the safety banner wraps instead of truncating.
- **Homebrew tab** no longer shows "Homebrew is not installed" while its first scan is running.
- **System Center localization:** Core breakdown, built-in GPU label, APFS volume kinds, byte counts, uptime, last-refresh date, identity groups, profile kinds/formats and profile messages are now localized 1:1 in `tr`, `en` and `ro` (previously Turkish or English text leaked into other languages).
- **No more invented values:** System Center shows "—" when a value cannot be read instead of placeholder data (firmware version, uptime, `id` output, GPU core count, disk/memory type, volume names and usage).
- **Wrong toasts:** Saving a system profile no longer reports "Item permanently deleted", and copying a checksum shows "Copied: SHA-256" instead of a raw `%@`.

## [1.0.0] - 2026-10-31

### Added
- **Embedded Mole Engine (`tw93/mole`) & GitHub Updater (`Scripts/update-mole.sh`, `Mole-Guncelle.command`):** Integrated `mole` CLI scripts and Apple Silicon (`arm64`) `analyze-go` / `status-go` Mach-O helpers.
- **Library Leftovers Audit (5 Groups `A`–`E`):** Detection of iOS `Wrapper/*.app` containers, 3-component root prefix matching, dead `containermanagerd` project metadata resolution, broken `LaunchAgents`/`LaunchDaemons`, and safe copyable single-line `sudo` generator ending with `echo TAMAM`.
- **Dated Trash Service (`DatedTrashService`) & One-Click Restore:** Safe relocation to `~/.Trash/Curatare-YYYY-MM-DD-HHmmss/` without permanent deletion (`rm -rf` prohibited), supported by `manifest.json` for one-click batch restoration.
- **Application Uninstaller & SmartDelete (`TrashWatcher`):** Scans Applications, Widgets, and Plugins with drag-and-drop support, Finder Services integration, and real-time `~/.Trash` monitoring for dragged apps.
- **Extended Scanners (`ExtendedScanners`):** GitHub project build artifact detection with tracked git file protection, AI tool and Ollama model audit, browser `IndexedDB` and `File System` caches, and local Time Machine snapshot thinning.
- **Trilingual Localization (`tr`, `en`, `ro`):** Complete 1:1 localization parity across Turkish, English, and Romanian.
- **Process Isolation & Sandbox:** Child process execution protected by `sandbox-exec` kernel sandbox profiles and `ChildProcessGuard`.
