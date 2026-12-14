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
    @AppStorage("ui") private var choice = ""
    @Environment(\.scenePhase) private var phase
    @State private var preferred = Locale.preferredLanguages
    private var language: AppLanguage { .active(choice, preferred:preferred) }
    private var identifier: String { language.identifier(preferred:preferred) }
    func t(_ zh:String,_ en:String,_ traditional:String,_ ja:String) -> String {
        switch language {
        case .mandarin: return zh
        case .taiwan, .cantonese: return traditional
        case .japanese: return ja
        default: return en
        }
    }

    func run(_ work: @escaping @MainActor () async throws -> Void) {
        studio.busy = true
        studio.player.pause()
        Task { @MainActor in
            defer { studio.busy = false }
            do { try await work() }
            catch Failure.permission { studio.error = t("请在系统设置中允许所需的相机和麦克风权限。","Allow the required camera and microphone permissions in Settings.","請在系統設定中允許使用相機和麥克風。","設定でカメラとマイクの使用を許可してください。") }
            catch Failure.video { studio.error = t("请使用含声音的视频。","Choose a video with audio.","請選擇有聲音的影片。","音声のある動画を選んでください。") }
            catch Failure.empty { studio.error = t("未识别到语音。","No speech found.","未辨識到語音。","音声が見つかりませんでした。") }
            catch Failure.speech { studio.error = t("此设备或语言暂不支持本地转写，请在地球菜单中选择支持的语言。","On-device transcription unavailable. Check device support or select another language.","此裝置或語言暫不支援本機轉錄，請在地球選單中選擇支援的語言。","この端末または言語では文字起こしが利用できません。地球のメニューで対応言語を選んでください。") }
            catch { studio.error = error.localizedDescription }
        }
    }
    func open(_ file: MovieFile) async throws {
        do { try await studio.recognize(file.url, language:identifier) }
        catch {
            if studio.source != file.url { try? FileManager.default.removeItem(at:file.url) }
            throw error
        }
    }
    var inputs: some View {
        HStack {
            PhotosPicker(selection:$pick,matching:.videos) {
                Label(t("导入视频","Import","匯入影片","動画を読み込む"),systemImage:"photo.on.rectangle").frame(maxWidth:.infinity)
            }
            Button {
                run {
                    guard UIImagePickerController.isSourceTypeAvailable(.camera),
                          await AVCaptureDevice.requestAccess(for:.video),
                          await AVCaptureDevice.requestAccess(for:.audio) else { throw Failure.permission }
                    camera = true
                }
            } label: { Label(t("拍摄","Record","拍攝","撮影"),systemImage:"video.fill").frame(maxWidth:.infinity) }
        }.buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal)
    }
    var settings: some View {
        Menu {
            Picker(t("语言","Language","語言","言語"),selection:$choice) {
                Text(t("跟随系统","System","跟隨系統","システムに合わせる")).tag("")
                Text("简体中文（普通话）").tag("zh")
                Text("繁體中文（國語）").tag("zh-TW")
                Text("繁體中文（廣東話）").tag("zh-HK")
                Text("English").tag("en")
                Text("日本語").tag("ja")
            }
            if let url = studio.source {
                Button(t("重新识别并重置剪辑","Transcribe again and reset cuts","重新辨識並重設剪輯","文字起こしをやり直して編集をリセット")) {
                    run { try await studio.recognize(url,language:identifier); history = []; future = [] }
                }
            }
        } label: { Image(systemName:"globe") }
    }


    @State private var editing: Phrase?
    @State private var draft = ""
    @FocusState private var typing: Bool
    private var editLabel: String { t("修改字幕","Edit caption","修改字幕","字幕を編集") }

    func captionSheet(_ row: Phrase) -> some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:14) {
                Text(clock(row.start) + " – " + clock(row.end)).monospacedDigit().foregroundStyle(.secondary)
                TextEditor(text:$draft)
                    .focused($typing).font(.title3)
                    .scrollContentBackground(.hidden).padding(10)
                    .background(.thinMaterial,in:RoundedRectangle(cornerRadius:14))
                HStack {
                    Button(t("恢复识别原文","Restore transcript","還原辨識原文","認識結果に戻す")) { draft = row.original ?? row.text }
                    Spacer()
                    Text(t("仅改字幕，不剪视频","Caption only, no cuts","只改字幕，不剪影片","字幕のみ変更")).font(.caption).foregroundStyle(.secondary)
                }
            }.padding()
            .navigationTitle(editLabel).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(t("取消","Cancel","取消","キャンセル")) { editing = nil }
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button(t("保存","Save","儲存","保存")) {
                        defer { editing = nil }
                        guard let i = studio.phrases.firstIndex(where: { $0.id == row.id }) else { return }
                        var rows = studio.phrases
                        rows[i].correct(draft)
                        guard rows[i].text != row.text else { return }
                        history.append(studio.phrases)
                        if history.count > 50 { history.removeFirst() }
                        future = []
                        studio.phrases = rows
                        if let j = studio.ids.firstIndex(of:row.id) { studio.captions[j].text = rows[i].text }
                        if !rows[i].text.localizedCaseInsensitiveContains(query) { query = "" }
                    }.disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
        }.onAppear { typing = true }
        .presentationDetents([.medium,.large])
        .interactiveDismissDisabled(draft != row.text)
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
            Picker(t("倍速","Speed","倍速","再生速度"),selection:$rate) {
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
            Text(row.pause ? t("停顿 ","Pause ","停頓 ","無音 ") + String(format:"%.2f s",row.end-row.start) : row.text)
                .strikethrough(!row.keep)
                .foregroundStyle(row.keep ? (row.pause ? Color.gray : .white) : .indigo)
                .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                .onTapGesture {
                    if let i = studio.ids.firstIndex(of:row.id) { studio.seek(studio.captions[i].start); studio.player.play() }
                }
                .contextMenu {
                    if row.original != nil {
                        Button(t("先恢复原文再按词剪辑","Restore transcript before word cuts","先還原原文再剪詞","単語編集には原文を復元")) {
                            studio.player.pause(); draft = row.text; editing = row
                        }
                    } else if row.words.count > 1 {
                        ForEach(row.words.indices,id:\.self) { index in
                            Button(t("删除 ","Remove ","刪除 ","削除 ") + row.words[index].text) {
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
            if !row.pause {
                Button {
                    studio.player.pause()
                    draft = row.text
                    editing = row
                } label: {
                    Image(systemName:row.original == nil ? "pencil" : "pencil.circle.fill")
                        .foregroundStyle(row.original == nil ? Color.secondary : Color.indigo)
                        .frame(width:44,height:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(editLabel)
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
                Text(t("长按文字删词","Hold text to remove a word","長按文字刪詞","長押しで単語を削除"))
                Spacer()
                Button(t("清除选中","Clear","清除選取","選択を解除")) { change(studio.phrases.map { var p = $0; p.keep = true; return p }) }.disabled(count == 0)
            }.font(.caption).padding(.horizontal)
            if search { TextField(t("搜索","Search","搜尋","検索"),text:$query).textFieldStyle(.roundedBorder).padding(.horizontal) }
            transcript
            HStack {
                Button { change(studio.phrases.filter{$0.keep}) } label: {
                    Label(t("确认删除","Delete","確認刪除","削除を確定") + " (\(count))",systemImage:"trash").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).disabled(count == 0 || count == studio.phrases.count)
                Button { search.toggle(); query = "" } label: { Image(systemName:"magnifyingglass") }.buttonStyle(.bordered)
                settings
            }.controlSize(.large).padding(.horizontal)
        }.fullScreenCover(isPresented:$fullscreen) {
            VideoPlayer(player:studio.player).overlay(alignment:.topLeading) { Button(t("返回","Back","返回","戻る")) { fullscreen = false }.padding() }
        }
    }
    var body: some View {
        NavigationStack {
            VStack {
                if studio.source == nil {
                    Spacer()
                    ContentUnavailableView(t("像删文字一样剪视频","Edit video by deleting words","像刪文字一樣剪影片","文字を消すように動画を編集"),systemImage:"text.badge.minus",description:Text(t("导入或拍摄，再点选不想保留的句子。","Import or record, then tap sentences to cut them.","匯入或拍攝，再點選不想保留的句子。","動画を読み込むか撮影して、不要な文をタップします。")))
                    Spacer()
                }
                if studio.source == nil { inputs }
                if studio.source != nil { timeline }
                else { Text(t("新视频将替换当前剪辑，原片不变。","New videos replace the current edit. Originals stay intact.","新影片會取代目前的剪輯，原始影片不變。","新しい動画を開くと編集中の内容が置き換わります。元の動画は変わりません。")).font(.caption).foregroundStyle(.secondary).padding() }
            }
            .navigationTitle(t("文字快剪","TextCut","文字快剪","TextCut")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    if studio.source == nil { settings } else {
                        Button { studio.player.pause(); studio.player.replaceCurrentItem(with:nil); if let url = studio.source { try? FileManager.default.removeItem(at:url) }; studio.source = nil; studio.phrases = []; history = []; future = []; query = ""; search = false } label: { Image(systemName:"xmark") }
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    if studio.source != nil {
                        Button(t("保存","Save","儲存","保存")) { run { try await studio.save(subtitles:subtitles); gallery = true } }.disabled(studio.composition == nil || count > 0)
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Button(t("作品","My Videos","作品","作品")) { studio.player.pause(); studio.refresh(); gallery = true }
                }
            }
        }
        .environment(\.locale, Locale(identifier:identifier))
        .onChange(of:phase) { _,value in
            if value == .active { preferred = Locale.preferredLanguages }
        }
        .preferredColorScheme(.dark).tint(.indigo)
        .disabled(studio.busy)
        .overlay { if studio.busy { ProgressView(studio.downloading ? t("正在下载语音模型…","Downloading speech model…","正在下載語音模型…","音声モデルをダウンロード中…") : t("处理中…","Processing…","處理中…","処理中…")).padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)) } }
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
        .sheet(item:$editing) { row in captionSheet(row) }
        .sheet(isPresented:$gallery) {
            NavigationStack {
                List(studio.works,id:\.self) { url in
                    NavigationLink(url.lastPathComponent) { Playback(url:url) }
                }
                .overlay { if studio.works.isEmpty { Text(t("还没有作品","No exports yet","還沒有作品","作品はまだありません")) } }
                .navigationTitle(t("作品","My Videos","作品","作品"))
                .toolbar { Button(t("完成","Done","完成","完了")) { gallery = false } }
            }
        }
        .alert(t("提示","Notice","提示","お知らせ"),isPresented:Binding(get:{ !studio.error.isEmpty },set:{ if !$0 { studio.error = "" } })) {
            Button(t("好","OK","好","OK")) {}
            Button(t("设置","Settings","設定","設定")) { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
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
