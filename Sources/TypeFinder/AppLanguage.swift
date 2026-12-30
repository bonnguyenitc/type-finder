import AppKit
import SwiftUI

/// Ngôn ngữ riêng của app, lưu ở AppleLanguages như khi đặt trong Cài đặt hệ thống.
enum AppLanguage: String, CaseIterable {
    case system, english = "en", chinese = "zh-Hans", vietnamese = "vi"

    private static let key = "AppleLanguages"

    /// Đọc đúng phần của app, vì UserDefaults.standard còn trả về cả ngôn ngữ của máy.
    static var current: AppLanguage {
        let saved = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] as? [String]
        return matching(saved?.first)
    }

    /// Cài đặt hệ thống lưu kèm vùng, ví dụ "vi-VN" hoặc "zh-Hans-CN".
    static func matching(_ code: String?) -> AppLanguage {
        allCases.first { $0 != .system && (code == $0.rawValue || code?.hasPrefix($0.rawValue + "-") == true) } ?? .system
    }

    var title: Text {
        switch self {
        case .system: Text("Same as macOS")
        case .english: Text(verbatim: "English")
        case .chinese: Text(verbatim: "简体中文")
        case .vietnamese: Text(verbatim: "Tiếng Việt")
        }
    }

    /// macOS chỉ nạp ngôn ngữ lúc mở app, nên phải mở lại.
    @MainActor func apply() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: Self.key)
        } else {
            UserDefaults.standard.set([rawValue], forKey: Self.key)
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Reopen TypeFinder to change the language?")
        alert.informativeText = String(localized: "You’ll need to scan again.")
        alert.addButton(withTitle: String(localized: "Reopen Now"))
        alert.addButton(withTitle: String(localized: "Later"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, _ in
            guard app != nil else { return }
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }
}
