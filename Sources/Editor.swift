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
                if !editing { applySpeed() }
            })
            .accessibilityLabel(t(.speed)).accessibilityValue(speedLabel)
            Text("2.0×")
        }
        .font(.caption.monospacedDigit())
        .padding(.horizontal,14).padding(.vertical,6)
        .background(Color(white:0.12),in:RoundedRectangle(cornerRadius:14))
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
                    .background(.thinMaterial,in:RoundedRectangle(cornerRadius:14))
                HStack {
                    Button(t(.restore)) { draft = row.original ?? row.text }
                    Spacer()
                    Text(t(.onlyCaption)).font(.caption).foregroundStyle(.secondary)
                }
            }.padding()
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
                Text(row.visibleText).font(.caption.bold()).shadow(radius:2).padding(4).background(.black.opacity(0.42)).padding(.bottom,16).allowsHitTesting(false)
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
            Text(clock(row.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if row.pause {
                Text(t(.pause) + String(format:"%.2f s",row.end-row.start))
                    .strikethrough(!row.keep).foregroundStyle(row.keep ? Color.gray : .indigo)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .onTapGesture { playRow(row) }
            } else {
                CharacterLine(row:row,play:{ playRow(row) }) { index in
                    guard let i = studio.phrases.firstIndex(where:{$0.id == row.id}),
                          studio.phrases[i].keep, studio.phrases[i].text == row.text else { return }
                    var rows = studio.phrases
                    if !rows[i].marked.insert(index).inserted { rows[i].marked.remove(index) }
                    change(rows)
                }.frame(maxWidth:.infinity,alignment:.leading)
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
        }.padding(.horizontal,10).background(studio.active == row.id ? Color.white.opacity(0.10) : .clear)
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
                }.padding(.leading,12).background(.thinMaterial,in:Capsule())
            } else {
                Text(t(.hold)).font(.caption).foregroundStyle(.white)
                Spacer()
            }
            Button {
                if search { submitSearch() } else { search = true }
            } label: {
                Image(systemName:search ? "arrow.right" : "magnifyingglass")
                    .font(.body.weight(.semibold)).frame(width:44,height:44)
                    .foregroundStyle(.white)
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
            .background(active ? Color.indigo : Color(white:0.17),in:RoundedRectangle(cornerRadius:15))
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
                .overlay(alignment:.bottomTrailing) {
                    Button { subtitles.toggle() } label: { Image(systemName:subtitles ? "captions.bubble.fill":"captions.bubble") }.padding()
                }
            Slider(value:Binding(get:{min(studio.position,studio.duration)},set:{studio.seek($0)}),in:0...max(0.01,studio.duration)).padding(.horizontal)
            controls
            if showSpeed { speedBar }
            searchBar
            transcript
            actions
        }.fullScreenCover(isPresented:$fullscreen) {
            VideoPlayer(player:studio.player).overlay(alignment:.topLeading) { Button(t(.back)) { fullscreen = false }.padding() }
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
        .preferredColorScheme(.dark).tint(.indigo)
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

private struct CharacterLine: UIViewRepresentable {
    let row: Phrase
    let play: () -> Void
    let mark: (Int) -> Void

    final class Handler: NSObject {
        var line: CharacterLine
        init(_ line: CharacterLine) { self.line = line }
        @objc func tap(_ gesture: UITapGestureRecognizer) { line.play() }
        @objc func hold(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let view = gesture.view as? UITextView,
                  line.row.keep else { return }
            var point = gesture.location(in:view)
            point.x -= view.textContainerInset.left
            point.y -= view.textContainerInset.top
            let layout = view.layoutManager
            let container = view.textContainer
            layout.ensureLayout(for:container)
            let glyph = layout.glyphIndex(for:point,in:container)
            guard glyph < layout.numberOfGlyphs,
                  layout.boundingRect(forGlyphRange:NSRange(location:glyph,length:1),in:container)
                    .insetBy(dx:-1,dy:-3).contains(point) else { return }
            let offset = layout.characterIndex(for:point,in:container,fractionOfDistanceBetweenInsertionPoints:nil)
            let text = line.row.text
            guard offset < text.utf16.count else { return }
            let range = (text as NSString).rangeOfComposedCharacterSequence(at:offset)
            guard let index = Range(range,in:text)?.lowerBound, !text[index].isWhitespace else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            line.mark(text.distance(from:text.startIndex,to:index))
        }
    }

    func makeCoordinator() -> Handler { Handler(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager:false)
        view.isEditable = false
        view.isSelectable = false
        view.isScrollEnabled = false
        view.textContainerInset = UIEdgeInsets(top:7,left:0,bottom:7,right:0)
        view.textContainer.lineFragmentPadding = 0
        view.backgroundColor = .clear
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let press = UILongPressGestureRecognizer(target:context.coordinator,action:#selector(Handler.hold(_:)))
        press.minimumPressDuration = 0.38
        let tap = UITapGestureRecognizer(target:context.coordinator,action:#selector(Handler.tap(_:)))
        tap.require(toFail:press)
        view.addGestureRecognizer(press)
        view.addGestureRecognizer(tap)
        return view
    }
    func updateUIView(_ view:UITextView,context:Context) {
        let previous = context.coordinator.line.row
        context.coordinator.line = self
        let font = UIFont.preferredFont(forTextStyle:.body)
        if view.text == row.text && previous.marked == row.marked && previous.keep == row.keep && view.font == font { return }
        let display = NSMutableAttributedString(string:row.text,attributes:[.font:font,.foregroundColor:UIColor.white])
        var offset = 0
        for (i,c) in row.text.enumerated() {
            let length = String(c).utf16.count
            if !row.keep || row.marked.contains(i) {
                display.addAttributes([.strikethroughStyle:NSUnderlineStyle.single.rawValue,
                    .foregroundColor:UIColor.systemIndigo],range:NSRange(location:offset,length:length))
            }
            offset += length
        }
        view.attributedText = display
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:UITextView,context:Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return uiView.sizeThatFits(CGSize(width:width,height:CGFloat.greatestFiniteMagnitude))
    }
}
