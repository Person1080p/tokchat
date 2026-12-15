#if os(iOS)
import SwiftUI
import TokChatCore
import UIKit
import WebKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var keyboardUp = false
    @State private var searchText = ""

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottom) {
            ZStack(alignment: .top) {
                // Full height: the chat list scrolls under the floating tab bar (the page pads its end).
                MainWebHost(controller: model.web)
                    .ignoresSafeArea(.container, edges: .bottom)
                if let snap = model.launchSnapshot {
                    LaunchSnapshotView(image: snap)
                        .onTapGesture { model.launchSnapshot = nil }
                        .transition(.opacity)
                }
                if model.isLoading && model.progress < 1 {
                    ProgressView(value: model.progress)
                        .progressViewStyle(.linear)
                        .frame(height: 2)
                        .transition(.opacity)
                }
                if let err = model.loadError {
                    LoadErrorView(message: err) { model.web.webView.reload() }
                }
            }
            // Always in the tree, moved away when hidden: a glass view removed with a transition can stay on
            // screen (seen on iOS 27), so the bar is slid off and faded instead.
            let barHidden = keyboardUp || model.chatOpen
            BottomBar()
                .offset(y: barHidden ? 120 : 0)
                .opacity(barHidden ? 0 : 1)
                .allowsHitTesting(!barHidden)
                .accessibilityHidden(barHidden)
        }
        .overlay(alignment: .topLeading) {
            if model.chatOpen {
                Button { model.web.showChatList() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassCircle()
                .padding(.leading, 10)
                .padding(.top, 18)
                .accessibilityLabel("Chats")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.35), value: model.chatOpen)
        .animation(.smooth(duration: 0.25), value: keyboardUp)
        .onChange(of: model.chatOpen, initial: true) { updateInsets() }
        .onChange(of: keyboardUp) { updateInsets() }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) {
            if let t = model.toastText {
                Text(t)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassCapsule()
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.bouncy(duration: 0.4), value: model.toastText)
        .sheet(item: $model.playing) { VideoPlayerSheet(video: $0.link, reply: $0.reply) }
        .sheet(item: $model.popup) { PopupSheet(popup: $0) }
        .sheet(isPresented: $model.showSettings) { SettingsView() }
        .alert("Find people", isPresented: $model.showSearch) {
            TextField("Name, @username or a TikTok link", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Search") { model.search(searchText); searchText = "" }
            Button("Paste link") {
                if let s = UIPasteboard.general.string { model.search(s) }
            }
            Button("Cancel", role: .cancel) { searchText = "" }
        } message: {
            Text("Search for someone to message, or paste a video link to watch it.")
        }
        .alert(
            "TikTok",
            isPresented: Binding(get: { model.pendingAlert != nil }, set: { if !$0 { model.pendingAlert = nil } }),
            presenting: model.pendingAlert
        ) { a in
            if a.isConfirm {
                Button("Cancel", role: .cancel) { a.respond(false); model.pendingAlert = nil }
                Button("OK") { a.respond(true); model.pendingAlert = nil }
            } else {
                Button("OK") { a.respond(true); model.pendingAlert = nil }
            }
        } message: { a in
            Text(a.message)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .task { model.start() }
        .task {
            // The saved chat list stays up until the live one is drawn (or something else is on screen).
            guard model.launchSnapshot != nil else { return }
            for _ in 0..<48 {
                try? await Task.sleep(for: .milliseconds(250))
                if model.listReady || model.chatOpen || model.playing != nil || model.loadError != nil { break }
                // Another page (the login page when signed out, a profile from a link) has loaded instead.
                if !model.onMessages && !model.isLoading && model.web.webView.url != nil { break }
            }
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeOut(duration: 0.25)) { model.launchSnapshot = nil }
        }
    }

    /// The page's bottom insets: the list ends above the floating tab bar, a chat above the home indicator (or the
    /// keyboard, which already shrinks the web view).
    private func updateInsets() {
        let home = BottomBar.homeInset
        model.web.setInsets(list: BottomBar.bottomPadding + BottomBar.height + 10,
                            chat: keyboardUp ? 0 : home)
    }
}

struct BottomBar: View {
    @Environment(AppModel.self) private var model
    static let height: CGFloat = 58
    /// The home indicator's height on this device (0 on a home-button iPhone).
    static var homeInset: CGFloat {
        let w = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return w?.safeAreaInsets.bottom ?? 0
    }
    /// From the bottom of the screen: floats just above the home indicator, like the system tab bar.
    static var bottomPadding: CGFloat { homeInset > 0 ? max(homeInset - 12, 10) : 10 }

    var body: some View {
        HStack(spacing: 0) {
            item("Chats", model.onMessages ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right") {
                model.web.goMessages()
            }
            item("Back", "chevron.backward", enabled: model.canGoBack || model.chatOpen || !model.onMessages) {
                model.web.back()
            }
            item("Find", "magnifyingglass") { model.showSearch = true }
            item("Reload", "arrow.clockwise") { model.web.webView.reload() }
            item("Settings", "gearshape") { model.showSettings = true }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .glassCapsule(interactive: true)
        .padding(.horizontal, 18)
        .padding(.bottom, Self.bottomPadding)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func item(_ title: String, _ icon: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 22)
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.5))
        .disabled(!enabled)
        .accessibilityLabel(title)
    }
}

extension View {
    /// Liquid Glass (iOS 26 and later), or a material on older systems.
    @ViewBuilder func glassCapsule(interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: .capsule)
        } else {
            background(.ultraThinMaterial, in: Capsule())
        }
    }

    @ViewBuilder func glassCircle() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .circle)
        } else {
            background(.ultraThinMaterial, in: Circle())
        }
    }
}

struct LoadErrorView: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
            Text("Couldn't load TikTok").font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Try again", action: retry).buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

/// Hosts an existing WKWebView (the app keeps one instance for its whole life).
struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Sign-in windows opened by TikTok's login (Google, Apple, Facebook…). They close themselves when done.
struct PopupSheet: View {
    let popup: PopupWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebViewHost(webView: popup.webView)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(popup.webView.url?.host ?? "Sign in")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                }
        }
    }
}
struct LaunchSnapshotView: View {
    let image: UIImage
    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .overlay(alignment: .top) {
                Label("Updating", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 10)
            }
            .contentShape(Rectangle())
            .accessibilityLabel("Chats, updating")
    }
}
#endif
