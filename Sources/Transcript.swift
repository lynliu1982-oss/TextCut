import Foundation

struct Word { let start: Double; let text: String }
struct Phrase: Identifiable {
    let id = UUID()
    var start, end: Double
    var text: String
    var keep = true
    var pause = false
    var words: [Word] = []
}

struct Token {
    let timestamp: Double
    var duration: Double
    var substring: String
}

enum Transcript {
    static func rows(_ words: [Token], length: Double, english: Bool) -> [Phrase] {
        var rows = [Phrase]()
        var start = 0.0
        if let first = words.first, first.timestamp > 0.6 {
            rows.append(Phrase(start:0,end:first.timestamp,text:"",pause:true))
            start = first.timestamp
        }
        func append(_ text: String, to line: inout String) {
            if line.last?.isASCII == true && (text.first?.isLetter == true || text.first?.isNumber == true) {
                line += " "
            }
            line += text
        }
        func gap(after i: Int) -> Double {
            let next = i+1 < words.count ? words[i+1].timestamp : length
            return max(0, next - (words[i].timestamp + words[i].duration))
        }
        var first = 0
        while first < words.count {
            var line = ""
            var last = first
            for i in first..<words.count {
                append(words[i].substring, to:&line)
                last = i
                let mark = line.last ?? " "
                if "。！？.!?".contains(mark) || gap(after:i) > 0.48 { break }
                if !english {
                    if line.count > 30 { break }
                    continue
                }
                if ",;:".contains(mark) { break }
                // Look ahead before wrapping so short endings stay with their clause.
                if line.count > 64 && i-first >= 5 {
                    var best = -Double.infinity
                    var size = 0
                    for j in first...(i-3) {
                        size += words[j].substring.count + 1
                        guard j >= first+2 else { continue }
                        let next = words[j+1].substring.lowercased()
                        let link = ["and","but","or","because","when","while","so"].contains(next)
                        let weak = ["i","we","you","they","he","she","the","a","an","to","of","and","in","on","my","along"].contains(words[j].substring.lowercased())
                        let score = gap(after:j)*50 - abs(Double(size)-38)
                            + (link ? 14.0 : 0) - (weak ? 30.0 : 0)
                        if score > best { best = score; last = j }
                    }
                    break
                }
            }
            let next = last+1 < words.count ? words[last+1].timestamp : length
            let silence = gap(after:last)
            let pause = silence > 0.6
            let end = pause ? next-silence : (last+1 == words.count ? length : next-silence/2)
            let parts = words[first...last].map { Word(start:$0.timestamp,text:$0.substring) }
            var text = ""
            for part in parts { append(part.text, to:&text) }
            rows.append(Phrase(start:start,end:end,text:text,words:parts))
            if pause { rows.append(Phrase(start:end,end:next,text:"",pause:true)) }
            start = pause ? next : end
            first = last+1
        }
        return rows
    }
}
