import Foundation

struct WorkFile: Identifiable {
    let url: URL
    let modified: Date
    var id: URL { url }
    enum Issue: Error { case invalid, taken }

    static func list(in folder: URL) throws -> [WorkFile] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey,.isRegularFileKey]
        return try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles)
            .compactMap { url -> WorkFile? in
                guard url.pathExtension.lowercased() == "mp4",
                      let values = try? url.resourceValues(forKeys:keys), values.isRegularFile == true else { return nil }
                return WorkFile(url:url,modified:values.contentModificationDate ?? .distantPast)
            }.sorted { $0.modified > $1.modified }
    }

    func rename(_ name: String) throws {
        var base = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if base.lowercased().hasSuffix(".mp4") { base.removeLast(4) }
        base = base.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !base.isEmpty, !base.hasPrefix("."), base.utf8.count <= 240,
              base.rangeOfCharacter(from:CharacterSet(charactersIn:"/\\:").union(.controlCharacters)) == nil else { throw Issue.invalid }
        let dest = url.deletingLastPathComponent().appendingPathComponent(base + ".mp4")
        if dest.lastPathComponent == url.lastPathComponent { return }
        let manager = FileManager.default
        if manager.fileExists(atPath:dest.path) { throw Issue.taken }
        try manager.moveItem(at:url,to:dest)
        try? manager.setAttributes([.modificationDate:Date()],ofItemAtPath:dest.path)
    }
}
