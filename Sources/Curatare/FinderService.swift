// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Foundation

/// Finder Hizmetler menüsündeki "Curatare ile Kaldır" (`uninstallWithCuratare`) çağrısını karşılar.
@MainActor
public final class FinderService: NSObject {
    private unowned let model: AppModel

    public init(model: AppModel) {
        self.model = model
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
        MainWindowPresenter.bringToFront()
        model.handleDroppedURLs(urls)
    }
}

/// Ana pencereyi başka bir uygulama (ör. Finder) öndeyken de öne getirir.
@MainActor
enum MainWindowPresenter {
    /// Ana pencere kapatılmışsa yeniden açmak için SwiftUI `openWindow` eylemi (`CuratareApp` tarafından atanır).
    static var openMainWindow: (() -> Void)?

    static func bringToFront() {
        openMainWindow?()
        NSApp.activate(ignoringOtherApps: true)
        // Hizmet çağrısında Finder etkin kalır ve macOS etkinleştirme isteğini yok sayabilir;
        // bu yüzden pencere ayrıca sıralamada zorla öne alınır.
        for window in NSApp.windows where window.identifier?.rawValue.hasPrefix(WindowID.main) == true {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }
}
