import AVFoundation
import CoreMotion
import SwiftUI
import Vision

/// Kamera mit Sucherhilfen: Rahmen, Live-Prüfung des Teils, Wasserwaage, Pfeil für „oben“.
final class CameraModel: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate,
                         AVCaptureVideoDataOutputSampleBufferDelegate {
    enum PieceStatus { case searching, tooSmall, tooLarge, ok }

    @Published var status: PieceStatus = .searching
    /// Schwerkraft in x und y (0, 0 = iPhone liegt waagerecht, Kamera nach unten)
    @Published var gravity: CGSize = .zero
    @Published var available = true
    @Published var authorized = true
    /// Abstand, bei dem das Teil den Rahmen füllt (nach Zoom), in cm
    @Published var distanceCM: Int?

    let session = AVCaptureSession()
    var detectPiece = true
    var onPhoto: ((Data) -> Void)?

    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "puzzleknecht.camera.session")
    private let videoQueue = DispatchQueue(label: "puzzleknecht.camera.video")
    private let motion = CMMotionManager()
    private var lastCheck = Date.distantPast
    private var device: AVCaptureDevice?

    /// Neigung gegenüber waagerecht, in Grad
    var tiltDegrees: Double {
        let s = min(1, (gravity.width * gravity.width + gravity.height * gravity.height).squareRoot())
        return asin(s) * 180 / .pi
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                    self.authorized = ok
                    if ok { self.configure() }
                }
            }
        default:
            authorized = false
        }
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 20
            motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
                guard let g = m?.gravity else { return }
                self?.gravity = CGSize(width: g.x, height: g.y)
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        sessionQueue.async { self.session.stopRunning() }
    }

    func capture() {
        photoOutput.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
    }

    private func configure() {
        sessionQueue.async {
            if !self.session.inputs.isEmpty {
                self.session.startRunning()
                return
            }
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                DispatchQueue.main.async { self.available = false }
                return
            }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            if self.session.canAddInput(input) { self.session.addInput(input) }
            if self.session.canAddOutput(self.photoOutput) { self.session.addOutput(self.photoOutput) }
            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.setSampleBufferDelegate(self, queue: self.videoQueue)
            if self.session.canAddOutput(self.videoOutput) { self.session.addOutput(self.videoOutput) }
            // Hochformat: oben im Foto = oben am iPhone
            for connection in [self.photoOutput.connection(with: .video), self.videoOutput.connection(with: .video)] {
                if let c = connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            }
            self.session.commitConfiguration()
            self.device = device
            self.configureFocus(device)
            self.session.startRunning()
        }
    }

    /// Dauerfokus auf die Bildmitte; für Teile Nahbereich und Zoom, damit das iPhone
    /// nicht näher als der kürzeste Fokusabstand an das Teil muss.
    private func configureFocus(_ device: AVCaptureDevice) {
        let zoom: (factor: CGFloat, distanceCM: Int?) = detectPiece ? Self.recommendedZoom(device) : (1, nil)
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
        if device.isAutoFocusRangeRestrictionSupported {
            device.autoFocusRangeRestriction = detectPiece ? .near : .none
        }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5) }
        device.videoZoomFactor = zoom.factor
        DispatchQueue.main.async { self.distanceCM = zoom.distanceCM }
    }

    /// Zoom, bei dem ein Teil (mit Nasen etwa 2,5 cm) den Rahmen füllt, während das iPhone
    /// etwas weiter weg ist als der kürzeste Fokusabstand. Der Rahmen ist 45 % der kurzen
    /// Bildseite breit, das sind 34 % der langen Seite, auf die sich das Bildfeld bezieht.
    static func recommendedZoom(_ device: AVCaptureDevice) -> (factor: CGFloat, distanceCM: Int?) {
        let fov = Double(device.activeFormat.videoFieldOfView) * .pi / 180
        guard fov > 0 else { return (1, nil) }
        let pieceMM = 25.0
        let fill = 0.45 * 0.75
        // Abstand, bei dem das Teil ohne Zoom den Rahmen füllt
        let natural = pieceMM / fill / 2 / tan(fov / 2)
        let minFocus = Double(device.minimumFocusDistance)   // mm, -1 wenn unbekannt
        let wanted = minFocus > 0 ? minFocus * 1.25 : 120
        let maxZoom = min(Double(device.activeFormat.videoMaxZoomFactor), 6)
        let factor = min(max(wanted / natural, 1), maxZoom)
        return (CGFloat(factor), Int((natural * factor / 10).rounded()))
    }

    /// Scharfstellen auf einen angetippten Punkt (Gerätekoordinaten 0…1).
    func focus(at point: CGPoint) {
        sessionQueue.async {
            guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = point }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = point }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        }
    }

    // MARK: Foto

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation() else { return }
        DispatchQueue.main.async { self.onPhoto?(data) }
    }

    // MARK: Live-Prüfung (etwa zweimal pro Sekunde)

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard detectPiece, Date().timeIntervalSince(lastCheck) > 0.4,
              let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastCheck = Date()
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up, options: [:])
        var result = PieceStatus.searching
        if (try? handler.perform([request])) != nil, let obs = request.results?.first, !obs.allInstances.isEmpty {
            result = Self.evaluate(obs.instanceMask)
        }
        DispatchQueue.main.async { self.status = result }
    }

    /// Größe des erkannten Vordergrunds im Bild: Anteil der Fläche und ob er den Bildrand berührt.
    static func evaluate(_ mask: CVPixelBuffer) -> PieceStatus {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return .searching }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        let bpr = CVPixelBufferGetBytesPerRow(mask)
        var count = 0, minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = base.advanced(by: y * bpr).assumingMemoryBound(to: UInt8.self)
            for x in 0..<w where row[x] != 0 {
                count += 1
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard count > 0 else { return .searching }
        let share = Double(count) / Double(w * h)
        let touches = minX <= 1 || minY <= 1 || maxX >= w - 2 || maxY >= h - 2
        if touches || share > 0.3 { return .tooLarge }
        if share < 0.015 { return .tooSmall }
        return .ok
    }
}

