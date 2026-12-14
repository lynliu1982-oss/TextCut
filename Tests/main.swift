import Foundation

let available = Set(["zh_CN","zh_TW","zh_HK","en_US","en_GB","ja_JP","fr_FR"].map { Locale(identifier:$0) })
func expect(_ system:String, _ expected:String?, manual:String = "") {
    let actual = SpeechLanguage.resolve(manual:manual, preferred:[system,"en-US"],supported:available)
    precondition(actual?.identifier == expected, "Failed: " + system + " => " + (actual?.identifier ?? "nil"))
}
expect("zh-Hans-US","zh_CN")
expect("zh-Hans-CN","zh_CN")
expect("zh-Hans","zh_CN")
expect("zh-Hant-US","zh_TW")
expect("zh-Hant-HK","zh_HK")
expect("yue-Hant-HK","zh_HK")
expect("en-CN","en_US")
expect("en-GB","en_GB")
expect("ja-US","ja_JP")
expect("fr-CA","fr_FR")
expect("xx-ZZ",nil)
expect("en-US","zh_CN",manual:"zh-CN")
expect("zh-Hans-CN","en_US",manual:"en-US")
precondition(SpeechLanguage.resolve(manual:"",preferred:[],supported:available) == nil)
print("14 speech preference checks passed")
