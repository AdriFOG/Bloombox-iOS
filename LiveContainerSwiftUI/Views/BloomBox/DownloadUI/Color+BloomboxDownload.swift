import SwiftUI

extension Color {
    static var bbSuccess: Color { Color(red: 134.0 / 255, green: 239.0 / 255, blue: 172.0 / 255) }
    static var bbTextMuted: Color { bbSecondaryText }
    static var bbDownloadGlass: Color { Color(red: 28.0 / 255, green: 20.0 / 255, blue: 46.0 / 255) }
    static var bbDownloadWarning: Color { Color(red: 1, green: 0.76, blue: 0.63) }
}

func downloadText(_ es: String, _ en: String) -> String {
    BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish)
}
