import SwiftUI
import PhotosUI
import AVKit

enum CutPalette {
    static let canvas = Color(red:0.945,green:0.949,blue:0.961)
    static let muted = Color(red:0.877,green:0.885,blue:0.91)
    static let ink = Color(red:0.14,green:0.15,blue:0.20)
    static let focus = Color(red:0.88,green:0.89,blue:0.99)
}

extension View {
    func cutCanvas() -> some View {
        self.frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(CutPalette.canvas.ignoresSafeArea())
            .toolbarBackground(CutPalette.canvas,for:.navigationBar)
            .toolbarBackground(.visible,for:.navigationBar)
    }
}

@main struct TextCutApp: App {
    var body: some Scene { WindowGroup { Editor() } }
}

struct Editor: View {
    @StateObject private var studio = Studio()
    @State private var pick: PhotosPickerItem?
    @State private var camera = false
    @State private var gallery = false
    @State private var photoRequest: URL?
    func exportVideo(_ photos:Bool) {
        run {
            let file = try await studio.save(subtitles:subtitles)
            photoRequest = photos ? file : nil
            gallery = true
        }
    }
    @State private var subtitles = true
    @State private var speedTick = 10.0
    @State private var showSpeed = false
    @State private var draggingSpeed = false
    private var speedLabel: String { String(format:"%.1f×", PlaybackRates.value(speedTick)) }

    func applySpeed() {
        let next = PlaybackRates.value(speedTick)
        let old = studio.speed
        guard old != next else { return }
        let resume = studio.player.rate > 0
        let rawTime = studio.player.currentTime().seconds
        let position = PlaybackRates.position(rawTime.isFinite ? rawTime : studio.position,from:old,to:next)
        studio.speed = next
        do {
            try studio.rebuild(play:false)
            studio.seek(min(max(0,position),studio.duration))
            if resume { studio.player.play() }
        } catch {
            studio.speed = old
            speedTick = (old * 10).rounded()
            try? studio.rebuild(play:false)
            studio.error = error.localizedDescription
        }
    }

    var speedBar: some View {
        HStack(spacing:10) {
            Text("0.5×")
            Slider(value:$speedTick, in:5...20, step:1, onEditingChanged: { editing in
                draggingSpeed = editing
                if !editing {
                    applySpeed()
                    withAnimation(.easeInOut(duration:0.18)) { showSpeed = false }
                }
            })
            .accessibilityLabel(t(.speed)).accessibilityValue(speedLabel)
            Text("2.0×")
        }
        .font(.caption.monospacedDigit())
        .padding(.horizontal,14).padding(.vertical,6)
        .background(Color.white,in:RoundedRectangle(cornerRadius:14))
        .padding(.horizontal,16)
        .onDisappear { draggingSpeed = false; applySpeed() }
    }
    @AppStorage("ui") private var choice = ""
    @Environment(\.scenePhase) private var phase
    @State private var preferred = Locale.preferredLanguages
    private var language: AppLanguage { .active(choice, preferred:preferred) }
    private var identifier: String { AppLanguage.speechID(choice,preferred:preferred) }
    func t(_ key: UIString) -> String { key.text(language) }

