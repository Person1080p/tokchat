#if os(iOS)
import AVFoundation
import SwiftUI

@main
struct TokChatApp: App {
    @State private var model = AppModel()

    init() {
        // Videos play with sound even when the ringer switch is on silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Color(red: 0.996, green: 0.173, blue: 0.333))
                .onOpenURL { model.handleIncoming($0) }
        }
    }
}
#endif
