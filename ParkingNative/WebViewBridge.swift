import WebKit

/// JavaScript → Native 브릿지
/// 웹(nativeBridge.ts)의 iOS 호출: window.webkit.messageHandlers[method].postMessage(payload)
/// 각 메서드별 개별 messageHandler 등록
class WebViewBridge: NSObject, WKScriptMessageHandler {

    weak var mainViewController: MainViewController?

    init(mainViewController: MainViewController) {
        self.mainViewController = mainViewController
    }

    // MARK: - 핸들러 목록

    static let allMethods: [String] = [
        // nativeBridge.ts 메서드
        "callPhone", "captureContact", "setFlash", "capturePhoto",
        "startPreview", "stopPreview", "capture",
        "clearTokens", "saveCredentials", "getCredentials", "clearCredentials",
        "openLoginPage", "startRecognition",
        // 추가 메서드 (호환 스크립트에서 호출)
        "postMessage",
    ]

    static func register(bridge: WebViewBridge, to controller: WKUserContentController) {
        for method in allMethods {
            controller.add(bridge, name: method)
        }
    }

    static func unregister(from controller: WKUserContentController) {
        for method in allMethods {
            controller.removeScriptMessageHandler(forName: method)
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let main = mainViewController else { return }

        print("[WebViewBridge] Received: \(message.name), body: \(message.body)")

        switch message.name {

        case "callPhone":
            let phone = message.body as? String
            Utils.callPhone(phone)

        case "captureContact":
            // 현재 미사용 (Android에서도 주석 처리)
            break

        case "setFlash":
            let enabled = message.body as? Bool ?? false
            main.setFlashEnabled(enabled)

        case "capturePhoto":
            main.openCameraApp()

        case "startPreview":
            main.startCameraPreview()

        case "stopPreview":
            main.stopCameraPreview()

        case "capture":
            // capture("on"/"off") - 실시간 감지 on/off
            let mode = message.body as? String
            if let mode = mode, !mode.isEmpty {
                if mode.lowercased() == "on" {
                    main.setRecognitionActive(true)
                } else if mode.lowercased() == "off" {
                    main.setRecognitionActive(false)
                }
            }

        case "startRecognition":
            main.setRecognitionActive(true)

        case "clearTokens":
            main.clearWebTokens()

        case "saveCredentials":
            // Android: saveCredentials(String jsonStr)
            // iOS: payload는 String (JSON)
            let jsonStr: String?
            if let str = message.body as? String {
                jsonStr = str
            } else if let dict = message.body as? [String: Any],
                      let data = try? JSONSerialization.data(withJSONObject: dict),
                      let str = String(data: data, encoding: .utf8) {
                jsonStr = str
            } else {
                jsonStr = nil
            }

            guard let jsonStr = jsonStr,
                  let currentUrl = main.webView.url?.absoluteString,
                  DomainValidator.isAllowedDomain(currentUrl),
                  DomainValidator.isPostLoginPath(currentUrl) else { return }

            if let data = jsonStr.data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let userId = dict["userId"] as? String ?? ""
                let password = dict["password"] as? String ?? ""
                let autoLogin = dict["autoLoginEnabled"] as? Bool ?? false
                guard !userId.isEmpty, !password.isEmpty else { return }
                SecureCredentialStore.save(userId: userId, password: password, autoLogin: autoLogin)
            }

        case "getCredentials":
            guard let currentUrl = main.webView.url?.absoluteString,
                  DomainValidator.isAllowedDomain(currentUrl),
                  DomainValidator.isLoginPage(currentUrl) else {
                // null 반환 (콜백 방식)
                DispatchQueue.main.async {
                    main.webView.evaluateJavaScript(
                        "if(window.App && window.App.onCredentials){window.App.onCredentials(null);}"
                    )
                }
                return
            }

            let creds = SecureCredentialStore.load()
            if let creds = creds, creds.autoLoginEnabled {
                let json = "{\"userId\":\"\(Utils.escapeForJS(creds.userId))\",\"password\":\"\(Utils.escapeForJS(creds.password))\",\"autoLoginEnabled\":true}"
                DispatchQueue.main.async {
                    main.webView.evaluateJavaScript(
                        "if(window.App && window.App.onCredentials){window.App.onCredentials(\(json));}"
                    )
                }
            } else {
                DispatchQueue.main.async {
                    main.webView.evaluateJavaScript(
                        "if(window.App && window.App.onCredentials){window.App.onCredentials(null);}"
                    )
                }
            }

        case "clearCredentials":
            guard let currentUrl = main.webView.url?.absoluteString,
                  DomainValidator.isAllowedDomain(currentUrl) else { return }
            SecureCredentialStore.clearCredentials()

        case "openLoginPage":
            main.openLoginPage()

        case "postMessage":
            if let msg = message.body as? String {
                print("[JS] \(msg)")
            }

        default:
            print("[WebViewBridge] Unknown: \(message.name)")
        }
    }

    // MARK: - 호환 스크립트 (추가 메서드 주입은 현재 불필요 - nativeBridge.ts가 처리)

    static func compatibilityScript() -> WKUserScript {
        // 모든 네이티브 메서드의 프록시를 window.App에 직접 생성
        // nativeBridge.ts의 getNativeBridge()가 프록시를 만들지 못하는 경우 대비
        let methods = allMethods.map { "\"\($0)\"" }.joined(separator: ",")
        let js = """
        (function() {
            function setup() {
                if (!window.App) window.App = {};
                var methods = [\(methods)];
                methods.forEach(function(name) {
                    if (typeof window.App[name] !== 'function') {
                        window.App[name] = function(payload) {
                            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[name]) {
                                window.webkit.messageHandlers[name].postMessage(payload !== undefined ? payload : null);
                            }
                        };
                    }
                });
            }
            setup();
            document.addEventListener('DOMContentLoaded', function() { setTimeout(setup, 0); });
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }
}
