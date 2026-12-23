import SwiftUI
import WebKit
import AVFoundation
import PhotosUI
import CoreImage
import QuartzCore

// Both tools load offline, from an explicitly allowed app-bundle document.
struct ClinicWebTool: UIViewRepresentable {
    let page: String
    func makeCoordinator() -> Coordinator { Coordinator(page: page) }
    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "pillCamera")
        view.navigationDelegate = nil
        view.stopLoading()
        coordinator.webView = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, PHPickerViewControllerDelegate {
        let page: String
        weak var webView: WKWebView?
        private let camera = PillCameraCapture()
        private var token = 0
        private var observer: NSObjectProtocol?
        private var errorButton: UIButton?
        private var document: URL? { Bundle.main.url(forResource: page == "pills" ? "VetPilotPillCounter" : "VetPilotBloodwork", withExtension: "html") }
        init(page: String) {
            self.page = page
            super.init()
            observer = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.stop()
                self?.webView?.evaluateJavaScript("if(typeof stop==='function'){stop();if(has)draw()}")
            }
        }
        deinit { if let observer { NotificationCenter.default.removeObserver(observer) }; camera.stop() }
        func makeWebView() -> WKWebView {
            let configuration = WKWebViewConfiguration()
            configuration.defaultWebpagePreferences.allowsContentJavaScript = true
            if page == "pills" { configuration.userContentController.add(self, name: "pillCamera") }
            let view = WKWebView(frame: .zero, configuration: configuration)
            webView = view
            view.navigationDelegate = self
            load()
            return view
        }
        func load() {
            guard let webView, let document else { showError("Tool file missing. Tap to retry."); return }
            errorButton?.removeFromSuperview()
            webView.loadFileURL(document, allowingReadAccessTo: document)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if url.isFileURL && url.standardizedFileURL.resolvingSymlinksInPath() == document?.standardizedFileURL.resolvingSymlinksInPath() { decisionHandler(.allow); return }
            if url.scheme == "https", action.navigationType == .linkActivated { UIApplication.shared.open(url) }
            decisionHandler(.cancel)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { showError("Unable to open tool. Tap to retry.") }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { showError("Unable to open tool. Tap to retry.") }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { stop(); showError("Tool interrupted. Tap to reload.") }
        private func showError(_ title: String) {
            guard let webView else { return }
            errorButton?.removeFromSuperview()
            let button = UIButton(type: .system)
            button.backgroundColor = .systemBackground
            button.setTitle(title, for: .normal)
            button.frame = webView.bounds
            button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            button.addAction(UIAction { [weak self] _ in self?.load() }, for: .touchUpInside)
            webView.addSubview(button); errorButton = button
        }
        func stop() { token += 1; camera.stop() }
        private func report(_ message: String, key: Int) {
            guard token == key else { return }
            webView?.callAsyncJavaScript("window.vetPilotCameraError(message,key)", arguments: ["message":message,"key":key], in: nil, in: .page, completionHandler: nil)
        }
        private func send(_ data: Data, key: Int, live: Bool) {
            guard token == key else { return }
            webView?.callAsyncJavaScript("await window.vetPilotImage(jpeg,key,live)", arguments: ["jpeg":data.base64EncodedString(),"key":key,"live":live], in: nil, in: .page, completionHandler: nil)
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard page == "pills", message.frameInfo.isMainFrame, webView?.url?.standardizedFileURL.resolvingSymlinksInPath() == document?.standardizedFileURL.resolvingSymlinksInPath(), let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
            switch action {
            case "stop": stop()
            case "start":
                guard let key = body["value"] as? Int else { return }; stop(); token = key
                camera.start(onFrame: { [weak self] data in self?.send(data, key: key, live: true) }, onError: { [weak self] error in self?.report(error, key: key) })
            case "photo":
                guard let key = body["value"] as? Int else { return }; stop(); token = key
                guard let presenter = presenter() else { report("Unable to open photos. Try again.", key: key); return }
                var config = PHPickerConfiguration(photoLibrary: .shared()); config.filter = .images; config.selectionLimit = 1
                let picker = PHPickerViewController(configuration: config); picker.delegate = self; presenter.present(picker, animated: true)
            case "share":
                guard let value = body["value"] as? String, let bytes = Data(base64Encoded: value), let image = UIImage(data: bytes), let presenter = presenter() else { return }
                let sheet = UIActivityViewController(activityItems: [image], applicationActivities: nil)
                sheet.popoverPresentationController?.sourceView = webView
                sheet.popoverPresentationController?.sourceRect = webView?.bounds ?? .zero
                presenter.present(sheet, animated: true)
            default: break
            }
        }
        private func presenter() -> UIViewController? {
            var responder: UIResponder? = webView
            while let current = responder { if let controller = current as? UIViewController { return controller }; responder = current.next }
            return nil
        }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider else { return }
            let key = token
            provider.loadObject(ofClass: UIImage.self) { [weak self] image, _ in
                guard let image = image as? UIImage, let data = Self.jpeg(image) else { DispatchQueue.main.async { self?.report("Cannot read photo. Try another image.", key: key) }; return }
                DispatchQueue.main.async { self?.send(data, key: key, live: false) }
            }
        }
        private static func jpeg(_ image: UIImage) -> Data? {
            let longest = max(image.size.width, image.size.height); guard longest > 0 else { return nil }
            let scale = min(1, 960 / longest), size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.9)
        }
    }
}

