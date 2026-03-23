import WebKit

enum SharedWebViewConfig {
    static let processPool = WKProcessPool()
    static let dataStore = WKWebsiteDataStore.default()

    static func makeConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.processPool = processPool
        config.websiteDataStore = dataStore
        config.allowsInlineMediaPlayback = true
        return config
    }

    /// WebView 생성 전에 쿠키를 세팅 (WKWebView 쿠키 유실 방지)
    static func setCookies(from tokenJson: String, completion: @escaping () -> Void) {
        guard let data = tokenJson.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            completion()
            return
        }

        let refreshToken = json["refresh_token"] as? String
        let baseURL = Environment.baseURL

        guard let url = URL(string: baseURL), let domain = url.host else {
            completion()
            return
        }

        let cookieStore = dataStore.httpCookieStore
        let group = DispatchGroup()

        let accessProps: [HTTPCookiePropertyKey: Any] = [
            .name: "access_token",
            .value: accessToken,
            .domain: domain,
            .path: "/",
        ]
        if let cookie = HTTPCookie(properties: accessProps) {
            group.enter()
            cookieStore.setCookie(cookie) { group.leave() }
        }

        if let rt = refreshToken, !rt.isEmpty {
            let refreshProps: [HTTPCookiePropertyKey: Any] = [
                .name: "refresh_token",
                .value: rt,
                .domain: domain,
                .path: "/",
            ]
            if let cookie = HTTPCookie(properties: refreshProps) {
                group.enter()
                cookieStore.setCookie(cookie) { group.leave() }
            }
        }

        group.notify(queue: .main) {
            print("[SharedConfig] Cookies set for domain: \(domain)")
            completion()
        }
    }
}
