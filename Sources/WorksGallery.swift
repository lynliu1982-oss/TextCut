import SwiftUI
import AVFoundation
import Photos

struct WorksGallery: View {
    @ObservedObject var studio: Studio
    let language: AppLanguage
    @Binding var photoRequest: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var editing: WorkFile?
    @State private var draft = ""
    @State private var message = ""
    @State private var showSettings = false
    @State private var copying = false
    func t(_ key:UIString) -> String { key.text(language) }

    @MainActor func copyToPhotos(_ url:URL) async {
        guard !copying else { return }
        copying = true
        defer { copying = false }
        showSettings = false
        let access = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        guard access == .authorized || access == .limited else {
            showSettings = true
            message = t(.photosDenied)
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with:.video,fileURL:url,options:nil)
            }
            message = t(.savedPhotos)
        } catch { message = error.localizedDescription }
    }

    private func edit(_ work:WorkFile) {
        draft = work.url.deletingPathExtension().lastPathComponent
        editing = work
    }

    private func card(_ work:WorkFile) -> some View {
        VStack(alignment:.leading,spacing:5) {
            NavigationLink {
                Playback(url:work.url).navigationTitle(work.url.lastPathComponent)
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                CoverFrame(url:work.url)
            }.buttonStyle(.plain).accessibilityLabel(work.url.lastPathComponent)
            HStack(spacing:2) {
                Button { edit(work) } label: {
                    Text(work.url.lastPathComponent).font(.subheadline.weight(.medium))
                        .lineLimit(2).truncationMode(.middle).multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,minHeight:38,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint(t(.rename))
                Menu {
                    Button(t(.rename),systemImage:"pencil") { edit(work) }
                    Button(t(.photos),systemImage:"photo.on.rectangle") { Task { await copyToPhotos(work.url) } }
                    ShareLink(item:work.url)
                } label: { Image(systemName:"ellipsis.circle").font(.title3).frame(width:34,height:40) }
            }
            Text(work.modified.formatted(date:.numeric,time:.shortened))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:145),spacing:14)],alignment:.leading,spacing:22) {
                    ForEach(studio.works) { work in card(work) }
                }.padding(16)
            }
            .overlay {
                if studio.works.isEmpty { ContentUnavailableView(t(.noExports),systemImage:"film") }
                if copying { ProgressView(t(.photos)).padding().background(.regularMaterial,in:RoundedRectangle(cornerRadius:14)) }
            }
            .cutCanvas()
            .navigationTitle(t(.gallery))
            .toolbar { Button(t(.done)) { dismiss() } }
        }
        .disabled(copying)
        .interactiveDismissDisabled(copying)
        .task {
            if let url = photoRequest {
                photoRequest = nil
                await copyToPhotos(url)
            }
        }
        .sheet(item:$editing) { work in
            RenameWork(work:work,language:language,draft:$draft) { studio.refresh() }
                .presentationDetents([.medium])
        }
        .alert(t(.notice),isPresented:Binding(get:{ !message.isEmpty },set:{ if !$0 { message = "" } })) {
            Button(t(.ok)) {}
            if showSettings {
                Button(t(.settings)) { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
            }
        } message: { Text(message) }
    }
}

private struct RenameWork: View {
    let work: WorkFile
    let language: AppLanguage
    @Binding var draft: String
    let refresh: () -> Void
    @State private var errorText = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    func t(_ key:UIString) -> String { key.text(language) }
    func save() {
        do {
            try work.rename(draft)
            refresh()
            dismiss()
        } catch WorkFile.Issue.taken { errorText = t(.taken) }
        catch WorkFile.Issue.invalid { errorText = t(.invalidName) }
        catch { errorText = error.localizedDescription }
    }
    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    TextField(t(.rename),text:$draft).focused($focused).onSubmit { save() }.autocorrectionDisabled()
                    Text(".mp4").foregroundStyle(.secondary)
                }
                if !errorText.isEmpty { Text(errorText).foregroundStyle(.red) }
            }
            .scrollContentBackground(.hidden)
            .cutCanvas()
            .navigationTitle(t(.rename)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(t(.cancel)) { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button(t(.save)) { save() } }
            }
        }.onAppear { focused = true }
    }
}

private struct CoverFrame: View {
    let url: URL
    @State private var image: UIImage?
    @State private var duration = ""
    var body: some View {
        CutPalette.muted.aspectRatio(1.25,contentMode:.fit)
            .overlay {
                if let image { Image(uiImage:image).resizable().scaledToFill() }
                else { Image(systemName:"film").foregroundStyle(.secondary) }
            }
            .clipped()
            .overlay(alignment:.bottom) {
                HStack {
                    Image(systemName:"play.fill")
                    Spacer()
                    Text(duration).monospacedDigit()
                }.font(.caption.bold()).foregroundStyle(.white).padding(10)
                    .background(LinearGradient(colors:[.clear,.black.opacity(0.72)],startPoint:.top,endPoint:.bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius:14,style:.continuous))
            .task(id:url) {
                let asset = AVURLAsset(url:url)
                let generator = AVAssetImageGenerator(asset:asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width:760,height:760)
                let seconds = (try? await asset.load(.duration).seconds) ?? 0
                let length = seconds.isFinite && seconds > 0 ? seconds : 0
                duration = String(format:"%d:%02d",Int(length)/60,Int(length)%60)
                for offset in [min(0.6,length*0.15),0] {
                    guard !Task.isCancelled else { return }
                    if let result = try? await generator.image(at:CMTime(seconds:offset,preferredTimescale:600)) {
                        image = UIImage(cgImage:result.image)
                        return
                    }
                }
            }
    }
}
