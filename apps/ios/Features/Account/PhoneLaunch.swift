import AVFoundation
import Combine
import SwiftUI

/// 由 App 持有，窗口重建或恢复前台都不会重新领取播放机会。
@MainActor @Observable
final class PhoneLaunch {
    enum Stage: Equatable {
        case waiting, playing(ColorScheme), finished
    }

    private(set) var stage = Stage.waiting

    static func movie(_ scheme: ColorScheme) -> URL? {
        Bundle.main.url(forResource: scheme == .dark ? "lymma-logo-launch-dark" : "lymma-logo-launch-light",
                        withExtension: "mp4")
    }

    func update(_ phase: ScenePhase, scheme: ColorScheme, reduceMotion: Bool) {
        if reduceMotion { finish(); return }
        switch (stage, phase) {
        case (.waiting, .active):
            stage = Self.movie(scheme) == nil ? .finished : .playing(scheme)
        case (.playing, .background):
            finish()
        default:
            break
        }
    }

    func finish() { stage = .finished }
}

struct PhoneEntry<Content: View>: View {
    let launch: PhoneLaunch
    let appearance: PhoneAppearance
    @ViewBuilder let content: (Bool) -> Content
    @State private var preparingContent = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let ready = launch.stage == .finished
        ZStack {
            if preparingContent || ready {
                content(ready)
                    .opacity(ready ? 1 : 0)
                    .allowsHitTesting(ready)
                    .accessibilityHidden(!ready)
            }
            switch launch.stage {
            case .waiting:
                backdrop(appearance.scheme ?? systemScheme).ignoresSafeArea()
            case .playing(let scheme):
                if let url = PhoneLaunch.movie(scheme) {
                    LaunchClip(url: url, background: backdrop(scheme), started: { preparingContent = true },
                               finish: launch.finish)
                        .transition(.opacity)
                } else {
                    backdrop(scheme).onAppear { launch.finish() }
                }
            case .finished:
                EmptyView()
            }
        }
        .onChange(of: phase, initial: true) { update() }
        .onChange(of: reduceMotion) { update() }
    }

    private func update() {
        launch.update(phase, scheme: appearance.scheme ?? systemScheme, reduceMotion: reduceMotion)
    }

    private func backdrop(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : Color(red: 1, green: 249 / 255, blue: 240 / 255)
    }
}

private struct LaunchClip: View {
    let url: URL
    let background: Color
    let started: () -> Void
    let finish: () -> Void
    @State private var player = AVPlayer()

    var body: some View {
        ZStack {
            background
            PlayerSurface(player: player)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 460)
                .mask {
                    GeometryReader { proxy in
                        let side = min(proxy.size.width, proxy.size.height)
                        RadialGradient(colors: [.black, .clear], center: .center,
                                       startRadius: side * 0.41, endRadius: side * 0.5)
                    }
                }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("跳过启动动画")
        .accessibilityIdentifier("brandLaunch")
        .accessibilityAction { finish() }
        .onReceive(player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)) { status in
            if status == .playing { started() }
        }
        .onReceive(player.publisher(for: \.currentItem)
            .compactMap { $0 }
            .map { $0.publisher(for: \.status) }
            .switchToLatest()
            .receive(on: DispatchQueue.main)) { status in
                if status == .failed { finish() }
            }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let item = note.object as? AVPlayerItem, item === player.currentItem else { return }
            withAnimation(.easeOut(duration: 0.18)) { finish() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)) { note in
            if let item = note.object as? AVPlayerItem, item === player.currentItem { finish() }
        }
        .task {
            player.isMuted = true
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            player.play()
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            finish()
        }
        .onDisappear {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
    }
}

private struct PlayerSurface: UIViewRepresentable {
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface { Surface() }

    let player: AVPlayer

    func updateUIView(_ view: Surface, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}
