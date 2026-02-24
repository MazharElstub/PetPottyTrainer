import Foundation

struct SupabaseConfig {
    let url: URL
    let anonKey: String
    let redirectURL: URL?

    static func fromMainBundle() -> SupabaseConfig? {
        guard
            let urlString = Bundle.main.object(forInfoDictionaryKey: "SupabaseURL") as? String,
            let anonKey = Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String,
            let url = URL(string: urlString),
            !anonKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !urlString.contains("YOUR_")
        else {
            return nil
        }

        let redirect = (Bundle.main.object(forInfoDictionaryKey: "SupabaseRedirectURL") as? String).flatMap(URL.init(string:))
        return SupabaseConfig(url: url, anonKey: anonKey, redirectURL: redirect)
    }
}
