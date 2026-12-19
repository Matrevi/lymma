import AVFoundation
import MapKit
import PhotosUI
import SwiftUI

/// 聊天输入栏：文字框右边依次是表情、语音和加号，有文字时加号换成发送。
/// 语音只做界面演示（按住计时生成语音气泡），不会真的录音，因此不需要麦克风权限。
struct ChatComposerBar: View {
    let dismissSignal: Int
    let send: (ChatMessage.Kind) -> Void

    private enum Panel { case none, emoji, plus }

    @State private var input = ""
    @State private var voiceMode = false
    @State private var panel = Panel.none
    @State private var pickerPresented = false
    @State private var pickerFilter = PHPickerFilter.images
    @State private var picked: [PhotosPickerItem] = []
    @State private var takingPhoto = false
    @State private var choosingPlace = false
    @FocusState private var focused: Bool

    private var hasText: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 6) {
                if voiceMode {
                    HoldToTalk { send(.voice(seconds: $0)) }
                } else {
                    TextField("发消息", text: $input, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focused)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Palette.group, in: .rect(cornerRadius: 20))
                        .accessibilityIdentifier("chatInput")
                }
                iconButton(panel == .emoji ? "keyboard" : "face.smiling", "表情", id: "chatEmoji") {
                    toggle(.emoji)
                }
                iconButton(voiceMode ? "keyboard" : "mic", voiceMode ? "切换到键盘" : "语音", id: "chatVoice") {
                    voiceMode.toggle()
                    panel = .none
                    focused = !voiceMode
                }
                if hasText && !voiceMode {
                    Button {
                        send(.text(input.trimmingCharacters(in: .whitespacesAndNewlines)))
                        input = ""
                    } label: {
                        Image(systemName: "arrow.up").font(.body.weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 40, height: 40)
                            .background(Palette.sun, in: Circle())
                    }
                    .accessibilityLabel("发送")
                    .accessibilityIdentifier("sendChat")
                } else {
                    iconButton("plus.circle", "更多", id: "chatPlus") { toggle(.plus) }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(.bar)

            switch panel {
            case .none: EmptyView()
            case .emoji:
                EmojiPanel(insert: { input += $0 }, delete: { if !input.isEmpty { input.removeLast() } })
                    .frame(height: 270).background(.bar)
            case .plus:
                plusPanel.frame(height: 200).background(.bar)
            }
        }
        .onChange(of: focused) { if focused { panel = .none } }
        .onChange(of: dismissSignal) {
            focused = false
            panel = .none
        }
        .photosPicker(isPresented: $pickerPresented, selection: $picked,
                      maxSelectionCount: pickerFilter == .videos ? 1 : 9, matching: pickerFilter)
        .onChange(of: picked) { _, items in handle(items) }
        .fullScreenCover(isPresented: $takingPhoto) {
            CameraPicker { send(.image($0)) }.ignoresSafeArea()
        }
        .sheet(isPresented: $choosingPlace) {
            ChatLocationPicker { send(.location($0)) }
        }
    }

    // MARK: 面板

    private var plusPanel: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 16) {
            plusItem("photo", "图片") { openPicker(.images) }
            plusItem("video", "视频") { openPicker(.videos) }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                plusItem("camera", "拍摄") { panel = .none; takingPhoto = true }
            }
            plusItem("mappin.and.ellipse", "位置") { panel = .none; choosingPlace = true }
        }
        .padding(.horizontal, 16).padding(.top, 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func plusItem(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Color.primary)
                    .frame(width: 60, height: 60)
                    .background(Palette.group, in: .rect(cornerRadius: 16))
                Text(title).font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("attach." + title)
    }

    private func iconButton(_ symbol: String, _ label: String, id: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.primary)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: 动作

    private func toggle(_ target: Panel) {
        if panel == target {
            panel = .none
            if !voiceMode { focused = true }
        } else {
            focused = false
            panel = target
            if target == .emoji { voiceMode = false }
        }
    }

    private func openPicker(_ filter: PHPickerFilter) {
        pickerFilter = filter
        panel = .none
        Task { @MainActor in pickerPresented = true }
    }

    private func handle(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        picked = []
        Task { @MainActor in
            for item in items {
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    if let movie = try? await item.loadTransferable(type: PickedMovie.self),
                       let thumbnail = await movie.thumbnail() {
                        send(.video(thumbnail: thumbnail, url: movie.url))
                    }
                } else if let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data)?.downscaled(to: 1600) {
                    send(.image(image))
                }
            }
        }
    }
}

