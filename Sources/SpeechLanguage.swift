import Foundation

enum SpeechLanguage {
    static func resolve(manual: String, preferred: [String], supported: Set<Locale>) -> Locale? {
        guard let raw = manual.isEmpty ? preferred.first : manual else { return nil }
        let tag = Locale(identifier: raw)
        guard let code = tag.language.languageCode?.identifier else { return nil }
        let region = tag.region?.identifier
        let script = tag.language.script?.identifier
        let options = supported.sorted { $0.identifier < $1.identifier }
        if code == "zh" || code == "yue" || code == "cmn" {
            let cantonese = code == "yue" || (code == "zh" && script != "Hans" && ["HK","MO"].contains(region ?? ""))
            let target = cantonese ? "HK" : (script == "Hant" ? "TW" : "CN")
            return options.first {
                let language = $0.language.languageCode?.identifier
                return (language == "zh" || language == (cantonese ? "yue" : "cmn")) && $0.region?.identifier == target
            }
        }
        let matches = options.filter { $0.language.languageCode?.identifier == code }
        if let exact = matches.first(where: { $0.region?.identifier == region }) { return exact }
        if code == "en", let us = matches.first(where: { $0.region?.identifier == "US" }) { return us }
        return matches.first(where: { $0.language.script?.identifier == script }) ?? matches.first
    }
}

enum AppLanguage: String, CaseIterable {
    case system = "", mandarin = "zh", taiwan = "zh-TW", cantonese = "zh-HK", english = "en", japanese = "ja"

    static func active(_ choice: String, preferred: [String]) -> AppLanguage {
        if let manual = AppLanguage(rawValue: choice), manual != .system { return manual }
        for tag in preferred {
            let locale = Locale(identifier: tag)
            switch locale.language.languageCode?.identifier {
            case "zh", "cmn":
                if locale.language.script?.identifier != "Hans" && ["HK","MO"].contains(locale.region?.identifier ?? "") { return .cantonese }
                return locale.language.script?.identifier == "Hant" ? .taiwan : .mandarin
            case "yue": return .cantonese
            case "ja": return .japanese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    func identifier(preferred: [String]) -> String {
        switch self {
        case .mandarin: return "zh-Hans-CN"
        case .taiwan: return "zh-Hant-TW"
        case .cantonese: return "zh-Hant-HK"
        case .japanese: return "ja-JP"
        case .english: return preferred.first { Locale(identifier:$0).language.languageCode?.identifier == "en" } ?? "en-US"
        case .system: return Self.active("",preferred:preferred).identifier(preferred:preferred)
        }
    }
}
