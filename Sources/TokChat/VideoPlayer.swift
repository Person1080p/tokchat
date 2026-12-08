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
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 18)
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
            PlayerWebView(url: useEmbed ? video.embedURL : video.playerURL, onSwipeUp: swipeAction) { url in
                // A tap on a creator, sound or "watch on TikTok" link: close and route it in the main view.
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    model.web.open(url)
                }
            }
            .id(useEmbed)
            .ignoresSafeArea(edges: replying ? Edge.Set() : Edge.Set.bottom)
            .overlay(alignment: .bottom) { if !replying { replyBar } }
            .safeAreaInset(edge: .bottom, spacing: 0) { if replying { replyBar } }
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
    }
}

struct PlayerWebView: UIViewRepresentable {
    let url: URL
    var onSwipeUp: (@MainActor () -> Void)?
    let onOpen: @MainActor (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onOpen: onOpen) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = true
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
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden; }
        iframe { position: fixed; inset: 0; width: 100%; height: 100%; border: 0; }</style></head>
        <body><iframe src="\(src)" allow="autoplay; fullscreen; picture-in-picture; encrypted-media" allowfullscreen></iframe></body></html>
        """
    }

    func updateUIView(_ wv: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
        let onOpen: @MainActor (URL) -> Void
        var onSwipeUp: (@MainActor () -> Void)?
        var home: URL?

        @objc func swiped() { onSwipeUp?() }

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
