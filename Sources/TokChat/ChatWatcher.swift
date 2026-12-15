#if os(iOS)
import BackgroundTasks
import Foundation
import SwiftUI
import TokChatCore
import UIKit
import UserNotifications

/// One row of TikTok's chat list, as the page script reports it.
struct Conversation: Equatable {
    let id: String
    let name: String
    let preview: String
}

/// Message notifications without TikTok's push service (an app can't receive TikTok's pushes): the page script
/// reports the chat list's rows, and a row whose last message changed while TokChat isn't on screen becomes a local
/// notification. Off screen the page keeps running for about 30 seconds; after that iOS's background refresh
/// reopens the messages page every so often (iOS decides when, usually 15 minutes or more apart).
@MainActor
final class ChatWatcher: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ChatWatcher()
    static let refreshTaskID = "com.tokchat.app.refresh"

    weak var model: AppModel?
    /// Conversation id -> last-message line, kept across launches so a background check compares with what was seen.
    private var known: [String: String]
    private var unseen = 0
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var refreshWaiter: CheckedContinuation<Void, Never>?
    /// Set when the app has actually gone to the background (scene phase), not merely "not active", which is also
    /// the state during launch: a message that arrived while the app was closed was being notified on opening.
    private var inBackground = false

    private override init() {
        known = UserDefaults.standard.dictionary(forKey: "conversationsSeen") as? [String: String] ?? [:]
        super.init()
    }

    var enabled: Bool { Settings.shared.notifications }

    // MARK: Setup

    /// Called from the App's init: background tasks must be registered before launch finishes.
    func register() {
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: .main) { task in
            MainActor.assumeIsolated { ChatWatcher.shared.handleRefresh(task) }
        }
    }

    func requestPermission() {
        guard enabled else { return }
        #if targetEnvironment(simulator)
        // Test runs: the system prompt can't be answered in a headless Simulator and covers the screenshots.
        if UserDefaults.standard.bool(forKey: "tcNoPrompt") { return }
        #endif
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }
    }

    // MARK: Chat list updates

    func update(_ items: [Conversation]) {
        let onScreen = !inBackground
        let hadBaseline = !known.isEmpty
        var fresh: [Conversation] = []
        for c in items where !c.preview.isEmpty {
            let old = known[c.id]
            if old != c.preview, hadBaseline, !Self.isOwnMessage(c.preview) { fresh.append(c) }
            known[c.id] = c.preview
        }
        if known.count > 300 { known = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.preview) }) }
        UserDefaults.standard.set(known, forKey: "conversationsSeen")
        if !onScreen && enabled { fresh.forEach(notify) }
        if !fresh.isEmpty { log.info("chat list: \(fresh.count) new message(s), on screen \(onScreen)") }
        refreshWaiter?.resume()
        refreshWaiter = nil
    }

    /// TikTok's preview of a message you sent ("You shared a video", "You: …").
    static func isOwnMessage(_ preview: String) -> Bool {
        preview.range(of: #"^You( shared| sent| reacted| replied| liked|:)"#, options: .regularExpression) != nil
    }

    private func notify(_ c: Conversation) {
        let content = UNMutableNotificationContent()
        content.title = c.name.isEmpty ? "New message" : c.name
        content.body = c.preview
        content.sound = .default
        content.threadIdentifier = c.id
        content.userInfo = ["conversation": c.id]
        unseen += 1
        content.badge = NSNumber(value: unseen)
        let req = UNNotificationRequest(identifier: "\(c.id)-\(Date().timeIntervalSince1970)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req) { error in
            if let error { log.error("notification not posted: \(error.localizedDescription, privacy: .public)") }
            else { log.info("notification posted") }
        }
    }

    // MARK: App lifecycle

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            inBackground = false
            unseen = 0
            UNUserNotificationCenter.current().setBadgeCount(0)
            endBackgroundTask()
        case .background:
            inBackground = true
            guard enabled else { return }
            scheduleRefresh()
            // Keep the page (and its live connection) running for the time iOS allows after leaving the app.
            if backgroundTask == .invalid {
                backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "chat-watch") { [weak self] in
                    MainActor.assumeIsolated { self?.endBackgroundTask() }
                }
            }
        default:
            break
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do { try BGTaskScheduler.shared.submit(req) } catch { log.error("background refresh not scheduled: \(error.localizedDescription, privacy: .public)") }
    }

    /// A background refresh: reload the messages page and wait (up to 25 s) for its chat list.
    private func handleRefresh(_ task: BGTask) {
        scheduleRefresh()
        guard enabled, let web = model?.web else { task.setTaskCompleted(success: true); return }
        let work = Task { @MainActor in
            web.load(Router.messagesURL)
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                refreshWaiter?.resume()
                refreshWaiter = c
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(25))
                    self.refreshWaiter?.resume()
                    self.refreshWaiter = nil
                }
            }
            // Give a just-loaded list a moment to settle on its latest messages.
            try? await Task.sleep(for: .seconds(3))
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo["conversation"] as? String
        await MainActor.run { self.model?.openConversation(id) }
    }
}
#endif
