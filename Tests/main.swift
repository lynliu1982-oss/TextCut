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

func unified(_ choice:String,_ system:String,_ ui:AppLanguage,_ expected:String) {
    let active = AppLanguage.active(choice,preferred:[system])
    precondition(active == ui)
    let id = active.identifier(preferred:[system])
    precondition(SpeechLanguage.resolve(manual:id, preferred:[], supported:available)?.identifier == expected)
}
unified("","zh-Hans-US",.mandarin,"zh_CN")
unified("","zh-Hant-HK",.cantonese,"zh_HK")
unified("","zh-Hant-TW",.taiwan,"zh_TW")
unified("","en-GB",.english,"en_GB")
unified("","ja-JP",.japanese,"ja_JP")
unified("zh","en-US",.mandarin,"zh_CN")
unified("en","zh-Hans-CN",.english,"en_US")
unified("ja","zh-CN",.japanese,"ja_JP")
unified("zh-HK","en-US",.cantonese,"zh_HK")
unified("zh-TW","en-US",.taiwan,"zh_TW")
print("10 unified language checks passed")

func segment(_ script: String) -> [Phrase] {
    let tokens = script.split(separator:" ").enumerated().map {
        Token(timestamp:Double($0.offset)*0.5,duration:0.4,substring:String($0.element))
    }
    let length = Double(tokens.count)*0.5
    let rows = Transcript.rows(tokens,length:length,english:true)
    precondition(rows.first?.start == 0 && rows.last?.end == length)
    for (a,b) in zip(rows,rows.dropFirst()) { precondition(a.end == b.start) }
    precondition(rows.flatMap { $0.words.map { $0.start } } == tokens.map { $0.timestamp })
    precondition(rows.map { $0.text }.joined(separator:" ") == script)
    return rows
}
for phrase in ["the story I hear,", "the stories I hear,"] {
    let clauses = ["The place I visit,",phrase,"and the people I met along the way."]
    precondition(segment(clauses.joined(separator:" ")).map { $0.text } == clauses)
}
precondition(segment("I always love the recording every life.").count == 1)
let longRows = segment("The walk through the city was beautiful and we watched the sun go down along the way.")
precondition(longRows.count == 2 && longRows.allSatisfy { $0.words.count >= 3 })
let paused = Transcript.rows([Token(timestamp:0,duration:1,substring:"Hello,"),
                              Token(timestamp:2,duration:1,substring:"world.")],length:3,english:true)
precondition(paused.count == 3 && paused[1].pause && paused[1].start == 1 && paused[1].end == 2)
print("Transcript segmentation checks passed")
