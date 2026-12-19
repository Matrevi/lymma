import PhotosUI
import SwiftUI

/// 点加号后直接进入新建动态页。
enum ComposeStart: String, Identifiable {
    case new
    var id: String { rawValue }
}

/// 草稿只保留在本次打开期间的内存里，不写入磁盘，也不上传。
@MainActor @Observable
final class CommunityDraftStore {
    static let shared = CommunityDraftStore()
    var draft: PostDraft?
}

struct CommunityComposer: View {
    let author: PostAuthor
    let scope: CommunityFeed
    var start: ComposeStart = .new
    let add: (CommunityPost) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = CommunityDraftStore.shared.draft ?? PostDraft()
    @State private var preview: CommunityPost?
    @State private var pickingPhotos = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var takingPhoto = false
    @State private var savedNotice = false
    @FocusState private var focus: Field?

    private enum Field { case title, body }
    private let maxPhotos = 9
    private let topics = ["今天练了什么", "晨跑打卡", "第一次挑战", "周末户外"]

    var body: some View {
        NavigationStack {
            Group {
                if let preview {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                PostAvatar(author: author, size: 36)
                                Text(author.name).font(.headline)
                            }
                            StoryContent(post: preview)
                        }
                        .padding(18)
                    }
                } else {
                    editor
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if preview == nil { close() } else { preview = nil }
                    } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel(preview == nil ? "返回" : "返回修改")
                }
                if let preview {
                    ToolbarItem(placement: .principal) { Text("发布预览").font(.headline) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { publish(preview) }
                            .fontWeight(.semibold)
                            .accessibilityIdentifier("confirmPost")
                    }
                }
            }
        }
        .photosPicker(isPresented: $pickingPhotos, selection: $pickedItems,
                      maxSelectionCount: max(1, maxPhotos - draft.photos.count), matching: .images)
        .onChange(of: pickedItems) { _, items in loadPhotos(items) }
        .fullScreenCover(isPresented: $takingPhoto) {
            CameraPicker { image in
                if draft.photos.count < maxPhotos { draft.photos.append(image) }
            }
            .ignoresSafeArea()
        }
        .task { focus = .body }
        .alert("已存为草稿", isPresented: $savedNotice) {
            Button("好", role: .cancel) { dismiss() }
        } message: {
            Text("下次点加号会继续这份草稿，退出应用后不保留。")
        }
    }

    // MARK: 编辑页

    private var editor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                photoStrip
                TextField("添加标题", text: $draft.title)
                    .font(.title3.weight(.semibold))
                    .focused($focus, equals: .title)
                    .submitLabel(.next)
                    .onSubmit { focus = .body }
                TextField("添加正文", text: $draft.text, axis: .vertical)
                    .lineLimit(8...30)
                    .focused($focus, equals: .body)
                    .accessibilityIdentifier("postBody")
                    .frame(minHeight: 160, alignment: .top)
                topicRow
                tokenRow
                visibilityRow
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
            .frame(maxWidth: .infinity, minHeight: 520, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { focus = nil }
        }
        .scrollDismissesKeyboard(.immediately)
        .scrollBounceBehavior(.always)
    }

    private var photoStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(Array(draft.photos.enumerated()), id: \.offset) { index, image in
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 96, height: 96)
                        .clipShape(.rect(cornerRadius: 12))
                        .overlay(alignment: .topTrailing) {
                            Text("\(index + 1)").font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(.black.opacity(0.5), in: Circle())
                                .padding(5)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            Button { draft.photos.remove(at: index) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.55))
                                    .font(.title3)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel("删除第 \(index + 1) 张")
                        }
                }
                if draft.photos.count < maxPhotos { addTile }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var addTile: some View {
        Menu {
            Button("从相册选择", systemImage: "photo.on.rectangle") { pickingPhotos = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("相机", systemImage: "camera") { takingPhoto = true }
            }
        } label: {
            Image(systemName: "plus").font(.title2).foregroundStyle(.secondary)
                .frame(width: 96, height: 96)
                .background(Palette.group, in: .rect(cornerRadius: 12))
        }
        .accessibilityLabel("添加照片")
        .accessibilityIdentifier("addPhoto")
    }

    private var topicRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(topics, id: \.self) { topic in
                    Button { insert("#\(topic) ") } label: {
                        Text("#\(topic)").font(.subheadline).foregroundStyle(Palette.muted)
                            .padding(.horizontal, 12).frame(height: 36)
                            .background(Palette.group, in: Capsule())
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var tokenRow: some View {
        HStack(spacing: 10) {
            token("number", "话题", "#")
            token("at", "用户", "@")
        }
    }

    private var visibilityRow: some View {
        Menu {
            Picker("谁可以看", selection: $draft.visibility) {
                ForEach(PostVisibility.allCases, id: \.self) { option in
                    Label(option.rawValue, systemImage: option.symbol).tag(option)
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: draft.visibility.symbol).frame(width: 24)
                Text("谁可以看").foregroundStyle(Color.primary)
                Text(draft.visibility.rawValue).foregroundStyle(Palette.muted)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
            }
            .font(.body)
            .foregroundStyle(Color.primary)
            .padding(.vertical, 12)
            
        }
        .accessibilityIdentifier("visibility")
        .accessibilityValue(draft.visibility.rawValue)
    }

    private func token(_ symbol: String, _ title: String, _ mark: String) -> some View {
        Button { insert(mark) } label: {
            Label(title, systemImage: symbol).font(.subheadline.weight(.medium))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 14).frame(height: 40)
                .background(Palette.group, in: Capsule())
        }
    }

    // MARK: 底栏

    @ViewBuilder private var bottomBar: some View {
        if preview == nil {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Button("存草稿") { saveDraft() }
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.primary)
                        .frame(width: 110, height: 52)
                        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1))
                        .disabled(!draft.canPreview && draft.title.isEmpty)
                        .accessibilityIdentifier("saveDraft")
                    Button("发布动态") { preview = draft.preview(by: author, in: scope) }
                        .accessibilityIdentifier("previewPost")
                        .buttonStyle(PrimaryAction())
                        .disabled(!draft.canPreview)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(.background)
        }
    }

    // MARK: 动作

    private func insert(_ snippet: String) {
        draft.text += snippet
        focus = .body
    }

    private func publish(_ post: CommunityPost) {
        add(post)
        CommunityDraftStore.shared.draft = nil
        dismiss()
    }

    private func saveDraft() {
        CommunityDraftStore.shared.draft = draft
        savedNotice = true
    }

    /// 没有内容时直接退出；有内容时保留为草稿，避免误触返回丢失。
    private func close() {
        let empty = draft.title.isEmpty && draft.text.isEmpty && draft.photos.isEmpty
        if !empty { CommunityDraftStore.shared.draft = draft }
        dismiss()
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task {
            for item in items {
                guard draft.photos.count < maxPhotos,
                      let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data)?.downscaled(to: 1600) else { continue }
                draft.photos.append(image)
            }
            pickedItems = []
        }
    }
}

extension UIImage {
    func downscaled(to maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image.downscaled(to: 1600))
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
