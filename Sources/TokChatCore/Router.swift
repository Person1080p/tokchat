import Foundation

/// Where a main-frame navigation should go. The app keeps TikTok's messages and the pages around them,
/// turns the scrolling feeds off, and plays linked videos one at a time in the embed player.
public enum Route: Equatable, Sendable {
    /// tiktok.com/messages: the home of the app.
    case messages
    /// A scrolling feed (For You, Following, Friends, Explore, LIVE). Never shown: the app goes to messages instead.
    case blockedFeed
    /// One video or photo post. Opened in the single-video player, never in TikTok's own (scrollable) video page.
    case video(VideoLink)
    /// vm.tiktok.com / vt.tiktok.com / tiktok.com/t/… : resolved by following the redirect, then routed again.
    case shortLink(URL)
    /// Sign-in pages of the providers TikTok's login offers (Google, Apple, Facebook, X, LINE, Kakao). Stay in-app.
    case auth
    /// Any other tiktok.com page (login, profiles, search, settings…). Shown in the main web view.
    case tiktok
    /// Not TikTok: opened in Safari.
    case external(URL)
    /// Not something to navigate to (about:blank, data:, javascript:, blob:…). Left to WebKit.
    case passThrough
}

public struct VideoLink: Equatable, Hashable, Sendable {
    public enum Kind: String, Sendable { case video, photo }
    public let id: String
    public let kind: Kind
    /// The link as it was found (used for sharing). Nil when only the id is known.
    public let original: URL?

    public init(id: String, kind: Kind = .video, original: URL? = nil) {
        self.id = id
        self.kind = kind
        self.original = original
    }

    /// TikTok's official single-video player: no feed, no related videos at the end (rel=0).
    public var playerURL: URL {
        var c = URLComponents(string: "https://www.tiktok.com/player/v1/\(id)")!
        c.queryItems = [
            ("autoplay", "1"), ("loop", "1"), ("rel", "0"), ("controls", "1"), ("progress_bar", "1"),
            ("play_button", "1"), ("volume_control", "1"), ("fullscreen_button", "1"), ("timestamp", "1"),
            ("music_info", "1"), ("description", "1"), ("closed_caption", "1"), ("native_context_menu", "1"),
        ].map { URLQueryItem(name: $0.0, value: $0.1) }
        return c.url!
    }

    /// The older embed page: the fallback when the player can't load a post. (It now answers photo posts with a
    /// "Watch this video on TikTok" app promo; the player shows them.)
    public var embedURL: URL { URL(string: "https://www.tiktok.com/embed/v2/\(id)")! }

    /// What to load first for this post: the player, for videos and photo posts alike.
    public var preferredURL: URL { playerURL }

    /// A link to share. TikTok redirects /@/video/<id> to the post, whoever made it.
    public var shareURL: URL {
        if let original, original.host.map(Router.isTikTokHost) == true, !Router.isShortLinkHost(original.host ?? "") {
            var c = URLComponents(url: original, resolvingAgainstBaseURL: false)
            c?.query = nil
            c?.fragment = nil
            if let u = c?.url { return u }
        }
        if let original { return original }
        return URL(string: "https://www.tiktok.com/@/\(kind.rawValue)/\(id)")!
    }
}

public enum Router {
    public static let messagesURL = URL(string: "https://www.tiktok.com/messages")!
    public static let loginURL = URL(
        string: "https://www.tiktok.com/login?redirect_url=https%3A%2F%2Fwww.tiktok.com%2Fmessages"
    )!

    /// Paths of the scrolling feeds, lowercased, without a trailing slash. "/" is the For You page.
    public static let feedPaths: Set<String> = ["/", "/foryou", "/following", "/friends", "/explore", "/live"]
    /// Path prefixes that are feeds too (LIVE rooms swipe to the next stream).
    public static let feedPrefixes: [String] = ["/live/", "/foryou/", "/explore/"]

    static let authHosts: [String] = [
        "accounts.google.com", "accounts.youtube.com", "appleid.apple.com", "idmsa.apple.com",
        "facebook.com", "m.facebook.com", "www.facebook.com", "twitter.com", "x.com", "api.twitter.com",
        "api.x.com", "access.line.me", "kauth.kakao.com", "accounts.kakao.com",
    ]

