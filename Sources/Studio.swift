import SwiftUI
import AVKit
import Speech
import PhotosUI
import UniformTypeIdentifiers

struct MovieFile: Transferable {
    let url: URL
    static func copy(_ source: URL) throws -> MovieFile {
        let destination = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
        try FileManager.default.copyItem(at: source, to: destination)
        return MovieFile(url: destination)
    }
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { try copy($0.file) }
    }
}

struct Camera: UIViewControllerRepresentable {
    let done: (Result<MovieFile,Error>?) -> Void
    class Delegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: Camera
        init(_ camera: Camera) { parent = camera }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.done(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey:Any]) {
            parent.done(Result {
                guard let url = info[.mediaURL] as? URL else { throw Failure.video }
                return try MovieFile.copy(url)
            })
        }
    }
    func makeCoordinator() -> Delegate { Delegate(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.mediaTypes = [UTType.movie.identifier]
        camera.cameraCaptureMode = .video
        if UIImagePickerController.isCameraDeviceAvailable(.front) { camera.cameraDevice = .front }
        camera.videoQuality = .typeHigh
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ ui: UIImagePickerController, context: Context) {}
}

enum Failure: Error { case video, speech, permission, empty, export }
struct Word { let start: Double; let text: String }
struct Phrase: Identifiable {
    let id = UUID()
    var start, end: Double
    var text: String
    var keep = true
    var pause = false
    var words: [Word] = []
}

