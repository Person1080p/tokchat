#if os(iOS)
import Foundation
import SwiftUI
import UIKit

/// One conversation row persisted locally so launch and reload show an immediately interactive chat list.
struct CachedChat: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let convKey: String
    let name: String
    let preview: String
    let time: String
    let unread: Bool
}

/// Persists the chat list (`Caches/chat-list.json`) and 96px JPEG avatars (`Caches/chat-avatars/<key>.jpg`).
@MainActor
enum ChatListCache {
    private static var avatarCache: [String: UIImage] = [:]
    private static var savedDataURLs: [String: String] = [:]
    private static var lastSavedJSON: Data?

    private static var cachesDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }
    private static var listURL: URL { cachesDir.appendingPathComponent("chat-list.json") }
    private static var avatarsDir: URL { cachesDir.appendingPathComponent("chat-avatars", isDirectory: true) }
    private static var legacySnapshotURL: URL { cachesDir.appendingPathComponent("chat-list.jpg") }

    static func load() -> [CachedChat] {
        guard let data = try? Data(contentsOf: listURL),
              let items = try? JSONDecoder().decode([CachedChat].self, from: data) else { return [] }
        lastSavedJSON = data
        return items
    }

    static func save(_ items: [CachedChat], avatars: [String: String]) {
        guard !items.isEmpty else { return }
        let fm = FileManager.default

        if let encoded = try? JSONEncoder().encode(items) {
            let existing = lastSavedJSON ?? (try? Data(contentsOf: listURL))
            if existing != encoded {
                try? encoded.write(to: listURL, options: .atomic)
            }
            lastSavedJSON = encoded
        }

        if !avatars.isEmpty {
            try? fm.createDirectory(at: avatarsDir, withIntermediateDirectories: true)
            for (id, dataURL) in avatars {
                let file = avatarURL(for: id)
                if savedDataURLs[id] == dataURL, fm.fileExists(atPath: file.path) { continue }
                guard let jpeg = decodeJPEGData(from: dataURL) else { continue }
                if (try? Data(contentsOf: file)) != jpeg {
                    try? jpeg.write(to: file, options: .atomic)
                }
                savedDataURLs[id] = dataURL
                if let img = UIImage(data: jpeg) { avatarCache[id] = img }
            }
        }

        let keepIds = Set(items.map(\.id))
        let keepFiles = Set(items.map { safeKey($0.id) + ".jpg" })
        if let files = try? fm.contentsOfDirectory(at: avatarsDir, includingPropertiesForKeys: nil) {
            for file in files where !keepFiles.contains(file.lastPathComponent) {
                try? fm.removeItem(at: file)
            }
        }
        avatarCache = avatarCache.filter { keepIds.contains($0.key) }
        savedDataURLs = savedDataURLs.filter { keepIds.contains($0.key) }

        if fm.fileExists(atPath: legacySnapshotURL.path) {
            try? fm.removeItem(at: legacySnapshotURL)
        }
    }

    static func avatar(for id: String) -> UIImage? {
        if let cached = avatarCache[id] { return cached }
        guard let data = try? Data(contentsOf: avatarURL(for: id)),
              let img = UIImage(data: data) else { return nil }
        avatarCache[id] = img
        return img
    }

    static func clear() {
        let fm = FileManager.default
        try? fm.removeItem(at: listURL)
        try? fm.removeItem(at: avatarsDir)
        try? fm.removeItem(at: legacySnapshotURL)
        avatarCache.removeAll()
        savedDataURLs.removeAll()
        lastSavedJSON = nil
    }

    private static func avatarURL(for id: String) -> URL {
        avatarsDir.appendingPathComponent(safeKey(id) + ".jpg")
    }

    private static func safeKey(_ id: String) -> String {
        let b64 = Data(id.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        if b64.count <= 120 { return b64.isEmpty ? "empty" : b64 }
        var h: UInt64 = 14695981039346656037
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(b64.prefix(96)) + "-" + String(h, radix: 16)
    }

    private static func decodeJPEGData(from dataURL: String) -> Data? {
        guard dataURL.hasPrefix("data:image/"),
              let marker = dataURL.range(of: ";base64,") else { return nil }
        let b64 = String(dataURL[marker.upperBound...])
        guard let raw = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
              !raw.isEmpty else { return nil }
        if raw.count >= 2 && raw[raw.startIndex] == 0xFF && raw[raw.index(after: raw.startIndex)] == 0xD8 {
            return raw
        }
        return UIImage(data: raw)?.jpegData(compressionQuality: 0.82)
    }
}

/// Interactive cached copy of TikTok's Messages list shown while the live web page loads underneath.
struct CachedChatListView: View {
    let chats: [CachedChat]
    let pendingConvId: String?
    let bottomInset: CGFloat
    let onScroll: (CGFloat) -> Void
    let onSelect: (CachedChat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Messages")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Color(white: 0.65))
                    Text("Updating")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(white: 0.65))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.08), in: Capsule())
                .accessibilityLabel("Messages, updating")
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 10)

            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(chats) { chat in
                        CachedChatRow(chat: chat, isPending: pendingConvId == chat.id) {
                            onSelect(chat)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, bottomInset)
            }
            .scrollIndicators(.hidden)
            .modifier(ScrollOffsetObserver(onScroll: onScroll))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}

private struct CachedChatRow: View {
    let chat: CachedChat
    let isPending: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                avatar
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(chat.name.isEmpty ? "TikTok User" : chat.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if !chat.time.isEmpty {
                            Text(chat.time)
                                .font(.system(size: 13))
                                .foregroundStyle(Color(white: 0.55))
                                .lineLimit(1)
                        }
                    }
                    HStack(spacing: 8) {
                        Text(chat.preview)
                            .font(.system(size: 14, weight: chat.unread ? .medium : .regular))
                            .foregroundStyle(chat.unread ? Color(white: 0.88) : Color(white: 0.58))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if isPending {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else if chat.unread {
                            Circle()
                                .fill(Color(red: 1.0, green: 0.17, blue: 0.33))
                                .frame(width: 8, height: 8)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(CachedChatRowButtonStyle(isPending: isPending))
    }

    @ViewBuilder private var avatar: some View {
        if let image = ChatListCache.avatar(for: chat.id) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(Circle())
        } else {
            ZStack {
                Circle().fill(Color(white: 0.16))
                Image(systemName: "person.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Color(white: 0.45))
            }
            .frame(width: 56, height: 56)
        }
    }
}

private struct CachedChatRowButtonStyle: ButtonStyle {
    let isPending: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(backgroundColor(pressed: configuration.isPressed))
            )
    }

    private func backgroundColor(pressed: Bool) -> Color {
        if pressed { return Color.white.opacity(0.09) }
        if isPending { return Color.white.opacity(0.11) }
        return .clear
    }
}

private struct ScrollOffsetObserver: ViewModifier {
    let onScroll: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                max(0, geo.contentOffset.y + geo.contentInsets.top)
            } action: { _, newValue in
                onScroll(newValue)
            }
        } else {
            content
        }
    }
}
#endif
