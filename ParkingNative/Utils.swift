import UIKit

enum Utils {

    /// URL 파싱 및 처리 (JSON 파싱, 상대 경로 처리)
    static func processUrl(_ url: String?) -> String {
        guard let url = url, !url.isEmpty else {
            return Environment.baseURL
        }

        var finalUrl = url

        // JSON 파싱
        if url.hasPrefix("{"),
           let data = url.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let parsedUrl = json["url"] as? String {
            finalUrl = parsedUrl
        }

        // 상대 경로 처리
        if !finalUrl.hasPrefix("http://") && !finalUrl.hasPrefix("https://") {
            if finalUrl.hasPrefix("/") {
                finalUrl = Environment.baseURL + finalUrl
            } else {
                finalUrl = Environment.baseURL + "/" + finalUrl
            }
        }

        return finalUrl
    }

    /// JSON에서 immersive 옵션 추출
    static func getImmersiveOption(_ url: String?) -> Bool {
        guard let url = url, url.hasPrefix("{"),
              let data = url.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return true
        }
        return json["immersive"] as? Bool ?? true
    }

    /// 전화걸기
    static func callPhone(_ phoneNumber: String?) {
        let digits = phoneNumber?.components(separatedBy: CharacterSet.decimalDigits.inverted).joined() ?? ""

        let urlString: String
        if !digits.isEmpty {
            urlString = "tel://\(digits)"
        } else {
            urlString = "tel://"
        }

        if let url = URL(string: urlString) {
            UIApplication.shared.open(url)
        }
    }

    /// JavaScript 문자열 이스케이프
    static func escapeForJS(_ str: String) -> String {
        return str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }
}
