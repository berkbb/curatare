// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Foundation

/// Finder Hizmetler menüsündeki "Curatare ile Kaldır" (`uninstallWithCuratare`) çağrısını karşılar.
@MainActor
public final class FinderService: NSObject {
    /// Seçili paketleri modele iletir. Soğuk açılışta model henüz yoksa `AppDelegate` bunları pencere görünene kadar bekletir.
    private let deliver: ([URL]) -> Void

    public init(deliver: @escaping ([URL]) -> Void) {
        self.deliver = deliver
    }

    @objc public func uninstallWithCuratare(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              !urls.isEmpty else {
            return
        }
        requestActivationFromBackground()
        MainWindowPresenter.bringToFront()
        deliver(urls)
    }

    /// Hizmetler sağlayıcıyı Finder öndeyken arka planda başlatır ve macOS 14+ `activate(ignoringOtherApps:)`
    /// isteğini reddedebilir. Kendi paketimizi LaunchServices ile yeniden açmak uygulamayı etkinleştirir;
    /// `bringToFront()` içindeki `activate` çağrısı yedek olarak kalır.
    private func requestActivationFromBackground() {
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration)
    }
}

/// Ana pencereyi başka bir uygulama (ör. Finder) öndeyken de öne getirir.
@MainActor
enum MainWindowPresenter {
    /// Ana pencere kapatılmışsa yeniden açmak için SwiftUI `openWindow` eylemi (`CuratareApp` tarafından atanır).
    static var openMainWindow: (() -> Void)?

    static func bringToFront(attempt: Int = 0) {
        if attempt == 0 {
            openMainWindow?()
            NSApp.activate(ignoringOtherApps: true)
        }
        // Hizmet çağrısında Finder etkin kalır ve macOS etkinleştirme isteğini yok sayabilir;
        // bu yüzden pencere ayrıca sıralamada zorla öne alınır.
        let windows = NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
        for window in windows {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
        // Soğuk açılışta ya da pencere kapalıyken SwiftUI penceresi henüz oluşmamış olabilir; yaklaşık 2 sn yeniden denenir.
        guard windows.isEmpty, attempt < 16 else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            bringToFront(attempt: attempt + 1)
        }
    }
}
