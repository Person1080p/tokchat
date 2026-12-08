#if os(iOS)
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var layout = Settings.shared.layout
    @State private var fixes = Settings.shared.layoutFixes
    @State private var notifications = Settings.shared.notifications
    @State private var confirmSignOut = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("For You, Following, Friends, Explore and LIVE are off", systemImage: "hand.raised.fill")
                    Label("Videos sent to you play one at a time, with no feed after them", systemImage: "play.rectangle")
                } header: {
                    Text("Always on")
                }

                Section {
                    Picker("Site layout", selection: $layout) {
                        ForEach(LayoutMode.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Single-pane chats", isOn: $fixes)
                        .disabled(layout != .phone)
                } header: {
                    Text("Layout")
                } footer: {
                    Text("TikTok's messages are only on its desktop site. The phone layout fits it to the screen and shows either the chat list or one chat. If a TikTok update breaks it, switch to Desktop.")
                }

                Section {
                    Toggle("New message notifications", isOn: $notifications)
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("TokChat can't get TikTok's push notifications. It notices new messages itself: right away while it's open, for about 30 seconds after you leave it, and then whenever iOS lets it check in the background (iOS decides how often, usually every 15 minutes or more). Turn on Background App Refresh for TokChat in iOS Settings.")
                }

                Section {
                    Button(role: .destructive) { confirmSignOut = true } label: {
                        Label("Sign out of TikTok", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } header: {
                    Text("Account")
                }

                Section {
                    Button {
                        Task {
                            UIPasteboard.general.string = await model.web.diagnostics()
                            copied = true
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy page diagnostics", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                } header: {
                    Text("Troubleshooting")
                } footer: {
                    Text("Open a chat first, then copy. This copies the page's layout outline (no messages or names from your chats' text) so the layout can be fixed.")
                }

                Section {
                    Text(AppInfo.versionLine).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: layout) { _, v in
                Settings.shared.layout = v
                model.applySettings()
            }
            .onChange(of: notifications) { _, v in
                Settings.shared.notifications = v
                ChatWatcher.shared.requestPermission()
            }
            .onChange(of: fixes) { _, v in
                Settings.shared.layoutFixes = v
                model.applySettings()
            }
            .confirmationDialog("Sign out of TikTok?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task { await model.signOut(); dismiss() }
                }
            } message: {
                Text("This clears TikTok's cookies and data from TokChat.")
            }
        }
    }
}
#endif
