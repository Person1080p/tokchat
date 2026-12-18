#if os(iOS)
import Foundation
import Observation
import SwiftUI
import TokChatCore
import UIKit
import WebKit

@MainActor
@Observable
final class AppModel {
    @ObservationIgnored let web = WebController()

    var canGoBack = false
    var isLoading = false
    var progress: Double = 0
    var onMessages = false
    var chatOpen = false
    /// The chat list is on screen with names (TikTok's or remembered ones).
    var listReady = false
    /// Cached conversation rows shown as an interactive list while the live page loads underneath.
    var cachedChats: [CachedChat] = ChatListCache.load()
    /// Whether the interactive cached chat list is currently active over the live web view.
    var showCachedList = false
    /// Keeps CachedChatListView mounted briefly while its opacity fades out (hit-testing turns off immediately).
    var cachedListMounted = false
    /// A row tapped in the cached chat list while the live page is still loading.
    var pendingChat: CachedChat?
    /// Vertical scroll position of the cached chat list, synced onto the live web list on handoff.
    var cachedScrollY: CGFloat = 0
    /// Waiting for the live chat list (a loading bar shows, over the cached list if there is one).
    var covering = false
    var loadError: String?

    var playing: PlayingVideo?
    var popup: PopupWindow?
    var toastText: String?
    var pendingAlert: PendingAlert?
    var showSettings = false
    var showSearch = false

    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var coverTask: Task<Void, Never>?
    @ObservationIgnored private var finishFallbackTask: Task<Void, Never>?
    @ObservationIgnored private var pendingOpenTask: Task<Void, Never>?
    @ObservationIgnored private var unmountTask: Task<Void, Never>?
    @ObservationIgnored private var openedPendingChat = false
    @ObservationIgnored private var started = false

    init() {
        web.model = self
        ChatWatcher.shared.model = self
    }

    /// A tapped message notification: show that conversation.
    func openConversation(_ id: String?) {
        showSettings = false
        showSearch = false
        playing = nil
        Task {
            if !onMessages {
                web.load(Router.messagesURL)
                try? await Task.sleep(for: .seconds(3))
            }
            guard let id else { return }
            for _ in 0..<10 {
                if await web.openConversation(id) { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Shows the interactive cached chat list until the live list is ready (or another screen appears), at most 12 s.
    func coverWithSnapshot() {
        guard !chatOpen, playing == nil else { return }
        if cachedChats.isEmpty { cachedChats = ChatListCache.load() }
        listReady = false
        covering = true
        pendingChat = nil
        openedPendingChat = false
        cachedScrollY = 0
        unmountTask?.cancel()
        unmountTask = nil
        let hasCache = !cachedChats.isEmpty
        showCachedList = hasCache
        cachedListMounted = hasCache
        cancelCoverTasks()
        coverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, !Task.isCancelled else { return }
            self.dismissCachedList()
        }
    }

    /// A row tapped in the cached chat list while the live page is loading underneath.
    func selectCachedChat(_ chat: CachedChat) {
        if pendingChat?.id == chat.id && openedPendingChat { return }
        pendingChat = chat
        if listReady {
            openPendingChat(chat)
        }
    }

    /// Called by WebController whenever `listReady`, `chatOpen`, `onMessages`, or load state changes.
    func handleStateChange() {
        guard covering || showCachedList else { return }
        if chatOpen || playing != nil || loadError != nil {
            dismissCachedList()
            return
        }
        if !onMessages && !isLoading && web.webView.url != nil {
            dismissCachedList()
            return
        }
        if listReady {
            handleListReady()
        }
    }

    /// Event-driven handoff when the live chat list is ready on screen.
    func handleListReady() {
        guard covering || showCachedList else { return }
        finishFallbackTask?.cancel()
        finishFallbackTask = nil
        if let pending = pendingChat {
            if !openedPendingChat {
                openPendingChat(pending)
            }
            return
        }
        if cachedScrollY > 2 {
            web.setListScrollTop(cachedScrollY)
        }
        dismissCachedList()
    }

    /// Called by WebController when a navigation finishes: reveals non-messages pages immediately, or sets a short
    /// fallback if `/messages` finishes with zero rows or an interstitial/captcha.
    func handleDidFinishLoad() {
        guard covering || showCachedList else { return }
        if !onMessages {
            dismissCachedList()
            return
        }
        if listReady {
            handleListReady()
            return
        }
        finishFallbackTask?.cancel()
        finishFallbackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2500))
            guard let self, !Task.isCancelled else { return }
            if !self.listReady {
                self.dismissCachedList()
            }
        }
    }

    private func openPendingChat(_ chat: CachedChat) {
        openedPendingChat = true
        pendingOpenTask?.cancel()
        pendingOpenTask = Task { [weak self] in
            guard let self else { return }
            let opened = await self.web.openConversation(chat.id, convKey: chat.convKey)
            guard !Task.isCancelled else { return }
            if !opened {
                if self.cachedScrollY > 2 { self.web.setListScrollTop(self.cachedScrollY) }
                self.dismissCachedList()
                return
            }
            // Keep the cached list up until `chatOpen` becomes true, with a 2.5 s safety fallback.
            try? await Task.sleep(for: .milliseconds(2500))
            guard !Task.isCancelled else { return }
            self.dismissCachedList()
        }
    }

    private func cancelCoverTasks() {
        coverTask?.cancel(); coverTask = nil
        finishFallbackTask?.cancel(); finishFallbackTask = nil
        pendingOpenTask?.cancel(); pendingOpenTask = nil
    }