@MainActor final class Studio: ObservableObject {
    @Published var phrases = [Phrase]()
    @Published var busy = false
    @Published var error = ""
    @Published var works = [URL]()
    let player = AVPlayer()
    var source: URL?
    @Published var downloading = false
    private struct Token {
        let timestamp: Double
        var duration: Double
        var substring: String
    }
    var composition: AVMutableComposition?
    var captions = [Phrase]()
    var ids = [UUID]()
    @Published var position = 0.0
    @Published var active: UUID?
    @Published var playing = false
    private var observer: Any?
    init() {
        observer = player.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:20),queue:.main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.position = time.seconds.isFinite ? time.seconds : 0
                self.playing = self.player.rate != 0
                self.active = self.captions.firstIndex { self.position >= $0.start && self.position < $0.end }.map { self.ids[$0] }
            }
        }
    }
    var duration: Double { captions.last?.end ?? 0 }
    func seek(_ second: Double) {
        player.seek(to:CMTime(seconds:second,preferredTimescale:60000),toleranceBefore:.zero,toleranceAfter:.zero)
    }
    func toggle() {
        if player.rate != 0 { player.pause(); playing = false }
        else if composition != nil {
            if position >= duration - 0.05 { seek(0) }
            player.play()
        }
    }
    var speed = 1.0
    func refresh() {
        works = ((try? FileManager.default.contentsOfDirectory(at: .documentsDirectory, includingPropertiesForKeys:nil)) ?? []).filter { $0.pathExtension == "mp4" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func recognize(_ url: URL, language: String) async throws {
        let asset = AVURLAsset(url:url)
        let length = try await asset.load(.duration).seconds
        guard length.isFinite, length > 0, !(try await asset.loadTracks(withMediaType:.audio)).isEmpty else { throw Failure.video }
        guard SpeechTranscriber.isAvailable else { throw Failure.speech }
        let locales = await SpeechTranscriber.supportedLocales
        guard let selected = SpeechLanguage.resolve(manual: language, preferred: Locale.preferredLanguages,
                                                    supported: Set(locales)) else { throw Failure.speech }
        let transcriber = SpeechTranscriber(locale: selected, transcriptionOptions: [],
                                           reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            downloading = true
            defer { downloading = false }
            try await download.downloadAndInstall()
        }
        let temp = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let audio = AVAssetExportSession(asset:asset,presetName:AVAssetExportPresetAppleM4A) else { throw Failure.video }
        audio.outputURL = temp
        audio.outputFileType = .m4a
        await audio.export()
        guard audio.status == .completed else { throw audio.error ?? Failure.video }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let input = try AVAudioFile(forReading: temp)
        var words = [Token]()
        try await analyzer.start(inputAudioFile: input, finishAfterFile: true)
        for try await result in transcriber.results where result.isFinal {
            let rich = result.text
            var batch = [Token]()
            var prefix = ""
            for run in rich.runs {
                let fragment = String(rich[run.range].characters)
                guard let range = run.audioTimeRange, range.isValid,
                      range.start.seconds.isFinite, range.end.seconds.isFinite,
                      range.duration.seconds > 0 else {
                    if batch.isEmpty { prefix += fragment }
                    else { batch[batch.count-1].substring += fragment }
                    continue
                }
                let begin = max(0, range.start.seconds)
                let end = min(length, range.end.seconds)
                guard begin < end else { continue }
                if let last = batch.last, begin <= last.timestamp {
                    batch[batch.count-1].substring += fragment
                    batch[batch.count-1].duration = max(last.duration,end-last.timestamp)
                } else {
                    batch.append(Token(timestamp:begin,duration:end-begin,substring:prefix+fragment))
                }
                prefix = ""
            }
            if batch.isEmpty, result.range.duration.seconds > 0 {
                batch.append(Token(timestamp:max(0,result.range.start.seconds),
                                   duration:result.range.duration.seconds,substring:String(rich.characters)))
            }
            for var token in batch {
                token.substring = token.substring.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !token.substring.isEmpty, (token.timestamp < length),
                      token.timestamp > (words.last?.timestamp ?? -1) else { continue }
                token.duration = min(token.duration,length-token.timestamp)
                words.append(token)
            }
        }
        withExtendedLifetime(analyzer) {}
        var rows = [Phrase]()
        var parts = [Word]()
        var line = "", start = 0.0
        for (i,w) in words.enumerated() {
            let next = i+1 < words.count ? words[i+1].timestamp : length
            let stop = min(next,w.timestamp + w.duration)
            if i == 0 && w.timestamp > 0.6 {
                rows.append(Phrase(start:0,end:w.timestamp,text:"",pause:true))
                start = w.timestamp
            }
            parts.append(Word(start:w.timestamp,text:w.substring))
            if line.last?.isASCII == true && w.substring.first?.isLetter == true { line += " " }
            line += w.substring
            let boundary = i == words.count-1 || next-stop > 0.48 || line.count > 30 || "。！？.!?".contains(line.last ?? " ")
            if boundary {
                let gap = next-stop > 0.6
                let end = gap ? stop : (i == words.count-1 ? length : min(length,next,(next+stop)/2))
                if end > start {
                    rows.append(Phrase(start:start,end:end,text:line,words:parts))
                    parts = []
                    if gap { rows.append(Phrase(start:end,end:next,text:"",pause:true)) }
                    line = ""
                    start = gap ? next : end
                }
            }
        }
        guard !rows.isEmpty else { throw Failure.empty }
        let previous = source
        source = url
        phrases = rows
        try rebuild(play:false)
        if let previous, previous != url { try? FileManager.default.removeItem(at:previous) }
    }

    func rebuild(play: Bool = true) throws {
        player.pause()
        player.replaceCurrentItem(with:nil)
        composition = nil
        captions = []
        ids = []
        position = 0; active = nil; playing = false
        guard let source, phrases.contains(where: { $0.keep }) else { return }
        let original = AVURLAsset(url:source)
        let movie = AVMutableComposition()
        func time(_ value: Double) -> CMTime { CMTime(seconds:value,preferredTimescale:60000) }
        for row in phrases where row.keep {
            let range = CMTimeRange(start:time(row.start),end:time(row.end))
            let at = movie.duration
            try movie.insertTimeRange(range,of:original,at:at)
            ids.append(row.id)
            captions.append(Phrase(start:at.seconds/speed,end:movie.duration.seconds/speed,text:row.text))
        }
        guard let src = original.tracks(withMediaType:.video).first, let dst = movie.tracks(withMediaType:.video).first else { throw Failure.video }
        dst.preferredTransform = src.preferredTransform
        movie.scaleTimeRange(CMTimeRange(start:.zero,duration:movie.duration),toDuration:time(movie.duration.seconds/speed))
        composition = movie
        let item = AVPlayerItem(asset:movie)
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with:item)
        if play { player.play() }
    }

    func save(subtitles: Bool) async throws {
        guard let movie = composition, let track = movie.tracks(withMediaType:.video).first,
              let writer = AVAssetExportSession(asset:movie,presetName:AVAssetExportPresetHighestQuality) else { throw Failure.export }
        player.pause()
        if subtitles {
            let edit = AVMutableVideoComposition(propertiesOf:movie)
            let frame = CGRect(origin:.zero,size:edit.renderSize)
            let root = CALayer(), video = CALayer()
            root.frame = frame
            video.frame = frame
            root.addSublayer(video)
            for row in captions where !row.text.isEmpty {
                let label = CATextLayer()
                label.string = row.text
                label.fontSize = frame.width * 0.043
                label.alignmentMode = .center
                label.isWrapped = true
                label.foregroundColor = UIColor.white.cgColor
                label.shadowOpacity = 1
                label.shadowRadius = 3
                label.shadowOffset = CGSize(width:1,height:-1)
                label.frame = CGRect(x:frame.width*0.04,y:frame.height*0.06,width:frame.width*0.92,height:label.fontSize*3.6)
                label.opacity = 0
                let show = CABasicAnimation(keyPath:"opacity")
                show.fromValue = 1
                show.toValue = 1
                show.beginTime = AVCoreAnimationBeginTimeAtZero + row.start
                show.duration = row.end-row.start
                show.isRemovedOnCompletion = false
                label.add(show,forKey:"caption")
                root.addSublayer(label)
            }
            edit.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer:video,in:root)
            writer.videoComposition = edit
        }
        let url = URL.documentsDirectory.appendingPathComponent("TextCut-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).mp4")
        writer.outputURL = url
        writer.outputFileType = .mp4
        writer.audioTimePitchAlgorithm = .timeDomain
        await writer.export()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at:url)
            throw writer.error ?? Failure.export
        }
        refresh()
    }
}
