// 포즈캠 — 참고 포즈 사진을 카메라 화면에 반투명하게 겹쳐 보여주는 앱
// Xcode 새 프로젝트(iOS App, SwiftUI)의 ContentView.swift 내용을 전부 이걸로 바꾸면 됩니다.
// Info 탭에 꼭 추가: Privacy - Camera Usage Description, Privacy - Photo Library Additions Usage Description

import SwiftUI
import AVFoundation
import PhotosUI

// MARK: - 메인 화면

struct ContentView: View {
    @StateObject private var camera = CameraModel()
    @AppStorage("opacity") private var opacity = 0.4
    @AppStorage("mirror") private var mirror = false
    @AppStorage("fill") private var fill = true
    @AppStorage("timer") private var timer = 0

    @State private var pickerItem: PhotosPickerItem?
    @State private var overlay: UIImage?
    @State private var countdown = 0
    @State private var shot: UIImage?
    @State private var busy = false
    @State private var flash = false

    private let timers = [0, 3, 10]

    var body: some View {
        ZStack {
            // 카메라 + 겹친 사진 (화면 전체)
            GeometryReader { geo in
                ZStack {
                    Color.black
                    CameraPreview(session: camera.session)
                    if let overlay {
                        Image(uiImage: overlay)
                            .resizable()
                            .aspectRatio(contentMode: fill ? .fill : .fit)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .scaleEffect(x: mirror ? -1 : 1, y: 1)
                            .opacity(opacity)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .ignoresSafeArea()

            if overlay == nil {
                Text("참고할 포즈 사진을\n위에서 골라주세요")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 4)
                    .allowsHitTesting(false)
            }

            if countdown > 0 {
                Text("\(countdown)")
                    .font(.system(size: 160, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 20)
                    .allowsHitTesting(false)
            }

            controls

            if flash {
                Color.white.opacity(0.8).ignoresSafeArea().allowsHitTesting(false)
            }

            if camera.permissionDenied {
                deniedView
            }
        }
        .statusBarHidden()
        .onAppear { camera.start() }
        .task(id: pickerItem) {
            guard let item = pickerItem,
                  let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { return }
            overlay = image
        }
        .fullScreenCover(isPresented: Binding(
            get: { shot != nil },
            set: { if !$0 { shot = nil } }
        )) {
            if let shot {
                ResultView(image: shot) { self.shot = nil }
            }
        }
    }

    // MARK: 버튼들

    private var controls: some View {
        VStack {
            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("사진 고르기", systemImage: "photo")
                        .pill(background: .white, foreground: .black)
                }
                Spacer()
                Button { mirror.toggle() } label: {
                    Text("좌우반전").pill(on: mirror)
                }
                Button { fill.toggle() } label: {
                    Text(fill ? "채움" : "맞춤").pill()
                }
            }

            Spacer()

            VStack(spacing: 18) {
                HStack(spacing: 12) {
                    Text("투명도")
                    Slider(value: $opacity, in: 0...0.9)
                        .tint(.yellow)
                    Text("\(Int(opacity * 100))%")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)

                HStack {
                    Button {
                        let i = timers.firstIndex(of: timer) ?? 0
                        timer = timers[(i + 1) % timers.count]
                    } label: {
                        Text(timer == 0 ? "타이머\n끔" : "타이머\n\(timer)초")
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .roundButton(on: timer > 0)
                    }

                    Spacer()

                    Button(action: takePhoto) {
                        ZStack {
                            Circle().stroke(.white, lineWidth: 4).frame(width: 78, height: 78)
                            Circle().fill(.white).frame(width: 64, height: 64)
                        }
                    }
                    .disabled(busy)

                    Spacer()

                    Button { camera.flip() } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.title3)
                            .roundButton()
                    }
                }
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var deniedView: some View {
        VStack(spacing: 16) {
            Text("카메라 권한이 필요해요").font(.headline)
            Text("설정에서 포즈캠의 카메라 접근을 허용해 주세요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("설정 열기") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .pill(background: .white, foreground: .black)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }

    // MARK: 촬영

    private func takePhoto() {
        guard !busy else { return }
        busy = true
        Task {
            if timer > 0 {
                for i in stride(from: timer, to: 0, by: -1) {
                    countdown = i
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                countdown = 0
            }
            flash = true
            try? await Task.sleep(nanoseconds: 80_000_000)
            withAnimation(.easeOut(duration: 0.25)) { flash = false }

            if let image = await camera.capture() {
                shot = image
            }
            busy = false
        }
    }
}

// MARK: - 찍은 사진 확인 화면

struct ResultView: View {
    let image: UIImage
    let close: () -> Void
    @State private var saved = false

    var body: some View {
        VStack(spacing: 16) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 12) {
                Button(saved ? "계속 찍기" : "다시 찍기", action: close)
                    .pill(big: true)
                Button(saved ? "저장했어요 ✓" : "저장하기") {
                    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                    saved = true
                }
                .pill(on: true, big: true)
                .disabled(saved)
            }
        }
        .padding(16)
        .background(Color.black.ignoresSafeArea())
    }
}

// MARK: - 버튼 모양

private extension View {
    func pill(on: Bool = false, background: Color? = nil, foreground: Color? = nil, big: Bool = false) -> some View {
        self
            .font(big ? .body.weight(.semibold) : .subheadline.weight(.semibold))
            .padding(.horizontal, big ? 26 : 14)
            .frame(height: big ? 50 : 40)
            .foregroundStyle(foreground ?? (on ? Color.black : Color.white))
            .background(background ?? (on ? Color.yellow : Color.white.opacity(0.18)), in: Capsule())
    }

    func roundButton(on: Bool = false) -> some View {
        self
            .frame(width: 56, height: 56)
            .foregroundStyle(on ? Color.black : Color.white)
            .background(on ? Color.yellow : Color.white.opacity(0.18), in: Circle())
    }
}

// MARK: - 카메라 미리보기

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

// MARK: - 카메라 제어

@MainActor
final class CameraModel: ObservableObject {
    @Published var permissionDenied = false
    private var position: AVCaptureDevice.Position
    private let engine = CameraEngine()

    var session: AVCaptureSession { engine.session }

    init() {
        position = UserDefaults.standard.bool(forKey: "front") ? .front : .back
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            engine.configure(position: position)
        case .notDetermined:
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) {
                    engine.configure(position: position)
                } else {
                    permissionDenied = true
                }
            }
        default:
            permissionDenied = true
        }
    }

    func flip() {
        position = position == .back ? .front : .back
        UserDefaults.standard.set(position == .front, forKey: "front")
        engine.configure(position: position)
    }

    func capture() async -> UIImage? {
        let pos = position
        let data: Data? = await withCheckedContinuation { cont in
            engine.capture(position: pos) { data in cont.resume(returning: data) }
        }
        return data.flatMap { UIImage(data: $0) }
    }
}

/// 카메라 작업은 전부 별도 큐에서 처리
final class CameraEngine: @unchecked Sendable {
    nonisolated(unsafe) let session = AVCaptureSession()
    nonisolated(unsafe) private let output = AVCapturePhotoOutput()
    nonisolated(unsafe) private let queue = DispatchQueue(label: "posecam.camera")
    nonisolated(unsafe) private var input: AVCaptureDeviceInput?
    nonisolated(unsafe) private var pending: [PhotoDelegate] = []

