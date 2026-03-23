import Foundation

enum DomainValidator {

    /// BASE_URL에서 허용된 도메인 추출
    private static var allowedDomain: String? {
        guard let url = URL(string: Environment.baseURL) else { return nil }
        return url.host
    }

    /// URL이 허용된 도메인인지 검증
    static func isAllowedDomain(_ urlString: String?) -> Bool {
        guard let urlString = urlString, let url = URL(string: urlString),
              let host = url.host, let allowed = allowedDomain else {
            return false
        }
        return host == allowed
    }

    /// 로그인 페이지인지 확인 (/login 또는 /login/*)
    static func isLoginPage(_ urlString: String?) -> Bool {
        guard let urlString = urlString, let url = URL(string: urlString) else { return false }
        let path = url.path
        return path == "/login" || path.hasPrefix("/login/")
    }

    /// 로그인 이후 경로인지 확인 (/ 또는 /login이 아닌 경로)
    static func isPostLoginPath(_ urlString: String?) -> Bool {
        guard let urlString = urlString, let url = URL(string: urlString) else { return false }
        let path = url.path
        return path == "/" || (!path.hasPrefix("/login"))
    }
}
