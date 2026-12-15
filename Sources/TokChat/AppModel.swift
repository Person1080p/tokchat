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
    /// The chat list as it last looked, shown over the page until the live list is drawn (at launch and whenever the
    /// page reloads), so the screen is never black or TikTok's grey placeholder rows.
    var launchSnapshot: UIImage? = ListSnapshot.load()
    /// Waiting for the live chat list (a loading bar shows, over the saved picture if there is one).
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

    /// Shows the saved chat list until the page has drawn the live one (or something else is on screen), at most 15 s.
    func coverWithSnapshot() {
        guard !chatOpen, playing == nil else { return }
        if launchSnapshot == nil { launchSnapshot = ListSnapshot.load() }
        listReady = false
        covering = true
        coverTask?.cancel()
        coverTask = Task { [weak self] in
            let started = Date()
            while let self, !Task.isCancelled, Date().timeIntervalSince(started) < 15 {
                try? await Task.sleep(for: .milliseconds(200))
                if self.listReady || self.chatOpen || self.playing != nil || self.loadError != nil { break }
                // Another page (the login page when signed out, a profile from a link) has loaded instead.
                if Date().timeIntervalSince(started) > 1.5, !self.onMessages, !self.isLoading, self.web.webView.url != nil { break }
            }
            guard let self, !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.easeOut(duration: 0.3)) {
                self.launchSnapshot = nil
                self.covering = false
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
        ListSnapshot.remove()
        launchSnapshot = nil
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
}

/// A picture of the chat list, saved whenever it's on screen and complete, so the next launch can show it at once
/// while TikTok's page loads (a cold start of the page takes several seconds).
@MainActor
enum ListSnapshot {
    static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("chat-list.jpg")
    }
    static func load() -> UIImage? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data, scale: UIScreen.main.scale)
    }
    static func save(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.6) else { return }
        try? data.write(to: url, options: .atomic)
    }
    static func remove() { try? FileManager.default.removeItem(at: url) }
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