    private func dismissCachedList() {
        cancelCoverTasks()
        guard covering || showCachedList || pendingChat != nil else { return }
        withAnimation(.easeOut(duration: 0.22)) {
            showCachedList = false
            covering = false
            pendingChat = nil
        }
        openedPendingChat = false
        if cachedListMounted {
            unmountTask?.cancel()
            unmountTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, !Task.isCancelled, !self.showCachedList else { return }
                self.cachedListMounted = false
            }
        }
    }

    /// Reload button: the chat list's reload is covered like a launch.
    func reload() {
        if onMessages, !chatOpen { coverWithSnapshot() }
        web.webView.reload()
    }

    func start() {
        guard !started else { return }
        started = true
        coverWithSnapshot()
        web.load(Router.messagesURL)
        ChatWatcher.shared.requestPermission()
        // Simulator screenshots (scripts/mac-sim-run.sh): open a link given as a launch argument.
        if let s = UserDefaults.standard.string(forKey: "tcOpenURL"), let url = URL(string: s) {
            Task {
                try? await Task.sleep(for: .seconds(2))
                handleIncoming(url)
            }
        }
    }

    /// tokchat://open?url=… , tokchat://messages, or a plain TikTok link.
    func handleIncoming(_ url: URL) {
        if let target = Router.target(ofAppURL: url) {
            web.open(target)
        } else if url.scheme?.hasPrefix("http") == true {
            web.open(url)
        }
    }

    /// The search box: a pasted link opens it, anything else searches people.
    func search(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let url = Router.firstTikTokURL(in: t) {
            web.open(url)
            return
        }
        var c = URLComponents(string: "https://www.tiktok.com/search/user")!
        c.queryItems = [URLQueryItem(name: "q", value: t)]
        web.load(c.url!)
    }

    func play(_ video: VideoLink) {
        log.info("play \(video.id, privacy: .public) (\(video.kind.rawValue, privacy: .public))")
        Task {
            let reply = await web.replyContext()
            playing = PlayingVideo(link: video, reply: reply)
            handleStateChange()
        }
    }

    /// The reply typed in the video player, sent in the chat the video came from.
    func sendReply(_ text: String, quote: Bool) async {
        switch await web.reply(text, quote: quote) {
        case "sent": toast("Reply sent")
        case "typed": toast("Your reply is in the message box: tap send")
        default:
            UIPasteboard.general.string = text
            toast("Couldn't reach the chat, so your reply was copied")
        }
    }

    func toast(_ text: String) {
        toastText = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { toastText = nil }
        }
    }

    func alert(_ message: String, confirm: Bool) async -> Bool {
        await withCheckedContinuation { cont in
            pendingAlert?.respond(false)
            pendingAlert = PendingAlert(message: message, isConfirm: confirm) { cont.resume(returning: $0) }
        }
    }

    func applySettings() {
        web.installScripts()
        web.webView.reload()
    }

    func signOut() async {
        let store = WKWebsiteDataStore.default()
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records)
        ChatListCache.clear()
        cachedChats = []
        cancelCoverTasks()
        unmountTask?.cancel()
        unmountTask = nil
        showCachedList = false
        cachedListMounted = false
        covering = false
        pendingChat = nil
        openedPendingChat = false
        web.load(Router.loginURL)
    }
}

struct PlayingVideo: Identifiable {
    let id = UUID()
    let link: VideoLink
    var reply: ReplyContext?
}

/// The chat a video was opened from: who to reply to, and whether the reply quotes the message with the video.
struct ReplyContext {
    let name: String
    let quoted: Bool
}

struct PopupWindow: Identifiable {
    let id = UUID()
    let webView: WKWebView
}

@MainActor
final class PendingAlert: Identifiable {
    let id = UUID()
    let message: String
    let isConfirm: Bool
    private var reply: ((Bool) -> Void)?
    init(message: String, isConfirm: Bool, reply: @escaping (Bool) -> Void) {
        self.message = message
        self.isConfirm = isConfirm
        self.reply = reply
    }
    func respond(_ ok: Bool) {
        reply?(ok)
        reply = nil
    }
}

enum LayoutMode: String, CaseIterable, Identifiable {
    case phone, desktop
    var id: String { rawValue }
    var title: String { self == .phone ? "Phone (fits the screen)" : "Desktop (zoomed out)" }
}

@MainActor
final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    var layout: LayoutMode {
        get { LayoutMode(rawValue: d.string(forKey: "layout") ?? "") ?? .phone }
        set { d.set(newValue.rawValue, forKey: "layout") }
    }

    /// Local notifications for new messages (see ChatWatcher).
    var notifications: Bool {
        get { d.object(forKey: "notifications") as? Bool ?? true }
        set { d.set(newValue, forKey: "notifications") }
    }

    /// Single-pane chats on the phone layout.
    var layoutFixes: Bool {
        get { d.object(forKey: "layoutFixes") as? Bool ?? true }
        set { d.set(newValue, forKey: "layoutFixes") }
    }

    /// Persistent mute preference for TikTok videos & inline DM videos (defaults to unmuted).
    var videosMuted: Bool {
        get { d.object(forKey: "videosMuted") as? Bool ?? false }
        set { d.set(newValue, forKey: "videosMuted") }
    }
}

enum AppInfo {
    static var versionLine: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let v = info["CFBundleShortVersionString"] as? String ?? "?"
        let commit = info["TokChatCommit"] as? String
        var s = "TokChat \(v)"
        if let commit { s += " (\(commit))" }
        if let t = info["TokChatBuiltAt"] as? String, let secs = TimeInterval(t) {
            s += " · " + Date(timeIntervalSince1970: secs).formatted(date: .abbreviated, time: .omitted)
        }
        return s
    }
}
#endif