/// Vorschau der Kamera.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// Antippen: Punkt in Gerätekoordinaten (0…1) zum Scharfstellen
    var onTap: ((CGPoint) -> Void)?

    final class Coordinator: NSObject {
        var onTap: ((CGPoint) -> Void)?
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let v = g.view as? PreviewView else { return }
            onTap?(v.previewLayer.captureDevicePointConverted(fromLayerPoint: g.location(in: v)))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        if let c = v.previewLayer.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        context.coordinator.onTap = onTap
        v.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator,
                                                      action: #selector(Coordinator.tapped(_:))))
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        context.coordinator.onTap = onTap
        if let c = uiView.previewLayer.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 {
            c.videoRotationAngle = 90
        }
    }
}

/// Bildschirm zum Fotografieren eines Teils oder des Motivs.
struct CameraScreen: View {
    enum Mode { case piece, poster }

    let mode: Mode
    var onImage: (Data) -> Void

    @StateObject private var camera = CameraModel()
    @Environment(\.dismiss) private var dismiss

    private var levelOK: Bool { camera.tiltDegrees < 5 }
    private var frameOK: Bool { mode == .poster || camera.status == .ok }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if !camera.authorized {
                ContentUnavailableView("Kein Kamerazugriff", systemImage: "camera.fill",
                                       description: Text("Bitte in den Einstellungen den Kamerazugriff für Puzzleknecht erlauben."))
                    .foregroundStyle(.white)
            } else if !camera.available {
                ContentUnavailableView("Keine Kamera", systemImage: "camera",
                                       description: Text("Auf diesem Gerät gibt es keine Kamera. Fotos lassen sich über „Fotos“ auswählen."))
                    .foregroundStyle(.white)
            } else {
                VStack(spacing: 14) {
                    if mode == .piece {
                        Label("oben im Puzzle", systemImage: "arrow.up")
                            .font(.headline)
                            .foregroundStyle(.white)
                        if let cm = camera.distanceCM {
                            Text("Abstand etwa \(cm) cm – zum Scharfstellen aufs Bild tippen")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    } else {
                        Text("Das ganze Motiv mit etwas Rand")
                            .font(.headline)
                            .foregroundStyle(.white)
                        // Das Motivfoto entscheidet über die Trefferquote mehr als alles andere
                        // (King Arthur: 7 statt 11 von 14 Teilen mit einem welligen, schräg aufgenommenen Poster).
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Poster glatt hinlegen, Ecken beschweren", systemImage: "rectangle.portrait")
                            Label("Hell und gleichmäßig ausgeleuchtet, kein Blitz, kein eigener Schatten", systemImage: "sun.max")
                            Label("iPhone waagerecht über die Mitte halten", systemImage: "level")
                        }
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.85))
                    }
                    CameraPreview(session: camera.session) { camera.focus(at: $0) }
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .overlay { guides }
                        .clipped()
                    hint
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(levelOK && frameOK ? Color.green : Color.white)
                        .multilineTextAlignment(.center)
                        .frame(minHeight: 44)
                    HStack {
                        Button("Abbrechen") { dismiss() }
                            .foregroundStyle(.white)
                            .frame(width: 100, alignment: .leading)
                        Spacer()
                        Button {
                            camera.capture()
                        } label: {
                            Circle()
                                .strokeBorder(.white, lineWidth: 4)
                                .background(Circle().fill(levelOK && frameOK ? Color.green : Color.white).padding(8))
                                .frame(width: 76, height: 76)
                        }
                        .accessibilityLabel(Text("Auslösen"))
                        Spacer()
                        Color.clear.frame(width: 100, height: 1)
                    }
                    .padding(.horizontal, 24)
                }
            }
        }
        .onAppear {
            camera.detectPiece = mode == .piece
            camera.onPhoto = { data in
                onImage(data)
                dismiss()
            }
            camera.start()
        }
        .onDisappear { camera.stop() }
    }

    /// Rahmen und Wasserwaage über der Vorschau.
    private var guides: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                if mode == .piece {
                    let side = w * 0.45
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(frameOK ? Color.green : Color.white, style: StrokeStyle(lineWidth: 3, dash: frameOK ? [] : [10, 6]))
                        .frame(width: side, height: side)
                        .position(x: w / 2, y: h / 2)
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [10, 6]))
                        .frame(width: w * 0.9, height: h * 0.9)
                        .position(x: w / 2, y: h / 2)
                }
                // Wasserwaage: Ring in der Mitte, Punkt wandert mit der Neigung
                Circle()
                    .stroke(Color.white.opacity(0.7), lineWidth: 1.5)
                    .frame(width: 34, height: 34)
                    .position(x: w / 2, y: h / 2)
                Circle()
                    .fill(levelOK ? Color.green : Color.yellow)
                    .frame(width: 14, height: 14)
                    .position(x: w / 2 + camera.gravity.width * 120, y: h / 2 - camera.gravity.height * 120)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var hint: some View {
        if !levelOK {
            Text("iPhone waagerecht halten, bis der Punkt im Kreis ist")
        } else if mode == .poster {
            Text("Gut – auslösen")
        } else {
            switch camera.status {
            case .searching: Text("Teil in den Rahmen legen")
            case .tooSmall: Text("Näher heran")
            case .tooLarge: Text("Weiter weg – das Teil muss ganz ins Bild")
            case .ok: Text("Gut – auslösen")
            }
        }
    }
}
