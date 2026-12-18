#if os(iOS)
import AVFoundation
import SwiftUI

@main
struct TokChatApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Start in `.ambient` so opening TokChat never interrupts background music (e.g. YTP Music);
        // `AudioFocusManager` switches to `.playback` while a video plays and notifies others on deactivation.
        AudioFocusManager.shared.configureIdle()
        ChatWatcher.shared.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Color(red: 0.996, green: 0.173, blue: 0.333))
                .onOpenURL { model.handleIncoming($0) }
                .onChange(of: scenePhase) { _, phase in
                    ChatWatcher.shared.scenePhaseChanged(phase)
                    if phase == .active { model.web.syncLayout() }
                    if phase == .background, model.playing == nil {
                        model.web.webView.pauseAllMediaPlayback()
                        AudioFocusManager.shared.releaseAll()
                    }
                }
        }
    }
}
#endif
