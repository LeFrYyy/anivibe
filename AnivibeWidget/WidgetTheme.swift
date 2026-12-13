import SwiftUI
import UIKit

/// Мини-палитра виджета. Намеренно независима от `Theme` приложения:
/// Виджет собирается отдельно и не использует ассеты основного приложения.
enum WidgetTheme {
    /// Акцент совпадает с базовым акцентом приложения (`Theme.accent`).
    static let accent = Color(uiColor: UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 0xA9 / 255, green: 0xA2 / 255, blue: 1, alpha: 1)
        }
        return UIColor(red: 0x53 / 255, green: 0x40 / 255, blue: 0xCA / 255, alpha: 1)
    })
    static let secondaryText = Color.secondary
    static let progressTrack = Color.primary.opacity(0.15)

    static let posterAspect: CGFloat = 2.0 / 3.0
}
