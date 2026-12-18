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
        _useEmbed = State(initialValue: false)  // the player shows photo posts too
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

    private func cancelReply() {
        replyFocused = false
        replyText = ""
        withAnimation(.snappy) { replying = false }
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

    /// Swipe up on the video to reply to the chat the video came from (no banner says so: the player stays clear).
    @ViewBuilder private var replyBar: some View {
        if reply != nil {
            if replying {
                HStack(alignment: .bottom, spacing: 10) {
                    Button(action: cancelReply) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                            .frame(width: 40, height: 40).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassCircle()
                    .accessibilityLabel("Cancel reply")
                    TextField("Reply to \(replyName)", text: $replyText, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($replyFocused)
                        .submitLabel(.send)
                        .onSubmit(sendReply)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .glassCapsule()
                    Button(action: sendReply) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
                    }
                    .disabled(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send reply")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.black)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    var body: some View {
        NavigationStack {
            PlayerWebView(url: useEmbed ? video.embedURL : video.playerURL,
                          initialMuted: Settings.shared.videosMuted,
                          onSwipeUp: swipeAction,
                          onFailed: { playerFailed = true }, onAction: handlePlayerTap,
                          onEdgeBack: { dismiss() },
                          onMutedChanged: { muted in
                              Settings.shared.videosMuted = muted
                              model.web.syncVideoMuted(muted)
                          }) { url in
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
        .onAppear {
            if !Settings.shared.videosMuted {
                AudioFocusManager.shared.beginPlayback(source: "player")
            }
        }
        .onDisappear { AudioFocusManager.shared.endPlayback(source: "player", immediate: true) }
    }
}

struct PlayerWebView: UIViewRepresentable {
    let url: URL
    var initialMuted: Bool = false
    var onSwipeUp: (@MainActor () -> Void)?
    var onFailed: (@MainActor () -> Void)?
    var onAction: (@MainActor (String, URL?) -> Void)?
    /// A swipe in from the left edge (closes the player).
    var onEdgeBack: (@MainActor () -> Void)?
    var onMutedChanged: (@MainActor (Bool) -> Void)?
    let onOpen: @MainActor (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onOpen: onOpen) }

    /// Runs in the player's frame. When TikTok's player fails it shows a carousel of other creators' videos (a feed
    /// by another name): links to any video but this one are hidden, and the failure is reported so the app can retry.
    static func frameGuard(initialMuted: Bool) -> String {
        let wantMuted = initialMuted ? "true" : "false"
        return #"""
    (() => {
      if (!/^\/(player|embed)\//.test(location.pathname)) return;
      const WANT_MUTED = __TC_WANT_MUTED__;
      const isEmbed = /^\/embed\//.test(location.pathname);
      const id = (location.pathname.match(/(\d{8,})/) || [])[1];
      // A press and hold on the player selects nothing (it showed Copy / Translate over the video).
      const noSelect = document.createElement('style');
      noSelect.textContent = '* { -webkit-user-select: none !important; user-select: none !important; -webkit-touch-callout: none !important; }';
      (document.head || document.documentElement).appendChild(noSelect);
      document.addEventListener('contextmenu', (e) => e.preventDefault(), true);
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

      // Pinch zoom on the video itself (driven by the app's pinch recognizer): everything else fades while zooming.
      let z = null;
      const zoomTarget = () => {
        const box = document.querySelector('[class*="EmbedPlayerContainer"]');
        if (box && !box.querySelector('a, button, [class*="ControlArea"]')) return box;
        const media = [...document.querySelectorAll('video, img, canvas')].map((el) => [el, el.getBoundingClientRect()])
          .filter(([, r]) => r.width > 80 && r.height > 80).sort((a, b) => b[1].width * b[1].height - a[1].width * a[1].height);
        if (!media.length) return null;
        const v = document.querySelector('[class*="EmbedPlayerVideoWrapper"]');
        return v || media[0][0];
      };
      window.__tcZoom = (phase, s, x, y) => {
        if (phase === 'begin') {
          if (z) return;
          const el = zoomTarget();
          if (!el) return;
          const faded = [];
          for (let a = el; a && a.parentElement && a !== document.body; a = a.parentElement) {
            for (const sib of a.parentElement.children) {
              if (sib === a || sib.contains(el) || /SCRIPT|STYLE/.test(sib.tagName)) continue;
              faded.push([sib, sib.style.opacity, sib.style.transition]);
              sib.style.transition = 'opacity .2s ease'; sib.style.opacity = '0';
            }
          }
          const r = el.getBoundingClientRect();
          z = { el, r, x0: x, y0: y, faded, prev: [el.style.transform, el.style.transformOrigin, el.style.transition] };
          el.style.transition = 'none'; el.style.transformOrigin = '0 0'; el.style.willChange = 'transform';
          return;
        }
        if (!z) return;
        const { el, r, x0, y0 } = z;
        if (phase === 'move') {
          const tx = x - r.left - s * (x0 - r.left), ty = y - r.top - s * (y0 - r.top);
          el.style.transform = 'translate(' + tx.toFixed(1) + 'px,' + ty.toFixed(1) + 'px) scale(' + s.toFixed(3) + ')';
          return;
        }
        const done = z; z = null;
        el.style.transition = 'transform .38s cubic-bezier(.2, .9, .3, 1.05)';
        el.style.transform = done.prev[0] || '';
        for (const [sib, op] of done.faded) sib.style.opacity = op;
        setTimeout(() => {
          if (z) return;
          el.style.transition = done.prev[2]; el.style.transformOrigin = done.prev[1]; el.style.willChange = '';
          for (const [sib, , tr] of done.faded) sib.style.transition = tr;
        }, 420);
      };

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

      // Report audible media state so TokChat holds `.playback` audio focus while playing and releases it
      // (resuming background music like YTP Music) when the video pauses or finishes.
      let lastAudio = null;
      const syncAudio = () => {
        const playing = [...document.querySelectorAll('video, audio')].some((el) => !el.paused && !el.ended && !el.muted && el.volume > 0);
        if (playing === lastAudio) return;
        lastAudio = playing;
        try { window.webkit.messageHandlers.tcplayer.postMessage({ audio: playing ? 'playing' : 'stopped' }); } catch (e) {}
      };
      for (const ev of ['play', 'playing', 'pause', 'ended', 'volumechange']) {
        document.addEventListener(ev, syncAudio, true);
      }

      // Fallback mute control for /embed/ pages (which don't expose the /player/v1/ x-tiktok-player postMessage API).
      if (isEmbed) {
        let embedApplied = false;
        let embedGraceUntil = 0;
        const applyEmbedMute = (el) => {
          if (!el || embedApplied) return;
          embedApplied = true;
          embedGraceUntil = Date.now() + 900;
          el.muted = WANT_MUTED;
          if (!WANT_MUTED && el.volume === 0) el.volume = 1;
          syncAudio();
        };
        document.addEventListener('play', (e) => {
          if (e.target && /^(VIDEO|AUDIO)$/.test(e.target.tagName)) applyEmbedMute(e.target);
        }, true);
        document.addEventListener('volumechange', (e) => {
          if (!embedApplied || Date.now() < embedGraceUntil) return;
          const el = e.target;
          if (!el || !/^(VIDEO|AUDIO)$/.test(el.tagName)) return;
          try { window.webkit.messageHandlers.tcplayer.postMessage({ muted: !!(el.muted || el.volume === 0) }); } catch (err) {}
        }, true);
      }
    })();
    """#.replacingOccurrences(of: "__TC_WANT_MUTED__", with: wantMuted)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = true
        config.userContentController.addUserScript(WKUserScript(source: Self.frameGuard(initialMuted: initialMuted), injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(WeakScriptHandler(context.coordinator), name: "tcplayer")
        context.coordinator.onFailed = onFailed
        context.coordinator.onAction = onAction
        context.coordinator.onMutedChanged = onMutedChanged
        context.coordinator.initialMuted = initialMuted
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
        context.coordinator.onEdgeBack = onEdgeBack
        let edge = UIScreenEdgePanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.edgePanned(_:)))
        edge.edges = .left
        wv.addGestureRecognizer(edge)
        // Pinch to zoom into the video itself (the page around it fades); it springs back when the fingers lift.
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
            wv.loadHTMLString(Self.framePage(url, muted: initialMuted), baseURL: Coordinator.frameBase)
        } else {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    static func framePage(_ url: URL, muted: Bool = false) -> String {
        let src = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        let wantMuted = muted ? "true" : "false"
        return """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
        <style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden; }
        iframe { position: fixed; inset: 0; width: 100%; height: 100%; border: 0; }</style></head>
        <body><iframe src="\(src)" allow="autoplay; fullscreen; picture-in-picture; encrypted-media" allowfullscreen></iframe>
        <script>
        window.__tcZoom = function () { try { var f = document.querySelector('iframe').contentWindow; return f.__tcZoom.apply(f, arguments); } catch (e) {} };
        (function () {
          var wantMuted = \(wantMuted);
          var applied = false;
          var graceUntil = 0;
          var lastReported = null;
          var post = function (msg) { try { window.webkit.messageHandlers.tcplayer.postMessage(msg); } catch (e) {} };
          var send = function (type, value) {
            try {
              var w = document.querySelector('iframe').contentWindow;
              w.postMessage({ 'x-tiktok-player': true, type: type, value: value === undefined ? null : value }, '*');
            } catch (e) {}
          };
          var applyDesired = function () {
            applied = true;
            graceUntil = Date.now() + 900;
            if (wantMuted) {
              send('mute');
            } else {
              send('unMute');
              send('changeVolume', 100);
            }
          };
          window.addEventListener('message', function (ev) {
            var d = ev.data;
            if (!d || !d['x-tiktok-player']) return;
            if (d.type === 'onPlayerReady') {
              applyDesired();
              setTimeout(function () {
                if (lastReported !== null && lastReported !== wantMuted && Date.now() <= graceUntil + 300) {
                  applyDesired();
                }
              }, 350);
              return;
            }
            if (d.type === 'onStateChange' && d.value === 1 && !applied) {
              applyDesired();
              return;
            }
            if (d.type === 'onMute') {
              var m = !!d.value;
              lastReported = m;
              if (!applied || Date.now() < graceUntil) {
                if (m !== wantMuted) applyDesired();
                return;
              }
              wantMuted = m;
              post({ muted: m });
            }
          });
        })();
        </script></body></html>
        """
    }

    func updateUIView(_ wv: WKWebView, context: Context) {}

    static func dismantleUIView(_ wv: WKWebView, coordinator: Coordinator) {
        wv.closeAllMediaPresentations(completionHandler: nil)
        wv.pauseAllMediaPlayback(completionHandler: nil)
        wv.stopLoading()
        wv.loadHTMLString("", baseURL: nil)
        wv.configuration.userContentController.removeScriptMessageHandler(forName: "tcplayer")
        AudioFocusManager.shared.endPlayback(source: "player", immediate: true)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate, WKScriptMessageHandler {
        let onOpen: @MainActor (URL) -> Void
        var onFailed: (@MainActor () -> Void)?
        var onAction: (@MainActor (String, URL?) -> Void)?
        var onMutedChanged: (@MainActor (Bool) -> Void)?
        var initialMuted = false
        private var retried = false

        /// The player failed: reload it once (it's usually a passing hiccup), then let the sheet say so.
        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            if let d = message.body as? [String: Any], let muted = d["muted"] as? Bool {
                initialMuted = muted
                onMutedChanged?(muted)
                if muted {
                    AudioFocusManager.shared.endPlayback(source: "player", immediate: false)
                } else {
                    AudioFocusManager.shared.beginPlayback(source: "player")
                }
                return
            }
            if let d = message.body as? [String: Any], let audio = d["audio"] as? String {
                if audio == "playing" {
                    AudioFocusManager.shared.beginPlayback(source: "player")
                } else {
                    AudioFocusManager.shared.endPlayback(source: "player", immediate: false)
                }
                return
            }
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
                    wv.loadHTMLString(PlayerWebView.framePage(home, muted: initialMuted), baseURL: Self.frameBase)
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

        var onEdgeBack: (@MainActor () -> Void)?
        @objc func edgePanned(_ g: UIScreenEdgePanGestureRecognizer) {
            guard g.state == .ended, let v = g.view else { return }
            if g.translation(in: v).x > 70 || g.velocity(in: v).x > 400 { onEdgeBack?() }
        }

        /// Zooms the video (not the page around it) about the pinch, following the fingers; it springs back on
        /// release. The page does the drawing (PlayerWebView.frameGuard's __tcZoom), in page coordinates.
        @objc func pinched(_ g: UIPinchGestureRecognizer) {
            guard let wv = g.view as? WKWebView else { return }
            let p = g.location(in: wv)
            let phase: String
            switch g.state {
            case .began: phase = "begin"
            case .changed: guard g.numberOfTouches >= 2 else { return }; phase = "move"
            default: phase = "end"
            }
            let s = min(max(g.scale, 1), 5)
            wv.evaluateJavaScript("window.__tcZoom && window.__tcZoom('\(phase)', \(s), \(p.x), \(p.y))")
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
