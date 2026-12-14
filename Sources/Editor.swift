import SwiftUI
import PhotosUI
import AVKit

@main struct TextCutApp: App {
    var body: some Scene { WindowGroup { Editor() } }
}

struct Editor: View {
    @StateObject private var studio = Studio()
    @State private var pick: PhotosPickerItem?
    @State private var camera = false
    @State private var gallery = false
    @State private var subtitles = true
    @State private var rate = 1.0
    @AppStorage("speech") private var speech = ""
    @AppStorage("ui") private var ui = ""
    private var chinese: Bool { (ui.isEmpty ? Locale.preferredLanguages.first ?? "en" : ui).hasPrefix("zh") }
    func t(_ zh:String,_ en:String) -> String { chinese ? zh : en }

    func run(_ work: @escaping @MainActor () async throws -> Void) {
        studio.busy = true
        studio.player.pause()
        Task { @MainActor in
            defer { studio.busy = false }
            do { try await work() }
            catch Failure.permission { studio.error = t("请在系统设置中允许所需的相机和麦克风权限。","Allow the required camera and microphone permissions in Settings.") }
            catch Failure.video { studio.error = t("请使用含声音的视频。","Choose a video with audio.") }
            catch Failure.empty { studio.error = t("未识别到语音。","No speech found.") }
            catch Failure.speech { studio.error = t("此设备或语言暂不支持本地转写，请在地球菜单中选择支持的语言。","On-device transcription unavailable. Check device support or select another language.") }
            catch { studio.error = error.localizedDescription }
        }
    }
    func open(_ file: MovieFile) async throws {
        do { try await studio.recognize(file.url, language:speech) }
        catch {
            if studio.source != file.url { try? FileManager.default.removeItem(at:file.url) }
            throw error
        }
    }
    var inputs: some View {
        HStack {
            PhotosPicker(selection:$pick,matching:.videos) {
                Label(t("导入视频","Import"),systemImage:"photo.on.rectangle").frame(maxWidth:.infinity)
            }
            Button {
                run {
                    guard UIImagePickerController.isSourceTypeAvailable(.camera),
                          await AVCaptureDevice.requestAccess(for:.video),
                          await AVCaptureDevice.requestAccess(for:.audio) else { throw Failure.permission }
                    camera = true
                }
            } label: { Label(t("拍摄","Record"),systemImage:"video.fill").frame(maxWidth:.infinity) }
        }.buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal)
    }
    var settings: some View {
        Menu {
            Picker(t("界面语言","Interface"),selection:$ui) {
                Text(t("跟随系统","System")).tag("")
                Text("中文").tag("zh")
                Text("English").tag("en")
            }
            Picker(t("识别语言","Speech"),selection:$speech) {
                Text(t("跟随系统","System") + " · " + (Locale.preferredLanguages.first ?? "—")).tag("")
                Text("普通话").tag("zh-CN")
                Text("English").tag("en-US")
                Text("廣東話").tag("zh-HK")
                Text("日本語").tag("ja-JP")
            }
            if let url = studio.source {
                Button(t("重新识别并重置剪辑","Transcribe again and reset cuts")) {
                    run { try await studio.recognize(url,language:speech); history = []; future = [] }
                }
            }
        } label: { Image(systemName:"globe") }
    }


    @State private var history = [[Phrase]]()
    @State private var future = [[Phrase]]()
    @State private var query = ""
    @State private var search = false
    @State private var fullscreen = false
    var count: Int { studio.phrases.filter { !$0.keep }.count }
    func change(_ rows:[Phrase], record:Bool = true) {
        if record {
            history.append(studio.phrases)
            if history.count > 50 { history.removeFirst() }
            future = []
        }
        studio.phrases = rows
        do { try studio.rebuild(play:false) } catch { studio.error = error.localizedDescription }
    }
    func clock(_ value:Double) -> String {
        String(format:"%02d:%02d",Int(value)/60,Int(value)%60)
    }
    var preview: some View {
        ZStack(alignment:.bottom) {
            Surface(player:studio.player).onTapGesture { studio.toggle() }
            if subtitles, let id = studio.active, let row = studio.phrases.first(where:{$0.id == id}), !row.pause {
                Text(row.text).font(.caption.bold()).shadow(radius:2).padding(4).background(.black.opacity(0.42)).padding(.bottom,16).allowsHitTesting(false)
            }
        }
    }
    var controls: some View {
        HStack(spacing:16) {
            Text(clock(studio.duration)).monospacedDigit()
            Picker("Speed",selection:$rate) {
                ForEach([0.5,1,1.5,2],id:\.self) { n in Text(String(format:"%g×",n)).tag(n) }
            }
            Spacer()
            Button { studio.toggle() } label: { Image(systemName:studio.playing ? "pause.fill":"play.fill") }
            Spacer()
            Button {
                if let rows = history.popLast() { future.append(studio.phrases); change(rows,record:false) }
            } label: { Image(systemName:"arrow.uturn.backward") }.disabled(history.isEmpty)
            Button {
                if let rows = future.popLast() { history.append(studio.phrases); change(rows,record:false) }
            } label: { Image(systemName:"arrow.uturn.forward") }.disabled(future.isEmpty)
            Button { fullscreen = true } label: { Image(systemName:"arrow.up.left.and.arrow.down.right") }
        }.font(.subheadline).padding(.horizontal)
    }
    func line(_ row:Phrase) -> some View {
        HStack {
            Button {
                var rows = studio.phrases
                guard let i = rows.firstIndex(where:{$0.id == row.id}) else { return }
                rows[i].keep.toggle()
                change(rows)
            } label: { Image(systemName:row.keep ? "circle":"checkmark.circle.fill").font(.title3).frame(width:36,height:44) }
            Text(clock(row.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Text(row.pause ? t("停顿 ","Pause ") + String(format:"%.2f s",row.end-row.start) : row.text)
                .strikethrough(!row.keep)
                .foregroundStyle(row.keep ? (row.pause ? Color.gray : .white) : .indigo)
                .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                .onTapGesture {
                    if let i = studio.ids.firstIndex(of:row.id) { studio.seek(studio.captions[i].start); studio.player.play() }
                }
                .contextMenu {
                    if row.words.count > 1 {
                        ForEach(row.words.indices,id:\.self) { index in
                            Button(t("删除 ","Remove ") + row.words[index].text) {
                                guard let i = studio.phrases.firstIndex(where:{$0.id == row.id}) else { return }
                                var rows = studio.phrases
                                let pieces = row.words.indices.filter{$0 != index}.map { j in
                                    Phrase(start:j == 0 ? row.start : row.words[j].start,
                                           end:j+1 == row.words.count ? row.end : row.words[j+1].start,
                                           text:row.words[j].text,keep:row.keep,words:[row.words[j]])
                                }
                                rows.replaceSubrange(i...i,with:pieces)
                                change(rows)
                            }
                        }
                    }
                }
        }.padding(.horizontal,10).background(studio.active == row.id ? Color.white.opacity(0.10) : .clear)
    }
    var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing:2) {
                    ForEach(studio.phrases.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }) { row in
                        line(row).id(row.id)
                    }
                }
            }.onChange(of:studio.active) { _,id in
                if let id, studio.playing { withAnimation { reader.scrollTo(id,anchor:.center) } }
            }
        }
    }
    var timeline: some View {
        VStack(spacing:4) {
            preview.frame(height:search ? 105 : 196)
                .overlay(alignment:.bottomTrailing) {
                    Button { subtitles.toggle() } label: { Image(systemName:subtitles ? "captions.bubble.fill":"captions.bubble") }.padding()
                }
            Slider(value:Binding(get:{min(studio.position,studio.duration)},set:{studio.seek($0)}),in:0...max(0.01,studio.duration)).padding(.horizontal)
            controls
            HStack {
                Text(t("长按文字删词","Hold text to remove a word"))
                Spacer()
                Button(t("清除选中","Clear")) { change(studio.phrases.map { var p = $0; p.keep = true; return p }) }.disabled(count == 0)
            }.font(.caption).padding(.horizontal)
            if search { TextField(t("搜索","Search"),text:$query).textFieldStyle(.roundedBorder).padding(.horizontal) }
            transcript
            HStack {
                Button { change(studio.phrases.filter{$0.keep}) } label: {
                    Label(t("确认删除","Delete") + " (\(count))",systemImage:"trash").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).disabled(count == 0 || count == studio.phrases.count)
                Button { search.toggle(); query = "" } label: { Image(systemName:"magnifyingglass") }.buttonStyle(.bordered)
                settings
            }.controlSize(.large).padding(.horizontal)
        }.fullScreenCover(isPresented:$fullscreen) {
            VideoPlayer(player:studio.player).overlay(alignment:.topLeading) { Button(t("返回","Back")) { fullscreen = false }.padding() }
        }
    }
    var body: some View {
        NavigationStack {
            VStack {
                if studio.source == nil {
                    Spacer()
                    ContentUnavailableView(t("像删文字一样剪视频","Edit video by deleting words"),systemImage:"text.badge.minus",description:Text(t("导入或拍摄，再点选不想保留的句子。","Import or record, then tap sentences to cut them.")))
                    Spacer()
                }
                if studio.source == nil { inputs }
                if studio.source != nil { timeline }
                else { Text(t("新视频将替换当前剪辑，原片不变。","New videos replace the current edit. Originals stay intact.")).font(.caption).foregroundStyle(.secondary).padding() }
            }
            .navigationTitle(t("文字快剪","TextCut")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    if studio.source == nil { settings } else {
                        Button { studio.player.pause(); studio.player.replaceCurrentItem(with:nil); if let url = studio.source { try? FileManager.default.removeItem(at:url) }; studio.source = nil; studio.phrases = []; history = []; future = []; query = ""; search = false } label: { Image(systemName:"xmark") }
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    if studio.source != nil {
                        Button(t("保存","Save")) { run { try await studio.save(subtitles:subtitles); gallery = true } }.disabled(studio.composition == nil || count > 0)
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Button(t("作品","My Videos")) { studio.player.pause(); studio.refresh(); gallery = true }
                }
            }
        }
        .preferredColorScheme(.dark).tint(.indigo)
        .disabled(studio.busy)
        .overlay { if studio.busy { ProgressView(studio.downloading ? t("正在下载语音模型…","Downloading speech model…") : t("处理中…","Processing…")).padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)) } }
        .onChange(of:pick) { _,item in
            guard let item else { return }
            run {
                defer { pick = nil }
                guard let file = try await item.loadTransferable(type:MovieFile.self) else { throw Failure.video }
                try await open(file)
            }
        }
        .onChange(of:rate) { _,value in
            studio.speed = value
            do { try studio.rebuild() } catch { studio.error = error.localizedDescription }
        }
        .fullScreenCover(isPresented:$camera) {
            Camera { result in
                camera = false
                if let result { run { try await open(result.get()) } }
            }.ignoresSafeArea()
        }
        .sheet(isPresented:$gallery) {
            NavigationStack {
                List(studio.works,id:\.self) { url in
                    NavigationLink(url.lastPathComponent) { Playback(url:url) }
                }
                .overlay { if studio.works.isEmpty { Text(t("还没有作品","No exports yet")) } }
                .navigationTitle(t("作品","My Videos"))
                .toolbar { Button(t("完成","Done")) { gallery = false } }
            }
        }
        .alert(t("提示","Notice"),isPresented:Binding(get:{ !studio.error.isEmpty },set:{ if !$0 { studio.error = "" } })) {
            Button("OK") {}
            Button(t("设置","Settings")) { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
        } message: { Text(studio.error) }
    }
}

struct Playback: View {
    let url: URL
    @State private var player = AVPlayer()
    var body: some View {
        VideoPlayer(player:player)
            .onAppear { player.replaceCurrentItem(with:AVPlayerItem(url:url)); player.play() }
            .onDisappear { player.pause() }
            .toolbar { ShareLink(item:url) }
    }
}

final class CanvasView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
}
struct Surface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context:Context) -> CanvasView { CanvasView() }
    func updateUIView(_ view:CanvasView,context:Context) { (view.layer as? AVPlayerLayer)?.player = player }
}
