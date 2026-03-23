import Foundation

enum Environment {
    #if DEBUG
    static let baseURL = "https://kaptin.apterp.co.kr"
    static let envName = "dev"
    #else
    static let baseURL = "https://kaptin.apterp.co.kr"
    static let envName = "production"
    #endif

    static let authBaseURL = "https://auth-api.toperp.co.kr"
    static let clientId = "parking-app"
    static let clientSecret = "parking-secret"
    static let redirectURI = "parking://callback"
}
