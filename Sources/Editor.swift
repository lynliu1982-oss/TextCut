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
            catch Failure.permission { studio.error = t("请在系统设置中允许所需的相机、麦克风或语音识别权限。","Allow the required camera, microphone or speech permissions in Settings.") }
            catch Failure.video { studio.error = t("请使用含声音的视频。","Choose a video with audio.") }
            catch Failure.empty { studio.error = t("未识别到语音。","No speech found.") }
            catch Failure.speech { studio.error = t("语音识别不可用，请切换语言或检查网络。","Speech unavailable. Check language and network.") }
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
                Text(t("跟随系统","System")).tag("")
                Text("普通话").tag("zh-CN")
                Text("English").tag("en-US")
                Text("廣東話").tag("zh-HK")
                Text("日本語").tag("ja-JP")
            }
            if let url = studio.source {
                Button(t("重新识别并重置剪辑","Transcribe again and reset cuts")) {
                    run { try await studio.recognize(url,language:speech) }
                }
            }
        } label: { Image(systemName:"globe") }
    }

    var timeline: some View {
        VStack(spacing:6) {
            VideoPlayer(player:studio.player).frame(maxWidth:.infinity).frame(height:205).background(.black)
            HStack {
                Picker("Speed",selection:$rate) {
                    ForEach([0.5,1,1.5,2],id:\.self) { value in
                        Text(String(format:"%g×",value)).tag(value)
                    }
                }.pickerStyle(.segmented)
                Toggle(t("字幕","CC"),isOn:$subtitles).fixedSize()
            }.padding(.horizontal)
            List {
                ForEach(studio.phrases.indices,id:\.self) { i in
                    let row = studio.phrases[i]
                    Button {
                        studio.phrases[i].keep.toggle()
                        do { try studio.rebuild() } catch { studio.error = error.localizedDescription }
                    } label: {
                        HStack {
                            Image(systemName:row.keep ? "checkmark.circle.fill":"xmark.circle.fill")
                                .foregroundStyle(row.keep ? Color.green : Color.red)
                            Text(String(format:"%02d:%02d",Int(row.start)/60,Int(row.start)%60))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(row.text).strikethrough(!row.keep).opacity(row.keep ? 1:0.4)
                        }
                    }.buttonStyle(.plain)
                }
            }.listStyle(.plain)
            Button {
                run { try await studio.save(subtitles:subtitles); gallery = true }
            } label: {
                Label(t("导出到作品","Export to My Videos"),systemImage:"square.and.arrow.up").frame(maxWidth:.infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal)
                .disabled(studio.composition == nil)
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
                inputs
                if studio.source != nil { timeline }
                else { Text(t("新视频将替换当前剪辑，原片不变。","New videos replace the current edit. Originals stay intact.")).font(.caption).foregroundStyle(.secondary).padding() }
            }
            .navigationTitle(t("文字快剪","TextCut")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { settings }
                ToolbarItem(placement:.topBarTrailing) {
                    Button(t("作品","My Videos")) { studio.player.pause(); studio.refresh(); gallery = true }
                }
            }
        }
        .tint(.teal)
        .disabled(studio.busy)
        .overlay { if studio.busy { ProgressView(t("处理中…","Processing…")).padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)) } }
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
