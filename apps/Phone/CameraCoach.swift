import AVFoundation
import RepCore
import SwiftUI
import Vision

/// Session configuration, Vision work and the counter are serialized off the main thread.
private final class CameraPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "repmate.capture", qos: .userInitiated)
    private let request = VNDetectHumanBodyPoseRequest()
    private var counter = SquatCounter()
    private var front = false
    private var leftSide: Bool?
    private var lastFrame = -Double.infinity
    private var callback: ((Int, String) -> Void)?

    func start(front: Bool, report: @escaping (Int, String) -> Void) {
        queue.async { [self] in
            self.front = front
            callback = report
            let output = AVCaptureVideoDataOutput()
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video,
                                                        position: front ? .front : .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                publish("相机不可用，请改用手记")
                return
            }
            session.beginConfiguration()
            if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
            session.addInput(input)
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                publish("无法读取画面，请改用手记")
                return
            }
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            session.addOutput(output)
            session.commitConfiguration()
            session.startRunning()
            if !session.isRunning { publish("相机启动失败，请改用手记") }
        }
    }

    func stop() {
        queue.async { [self] in
            callback = nil
            session.stopRunning()
        }
    }

    private func publish(_ hint: String) {
        guard let callback else { return }
        let count = counter.count
        DispatchQueue.main.async { callback(count, hint) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
        guard time - lastFrame >= 0.08, let image = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastFrame = time
        let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: front ? .leftMirrored : .right)
        do {
            try handler.perform([request])
            let people = request.results ?? []
            guard people.count == 1, let person = people.first else {
                interrupt(people.isEmpty ? "请侧身站进画面" : "画面中有多人，已暂停计数")
                return
            }
            let points = try person.recognizedPoints(.all)
            // The Vision input is rotated into portrait. Its width is the raw buffer height.
            let width = Double(CVPixelBufferGetHeight(image))
            let height = Double(CVPixelBufferGetWidth(image))
            func joint(_ name: VNHumanBodyPoseObservation.JointName) -> RepCore.Joint {
                guard let point = points[name] else { return RepCore.Joint(x: 0, y: 0, confidence: 0) }
                return RepCore.Joint(x: point.location.x * width, y: point.location.y * height,
                             confidence: Double(point.confidence))
            }
            let left = Leg(hip: joint(.leftHip), knee: joint(.leftKnee), ankle: joint(.leftAnkle))
            let right = Leg(hip: joint(.rightHip), knee: joint(.rightKnee), ankle: joint(.rightAnkle))
            if leftSide == nil {
                func score(_ leg: Leg) -> Double {
                    min(leg.hip.confidence, leg.knee.confidence, leg.ankle.confidence)
                }
                leftSide = score(left) >= score(right)
            }
            guard let angle = (leftSide == true ? left : right).kneeAngle else {
                interrupt("看不清髋、膝或脚踝，请调整机位")
                return
            }
            counter.observe(angle: angle, at: time)
            switch counter.phase {
            case .waiting: publish("请先侧身站稳")
            case .standing: publish("已就绪，按自己的节奏下蹲")
            case .bent: publish("已检测到下蹲，回到站姿后计次")
            }
        } catch {
            interrupt("画面识别中断，请重新站好")
        }
    }

    private func interrupt(_ hint: String) {
        counter.interrupt()
        leftSide = nil
        publish(hint)
    }
}

private final class PreviewSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewSurface {
        let surface = PreviewSurface()
        if let layer = surface.layer as? AVCaptureVideoPreviewLayer {
            layer.videoGravity = .resizeAspect
            layer.session = session
        }
        return surface
    }
    func updateUIView(_ uiView: PreviewSurface, context: Context) {}
}

struct CameraCoach: View {
    let front: Bool
    let accept: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = CameraPipeline()
    @State private var count = 0
    @State private var hint = "准备相机…"

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: camera.session)
            VStack {
                Text("\(count)").font(.system(size: 78, weight: .bold, design: .rounded))
                    .monospacedDigit().shadow(radius: 8)
                Text(hint).multilineTextAlignment(.center).padding(12).background(.black.opacity(0.75), in: Capsule())
                Spacer()
                HStack {
                    Button("取消") { dismiss() }
                    Spacer()
                    Button("结束并核对") { accept(count); dismiss() }.tint(.teal)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding()
        }
        .foregroundStyle(.white)
        .task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                hint = "相机未获授权，可结束后手记"
                return
            }
            guard !Task.isCancelled else { return }
            camera.start(front: front) { value, message in
                count = value
                hint = message
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { accept(count); dismiss() }
        }
        .onDisappear { camera.stop() }
    }
}
