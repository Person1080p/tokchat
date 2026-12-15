#if os(iOS)
import SwiftUI
import TokChatCore
import UIKit
import WebKit

/// One linked video (or photo post) in TikTok's embed player. No feed, no swiping to the next one.
struct VideoPlayerSheet: View {
    let video: VideoLink
    let reply: ReplyContext?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var useEmbed: Bool
    @State private var replying = false
    @State private var playerFailed = false
    @State private var showComments = false
    @State private var attempt = 0
    @State private var replyText = ""
    @FocusState private var replyFocused: Bool

    init(video: VideoLink, reply: ReplyContext? = nil) {
        self.video = video
        self.reply = reply
        _useEmbed = State(initialValue: video.kind == .photo)
    }

    private var replyName: String {
        guard let n = reply?.name, !n.isEmpty else { return "chat" }
        return n
    }

    private func startReply() {
        guard reply != nil, !replying else { return }
        withAnimation(.snappy) { replying = true }
        replyFocused = true
    }

    private func sendReply() {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let reply else { return }
        replyFocused = false
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            await model.sendReply(text, quote: reply.quoted)
        }
    }

    /// A tap on one of the player's own buttons (see PlayerWebView.frameGuard).
    private func handlePlayerTap(_ action: String, _ href: URL?) {
        switch action {
        case "comments": showComments = true
        case "share":
            UIPasteboard.general.url = video.shareURL
            model.toast("Link copied")
        case "like": model.toast("Liking isn't available in the player")
        case "profile":
            if let href {
                dismiss()
                Task { try? await Task.sleep(for: .milliseconds(450)); model.web.open(href) }
            }
        default: break
        }
    }

    private var swipeAction: (@MainActor () -> Void)? {
        guard reply != nil else { return nil }
        return { startReply() }
    }

    /// Swipe up (on the video or this strip) to reply to the chat the video came from.
    @ViewBuilder private var replyBar: some View {
        if reply != nil {
            if replying {
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("Reply to \(replyName)", text: $replyText, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($replyFocused)
                        .submitLabel(.send)
                        .onSubmit(sendReply)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 20))
                    Button(action: sendReply) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
                    }
                    .disabled(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send reply")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.black.opacity(0.85))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Label("Swipe up to reply to \(replyName)", systemImage: "chevron.up")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(Color.black)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 8).onEnded { v in
                        if v.translation.height < -24 { startReply() }
                    })
                    .onTapGesture(perform: startReply)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { startReply() }
            }
        }
    }

    var body: some View {
        NavigationStack {
            PlayerWebView(url: useEmbed ? video.embedURL : video.playerURL, onSwipeUp: swipeAction,
                          onFailed: { playerFailed = true }, onAction: handlePlayerTap) { url in
                // A tap on a creator, sound or "watch on TikTok" link: close and route it in the main view.
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    model.web.open(url)
                }
            }
            .id("\(useEmbed)-\(attempt)")
            .overlay {
                if playerFailed {
                    ContentUnavailableView {
                        Label("Couldn't play this video", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("TikTok's player didn't load it. Try again in a moment.")
                    } actions: {
                        Button("Try again") { playerFailed = false; attempt += 1 }
                            .buttonStyle(.borderedProminent)
                        Button(useEmbed ? "Use the video player" : "Use the embed view") {
                            playerFailed = false; useEmbed.toggle()
                        }
                    }
                    .background(Color.black)
                }
            }
            // The player stays above the home indicator (its seek bar and buttons are at its very bottom), and the
            // reply strip sits below it rather than over those controls.
            .safeAreaInset(edge: .bottom, spacing: 0) { replyBar }
            .background(Color.black)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
                ToolbarItem(placement: .principal) {
                    Text(video.kind == .photo ? "Photo" : "Video").font(.headline)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    ShareLink(item: video.shareURL) { Image(systemName: "square.and.arrow.up") }
                    Menu {
                        Button {
                            useEmbed.toggle()
                        } label: {
                            Label(useEmbed ? "Use the video player" : "Use the embed view (if it won't play)",
                                  systemImage: "arrow.triangle.2.circlepath")
                        }
                        Button {
                            UIPasteboard.general.url = video.shareURL
                            model.toast("Link copied")
                        } label: {
                            Label("Copy link", systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .presentationBackground(.black)
        .sheet(isPresented: $showComments) { CommentsSheet(videoID: video.id) }
    }
}

struct PlayerWebView: UIViewRepresentable {
    let url: URL
    var onSwipeUp: (@MainActor () -> Void)?
    var onFailed: (@MainActor () -> Void)?
    var onAction: (@MainActor (String, URL?) -> Void)?
    let onOpen: @MainActor (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onOpen: onOpen) }

    /// Runs in the player's frame. When TikTok's player fails it shows a carousel of other creators' videos (a feed
    /// by another name): links to any video but this one are hidden, and the failure is reported so the app can retry.
    static let frameGuard = #"""
    (() => {
      if (!/^\/(player|embed)\//.test(location.pathname)) return;
      const id = (location.pathname.match(/(\d{8,})/) || [])[1];
      let reported = false;
      const otherVideo = (a) => {
        const h = decodeURIComponent(decodeURIComponent(a.href || ''));
        const m = h.match(/(?:video|aweme\/detail)\/(\d{8,})/);
        return !!m && m[1] !== id;
      };
      const check = () => {
        const others = [...document.querySelectorAll('a[href]')].filter(otherVideo);
        if (others.length) {
          let anc = others[0];
          while (anc && !others.every((a) => anc.contains(a))) anc = anc.parentElement;
          const target = anc && anc !== document.body && anc !== document.documentElement ? [anc] : others;
          target.forEach((el) => el.style.setProperty('display', 'none', 'important'));
        }
        const text = document.body ? document.body.innerText : '';
        if (!reported && /Player error|error occurred with the video player/i.test(text)) {
          reported = true;
          try { window.webkit.messageHandlers.tcplayer.postMessage('error'); } catch (e) {}
        }
      };
      new MutationObserver(check).observe(document, { childList: true, subtree: true });
      document.addEventListener('DOMContentLoaded', check);

      // TikTok lays invisible "open in the app" links over the player's buttons (comments, like, share...). Taps on
      // any link are decided here: comments open TokChat's comments view; nothing ever opens the TikTok app.
      const appLink = (a) => /tiktokv\.com|onelink\.me|^snssdk/i.test(a.href || '') || a.classList.contains('matrix-smart-wrapper');
      document.addEventListener('click', (e) => {
        const a = e.target && e.target.closest && e.target.closest('a[href]');
        if (!a) return;
        e.preventDefault(); e.stopImmediatePropagation();
        let label = a.getAttribute('aria-label') || '', href = a.href || '';
        if (appLink(a) && !label) {
          const under = document.elementsFromPoint(e.clientX, e.clientY)
            .map((el) => el.closest && el.closest('a[aria-label], button[aria-label]')).find((el) => el && !appLink(el));
          if (under) { label = under.getAttribute('aria-label') || ''; href = under.href || ''; }
        }
        const action = /^comment/i.test(label) ? 'comments' : /^like/i.test(label) ? 'like' : /^share/i.test(label) ? 'share'
          : /profile/i.test(label) ? 'profile' : 'none';
        try { window.webkit.messageHandlers.tcplayer.postMessage({ action, label, href: appLink({ href, classList: { contains: () => false } }) ? '' : href }); } catch (err) {}
      }, true);
    })();
    """#

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = true
        config.userContentController.addUserScript(WKUserScript(source: Self.frameGuard, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(context.coordinator, name: "tcplayer")
        context.coordinator.onFailed = onFailed
        context.coordinator.onAction = onAction
        config.userContentController.addUserScript(WKUserScript(
            source: "document.documentElement.style.background = '#000'; addEventListener('DOMContentLoaded', () => { document.body.style.background = '#000'; });",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let wv = WKWebView(frame: .zero, configuration: config)
        // The same desktop Safari identity as the main view (and its cookies), so TikTok treats both alike.
        wv.customUserAgent = WebController.desktopUserAgent
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        wv.scrollView.bounces = false
        if onSwipeUp != nil {
            context.coordinator.onSwipeUp = onSwipeUp
            let swipe = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swiped))
            swipe.direction = .up
            swipe.delegate = context.coordinator
            wv.addGestureRecognizer(swipe)
        }
        // Pinch to zoom into the video; it springs back when the fingers lift. (The page itself doesn't zoom.)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinched(_:)))
        pinch.delegate = context.coordinator
        pinch.cancelsTouchesInView = false
        wv.addGestureRecognizer(pinch)
        context.coordinator.home = url
        #if targetEnvironment(simulator)
        WebController.debugPlayer = wv
        #endif
        if url.path.lowercased().hasPrefix("/player/") {
            // Opened as a page of its own, TikTok's player now answers "rate limited" and shows a "Watch this video
            // on TikTok" app promo. Embedded in an iframe, the way websites use it, it plays.
            wv.loadHTMLString(Self.framePage(url), baseURL: Coordinator.frameBase)
        } else {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    static func framePage(_ url: URL) -> String {
        let src = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        return """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
        <style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden; }
        iframe { position: fixed; inset: 0; width: 100%; height: 100%; border: 0; }</style></head>
        <body><iframe src="\(src)" allow="autoplay; fullscreen; picture-in-picture; encrypted-media" allowfullscreen></iframe></body></html>
        """
    }

    func updateUIView(_ wv: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate, WKScriptMessageHandler {
        let onOpen: @MainActor (URL) -> Void
        var onFailed: (@MainActor () -> Void)?
        var onAction: (@MainActor (String, URL?) -> Void)?
        private var retried = false

        /// The player failed: reload it once (it's usually a passing hiccup), then let the sheet say so.
        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            if let d = message.body as? [String: Any], let action = d["action"] as? String {
                let href = (d["href"] as? String).flatMap(URL.init(string:))
                log.info("player tap: \(action, privacy: .public) (\(d["label"] as? String ?? "", privacy: .public))")
                onAction?(action, href)
                return
            }
            guard let wv = message.webView, let home else { return }
            log.info("player error (retried \(self.retried))")
            if !retried {
                retried = true
                if home.path.lowercased().hasPrefix("/player/") {
                    wv.loadHTMLString(PlayerWebView.framePage(home), baseURL: Self.frameBase)
                } else {
                    wv.load(URLRequest(url: home))
                }
            } else {
                onFailed?()
            }
        }
        var onSwipeUp: (@MainActor () -> Void)?
        var home: URL?

        @objc func swiped() { onSwipeUp?() }

        private var pinchStart = CGPoint.zero
        /// Zooms the whole player view about the pinch, following the fingers; back to normal size on release.
        @objc func pinched(_ g: UIPinchGestureRecognizer) {
            guard let v = g.view, let host = v.superview else { return }
            switch g.state {
            case .began:
                pinchStart = g.location(in: host)
                v.layer.zPosition = 1
            case .changed:
                guard g.numberOfTouches >= 2 else { return }
                let s = min(max(g.scale, 1), 5)
                let p = g.location(in: host), c = CGPoint(x: v.center.x, y: v.center.y)
                let t = CGPoint(x: p.x - c.x - s * (pinchStart.x - c.x), y: p.y - c.y - s * (pinchStart.y - c.y))
                v.transform = CGAffineTransform(translationX: t.x, y: t.y).scaledBy(x: s, y: s)
            default:
                UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
                    v.transform = .identity
                } completion: { _ in v.layer.zPosition = 0 }
            }
        }

        // The player keeps its own taps and scrubbing; the swipe is recognized alongside them.
        nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        /// The base URL of the page that frames the player (so it is loaded with a tiktok.com referrer).
        static let frameBase = URL(string: "https://www.tiktok.com/")!
        init(onOpen: @escaping @MainActor (URL) -> Void) { self.onOpen = onOpen }

        static func isPlayerPage(_ url: URL) -> Bool {
            guard let h = url.host, Router.isTikTokHost(h) else { return false }
            let p = url.path.lowercased()
            return p.hasPrefix("/player/") || p.hasPrefix("/embed/")
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
            guard let url = action.request.url else { return (.allow, preferences) }
            if let f = action.targetFrame, !f.isMainFrame { return (.allow, preferences) }
            if Self.isPlayerPage(url) || url.scheme == "about" { return (.allow, preferences) }
            if url == Self.frameBase && action.navigationType == .other { return (.allow, preferences) }  // the frame page
            // "Open in the TikTok app" links (app redirects, onelink, the app's own scheme) are never followed.
            let host = url.host?.lowercased() ?? ""
            if host.hasSuffix("tiktokv.com") || host.hasSuffix("onelink.me") || (url.scheme ?? "").hasPrefix("snssdk") {
                log.info("player: app link dropped")
                return (.cancel, preferences)
            }
            if action.navigationType == .linkActivated {
                onOpen(url)
            }
            log.info("player blocked navigation to \(url.absoluteString, privacy: .public)")
            return (.cancel, preferences)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, url.scheme?.hasPrefix("http") == true { onOpen(url) }
            return nil
        }
    }
}
#endif
