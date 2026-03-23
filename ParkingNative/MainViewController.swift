import UIKit
import WebKit
import AVFoundation

/// 메인 화면: 전체화면 카메라 배경 + 투명 WebView 오버레이 + TFLite 번호판 인식
/// Android의 MainFragment.java 대응
class MainViewController: UIViewController {

    static weak var current: MainViewController?

    // MARK: - Public
    private(set) var webView: WKWebView!
    var tokenData: String?

    // MARK: - UI
    private var statusBarBackground: UIView!

    // MARK: - Camera
    private var previewView: UIView!
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var detectionOverlay: DetectionOverlayView!

    private var captureSession: AVCaptureSession?
    private var photoOutput: AVCapturePhotoOutput?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var captureDevice: AVCaptureDevice?
    private var isCameraStarted = false
    private var isCameraStarting = false
    private var photoCaptureCompletion: ((Data?) -> Void)?

    // MARK: - Recognition
    private var recognitionPipeline: PlateRecognitionPipeline?
    private var isRecognitionActive = false
    private var previousBox: CGRect?
    private let stabilityThreshold: CGFloat = 0.15
    private var stableFrameCount = 0
    private let requiredStableFrames = 2
    private let processingQueue = DispatchQueue(label: "com.inogard.parking.processing")
    private var frameCount = 0

    // MARK: - Bottom SafeArea
    private var bottomSafeAreaBackground: UIView!

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        MainViewController.current = self
        view.backgroundColor = .black
        configureFullScreen()

        setupPreviewView()
        setupDetectionOverlay()
        checkCameraPermission()
        initializeModels()

        setupWebView()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
    override var prefersStatusBarHidden: Bool { false }

    private func configureFullScreen() {
        edgesForExtendedLayout = .all
        extendedLayoutIncludesOpaqueBars = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = previewView.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isRecognitionActive {
            setRecognitionActive(false)
            sendCaptureStateChangeToWeb(false)
        }
        // modal present(UIImagePickerController 등)에서는 cleanup 안 함
        if presentedViewController != nil { return }
        cleanup()
    }

    private var didCleanup = false

    private func cleanup() {
        guard !didCleanup else { return }
        didCleanup = true
        MainViewController.current = nil
        stopCameraPreviewSync()
        if let controller = webView?.configuration.userContentController {
            WebViewBridge.unregister(from: controller)
        }
    }

    /// 동기적으로 카메라 정리 (deinit/viewWillDisappear용)
    private func stopCameraPreviewSync() {
        captureSession?.stopRunning()
        videoOutput?.setSampleBufferDelegate(nil, queue: nil)
        previewLayer?.removeFromSuperlayer()
        previewLayer = nil
        captureSession = nil
        photoOutput = nil
        videoOutput = nil
        captureDevice = nil
        isCameraStarted = false
        isCameraStarting = false
        isRecognitionActive = false
    }

    deinit {
        cleanup()
    }

    // MARK: - UI Setup