// MARK: 表情

private struct EmojiPanel: View {
    let insert: (String) -> Void
    let delete: () -> Void

    private static let all = Array("😀😁😂🤣😊😍😘😎🤔😅😭😡😴🤩🥳😬🙌👍👎👏🙏💪👀✨🔥❤️💯🎉🏃🚴🏋️🧘🏊🧗⚽🏀🎾🏸🏓🥊🏆🥇🍎🍌🥗🍜☕💧🌞🌧️")

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 6) {
                ForEach(Array(Self.all.enumerated()), id: \.offset) { _, emoji in
                    Button { insert(String(emoji)) } label: {
                        Text(String(emoji)).font(.system(size: 30)).frame(height: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 60)
        }
        .overlay(alignment: .bottomTrailing) {
            Button(action: delete) {
                Image(systemName: "delete.left").font(.title3).foregroundStyle(Color.primary)
                    .frame(width: 56, height: 44)
                    .background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
            .padding(12)
            .accessibilityLabel("删除")
        }
        .accessibilityIdentifier("emojiPanel")
    }
}

// MARK: 语音（界面演示）

private struct HoldToTalk: View {
    let finish: (Int) -> Void
    @State private var startedAt: Date?
    @State private var cancelling = false

    var body: some View {
        Text(startedAt == nil ? "按住 说话" : (cancelling ? "松开 取消" : "松开 发送，上滑取消"))
            .font(.body.weight(.medium))
            .foregroundStyle(cancelling ? Color.white : (startedAt == nil ? Color.primary : Palette.ink))
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(startedAt == nil ? Palette.group : (cancelling ? Color.red : Palette.sun),
                        in: .rect(cornerRadius: 20))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if startedAt == nil {
                            startedAt = .now
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        cancelling = value.translation.height < -60
                    }
                    .onEnded { _ in
                        if let startedAt, !cancelling {
                            let seconds = Date.now.timeIntervalSince(startedAt)
                            if seconds >= 1 { finish(min(60, Int(seconds.rounded()))) }
                        }
                        startedAt = nil
                        cancelling = false
                    }
            )
            .accessibilityIdentifier("holdToTalk")
    }
}

// MARK: 视频

struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("chat-\(UUID().uuidString).mov")
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedMovie(url: destination)
        }
    }

    func thumbnail() async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        guard let result = try? await generator.image(at: .zero) else { return nil }
        return UIImage(cgImage: result.image)
    }
}

// MARK: 位置

/// 搜索地点并发送。搜索词会交给系统地图查询，不需要定位权限，也不读取本机位置。
struct ChatLocationPicker: View {
    let pick: (ChatPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [ChatPlace] = []
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    Button { choose(ChatPlace(name: name, address: "")) } label: {
                        Label("使用「\(name)」作为位置", systemImage: "mappin")
                    }
                }
                ForEach(Array(results.enumerated()), id: \.offset) { _, place in
                    Button { choose(place) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).foregroundStyle(Color.primary)
                            Text(place.address).font(.caption).foregroundStyle(Palette.muted)
                        }
                    }
                }
                if results.isEmpty && !searching && name.isEmpty {
                    Text("输入地点名称后按搜索").foregroundStyle(Palette.muted)
                }
            }
            .overlay { if searching { ProgressView() } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索地点")
            .onSubmit(of: .search) { search() }
            .navigationTitle("发送位置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    private func choose(_ place: ChatPlace) {
        pick(place)
        dismiss()
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        Task { @MainActor in
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = text
            let response = try? await MKLocalSearch(request: request).start()
            results = (response?.mapItems ?? []).prefix(12).map { item in
                ChatPlace(name: item.name ?? text, address: item.placemark.title ?? "",
                          coordinate: item.placemark.coordinate)
            }
            searching = false
        }
    }
}
