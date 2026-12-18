#if os(iOS)
import AVFoundation
import Foundation
import os

/// Coordinates `AVAudioSession` focus so TikTok videos play with sound even on the silent switch,
/// and background music apps (like YTP Music) automatically resume once playback pauses, ends,
/// or the video sheet closes.
///
/// Key iOS / WebKit behavior:
/// 1. At idle, keep `.ambient` so opening TokChat never interrupts background audio.
/// 2. While a video or DM audio is active, switch to `.playback` (`.moviePlayback`) and activate.
/// 3. When playback stops or the player closes, call `setActive(false, options: .notifyOthersOnDeactivation)`
///    so iOS delivers `AVAudioSession.InterruptionType.ended` with `.shouldResume` to the interrupted app.
/// 4. Because `WKWebView` renders audio in an out-of-process GPU/WebContent process, CoreAudio can return
///    `AVAudioSessionErrorCodeIsBusy` for a few hundred milliseconds after `pauseAllMediaPlayback()`, so we
///    retry deactivation briefly until WebKit finishes releasing its audio units.
@MainActor
final class AudioFocusManager {
    static let shared = AudioFocusManager()

    private static let logger = Logger(subsystem: "com.tokchat.app", category: "audio")
    private var activeSources: Set<String> = []
    private var hasExclusiveFocus = false
    private var releaseTask: Task<Void, Never>?

    private init() {}

    /// Call once at launch so TokChat does not interrupt background music while browsing chats.
    func configureIdle() {
        guard activeSources.isEmpty, !hasExclusiveFocus else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [])
    }

    /// Acquires exclusive `.playback` focus for a video or DM voice/video message.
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

    /// Releases focus for `source`. When no sources remain active, deactivates the audio session with
    /// `.notifyOthersOnDeactivation` so interrupted music apps (e.g. YTP Music) resume.
    func endPlayback(source: String, immediate: Bool = false) {
        activeSources.remove(source)
        guard activeSources.isEmpty else { return }
        scheduleRelease(delayMs: immediate ? 0 : 450)
    }

    /// Force-releases any held audio focus (e.g. when entering background with no active video sheet).
    func releaseAll() {
        activeSources.removeAll()
        scheduleRelease(delayMs: 0)
    }

    private func scheduleRelease(delayMs: Int) {
        releaseTask?.cancel()
        releaseTask = Task { @MainActor [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard let self, !Task.isCancelled, self.activeSources.isEmpty else { return }
            let retryDelays = [0, 180, 450, 900]
            for wait in retryDelays {
                if wait > 0 {
                    try? await Task.sleep(for: .milliseconds(wait))
                }
                guard !Task.isCancelled, self.activeSources.isEmpty else { return }
                if self.tryDeactivateAndNotifyOthers() {
                    return
                }
            }
        }
    }

    private func tryDeactivateAndNotifyOthers() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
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
