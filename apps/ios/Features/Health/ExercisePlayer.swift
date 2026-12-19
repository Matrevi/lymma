import AVFoundation
import SwiftUI

/// 仅使用随包分发的教学素材，不读取或展示用户训练录像。
struct ExerciseMedia {
    let exercise: Exercise

    private var stem: String { "lymma-demo-" + exercise.rawValue }
    var video: URL? { Bundle.main.url(forResource: stem, withExtension: "mp4") }
    var poster: UIImage? { UIImage(named: stem + ".jpg") }
    var guide: UIImage? { UIImage(named: stem + "-guide.jpg") }
}

struct ExercisePlayer: View {
    let exercise: Exercise
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var playing = false
    @State private var expanded = false
    @State private var elapsed = 0.0
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size

    // 所有片段均为 4 秒的单次动作。资源测试会核对时长和无声轨约定。
    private let duration = 4.0
    private var media: ExerciseMedia { ExerciseMedia(exercise: exercise) }

    var body: some View {
        surface(full: false)
            .fullScreenCover(isPresented: $expanded) {
                NavigationStack {
                    surface(full: true).padding(.horizontal, 12)
                        .navigationTitle(exercise.title + " · 标准示范")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { expanded = false }
                            }
                        }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
                guard let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
                playing = false
                elapsed = duration
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)) { note in
                guard let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
                fail()
            }
            .onChange(of: phase) { if phase != .active { pause() } }
            .onDisappear { if !expanded { pause() } }
    }

    private func prepare() -> AVPlayer? {
        if let player { return player }
        guard let url = media.video else { return nil }
        let video = AVPlayer(url: url)
        video.isMuted = true
        video.preventsDisplaySleepDuringVideoPlayback = false
        player = video
        return video
    }

    private func fail() {
        player?.pause()
        playing = false
        failed = true
        player = nil
    }

    private func position() -> Double {
        guard playing, let seconds = player?.currentTime().seconds, seconds.isFinite else { return elapsed }
        return min(duration, max(0, seconds))
    }

    private func pause() {
        guard playing else { return }
        player?.pause()
        elapsed = position()
        playing = false
    }

    private func seek(_ seconds: Double) {
        guard let video = prepare() else { return }
        video.pause()
        playing = false
        elapsed = seconds
        // 片尾取最后一帧，避免拖到底时显示空画面。
        let time = CMTime(seconds: min(seconds, duration - 1 / 30.0), preferredTimescale: 600)
        video.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func play(restart: Bool = false) {
        guard let video = prepare() else { return }
        if restart || elapsed >= duration { seek(0) }
        playing = true
        video.play()
    }

    private func surface(full: Bool) -> some View {
        VStack(spacing: 0) {
            ZStack {
                if let poster = media.poster {
                    Image(uiImage: poster).resizable().scaledToFit()
                }
                if let player, let item = player.currentItem, full == expanded {
                    DemoVideoLayer(player: player)
                        .onReceive(item.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
                            if status == .failed { fail() }
                        }
                }
            }
            .aspectRatio(1.7, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: full ? .infinity : nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(exercise.title + "三维动作示范，绿色曲线标出运动轨迹")
            if failed || media.video == nil {
                Text("暂时无法播放，请参考动作要点。")
                    .font(.footnote).foregroundStyle(Palette.muted).padding(10)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing || full != expanded)) { _ in
                    controls(position(), full: full)
                }
            }
        }
        .background(Palette.homeCanvas)
        .clipShape(.rect(cornerRadius: 16))
    }

    private func controls(_ seconds: Double, full: Bool) -> some View {
        VStack(spacing: 0) {
            if size.isAccessibilitySize { scrub(seconds).padding(.horizontal, 14) }
            HStack(spacing: 0) {
                Button { playing ? pause() : play() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 44, height: 44)
                }
                .accessibilityLabel(playing ? "暂停动作示范" : "播放动作示范")
                .accessibilityIdentifier("demoPlay")
                Button { play(restart: true) } label: {
                    Image(systemName: "gobackward").frame(width: 44, height: 44)
                }.accessibilityLabel("重新播放")
                if !size.isAccessibilitySize { scrub(seconds) }
                Spacer(minLength: 6)
                Text("0:0\(Int(seconds)) / 0:04")
                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge).fixedSize()
                if !full {
                    Button { expanded = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("全屏查看示范").accessibilityIdentifier("demoExpand")
                }
            }
            .font(.subheadline).buttonStyle(.plain).padding(.trailing, full ? 12 : 0)
        }
    }

    private func scrub(_ seconds: Double) -> some View {
        Slider(value: Binding(get: { seconds }, set: seek), in: 0...duration)
            .tint(Palette.honey)
            .accessibilityLabel("示范进度")
            .accessibilityValue((seconds / duration).formatted(.percent.precision(.fractionLength(0))))
            .reservesHorizontalDrag()
    }
}

private struct DemoVideoLayer: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}
