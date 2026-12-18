#if os(iOS)
import AVFoundation
import Foundation
import MediaPlayer
import os
import UIKit
import WebKit

/// Coordinates `AVAudioSession` focus and `WKWebView` media teardown so TikTok videos play with sound
/// even on the silent switch, never linger as `tiktok.com` in Control Center after closing a video or
/// leaving TokChat, and reliably resume background music apps (like YTP Music).
///
/// Key iOS / WebKit behavior:
/// - `WKWebView` plays HTML5 media in an out-of-process `com.apple.WebKit.GPU` process that claims
///   both CoreAudio and `MPNowPlayingInfoCenter` (`tiktok.com`).
/// - Calling `setActive(false, options: .notifyOthersOnDeactivation)` *before* `WebKit.GPU` finishes
///   tearing down its audio units is ignored or fails silently because `WebKit.GPU` still holds audio.
/// - Therefore, on close or backgrounding we:
///   1. Begin a short `UIBackgroundTask` so iOS does not freeze TokChat mid-teardown on app switch.
///   2. Pause & suspend media on all active `WKWebView`s (`closeAllMediaPresentations`,
///      `pauseAllMediaPlayback`, `setAllMediaPlaybackSuspended(true)`) and unload torn-down players.
///   3. Clear `MPNowPlayingInfoCenter.default().nowPlayingInfo`.
///   4. Wait briefly (~280 ms) for `WebKit.GPU` to drop its audio session, then explicitly activate +
///      deactivate the app's `AVAudioSession` with `.notifyOthersOnDeactivation` (retrying if busy)
///      so iOS is guaranteed to deliver `.ended` + `.shouldResume` to YTP Music, then restore `.ambient`.
@MainActor
final class AudioFocusManager {
    static let shared = AudioFocusManager()

    private static let logger = Logger(subsystem: "com.tokchat.app", category: "audio")
    private var activeSources: Set<String> = []
    private var hasExclusiveFocus = false
    private var releaseTask: Task<Void, Never>?

    weak var mainWebView: WKWebView?
    weak var activePlayerWebView: WKWebView?

    private init() {}

