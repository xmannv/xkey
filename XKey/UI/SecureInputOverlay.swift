//
//  SecureInputOverlay.swift
//  XKey
//
//  Shared Secure Input warning presenter for XKey.app and standalone XKeyIM.
//

import Foundation
import SwiftUI

final class SecureInputOverlay: SecureInputPresenting {
    static let shared = SecureInputOverlay()

    /// Independent from translation and other overlays.
    private let overlay = FloatingOverlay()

    private init() {}

    func show(appName: String) {
        let subtitle: String
        if let suspect = SystemSecureInputDetector.backgroundBrowserSuspect() {
            subtitle = String(localized: "Có thể do \(suspect) chạy ngầm (macOS báo là \(appName))")
        } else {
            subtitle = String(localized: "\(appName) đang chặn XKey xử lý Tiếng Việt")
        }
        present(subtitle: subtitle, at: SharedSettings.shared.secureInputToastPosition)
    }

    /// Sample toast for Settings, shown where the user just chose to have it.
    func preview(at position: OverlayPosition) {
        present(subtitle: String(localized: "Cảnh báo sẽ hiển thị ở vị trí này"), at: position)
    }

    private func present(subtitle: String, at position: OverlayPosition) {
        overlay.show(
            content: AnyView(OverlayWarningView(
                title: String(localized: "Secure Input đang bật"),
                subtitle: subtitle
            )),
            position: position,
            autoHideAfter: 5
        )
    }

    func hide() {
        overlay.hide()
    }
}
