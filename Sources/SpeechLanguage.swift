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
