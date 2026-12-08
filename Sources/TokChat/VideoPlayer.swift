#if os(iOS)
import SwiftUI
import TokChatCore
import UIKit
import WebKit

/// One linked video (or photo post) in TikTok's embed player. No feed, no swiping to the next one.
struct VideoPlayerSheet: View {
    let video: VideoLink
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var useEmbed: Bool

    init(video: VideoLink) {
        self.video = video
        _useEmbed = State(initialValue: video.kind == .photo)
    }

    var body: some View {
        NavigationStack {
            PlayerWebView(url: useEmbed ? video.embedURL : video.playerURL) { url in
                // A tap on a creator, sound or "watch on TikTok" link: close and route it in the main view.
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    model.web.open(url)
                }
            }
            .id(useEmbed)
            .ignoresSafeArea(edges: .bottom)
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
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let onOpen: @MainActor (URL) -> Void
        var home: URL?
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
