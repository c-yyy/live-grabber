import Foundation

/// App 内支持的语言。默认中文（zh-Hans）。
enum AppLanguage: String, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"
    var id: String { rawValue }
}

/// 当前 App 语言：读取 UserDefaults，默认中文。
func currentAppLanguage() -> String {
    UserDefaults.standard.string(forKey: "appLanguage") ?? "zh-Hans"
}

/// App 内文案本地化。
/// 与系统语言协商解耦：始终按 appLanguage 取值，缺失时回退中文，避免出现原始 key。
func tr(_ key: String, comment: String = "") -> String {
    let lang = currentAppLanguage()
    if let path = Bundle.main.path(forResource: lang, ofType: "lproj"),
       let bundle = Bundle(path: path) {
        let s = bundle.localizedString(forKey: key, value: nil, table: nil)
        if s != key { return s }
    }
    // 回退到中文
    if let path = Bundle.main.path(forResource: "zh-Hans", ofType: "lproj"),
       let bundle = Bundle(path: path) {
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
    return key
}