    public static func isTikTokHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "tiktok.com" || h.hasSuffix(".tiktok.com")
    }

    public static func isShortLinkHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "vm.tiktok.com" || h == "vt.tiktok.com"
    }

    static func isAuthHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return authHosts.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// Lowercased path without trailing slashes; "" becomes "/".
    static func normalizedPath(_ url: URL) -> String {
        var p = url.path.lowercased()
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p.isEmpty ? "/" : p
    }

    public static func isFeed(_ url: URL) -> Bool {
        guard let host = url.host, isTikTokHost(host), !isShortLinkHost(host) else { return false }
        let p = normalizedPath(url)
        if feedPaths.contains(p) { return true }
        return feedPrefixes.contains { p.hasPrefix($0) }
    }

    /// The video or photo post a URL points at, if any.
    public static func videoLink(in url: URL) -> VideoLink? {
        guard let host = url.host, isTikTokHost(host) else { return nil }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        func numeric(_ s: String) -> String? {
            let id = s.hasSuffix(".html") ? String(s.dropLast(5)) : s
            return !id.isEmpty && id.count <= 25 && id.allSatisfy(\.isASCII) && id.allSatisfy(\.isNumber) ? id : nil
        }
        // /@user/video/<id>, /@user/photo/<id>
        if parts.count >= 3, parts[0].hasPrefix("@"), let kind = VideoLink.Kind(rawValue: parts[1].lowercased()),
           let id = numeric(parts[2]) {
            return VideoLink(id: id, kind: kind, original: url)
        }
        guard parts.count >= 2 else { return nil }
        switch parts[0].lowercased() {
        case "video", "v":  // /video/<id>, m.tiktok.com/v/<id>.html
            if let id = numeric(parts[1]) { return VideoLink(id: id, kind: .video, original: url) }
        case "photo":
            if let id = numeric(parts[1]) { return VideoLink(id: id, kind: .photo, original: url) }
        case "embed":  // /embed/<id>, /embed/v2/<id>
            if let id = numeric(parts[1]) { return VideoLink(id: id, original: url) }
            if parts.count >= 3, let id = numeric(parts[2]) { return VideoLink(id: id, original: url) }
        case "player":  // /player/v1/<id>
            if parts.count >= 3, let id = numeric(parts[2]) { return VideoLink(id: id, original: url) }
        default: break
        }
        return nil
    }

    public static func isShortLink(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), isTikTokHost(host) else { return false }
        if isShortLinkHost(host) { return url.path.count > 1 }
        let parts = url.path.split(separator: "/").map(String.init)
        return parts.count >= 2 && parts[0] == "t"
    }

    /// Routes a main-frame navigation.
    public static func route(_ url: URL) -> Route {
        guard let scheme = url.scheme?.lowercased() else { return .passThrough }
        guard scheme == "http" || scheme == "https" else {
            // tel:, mailto:, sms:, itms-apps: … belong to other apps; about:/data:/blob:/javascript: to WebKit.
            return ["tel", "mailto", "sms", "facetime", "itms-apps", "maps"].contains(scheme) ? .external(url) : .passThrough
        }
        guard let host = url.host?.lowercased() else { return .passThrough }
        if isTikTokHost(host) {
            if let v = videoLink(in: url) { return .video(v) }
            if isShortLink(url) { return .shortLink(url) }
            if isFeed(url) { return .blockedFeed }
            if normalizedPath(url).hasPrefix("/messages") { return .messages }
            return .tiktok
        }
        if isAuthHost(host) { return .auth }
        return .external(url)
    }

    /// Finds a TikTok link in shared or pasted text ("Check this out https://vm.tiktok.com/ZM123/ !").
    public static func firstTikTokURL(in text: String) -> URL? {
        let trim = CharacterSet(charactersIn: "<>()[]{}\"'“”‘’.,;:!?")
        for word in text.split(whereSeparator: { $0.isWhitespace }) {
            var w = String(word).trimmingCharacters(in: trim)
            if let r = w.range(of: "http", options: .caseInsensitive), r.lowerBound != w.startIndex {
                w = String(w[r.lowerBound...])  // "link:https://…"
            }
            if !w.lowercased().hasPrefix("http") {
                guard w.lowercased().hasPrefix("vm.tiktok.com/") || w.lowercased().hasPrefix("vt.tiktok.com/")
                    || w.lowercased().hasPrefix("www.tiktok.com/") || w.lowercased().hasPrefix("tiktok.com/") else { continue }
                w = "https://" + w
            }
            if let u = URL(string: w), let h = u.host, isTikTokHost(h) { return u }
        }
        return nil
    }

    /// tokchat://open?url=<encoded>  or  tokchat://messages
    public static func target(ofAppURL url: URL) -> URL? {
        guard url.scheme?.lowercased() == "tokchat" else { return nil }
        if url.host?.lowercased() == "messages" { return messagesURL }
        let c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if let s = c?.queryItems?.first(where: { $0.name == "url" })?.value, let u = URL(string: s) { return u }
        return nil
    }
}
