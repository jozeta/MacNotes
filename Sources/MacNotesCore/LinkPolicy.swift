import Foundation

public enum LinkPolicy {
    /// The URL if a note may open it. Notes can come from other apps, so only web and mail links are allowed:
    /// other schemes can start programs or open local files.
    public static func openableURL(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased() else { return nil }
        switch scheme {
        case "http", "https": return url.host()?.isEmpty == false ? url : nil
        case "mailto": return url
        default: return nil
        }
    }
}