    /// Call once at launch so TokChat does not interrupt background music while browsing chats.
    func configureIdle() {
        guard activeSources.isEmpty, !hasExclusiveFocus else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [])
    }

    /// Acquires exclusive `.playback` focus for an audible video or DM voice/video message.
    func beginPlayback(source: String) {
        releaseTask?.cancel()
        releaseTask = nil
        activeSources.insert(source)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
            hasExclusiveFocus = true
            Self.logger.info("audio focus acquired by \(source, privacy: .public)")
        } catch {
            Self.logger.warning("audio focus acquire failed (\(source, privacy: .public)): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Releases focus when a video/audio pauses or ends while its view is still on screen.
    func endPlayback(source: String, immediate: Bool = false) {
        activeSources.remove(source)
        guard activeSources.isEmpty else { return }
        scheduleRelease(delayMs: immediate ? 260 : 500, suspendWebViews: false, unloadPlayer: nil)
    }

    /// Called when `PlayerWebView` is dismantled (video sheet closed): tears down the WebKit player
    /// completely so `WebKit.GPU` releases CoreAudio & `tiktok.com` Now Playing, then notifies other apps.
    func playerClosed(_ webView: WKWebView) {
        if activePlayerWebView === webView {
            activePlayerWebView = nil
        }
        activeSources.remove("player")
        guard activeSources.isEmpty else {
            teardownPlayerWebView(webView)
            return
        }
        scheduleRelease(delayMs: 280, suspendWebViews: false, unloadPlayer: webView)
    }

    /// Called when TokChat enters the background (even mid-video): suspends all WebKit media playback,
    /// drops `tiktok.com` from Control Center, and hands audio back to interrupted apps inside a background task.
    func appDidEnterBackground() {
        let hadAudio = hasExclusiveFocus || !activeSources.isEmpty || activePlayerWebView != nil
        activeSources.removeAll()
        if let playerWV = activePlayerWebView {
            playerWV.evaluateJavaScript("window.__tcPause && window.__tcPause()", completionHandler: nil)
        }
        guard hadAudio else {
            Task { @MainActor in
                await mainWebView?.pauseAllMediaPlayback()
                await mainWebView?.setAllMediaPlaybackSuspended(true)
            }
            return
        }
        scheduleRelease(delayMs: 280, suspendWebViews: true, unloadPlayer: nil)
    }

    /// Called when TokChat returns to the foreground so media can play again if the user taps play.
    func appDidBecomeActive() {
        Task { @MainActor in
            await mainWebView?.setAllMediaPlaybackSuspended(false)
            await activePlayerWebView?.setAllMediaPlaybackSuspended(false)
        }
    }

    private func teardownPlayerWebView(_ wv: WKWebView) {
        wv.evaluateJavaScript("window.__tcPause && window.__tcPause()", completionHandler: nil)
        wv.closeAllMediaPresentations(completionHandler: nil)
        wv.pauseAllMediaPlayback(completionHandler: nil)
        wv.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        wv.stopLoading()
        wv.loadHTMLString("", baseURL: nil)
        wv.configuration.userContentController.removeScriptMessageHandler(forName: "tcplayer")
    }

    private func scheduleRelease(delayMs: Int, suspendWebViews: Bool, unloadPlayer: WKWebView?) {
        releaseTask?.cancel()
        if let unloadPlayer {
            teardownPlayerWebView(unloadPlayer)
        }
        releaseTask = Task { @MainActor [weak self] in
            var bgTask = UIBackgroundTaskIdentifier.invalid
            bgTask = UIApplication.shared.beginBackgroundTask(withName: "tokchat.audio.release") {
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }
            defer {
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }

            guard let self else { return }

            if suspendWebViews {
                if let playerWV = self.activePlayerWebView {
                    await playerWV.closeAllMediaPresentations()
                    await playerWV.pauseAllMediaPlayback()
                    await playerWV.setAllMediaPlaybackSuspended(true)
                }
                if let mainWV = self.mainWebView {
                    await mainWV.closeAllMediaPresentations()
                    await mainWV.pauseAllMediaPlayback()
                    await mainWV.setAllMediaPlaybackSuspended(true)
                }
            }

            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil

            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard !Task.isCancelled, self.activeSources.isEmpty else { return }

            // Retry deactivation briefly in case WebKit's GPU process is still finishing audio unit teardown.
            let retryDelays = [0, 220, 500]
            for wait in retryDelays {
                if wait > 0 {
                    try? await Task.sleep(for: .milliseconds(wait))
                }
                guard !Task.isCancelled, self.activeSources.isEmpty else { return }
                if self.bounceAndNotifyOthers() {
                    return
                }
            }
        }
    }

    /// Deactivates `.playback` with `.notifyOthersOnDeactivation` so iOS delivers `.ended` + `.shouldResume`
    /// to interrupted music apps (e.g. YTP Music). When in the foreground (e.g. closing the video sheet),
    /// bounces `setActive(true)` first (non-throwing) in case `WebKit.GPU` already silently dropped its own
    /// audio session without notifying others.
    private func bounceAndNotifyOthers() -> Bool {
        let session = AVAudioSession.sharedInstance()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        do {
            if UIApplication.shared.applicationState == .active {
                try? session.setCategory(.playback, mode: .moviePlayback, options: [])
                try? session.setActive(true)
            }
            try session.setActive(false, options: .notifyOthersOnDeactivation)
            hasExclusiveFocus = false
            try? session.setCategory(.ambient, mode: .default, options: [])
            Self.logger.info("audio focus released (notified others to resume)")
            return true
        } catch {
            Self.logger.debug("audio focus release busy/failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
#endif