    nonisolated init() {}

    nonisolated func configure(position: AVCaptureDevice.Position) {
        queue.async { [self] in
            session.beginConfiguration()
            session.sessionPreset = .photo
            if let old = input {
                session.removeInput(old)
                input = nil
            }
            if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
               let newInput = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(newInput) {
                session.addInput(newInput)
                input = newInput
            }
            if session.outputs.isEmpty, session.canAddOutput(output) {
                session.addOutput(output)
            }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
        }
    }

    nonisolated func capture(position: AVCaptureDevice.Position, done: @escaping @Sendable (Data?) -> Void) {
        queue.async { [self] in
            guard session.isRunning, let conn = output.connection(with: .video) else {
                done(nil)
                return
            }
            if #available(iOS 17.0, *) {
                if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
            } else if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
            // 전면 카메라는 미리보기처럼 거울 모드로 저장
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = position == .front
            }
            let delegate = PhotoDelegate { [self] finished, data in
                done(data)
                queue.async { [self] in pending.removeAll { $0 === finished } }
            }
            pending.append(delegate)
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: delegate)
        }
    }
}

final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    nonisolated(unsafe) private let onDone: (PhotoDelegate, Data?) -> Void

    nonisolated init(onDone: @escaping (PhotoDelegate, Data?) -> Void) {
        self.onDone = onDone
        super.init()
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput,
                                 didFinishProcessingPhoto photo: AVCapturePhoto,
                                 error: Error?) {
        onDone(self, error == nil ? photo.fileDataRepresentation() : nil)
    }
}

#Preview {
    ContentView()
}