    func run(_ work: @escaping @MainActor () async throws -> Void) {
        studio.busy = true
        studio.player.pause()
        Task { @MainActor in
            defer { studio.busy = false }
            do { try await work() }
            catch Failure.permission { studio.error = t(.permissions) }
            catch Failure.video { studio.error = t(.video) }
            catch Failure.empty { studio.error = t(.empty) }
            catch Failure.speech { studio.error = t(.unsupported) }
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
                Label(t(.importMovie),systemImage:"photo.on.rectangle").frame(maxWidth:.infinity)
            }
            Button {
                run {
                    guard UIImagePickerController.isSourceTypeAvailable(.camera),
                          await AVCaptureDevice.requestAccess(for:.video),
                          await AVCaptureDevice.requestAccess(for:.audio) else { throw Failure.permission }
                    camera = true
                }
            } label: { Label(t(.record),systemImage:"video.fill").frame(maxWidth:.infinity) }
        }.buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal)
    }
    var settings: some View {
        Menu {
            Picker(t(.language),selection:$choice) {
                Text(t(.system)).tag("")
                Text("English").tag("en")
                Text("简体中文").tag("zh")
                Text("繁體中文").tag("zh-TW")
                Text("日本語").tag("ja")
                Text("Deutsch").tag("de")
                Text("Français").tag("fr")
                Text("Español").tag("es")
                Text("Português").tag("pt")
                Text("한국어").tag("ko")
            }
        } label: { Image(systemName:"globe") }
    }


    @State private var editing: Phrase?
    @State private var draft = ""
    @FocusState private var typing: Bool
    private var editLabel: String { t(.editCaption) }

    func captionSheet(_ row: Phrase) -> some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:14) {
                Text(clock(row.start) + " – " + clock(row.end)).monospacedDigit().foregroundStyle(.secondary)
                TextEditor(text:$draft)
                    .focused($typing).font(.title3)
                    .scrollContentBackground(.hidden).padding(10)
                    .background(Color.white,in:RoundedRectangle(cornerRadius:14))
                HStack {
                    Button(t(.restore)) { draft = row.original ?? row.text }
                    Spacer()
                    Text(t(.onlyCaption)).font(.caption).foregroundStyle(.secondary)
                }
            }.padding()
            .cutCanvas()
            .navigationTitle(editLabel).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(t(.cancel)) { editing = nil }
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button(t(.save)) {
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
                        if !filter.matches(rows[i]) { filter = CaptionSearch() }
                    }.disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
        }.onAppear { typing = true }
        .presentationDetents([.medium,.large])
        .interactiveDismissDisabled(draft != row.text)
    }

    @State private var history = [[Phrase]]()
    @State private var future = [[Phrase]]()
    @State private var filter = CaptionSearch()
    @FocusState private var searchFocus: Bool
    @State private var search = false
    @State private var fullscreen = false
    var selection: CutSelection { CutSelection(studio.phrases) }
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
                Text(row.visibleText).font(.caption.bold()).foregroundStyle(.white).shadow(radius:2).padding(4).background(.black.opacity(0.42)).padding(.bottom,16).allowsHitTesting(false)
            }
        }
    }
    var controls: some View {
        HStack(spacing:16) {
            Text(clock(studio.duration)).monospacedDigit()
            Button {
                withAnimation(.easeInOut(duration:0.18)) { showSpeed.toggle() }
            } label: {
                HStack(spacing:4) {
                    Text(speedLabel).monospacedDigit()
                    Image(systemName:showSpeed ? "chevron.up" : "chevron.down").font(.caption2)
                }.foregroundStyle(showSpeed ? Color.white : Color.indigo)
                    .padding(.horizontal,9).frame(height:32)
                    .background(Color.indigo.opacity(showSpeed ? 1 : 0.12),in:Capsule())
            }.accessibilityLabel(t(.speed)).accessibilityValue(speedLabel)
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
    @State private var wordTarget: Phrase?

    func chooseWords(_ row:Phrase) {
        guard row.keep, !row.pause else { return }
        studio.player.pause()
        searchFocus = false
        wordTarget = row
    }

    func playRow(_ row:Phrase) {
        if let i = studio.ids.firstIndex(of:row.id) {
            studio.seek(studio.captions[i].start)
            studio.player.play()
        }
    }
    func line(_ row:Phrase) -> some View {
        HStack {
            Button {
                var rows = studio.phrases
                guard let i = rows.firstIndex(where:{$0.id == row.id}) else { return }
                rows[i].keep.toggle()
                change(rows)
            } label: { Image(systemName:row.selectionSymbol)
                    .foregroundStyle(row.keep && row.marked.isEmpty ? Color.secondary : Color.indigo)
                    .font(.title3).frame(width:40,height:44) }
                .accessibilityLabel(t(.delete) + " " + row.text)
                .accessibilityAddTraits(row.keep && row.marked.isEmpty ? [] : .isSelected)
            Button { playRow(row) } label: {
                Text(clock(row.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(Text(clock(row.start)))
            if row.pause {
                Text(t(.pause) + String(format:"%.2f s",row.end-row.start))
                    .strikethrough(!row.keep).foregroundStyle(row.keep ? Color.secondary : .indigo)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .onTapGesture { playRow(row) }
            } else {
                MarkedSentence(row:row)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.vertical,8).contentShape(Rectangle())
                    .gesture(LongPressGesture(minimumDuration:0.38).exclusively(before:TapGesture())
                        .onEnded { action in
                            switch action {
                            case .first: chooseWords(row)
                            case .second: playRow(row)
                            }
                        })
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { playRow(row) }
                    .accessibilityAction(named: Text(t(.pickWords))) { chooseWords(row) }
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
                }.buttonStyle(.plain).accessibilityLabel(editLabel).disabled(!row.marked.isEmpty)
            }
        }.padding(.horizontal,10).background(studio.active == row.id ? CutPalette.focus : .clear)
    }
    var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing:2) {
                    ForEach(studio.phrases.filter(filter.matches)) { row in
                        line(row).id(row.id)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay {
                if !filter.keyword.isEmpty && !studio.phrases.contains(where:filter.matches) {
                    ContentUnavailableView.search(text:filter.keyword)
                }
            }
            .onChange(of:studio.active) { _,id in
                if let id, studio.playing { withAnimation { reader.scrollTo(id,anchor:.center) } }
            }
        }
    }
    func closeSearch() {
        searchFocus = false
        filter = CaptionSearch()
        search = false
    }

    func submitSearch() {
        filter.submit()
        searchFocus = false
    }

    var searchBar: some View {
        HStack(spacing:6) {
            if search {
                HStack {
                    TextField(t(.search),text:$filter.draft)
                        .focused($searchFocus).submitLabel(.search)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .onSubmit { submitSearch() }
                        .onAppear { searchFocus = true }
                    Button { closeSearch() } label: {
                        Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width:36,height:38)
                    }.accessibilityLabel(t(.cancel))
                }.padding(.leading,12).background(Color.white,in:Capsule())
            } else {
                let pauses = PauseSelection(studio.phrases)
                Button {
                    change(pauses.toggled(studio.phrases))
                } label: {
                    HStack(spacing:6) {
                        Image(systemName:pauses.allMarked ? "checkmark" : "waveform")
                        Text(t(.selectPauses) + " (\(pauses.count))")
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(pauses.allMarked ? Color.white : CutPalette.ink)
                    .padding(.horizontal,9).frame(height:30)
                    .background(pauses.allMarked ? Color.indigo : CutPalette.muted,in:Capsule())
                    .frame(minHeight:44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(pauses.count == 0)
                .opacity(pauses.count == 0 ? 0.45 : 1)
                .accessibilityAddTraits(pauses.allMarked ? .isSelected : [])
                Button {
                    change(CutSelection.cleared(studio.phrases))
                } label: {
                    Text(t(.deselectAll))
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.72)
                        .foregroundStyle(CutPalette.ink)
                        .padding(.horizontal,9).frame(height:30)
                        .background(CutPalette.muted,in:Capsule())
                        .frame(minHeight:44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selection.pending == 0)
                .opacity(selection.pending == 0 ? 0.45 : 1)
                Spacer(minLength:0)
            }
            Button {
                if search { submitSearch() } else { search = true }
            } label: {
                Image(systemName:search ? "arrow.right" : "magnifyingglass")
                    .font(.body.weight(.semibold)).frame(width:44,height:44)
                    .foregroundStyle(search ? Color.white : CutPalette.ink)
                    .background(search ? Color.indigo : Color.clear,in:Circle())
            }.accessibilityLabel(t(.search))
        }.padding(.horizontal,12)
    }

    func actionLabel(_ title:String, icon:String, active:Bool) -> some View {
        HStack(spacing:6) {
            Image(systemName:icon)
            Text(title).lineLimit(1).minimumScaleFactor(0.66)
        }.font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? Color.white : Color.secondary)
            .padding(.horizontal,8)
            .frame(maxWidth:.infinity,minHeight:50)
            .background(active ? Color.indigo : CutPalette.muted,in:RoundedRectangle(cornerRadius:15))
            .contentShape(Rectangle())
    }

    var actions: some View {
        let state = selection
        let saveEnabled = state.canSave && studio.composition != nil
        let deleteTitle = t(.delete) + (state.pending > 0 ? " (\(state.pending))" : "")
        return GeometryReader { proxy in
            HStack(spacing:10) {
                Button {
                    closeSearch()
                    change(studio.phrases.compactMap { $0.confirmed() })
                } label: {
                    actionLabel(deleteTitle,icon:"trash",active:state.canDelete)
                }
                .frame(width:max(0,proxy.size.width-10)*CGFloat(state.deleteFraction))
                .disabled(!state.canDelete)
                Menu {
                    Button(t(.gallery),systemImage:"square.grid.2x2") { exportVideo(false) }
                    Button(t(.both),systemImage:"photo.on.rectangle") { exportVideo(true) }
                } label: {
                    actionLabel(t(.save),icon:"square.and.arrow.down",active:saveEnabled)
                }.disabled(!saveEnabled)
            }.buttonStyle(.plain)
                .animation(.easeInOut(duration:0.2),value:state.pending > 0)
        }.frame(height:50).padding(.horizontal,16).padding(.bottom,6)
    }

    var timeline: some View {
        VStack(spacing:4) {
            preview.frame(height:searchFocus ? 105 : 196)
                .background(CutPalette.muted)
                .overlay(alignment:.bottomTrailing) {
                    Button { subtitles.toggle() } label: { Image(systemName:subtitles ? "captions.bubble.fill":"captions.bubble").padding(8).background(.regularMaterial,in:Circle()) }.padding()
                }
            Slider(value:Binding(get:{min(studio.position,studio.duration)},set:{studio.seek($0)}),in:0...max(0.01,studio.duration)).padding(.horizontal)
            controls
            if showSpeed { speedBar }
            searchBar
            transcript
            actions
        }.fullScreenCover(isPresented:$fullscreen) {
            VideoPlayer(player:studio.player).overlay(alignment:.topLeading) { Button(t(.back)) { fullscreen = false }.padding(10).background(.regularMaterial,in:Capsule()).padding() }
        }
    }
    var body: some View {
        NavigationStack {
            VStack {
                if studio.source == nil {
                    Spacer()
                    ContentUnavailableView(t(.title),systemImage:"text.badge.minus",description:Text(t(.instructions)))
                    Spacer()
                }
                if studio.source == nil { inputs }
                if studio.source != nil { timeline }
                else { Text(t(.replace)).font(.caption).foregroundStyle(.secondary).padding() }
            }
            .cutCanvas()
            .navigationTitle(t(.name)).navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu {
                if let url = studio.source {
                    Button(t(.retranscribe)) {
                        run {
                            try await studio.recognize(url,language:identifier)
                            history = []; future = []; closeSearch()
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    if studio.source == nil { settings } else {
                        Button { studio.player.pause(); studio.player.replaceCurrentItem(with:nil); if let url = studio.source { try? FileManager.default.removeItem(at:url) }; showSpeed = false; studio.source = nil; studio.phrases = []; history = []; future = []; closeSearch() } label: { Image(systemName:"xmark") }
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Button(t(.gallery)) { studio.player.pause(); studio.refresh(); gallery = true }
                }
            }
        }
        .environment(\.locale, Locale(identifier:language.identifier(preferred:preferred)))
        .onAppear { if choice == "zh-HK" { choice = "zh-TW" } }
        .onChange(of:phase) { _,value in
            if value == .active { preferred = Locale.preferredLanguages }
        }
        .preferredColorScheme(.light).tint(.indigo)
        .disabled(studio.busy)
        .overlay { if studio.busy { ProgressView(studio.downloading ? t(.download) : t(.processing)).padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)) } }
        .onChange(of:pick) { _,item in
            guard let item else { return }
            run {
                defer { pick = nil }
                guard let file = try await item.loadTransferable(type:MovieFile.self) else { throw Failure.video }
                try await open(file)
            }
        }
        .onChange(of:speedTick) { _,_ in
            if !draggingSpeed { applySpeed() }
        }
        .fullScreenCover(isPresented:$camera) {
            Camera { result in
                camera = false
                if let result { run { try await open(result.get()) } }
            }.ignoresSafeArea()
        }
        .sheet(item:$wordTarget) { row in
            WordPicker(row:row,language:language) { marked in
                guard let i = studio.phrases.firstIndex(where: { $0.id == row.id }),
                      studio.phrases[i].text == row.text, studio.phrases[i].marked != marked else { return }
                var rows = studio.phrases
                rows[i].marked = marked
                change(rows)
            }
        }
        .sheet(item:$editing) { row in captionSheet(row) }
        .sheet(isPresented:$gallery) {
            WorksGallery(studio:studio,language:language,photoRequest:$photoRequest)
                .environment(\.locale, Locale(identifier:language.identifier(preferred:preferred)))
        }
        .alert(t(.notice),isPresented:Binding(get:{ !studio.error.isEmpty },set:{ if !$0 { studio.error = "" } })) {
            Button(t(.ok)) {}
            Button(t(.settings)) { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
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


private struct MarkedSentence: View {
    let row: Phrase
    var body: some View {
        Text(attributed)
    }
    private var attributed: AttributedString {
        var output = AttributedString()
        var buffer = ""
        var struck = false
        func flush() {
            guard !buffer.isEmpty else { return }
            var part = AttributedString(buffer)
            part.foregroundColor = struck ? Color.indigo : CutPalette.ink
            if struck { part.strikethroughStyle = Text.LineStyle(pattern:.solid,color:.indigo) }
            output.append(part)
            buffer = ""
        }
        for (offset,c) in row.text.enumerated() {
            let deleted = !row.keep || row.marked.contains(offset)
            if deleted != struck { flush(); struck = deleted }
            buffer.append(c)
        }
        flush()
        return output
    }
}

private struct WordPicker: View {
    let row: Phrase
    let language: AppLanguage
    let apply: (Set<Int>) -> Void
    let choices: [CaptionWord]
    @State private var marked: Set<Int>
    @Environment(\.dismiss) private var dismiss

    init(row:Phrase,language:AppLanguage,apply:@escaping (Set<Int>)->Void) {
        self.row = row
        self.language = language
        self.apply = apply
        choices = CaptionWord.choices(in:row.text)
        _marked = State(initialValue:row.marked)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:12) {
                MarkedSentence(row:preview).font(.headline).padding(.horizontal)
                    .fixedSize(horizontal:false,vertical:true)
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:90),spacing:8)],spacing:10) {
                        ForEach(choices) { word in
                            let selected = marked.contains(word.id)
                            Button {
                                if selected { marked.subtract(word.range) }
                                else { marked.formUnion(word.range) }
                            } label: {
                                Text(word.text).strikethrough(selected)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(selected ? Color.indigo : CutPalette.ink)
                                    .padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:46)
                                    .background(selected ? Color.indigo.opacity(0.18) : Color.white,in:RoundedRectangle(cornerRadius:12))
                            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }.padding(.horizontal)
                }
            }
            .cutCanvas()
            .navigationTitle(UIString.pickWords.text(language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(UIString.cancel.text(language)) { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(UIString.done.text(language)) { apply(marked); dismiss() }
                        .disabled(marked == row.marked)
                }
            }
        }.presentationDetents([.medium,.large])
    }
    private var preview: Phrase {
        var p = row
        p.marked = marked
        return p
    }
}