// Native camera permission and frames are independent of the WebKit origin.
private final class PillCameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "vetpilot.pill-camera")
    private let session = AVCaptureSession()
    private let context = CIContext()
    private var frameHandler: ((Data) -> Void)?
    private var lastFrame: CFTimeInterval = 0
    private var generation = 0 // accessed on the serial capture queue
    func start(onFrame: @escaping (Data) -> Void, onError: @escaping (String) -> Void) {
        queue.async {
            self.generation += 1; let generation = self.generation
            let configure: () -> Void = { [weak self] in
                guard let self else { return }
                self.queue.async {
                    guard self.generation == generation else { return }
                    guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { DispatchQueue.main.async { onError("Camera access denied. Enable VetPilot in Settings or choose a photo.") }; return }
                    self.session.beginConfiguration()
                    for input in self.session.inputs { self.session.removeInput(input) }
                    for output in self.session.outputs { self.session.removeOutput(output) }
                    self.session.sessionPreset = .vga640x480
                    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back), let input = try? AVCaptureDeviceInput(device: device), self.session.canAddInput(input) else {
                        self.session.commitConfiguration(); DispatchQueue.main.async { onError("Camera unavailable. Choose a tray photo instead.") }; return
                    }
                    self.session.addInput(input)
                    let output = AVCaptureVideoDataOutput(); output.alwaysDiscardsLateVideoFrames = true
                    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                    guard self.session.canAddOutput(output) else { self.session.commitConfiguration(); DispatchQueue.main.async { onError("Camera unavailable. Choose a tray photo instead.") }; return }
                    self.session.addOutput(output); output.setSampleBufferDelegate(self, queue: self.queue)
                    if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
                    self.session.commitConfiguration(); self.frameHandler = onFrame; self.lastFrame = 0
                    self.session.startRunning()
                    if !self.session.isRunning { self.frameHandler = nil; DispatchQueue.main.async { onError("Camera could not start. Choose a photo or retry.") } }
                }
            }
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { AVCaptureDevice.requestAccess(for: .video) { _ in configure() } } else { configure() }
        }
    }
    func stop() { queue.async { self.generation += 1; self.frameHandler = nil; if self.session.isRunning { self.session.stopRunning() } } }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard now - lastFrame >= 0.35, let handler = frameHandler, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = now
        let image = CIImage(cvPixelBuffer: buffer)
        guard let cg = context.createCGImage(image, from: image.extent), let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85) else { return }
        DispatchQueue.main.async { handler(data) }
    }
}
