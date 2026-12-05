import Foundation

public enum DemonstrationLink {
    /// Paper URLs, homepages and search results must never be presented as videos. Accepts
    /// `watch?v=<id>` (with optional `t=`/`start=`) and `youtu.be/<id>` (with optional `?t=`).
    public static func directVideo(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), url.scheme == "https", videoID(url) != nil else { return nil }
        return url
    }
    public static func videoID(_ url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let id: String?
        if ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(host), url.path == "/watch" {
            id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
        } else if host == "youtu.be" { id = String(url.path.dropFirst()) }
        else { return nil }
        guard let id, id.count == 11, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return id
    }
    /// Start second from `t=90`, `t=90s`, `t=1m30s` or `start=90`; nil when absent.
    public static func startSeconds(_ url: URL) -> Int? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let value = items.first(where: { $0.name == "t" || $0.name == "start" })?.value, !value.isEmpty else { return nil }
        if let plain = Int(value.trimmingCharacters(in: CharacterSet(charactersIn: "s"))) { return plain }
        var total = 0, number = ""
        for c in value {
            if c.isNumber { number.append(c) }
            else if let n = Int(number) {
                switch c { case "h": total += n * 3600; case "m": total += n * 60; case "s": total += n; default: return nil }
                number = ""
            } else { return nil }
        }
        return total > 0 ? total : nil
    }
    /// A direct link that opens at a start second.
    public static func watchURL(videoID: String, start: Int?) -> URL {
        var components = URLComponents(string: "https://www.youtube.com/watch")!
        components.queryItems = [URLQueryItem(name: "v", value: videoID)] + ((start ?? 0) > 0 ? [URLQueryItem(name: "t", value: "\(start!)s")] : [])
        return components.url!
    }
    /// The official IFrame player: inline on iPhone, from start to end, related videos limited to the channel.
    public static func embedURL(videoID: String, start: Int?, end: Int?) -> URL {
        var components = URLComponents(string: "https://www.youtube.com/embed/" + videoID)!
        var items = [URLQueryItem(name: "playsinline", value: "1"), URLQueryItem(name: "rel", value: "0")]
        if let start, start > 0 { items.append(URLQueryItem(name: "start", value: String(start))) }
        if let end, end > (start ?? 0) { items.append(URLQueryItem(name: "end", value: String(end))) }
        components.queryItems = items
        return components.url!
    }
    /// Unreviewed search, offered only as a hidden fallback.
    public static func search(_ name: String) -> URL {
        var components = URLComponents(string: "https://www.youtube.com/results")!
        components.queryItems = [URLQueryItem(name: "search_query", value: name + " technique demonstration")]
        return components.url!
    }
}
