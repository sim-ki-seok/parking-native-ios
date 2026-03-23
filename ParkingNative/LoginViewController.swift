import UIKit
import WebKit
import CommonCrypto

/// OAuth2/PKCE 로그인 화면
/// Android의 LoginFragment.java 대응
class LoginViewController: UIViewController {

    private var webView: WKWebView!
    private var codeVerifier: String!
    private var codeChallenge: String!

    override func viewDidLoad() {
        super.viewDidLoad()
        print("[Login] viewDidLoad called")
        view.backgroundColor = .white

        codeVerifier = generateCodeVerifier()
        codeChallenge = generateCodeChallenge(codeVerifier)

        setupWebView()

        // 백업된 쿠키 복원 후 로드
        CookieBackup.restore {
            print("[Login] Cookies restored, loading auth URL")
            self.loadAuthURL()
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    // MARK: - WebView

    private func setupWebView() {
        let config = SharedWebViewConfig.makeConfiguration()

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.scrollView.bounces = false

        view.addSubview(webView)
        webView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private func loadAuthURL() {
        let urlString = "\(Environment.authBaseURL)/oauth2/authorize?"
            + "response_type=code"
            + "&client_id=\(Environment.clientId)"
            + "&redirect_uri=\(Environment.redirectURI.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"
            + "&scope=openid%20profile%20offline_access"
            + "&code_challenge=\(codeChallenge!)"
            + "&code_challenge_method=S256"

        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
    }

    // MARK: - OAuth2 Callback

    private func handleCallback(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let code = components.queryItems?.first(where: { $0.name == "code" })?.value else {
            print("[Login] Authorization code not found")
            return
        }

        // 로그인 성공 → OAuth2 서버 쿠키를 백업 (앱 재시작 시 복원용)
        CookieBackup.save()

        webView.isHidden = true
        requestToken(code: code)
    }

    private func requestToken(code: String) {
        guard let url = URL(string: "\(Environment.authBaseURL)/oauth2/token") else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        // Basic Auth
        let credentials = "\(Environment.clientId):\(Environment.clientSecret)"
        let basicAuth = "Basic " + Data(credentials.utf8).base64EncodedString()
        request.setValue(basicAuth, forHTTPHeaderField: "Authorization")

        let body = "grant_type=authorization_code"
            + "&code=\(code)"
            + "&redirect_uri=\(Environment.redirectURI)"
            + "&code_verifier=\(codeVerifier!)"
        request.httpBody = body.data(using: .utf8)

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("[Login] Token request failed: \(error)")
                    self?.webView.isHidden = false
                    return
                }

                guard let data = data, let tokenString = String(data: data, encoding: .utf8) else {
                    self?.webView.isHidden = false
                    return
                }

                // MainViewController로 전환
                if let scene = self?.view.window?.windowScene?.delegate as? SceneDelegate {
                    scene.switchToMain(tokenData: tokenString)
                }
            }
        }.resume()
    }

    // MARK: - PKCE

    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func generateCodeChallenge(_ verifier: String) -> String {
        guard let data = verifier.data(using: .utf8) else { return "" }
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { _ = CC_SHA256($0.baseAddress, CC_LONG(data.count), &hash) }
        return Data(hash)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - WKNavigationDelegate

extension LoginViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url {
            print("[Login] Navigation: \(url.absoluteString)")
            if url.scheme == "parking" {
                handleCallback(url)
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let url = webView.url?.absoluteString ?? ""
        print("[Login] didFinish: \(url)")

        // 로그인 페이지에 머물러 있으면 (자동 로그인 실패) WebView 표시
        if url.contains("custom-login") || url.contains("/login") {
            // 약간 딜레이 후 표시 (자동 submit 대기)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if self.webView.isHidden, let currentUrl = self.webView.url?.absoluteString,
                   currentUrl.contains("login") {
                    self.webView.isHidden = false
                }
            }
        }
    }
}