    private func setupPreviewView() {
        previewView = UIView()
        previewView.backgroundColor = .black
        previewView.isHidden = true
        view.addSubview(previewView)

        previewView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            previewView.topAnchor.constraint(equalTo: view.topAnchor),
            previewView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            previewView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private func setupDetectionOverlay() {
        detectionOverlay = DetectionOverlayView()
        detectionOverlay.isHidden = true
        view.addSubview(detectionOverlay)

        detectionOverlay.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            detectionOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            detectionOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            detectionOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            detectionOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private func setupWebView() {
        let config = SharedWebViewConfig.makeConfiguration()
        let contentController = config.userContentController

        // JS console.log를 네이티브로 전달
        let consoleScript = WKUserScript(source: """
        (function() {
            var origLog = console.log, origErr = console.error, origWarn = console.warn;
            console.log = function() { origLog.apply(console, arguments); window.webkit.messageHandlers.postMessage.postMessage('console:log:' + Array.from(arguments).join(' ')); };
            console.error = function() { origErr.apply(console, arguments); window.webkit.messageHandlers.postMessage.postMessage('console:error:' + Array.from(arguments).join(' ')); };
            console.warn = function() { origWarn.apply(console, arguments); window.webkit.messageHandlers.postMessage.postMessage('console:warn:' + Array.from(arguments).join(' ')); };
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        contentController.addUserScript(consoleScript)
        contentController.addUserScript(WebViewBridge.compatibilityScript())
        let bridge = WebViewBridge(mainViewController: self)
        WebViewBridge.register(bridge: bridge, to: contentController)

        webView = WKWebView(frame: .zero, configuration: config)
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .clear

        view.addSubview(webView)
        webView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // 상단 safe area 배경
        statusBarBackground = UIView()
        statusBarBackground.backgroundColor = .clear
        view.addSubview(statusBarBackground)
        statusBarBackground.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusBarBackground.topAnchor.constraint(equalTo: view.topAnchor),
            statusBarBackground.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            statusBarBackground.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBarBackground.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // 하단 safe area 배경 (항상 흰색)
        bottomSafeAreaBackground = UIView()
        bottomSafeAreaBackground.backgroundColor = .white
        view.addSubview(bottomSafeAreaBackground)
        bottomSafeAreaBackground.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bottomSafeAreaBackground.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            bottomSafeAreaBackground.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomSafeAreaBackground.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomSafeAreaBackground.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // 토큰이 있으면 WebView 내에서 set-token API 호출 후 페이지 이동
        // WebView에서 직접 fetch하면 Set-Cookie가 WKWebView 쿠키 저장소에 저장됨
        if let tokenData = tokenData,
           let data = tokenData.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let accessToken = json["access_token"] as? String {

            let refreshToken = json["refresh_token"] as? String ?? ""
            let setTokenUrl = Environment.baseURL + "/api/auth/set-token"
            let redirectUrl = Environment.baseURL + "/user/main"

            print("[MainVC] Setting token via WebView fetch: accessToken=\(accessToken.prefix(20))..., refreshToken=\(refreshToken.prefix(20))...")

            let html = """
            <html><body><script>
            fetch('\(setTokenUrl)', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                credentials: 'include',
                body: JSON.stringify({
                    accessToken: '\(Utils.escapeForJS(accessToken))',
                    refreshToken: '\(Utils.escapeForJS(refreshToken))'
                })
            }).then(function(res) {
                return res.json().then(function(data) {
                    console.log('set-token status:', res.status, 'data:', JSON.stringify(data));
                    console.log('cookies after set-token:', document.cookie);
                    window.location.href = '\(redirectUrl)';
                });
            }).catch(function(err) {
                console.error('set-token error:', err);
                window.location.href = '\(redirectUrl)';
            });
            </script></body></html>
            """
            webView.loadHTMLString(html, baseURL: URL(string: Environment.baseURL))
        } else {
            let startUrl = Environment.baseURL + "/user/main"
            if let url = URL(string: startUrl) {
                webView.load(URLRequest(url: url))
            }
        }
    }

    // MARK: - Token → Cookie

    private func setTokenAsCookie(_ tokenJson: String, completion: (() -> Void)? = nil) {
        guard let data = tokenJson.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            print("[MainVC] Token parse failed")
            completion?()
            return
        }

        let refreshToken = json["refresh_token"] as? String
        let baseURL = Environment.baseURL

        guard let url = URL(string: baseURL), let domain = url.host else {
            completion?()
            return
        }

        // Android와 동일: WKWebsiteDataStore가 아닌 HTTPCookieStorage에도 설정
        // WKWebView의 cookieStore에 설정
        let cookieStore = webView.configuration.websiteDataStore.httpCookieStore

        let group = DispatchGroup()

        // access_token 쿠키 (Android: "access_token=" + accessToken + "; Path=/")
        let accessProps: [HTTPCookiePropertyKey: Any] = [
            .name: "access_token",
            .value: accessToken,
            .domain: domain,
            .path: "/",
            .secure: baseURL.hasPrefix("https"),
        ]
        if let cookie = HTTPCookie(properties: accessProps) {
            group.enter()
            cookieStore.setCookie(cookie) { group.leave() }
            // HTTPCookieStorage에도 설정 (URLRequest 용)
            HTTPCookieStorage.shared.setCookie(cookie)
        }

        // refresh_token 쿠키
        if let rt = refreshToken, !rt.isEmpty {
            let refreshProps: [HTTPCookiePropertyKey: Any] = [
                .name: "refresh_token",
                .value: rt,
                .domain: domain,
                .path: "/",
                .secure: baseURL.hasPrefix("https"),
            ]
            if let cookie = HTTPCookie(properties: refreshProps) {
                group.enter()
                cookieStore.setCookie(cookie) { group.leave() }
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }

        group.notify(queue: .main) {
            print("[MainVC] Cookies set for domain: \(domain) (access_token: set, refresh_token: \(refreshToken != nil ? "set" : "null"))")
            completion?()
        }
    }

    /// /api/auth/set-token API로 서버사이드 쿠키 세팅
    /// 서버가 Set-Cookie 헤더로 httpOnly 쿠키를 세팅하면,
    /// WKWebView가 자동으로 쿠키를 저장하고 후속 요청에 포함시킴
    private func setTokenViaAPI(_ tokenJson: String, completion: @escaping () -> Void) {
        guard let data = tokenJson.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            print("[MainVC] Token parse failed")
            completion()
            return
        }

        let refreshToken = json["refresh_token"] as? String
        let apiUrl = Environment.baseURL + "/api/auth/set-token"

        guard let url = URL(string: apiUrl) else {
            completion()
            return
        }

        var body: [String: Any] = ["accessToken": accessToken]
        if let rt = refreshToken {
            body["refreshToken"] = rt
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        // WKWebView와 동일한 쿠키 저장소를 쓰기 위해 URLSession 대신
        // WKWebView에서 fetch를 실행 (Set-Cookie가 WKWebView 쿠키 저장소에 저장됨)
        // 하지만 WebView가 아직 없으므로 URLSession으로 보내고 Set-Cookie를 수동 저장

        // 임시 WKWebView 없이 처리: 직접 URLSession + Set-Cookie 파싱
        let session = URLSession.shared
        session.dataTask(with: request) { [weak self] responseData, response, error in
            if let httpResponse = response as? HTTPURLResponse {
                // Set-Cookie 헤더에서 쿠키 추출하여 WKWebView 쿠키 저장소에 저장
                let cookies = HTTPCookie.cookies(
                    withResponseHeaderFields: httpResponse.allHeaderFields as? [String: String] ?? [:],
                    for: url
                )
                let cookieStore = SharedWebViewConfig.dataStore.httpCookieStore
                let group = DispatchGroup()
                for cookie in cookies {
                    group.enter()
                    cookieStore.setCookie(cookie) { group.leave() }
                }
                group.notify(queue: .main) {
                    print("[MainVC] Server cookies set: \(cookies.map { $0.name })")
                    completion()
                }
            } else {
                print("[MainVC] set-token API failed: \(error?.localizedDescription ?? "unknown")")
                DispatchQueue.main.async { completion() }
            }
        }.resume()
    }

    /// 토큰 JSON에서 Cookie 헤더 문자열 생성
    private func buildCookieHeader(_ tokenJson: String) -> String {
        guard let data = tokenJson.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ""
        }
        var parts: [String] = []
        if let at = json["access_token"] as? String {
            parts.append("access_token=\(at)")
        }
        if let rt = json["refresh_token"] as? String {
            parts.append("refresh_token=\(rt)")
        }
        return parts.joined(separator: "; ")
    }

    // MARK: - Camera Permission

    private func checkCameraPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { _ in }
        default:
            break
        }
    }

    // MARK: - Camera Control

    func startCameraPreview() {
        guard !isCameraStarted, !isCameraStarting else { return }
        isCameraStarting = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            let session = AVCaptureSession()
            session.sessionPreset = .hd1920x1080

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                DispatchQueue.main.async { self.isCameraStarting = false }
                return
            }
            session.addInput(input)

            // Photo output
            let photoOut = AVCapturePhotoOutput()
            if session.canAddOutput(photoOut) { session.addOutput(photoOut) }

            // Video output (실시간 프레임 분석)
            let videoOut = AVCaptureVideoDataOutput()
            videoOut.alwaysDiscardsLateVideoFrames = true
            videoOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            videoOut.setSampleBufferDelegate(self, queue: self.processingQueue)
            if session.canAddOutput(videoOut) { session.addOutput(videoOut) }

            // 카메라 방향 설정
            if let connection = videoOut.connection(with: .video) {
                if #available(iOS 17.0, *) {
                    connection.videoRotationAngle = 90
                } else {
                    connection.videoOrientation = .portrait
                }
            }

            self.captureSession = session
            self.photoOutput = photoOut
            self.videoOutput = videoOut
            self.captureDevice = device

            session.startRunning()

            DispatchQueue.main.async {
                // 기존 프리뷰 레이어 확실히 제거
                self.previewLayer?.removeFromSuperlayer()
                self.previewView.layer.sublayers?
                    .compactMap { $0 as? AVCaptureVideoPreviewLayer }
                    .forEach { $0.removeFromSuperlayer() }

                // 보이게 한 뒤 레이아웃 갱신 → 정확한 bounds 확보
                self.previewView.isHidden = false
                self.detectionOverlay.isHidden = false
                self.previewView.layoutIfNeeded()

                let layer = AVCaptureVideoPreviewLayer(session: session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = self.previewView.bounds
                self.previewView.layer.insertSublayer(layer, at: 0)
                self.previewLayer = layer

                self.isCameraStarted = true
                self.isCameraStarting = false

                // 카메라: 상단 safe area 투명
                self.view.backgroundColor = .black
                self.statusBarBackground?.backgroundColor = .clear
            }
        }
    }

    func stopCameraPreview() {
        // 비카메라: 상단 흰색
        self.view.backgroundColor = .white
        self.statusBarBackground?.backgroundColor = .white

        // 플래그를 즉시 리셋 (startPreview가 바로 호출되어도 동작하도록)
        isCameraStarted = false
        isCameraStarting = false
        isRecognitionActive = false

        // 세션 정리는 백그라운드에서
        let session = captureSession
        let videoOut = videoOutput
        let layer = previewLayer

        captureSession = nil
        photoOutput = nil
        videoOutput = nil
        captureDevice = nil
        previewLayer = nil

        processingQueue.async {
            videoOut?.setSampleBufferDelegate(nil, queue: nil)
            session?.stopRunning()
        }

        // UI 업데이트
        layer?.removeFromSuperlayer()
        previewView?.isHidden = true
        detectionOverlay?.isHidden = true
        detectionOverlay?.clearDetectionBox()

        webView?.evaluateJavaScript(
            "if(window.App && window.App.onCameraStopSuccess){window.App.onCameraStopSuccess(true);}"
        )
    }

    func setFlashEnabled(_ enabled: Bool) {
        guard let device = captureDevice, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = enabled ? .on : .off
            device.unlockForConfiguration()
        } catch {
            print("[MainVC] Flash error: \(error)")
        }
    }

    // MARK: - Recognition Control

    func setRecognitionActive(_ active: Bool) {
        print("[MainVC] setRecognitionActive: \(active), cameraStarted: \(isCameraStarted), pipeline: \(recognitionPipeline != nil)")
        guard isCameraStarted else { return }
        isRecognitionActive = active

        if !active {
            previousBox = nil
            stableFrameCount = 0
            DispatchQueue.main.async { self.detectionOverlay?.clearDetectionBox() }
        }
    }

    func sendCaptureStateChangeToWeb(_ state: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(
                "if(window.App && window.App.onCaptureStateChange){window.App.onCaptureStateChange(\(state));}"
            )
        }
    }

    // MARK: - TFLite Models

    private func initializeModels() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let pipeline = try PlateRecognitionPipeline()
                DispatchQueue.main.async {
                    self?.recognitionPipeline = pipeline
                    print("[MainVC] All models loaded")
                }
            } catch {
                print("[MainVC] Model loading failed: \(error)")
            }
        }
    }

    // MARK: - Photo Capture (시스템 카메라 앱)

    func openCameraApp() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
        // 이미 다른 VC가 present 중이면 무시 (dismiss 애니메이션 완료 전 재호출 방지)
        guard presentedViewController == nil else {
            print("[MainVC] Cannot present camera - another VC is already presented")
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = self
        present(picker, animated: true)
    }

    // MARK: - Web Tokens

    func clearWebTokens() {
        let dataStore = WKWebsiteDataStore.default()
        let types: Set<String> = [WKWebsiteDataTypeCookies]
        dataStore.fetchDataRecords(ofTypes: types) { records in
            dataStore.removeData(ofTypes: types, for: records, completionHandler: {})
        }
        CookieBackup.clear()
    }

    // MARK: - Navigation

    func openLoginPage() {
        print("[MainVC] openLoginPage called! Current URL: \(webView?.url?.absoluteString ?? "nil")")
        if let scene = view.window?.windowScene?.delegate as? SceneDelegate {
            scene.switchToLogin()
        }
    }

    func callPhone(_ phoneNumber: String?) {
        Utils.callPhone(phoneNumber)
    }

    // MARK: - URL Camera Check

    private func checkUrlForCamera(_ url: String) {
        let isCameraPage = url.hasSuffix("/user/main")

        if isCameraPage {
            if !isCameraStarted && !isCameraStarting {
                startCameraPreview()
            }
        } else {
            if isCameraStarted {
                stopCameraPreview()
            }
        }

    }

    // MARK: - SafeArea 상단 색상 동기화

    private func syncTopSafeAreaColor() {
        let js = """
        (function() {
            var el = document.elementFromPoint(window.innerWidth / 2, 1);
            if (!el) return 'rgb(255,255,255)';
            return window.getComputedStyle(el).backgroundColor;
        })();
        """
        webView?.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self else { return }
            let color = (result as? String).flatMap { self.parseColor($0) } ?? .white
            UIView.animate(withDuration: 0.15) {
                self.view.backgroundColor = color
                self.statusBarBackground?.backgroundColor = color
            }
        }
    }

    /// CSS rgb(r,g,b) / rgba(r,g,b,a) → UIColor
    private func parseColor(_ css: String) -> UIColor? {
        if css.contains("rgba") {
            let nums = css.replacingOccurrences(of: "rgba(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard nums.count >= 4,
                  let r = Float(nums[0]), let g = Float(nums[1]),
                  let b = Float(nums[2]), let a = Float(nums[3]) else { return nil }
            if a < 0.1 { return .white }
            return UIColor(red: CGFloat(r/255), green: CGFloat(g/255), blue: CGFloat(b/255), alpha: CGFloat(a))
        } else if css.contains("rgb") {
            let nums = css.replacingOccurrences(of: "rgb(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard nums.count >= 3,
                  let r = Float(nums[0]), let g = Float(nums[1]), let b = Float(nums[2]) else { return nil }
            return UIColor(red: CGFloat(r/255), green: CGFloat(g/255), blue: CGFloat(b/255), alpha: 1)
        }
        return nil
    }

    // MARK: - Stability Check

    private func isBoxStable(_ box1: CGRect, _ box2: CGRect) -> Bool {
        let cx1 = box1.midX, cy1 = box1.midY
        let cx2 = box2.midX, cy2 = box2.midY
        let avgW = (box1.width + box2.width) / 2
        let avgH = (box1.height + box2.height) / 2

        guard avgW > 0, avgH > 0 else { return false }

        let dx = abs(cx2 - cx1) / avgW
        let dy = abs(cy2 - cy1) / avgH
        let wChange = abs(box2.width - box1.width) / box1.width
        let hChange = abs(box2.height - box1.height) / box1.height

        return dx <= stabilityThreshold && dy <= stabilityThreshold
            && wChange <= stabilityThreshold && hChange <= stabilityThreshold
    }
}

// MARK: - WKNavigationDelegate

extension MainViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let currentUrl = webView.url?.absoluteString ?? ""
        print("[WebView] didFinish: \(currentUrl)")

        if !currentUrl.isEmpty {
            checkUrlForCamera(currentUrl)
        }


        // 쿠키 JS 주입 (WKWebView 쿠키 유실 방지)
        if let tokenData = self.tokenData {
            let cookieHeader = buildCookieHeader(tokenData)
            let parts = cookieHeader.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            for part in parts {
                webView.evaluateJavaScript("document.cookie = '\(part); path=/';")
            }
        }

        // 브릿지 디버그
        webView.evaluateJavaScript("""
            (function(){
                var hasWebkit = !!(window.webkit && window.webkit.messageHandlers);
                var hasApp = !!window.App;
                var methods = window.App ? Object.keys(window.App).filter(function(k){ return typeof window.App[k] === 'function'; }) : [];
                return JSON.stringify({webkit: hasWebkit, app: hasApp, methods: methods});
            })();
        """) { result, error in
            print("[WebView] Bridge status: \(result ?? "nil"), error: \(error?.localizedDescription ?? "none")")
        }

        // 키보드 input 스크롤 처리 JS 주입
        let scrollScript = """
        (function(){
            function scrollToInput(el){ setTimeout(function(){ el.scrollIntoView({behavior:'smooth',block:'center'}); }, 300); }
            document.querySelectorAll('input,textarea,select').forEach(function(el){
                el.addEventListener('focus', function(e){ scrollToInput(e.target); });
            });
            if(window.visualViewport){
                window.visualViewport.addEventListener('resize', function(){
                    var a = document.activeElement;
                    if(a && (a.tagName==='INPUT'||a.tagName==='TEXTAREA'||a.tagName==='SELECT')){
                        setTimeout(function(){ a.scrollIntoView({behavior:'smooth',block:'center'}); }, 100);
                    }
                });
            }
        })();
        """
        webView.evaluateJavaScript(scrollScript)

        // 엔터키 누르면 키보드 내리기
        let enterScript = """
        (function(){
            document.addEventListener('keydown', function(e){
                if(e.key === 'Enter' || e.keyCode === 13){
                    var a = document.activeElement;
                    if(a && a.tagName === 'INPUT' && a.type !== 'textarea'){
                        a.blur();
                    }
                }
            });
        })();
        """
        webView.evaluateJavaScript(enterScript)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url?.absoluteString {
            print("[WebView] Navigation: \(url)")
            // TODO: DomainValidator 검증 - 안정화 후 활성화
            // if !DomainValidator.isAllowedDomain(url) && !url.hasPrefix("about:") && !url.hasPrefix("data:") {
            //     decisionHandler(.cancel)
            //     return
            // }
        }
        decisionHandler(.allow)
    }
}

// MARK: - WKUIDelegate

extension MainViewController: WKUIDelegate {}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate (실시간 프레임 분석)

extension MainViewController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard isRecognitionActive, let pipeline = recognitionPipeline else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        frameCount += 1
        let logEnabled = (frameCount % 30 == 1)

        let imageWidth = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
        let imageHeight = CGFloat(CVPixelBufferGetHeight(pixelBuffer))

        if logEnabled {
            print("[Frame \(frameCount)] PixelBuffer: \(Int(imageWidth))x\(Int(imageHeight)), recognition: \(isRecognitionActive)")
        }

        // 1단계: 번호판 검출만 (박스 좌표)
        guard let currentBox = pipeline.detectBoxOnly(pixelBuffer: pixelBuffer, imageWidth: imageWidth, imageHeight: imageHeight) else {
            previousBox = nil
            stableFrameCount = 0
            DispatchQueue.main.async { self.detectionOverlay?.clearDetectionBox() }
            return
        }

        // 박스 표시
        DispatchQueue.main.async {
            guard self.isRecognitionActive else {
                self.detectionOverlay?.clearDetectionBox()
                return
            }
            self.detectionOverlay?.setDetectionBox(currentBox, imageWidth: imageWidth, imageHeight: imageHeight)
        }

        // 안정성 체크
        if let prev = previousBox {
            if isBoxStable(prev, currentBox) {
                stableFrameCount += 1
            } else {
                stableFrameCount = 0
            }
        } else {
            stableFrameCount = 0
        }

        previousBox = currentBox

        // 안정적일 때만 OCR
        guard stableFrameCount >= requiredStableFrames, isRecognitionActive else { return }

        // 2단계: 전체 파이프라인
        if let result = pipeline.processImage(pixelBuffer: pixelBuffer, box: currentBox) {
            let escaped = Utils.escapeForJS(result.text)
            let fps = result.fps
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isRecognitionActive else { return }
                self.webView.evaluateJavaScript(
                    "if(window.App && window.App.onNativeOcr){window.App.onNativeOcr('\(escaped)', '\(fps)');}"
                )
            }
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension MainViewController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        photoCaptureCompletion?(photo.fileDataRepresentation())
        photoCaptureCompletion = nil
    }
}

// MARK: - UIImagePickerControllerDelegate (시스템 카메라)

extension MainViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        guard let image = info[.originalImage] as? UIImage,
              let jpegData = image.jpegData(compressionQuality: 0.8) else {
            picker.dismiss(animated: true)
            return
        }

        let base64 = jpegData.base64EncodedString()
        let dataUrl = "data:image/jpeg;base64,\(base64)"
        picker.dismiss(animated: true) { [weak self] in
            self?.webView.evaluateJavaScript("if(window.App && window.App.onNativePhoto){window.App.onNativePhoto('\(dataUrl)');}")
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }
}
