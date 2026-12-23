#if os(iOS)
import Combine
import Foundation
import os
import TokChatCore
import UIKit
import WebKit

let log = Logger(subsystem: "com.tokchat.app", category: "web")

/// Owns the one WKWebView that shows tiktok.com and enforces the routing rules:
/// feeds → messages, videos → the single-video player, short links → resolved, other sites → Safari.
@MainActor
final class WebController: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    /// TikTok serves its messages page only to desktop browsers, so the app presents itself as Safari on a Mac.
    nonisolated static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    let webView: WKWebView
    weak var model: AppModel?
    private var bag = Set<AnyCancellable>()
    /// A short link that already failed to resolve natively: let it load once, the redirect is then routed.
    private var allowOnce: URL?
    private var lastFeedRedirect = Date.distantPast
    private var lastMessagesLoad = Date.distantPast
    /// The on-screen container that animates between the chat list and a chat.
    weak var container: MainWebContainer?
    /// Bottom insets for the page (CSS px): under the floating tab bar (list), above the home indicator (chat).
    private var insets = (list: CGFloat(0), chat: CGFloat(0))

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()  // persistent: stays signed in
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsPictureInPictureMediaPlayback = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        AudioFocusManager.shared.mainWebView = webView
        webView.customUserAgent = Self.desktopUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        config.userContentController.add(WeakScriptHandler(self), name: "tokchat")
        installScripts()
        #if targetEnvironment(simulator)
        startDebugBridge()
        #endif

        webView.publisher(for: \.url)
            .receive(on: RunLoop.main)
            .sink { [weak self] url in self?.urlChanged(url) }
            .store(in: &bag)
        webView.publisher(for: \.canGoBack)
            .receive(on: RunLoop.main)
            .sink { [weak self] v in self?.model?.canGoBack = v }
            .store(in: &bag)
        webView.publisher(for: \.estimatedProgress)
            .receive(on: RunLoop.main)
            .sink { [weak self] v in self?.model?.progress = v }
            .store(in: &bag)
        webView.publisher(for: \.isLoading)
            .receive(on: RunLoop.main)
            .sink { [weak self] v in self?.model?.isLoading = v }
            .store(in: &bag)
    }

    #if targetEnvironment(simulator)
    /// The open video player's web view: tc-eval.js that starts with `//player` runs there.
    static weak var debugPlayer: WKWebView?

    /// Simulator only: runs Documents/tc-eval.js in the page (as an async function body) and writes the result,
    /// or the error, to Documents/tc-eval.out. Lets scripts on the host inspect a signed-in page.
    private func startDebugBridge() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let inFile = docs.appendingPathComponent("tc-eval.js"), outFile = docs.appendingPathComponent("tc-eval.out")
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let js = try? String(contentsOf: inFile, encoding: .utf8) else { return }
                try? FileManager.default.removeItem(at: inFile)
                let target = js.hasPrefix("//player") ? (Self.debugPlayer ?? self.webView) : self.webView
                target.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { result in
                    let text: String
                    switch result {
                    case .success(let v): text = "\(v)"
                    case .failure(let e): text = "ERROR \(e)"
                    }
                    try? text.write(to: outFile, atomically: true, encoding: .utf8)
                }
            }
        }
    }
    #endif

    // MARK: Settings

    func installScripts() {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        let s = Settings.shared
        let opts = WebScripts.Options(phoneLayout: s.layout == .phone, layoutFixes: s.layoutFixes, videosMuted: s.videosMuted)
        ucc.addUserScript(WKUserScript(source: WebScripts.bootstrap(opts), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView.configuration.defaultWebpagePreferences.preferredContentMode = s.layout == .phone ? .mobile : .desktop
    }

    func syncVideoMuted(_ muted: Bool) {
        webView.evaluateJavaScript("window.__tokchat && window.__tokchat.setMuted && window.__tokchat.setMuted(\(muted ? "true" : "false"))")
    }

    // MARK: Navigation commands

    func load(_ url: URL) {
        log.info("load \(url.absoluteString, privacy: .public)")
        if Router.route(url) == .messages { lastMessagesLoad = Date() }
        webView.load(URLRequest(url: url))
    }

    func goMessages() {
        if model?.onMessages == true {
            if model?.chatOpen == true { showChatList() } else { webView.reload() }
        } else {
            load(Router.messagesURL)
        }
    }

    /// Back to the chat list, sliding the chat away.
    func showChatList() {
        if model?.chatOpen == true, let container {
            container.closeChat { [weak self] in self?.showChatListNow() }
        } else {
            showChatListNow()
        }
    }

    func showChatListNow() {
        webView.evaluateJavaScript("window.__tokchat && window.__tokchat.showList()")
    }

    /// A swipe back that didn't go far enough: the chat it started from shows again.
    func reopenChat() {
        webView.evaluateJavaScript("window.__tokchat && window.__tokchat.relayout()")
    }

    /// Reconciles layout/restore/daily-limit state after returning from background or dismissing a sheet.
    func syncLayout() {
        webView.evaluateJavaScript("window.__tokchat && window.__tokchat.sync()")
    }

    func setInsets(list: CGFloat, chat: CGFloat) {
        guard insets.list != list || insets.chat != chat else { return }
        insets = (list, chat)
        applyInsets()
    }

    private func applyInsets() {
        let js = "document.documentElement.style.setProperty('--tc-list-bottom', '\(Int(insets.list))px');" +
            "document.documentElement.style.setProperty('--tc-chat-bottom', '\(Int(insets.chat))px');"
        webView.evaluateJavaScript(js)
    }

    func back() {
        if model?.chatOpen == true { showChatList() } else if webView.canGoBack { webView.goBack() } else { load(Router.messagesURL) }
    }

    /// The open chat a video was opened from (nil when it wasn't opened from a chat).
    func replyContext() async -> ReplyContext? {
        let js = "return window.__tokchat ? window.__tokchat.replyInfo() : null"
        guard let r = try? await webView.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page),
              let d = r as? [String: Any] else { return nil }
        return ReplyContext(name: d["name"] as? String ?? "", quoted: d["quoted"] as? Bool ?? false)
    }

    /// Sends a reply in the open chat: "sent", "typed" (left in the composer), "no-editor" or "no-chat".
    func reply(_ text: String, quote: Bool) async -> String {
        let js = "return window.__tokchat ? await window.__tokchat.reply(text, quote) : 'no-chat'"
        let r = try? await webView.callAsyncJavaScript(js, arguments: ["text": text, "quote": quote], in: nil, contentWorld: .page)
        return r as? String ?? "no-chat"
    }

    /// Opens a conversation by DOM row id or `data-conv-id` key (returns true if its row is on the page).
    func openConversation(_ id: String, convKey: String = "") async -> Bool {
        let js = "return window.__tokchat ? window.__tokchat.openConversation(id, convKey) : false"
        return (try? await webView.callAsyncJavaScript(js, arguments: ["id": id, "convKey": convKey], in: nil, contentWorld: .page)) as? Bool ?? false
    }

    /// Syncs the native cached list's scroll offset onto the live web list scroller on handoff.
    func setListScrollTop(_ y: CGFloat) {
        let top = max(0, Int(y.rounded()))
        webView.evaluateJavaScript("window.__tokchat && window.__tokchat.setListScrollTop && window.__tokchat.setListScrollTop(\(top))")
    }

    /// GET a TikTok API path from the page (signed-in session, TikTok's own request signing) and parse the JSON.
    func fetchJSON(_ path: String) async -> [String: Any]? {
        let js = "const r = await fetch(path, { credentials: 'include' }); return r.ok ? await r.text() : ''"
        guard let text = (try? await webView.callAsyncJavaScript(js, arguments: ["path": path], in: nil, contentWorld: .page)) as? String,
              let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    func diagnostics() async -> String {
        let native = "app \(AppInfo.versionLine)\nios \(UIDevice.current.systemVersion) layout \(Settings.shared.layout.rawValue) fixes \(Settings.shared.layoutFixes)\n"
        let page = (try? await webView.evaluateJavaScript("window.__tokchat ? window.__tokchat.diag() : 'scripts not loaded'")) as? String
        return native + (page ?? "no page")
    }

    /// Opens anything: a tokchat:// link, a TikTok link, pasted text with a link in it.
    func open(_ url: URL, fromUser: Bool = true) {
        switch Router.route(url) {
        case .video(let v): model?.play(v)
        case .shortLink(let u): resolveShortLink(u)
        case .blockedFeed: feedBlocked(redirect: webView.url == nil)
        case .messages, .tiktok, .auth: load(url)
        case .external(let u): UIApplication.shared.open(u)
        case .passThrough: break
        }
    }

    // MARK: Routing

    private func feedBlocked(redirect: Bool) {
        model?.toast("For You is off in TokChat")
        if redirect {
            // Debounce: TikTok sometimes replaceState()s twice in a row on its way to the feed.
            guard Date().timeIntervalSince(lastFeedRedirect) > 1 else { return }
            lastFeedRedirect = Date()
            // Signed out, tiktok.com/messages bounces to the feed: send that bounce to the login page instead.
            if Date().timeIntervalSince(lastMessagesLoad) < 8 {
                log.info("messages bounced to the feed: showing login")
                lastMessagesLoad = .distantPast
                load(Router.loginURL)
            } else {
                load(Router.messagesURL)
            }
        }
    }

    /// Watches in-page (pushState) navigation, which the navigation delegate never sees.
    private func urlChanged(_ url: URL?) {
        guard let url else { return }
        model?.onMessages = Router.route(url) == .messages
        model?.handleStateChange()
        switch Router.route(url) {
        case .blockedFeed:
            log.info("feed reached in-page: \(url.absoluteString, privacy: .public)")
            feedBlocked(redirect: true)
        case .video(let v):
            log.info("video reached in-page: \(url.absoluteString, privacy: .public)")
            model?.play(v)
            if webView.canGoBack { webView.goBack() } else { load(Router.messagesURL) }
        default:
            break
        }
    }

    private func resolveShortLink(_ url: URL) {
        Task {
            if let final = await ShortLinkResolver.resolve(url) {
                log.info("short link \(url.absoluteString, privacy: .public) -> \(final.absoluteString, privacy: .public)")
                if case .shortLink = Router.route(final) {
                    allowOnce = url
                    load(url)
                } else {
                    open(final)
                }
            } else {
                // Let the web view follow the redirect itself; the redirect target is routed in decidePolicyFor.
                allowOnce = url
                load(url)
            }
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        guard let url = action.request.url else { return (.allow, preferences) }
        // Subframes (captcha, embeds, login widgets) are TikTok's business.
        if let frame = action.targetFrame, !frame.isMainFrame { return (.allow, preferences) }
        if url == allowOnce {
            allowOnce = nil
            return (.allow, preferences)
        }
        switch Router.route(url) {
        case .messages, .tiktok, .auth, .passThrough:
            return (.allow, preferences)
        case .blockedFeed:
            log.info("feed navigation cancelled: \(url.absoluteString, privacy: .public)")
            // Nothing on screen yet (first launch, or the login redirect): go to messages instead.
            feedBlocked(redirect: true)
            return (.cancel, preferences)
        case .video(let v):
            model?.play(v)
            return (.cancel, preferences)
        case .shortLink(let u):
            resolveShortLink(u)
            return (.cancel, preferences)
        case .external(let u):
            // Only a tap opens Safari; scripted redirects to other sites are dropped.
            if action.navigationType == .linkActivated { _ = await UIApplication.shared.open(u) }
            return (.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        model?.loadError = nil
        if let url = webView.url { model?.onMessages = Router.route(url) == .messages }
        applyInsets()
        model?.handleDidFinishLoad()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        guard e.code != NSURLErrorCancelled, !(e.domain == "WebKitErrorDomain" && e.code == 102) else { return }
        log.error("load failed: \(e.localizedDescription, privacy: .public)")
        model?.loadError = e.localizedDescription
        model?.handleStateChange()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        log.error("web content process terminated, reloading")
        // iOS ended the page (usually while the app was in the background): the saved chat list covers the reload.
        model?.coverWithSnapshot()
        webView.reload()
    }

    // MARK: WKUIDelegate (window.open / target=_blank, alerts)

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = action.request.url
        let route = url.map(Router.route) ?? .passThrough
        let isLoginPage: Bool = {
            guard let p = url?.path.lowercased() else { return false }
            return p.contains("login") || p.contains("passport") || p.contains("oauth") || p.contains("/auth")
        }()
        switch route {
        case .auth, .passThrough:
            return makePopup(configuration)  // Google / Apple / Facebook sign-in, or about:blank before it
        case .tiktok, .messages:
            if isLoginPage { return makePopup(configuration) }
            if let url { load(url) }
            return nil
        case .video(let v): model?.play(v)
        case .shortLink(let u): resolveShortLink(u)
        case .blockedFeed: feedBlocked(redirect: false)
        case .external(let u): UIApplication.shared.open(u)
        }
        return nil
    }

    private func makePopup(_ configuration: WKWebViewConfiguration) -> WKWebView {
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.customUserAgent = Self.desktopUserAgent
        popup.uiDelegate = self
        popup.navigationDelegate = PopupNavigationDelegate.shared
        model?.popup = PopupWindow(webView: popup)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if model?.popup?.webView === webView { model?.popup = nil }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        _ = await model?.alert(message, confirm: false)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await model?.alert(message, confirm: true) ?? false
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        Router.isTikTokHost(origin.host) ? .prompt : .deny
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "link":
            if let s = body["url"] as? String, let url = URL(string: s) {
                log.info("link tap \(s, privacy: .public)")
                open(url)
            }
        case "convs":
            let raw = body["items"] as? [[String: Any]] ?? []
            let prevById = Dictionary((model?.cachedChats ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var convs: [Conversation] = []
            var cached: [CachedChat] = []
            var avatars: [String: String] = [:]
            convs.reserveCapacity(raw.count)
            cached.reserveCapacity(raw.count)
            for d in raw {
                guard let id = d["id"] as? String, !id.isEmpty else { continue }
                let prev = prevById[id]
                let rawName = d["name"] as? String ?? ""
                let name = rawName.isEmpty ? (prev?.name ?? "") : rawName
                let preview = d["preview"] as? String ?? ""
                let rawConvKey = d["convKey"] as? String ?? ""
                let convKey = rawConvKey.isEmpty ? (prev?.convKey ?? "") : rawConvKey
                let time = d["time"] as? String ?? ""
                let unread = d["unread"] as? Bool ?? false
                convs.append(Conversation(id: id, name: name, preview: preview))
                cached.append(CachedChat(id: id, convKey: convKey, name: name, preview: preview, time: time, unread: unread))
                if let av = d["avatar"] as? String, !av.isEmpty {
                    avatars[id] = av
                }
            }
            ChatWatcher.shared.update(convs)
            if !cached.isEmpty && (cached.contains { !$0.name.isEmpty } || (model?.cachedChats.isEmpty ?? true)) {
                ChatListCache.save(cached, avatars: avatars)
                model?.cachedChats = cached
            }
        case "opening":
            // A chat row was tapped: the container pictures the list before the page switches to the chat.
            // Skip the webView snapshot transition while the native cached list is covering the page.
            let go = { [weak self] in _ = self?.webView.evaluateJavaScript("window.__tokchat && window.__tokchat.go()") }
            if model?.showCachedList == true {
                go()
            } else if let container {
                container.chatWillOpen(go: go)
            } else {
                go()
            }
        case "state":
            model?.onMessages = body["messages"] as? Bool ?? false
            let open = body["chatOpen"] as? Bool ?? false
            model?.chatOpen = open
            // In a chat, a swipe from the left edge goes back to the list (the container's); elsewhere it's web history.
            webView.allowsBackForwardNavigationGestures = !open
            container?.pageState(chatOpen: open)
            applyInsets()
            model?.listReady = body["listReady"] as? Bool ?? false
            model?.handleStateChange()
        case "haptic":
            // A message swiped far enough to reply to it (light), or held for its menu (medium).
            UIImpactFeedbackGenerator(style: body["style"] as? String == "medium" ? .medium : .light).impactOccurred()
        case "copy":
            // From the message menu: the message's text or its video's link.
            if let text = body["text"] as? String, !text.isEmpty {
                UIPasteboard.general.string = text
                model?.toast(body["what"] as? String ?? "Copied")
            }
        case "limitPassed":
            log.info("passed TikTok's daily limit screen")
        case "media":
            let playing = body["playing"] as? Bool ?? false
            if playing {
                AudioFocusManager.shared.beginPlayback(source: "chat")
            } else {
                AudioFocusManager.shared.endPlayback(source: "chat", immediate: false)
            }
        case "mute":
            if let muted = body["muted"] as? Bool {
                Settings.shared.videosMuted = muted
            }
        default:
            break
        }
    }
}

/// The popup (sign-in) windows follow whatever the provider does.
@MainActor
final class PopupNavigationDelegate: NSObject, WKNavigationDelegate {
    static let shared = PopupNavigationDelegate()
}

/// WKUserContentController retains its handlers; this breaks the cycle.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}

enum ShortLinkResolver {
    /// Follows vm.tiktok.com / vt.tiktok.com / tiktok.com/t/ redirects to the post they point at.
    static func resolve(_ url: URL) async -> URL? {
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "GET"
        req.setValue(WebController.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let final = response.url, final != url else { return nil }
            return final
        } catch {
            return nil
        }
    }
}
#endif
