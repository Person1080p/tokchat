#if os(iOS)
import AVFoundation
import SwiftUI

@main
struct TokChatApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Videos play with sound even when the ringer switch is on silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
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
                }
        }
    }
}
#endif
