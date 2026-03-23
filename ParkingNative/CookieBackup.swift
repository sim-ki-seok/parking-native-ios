import WebKit

/// WKWebView 세션 쿠키를 UserDefaults에 백업/복원
/// iOS WKWebView는 session cookie(만료 없음)를 앱 종료 시 유지 안 함
/// Android CookieManager는 session cookie도 유지하므로 이 차이를 보완
enum CookieBackup {
    private static let key = "backed_up_cookies"

    /// 현재 WKWebView 쿠키를 UserDefaults에 백업
    static func save() {
        SharedWebViewConfig.dataStore.httpCookieStore.getAllCookies { cookies in
            let data = cookies.compactMap { cookie -> [String: Any]? in
                guard var props = cookie.properties else { return nil }
                // session cookie에 만료 시간 부여 (7일)
                if props[.expires] == nil || props[.discard] != nil {
                    props[.expires] = Date().addingTimeInterval(7 * 24 * 60 * 60)
                    props.removeValue(forKey: .discard)
                }
                // HTTPCookiePropertyKey → String으로 변환
                var stringDict: [String: Any] = [:]
                for (k, v) in props {
                    stringDict[k.rawValue] = v
                }
                return stringDict
            }
            UserDefaults.standard.set(data, forKey: key)
            print("[CookieBackup] Saved \(data.count) cookies")
        }
    }

    /// UserDefaults에서 쿠키 복원하여 WKWebView에 주입
    static func restore(completion: @escaping () -> Void) {
        guard let data = UserDefaults.standard.array(forKey: key) as? [[String: Any]] else {
            print("[CookieBackup] No backed up cookies")
            completion()
            return
        }

        let cookieStore = SharedWebViewConfig.dataStore.httpCookieStore
        let group = DispatchGroup()

        for dict in data {
            // String → HTTPCookiePropertyKey 변환
            var props: [HTTPCookiePropertyKey: Any] = [:]
            for (k, v) in dict {
                props[HTTPCookiePropertyKey(k)] = v
            }
            if let cookie = HTTPCookie(properties: props) {
                group.enter()
                cookieStore.setCookie(cookie) { group.leave() }
            }
        }

        group.notify(queue: .main) {
            print("[CookieBackup] Restored \(data.count) cookies")
            completion()
        }
    }

    /// 백업 삭제 (로그아웃 시)
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
