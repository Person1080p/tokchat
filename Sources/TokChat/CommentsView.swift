#if os(iOS)
import SwiftUI

/// A video's comments, read from TikTok's comment API (through the main web view, so it carries the signed-in
/// session and TikTok's own request signing). Read-only; no feed and nothing that leads into one.
struct CommentItem: Identifiable, Hashable {
    let id: String
    let text: String
    let name: String
    let username: String
    let avatar: URL?
    let likes: Int
    let replyCount: Int
    let created: Date

    init?(_ d: [String: Any]) {
        guard let cid = d["cid"] as? String ?? (d["cid"] as? NSNumber)?.stringValue else { return nil }
        id = cid
        text = d["text"] as? String ?? ""
        let user = d["user"] as? [String: Any] ?? [:]
        name = user["nickname"] as? String ?? ""
        username = user["unique_id"] as? String ?? ""
        let thumbs = (user["avatar_thumb"] as? [String: Any])?["url_list"] as? [String]
        avatar = thumbs?.first.flatMap(URL.init(string:))
        likes = (d["digg_count"] as? NSNumber)?.intValue ?? 0
        replyCount = (d["reply_comment_total"] as? NSNumber)?.intValue ?? 0
        created = Date(timeIntervalSince1970: (d["create_time"] as? NSNumber)?.doubleValue ?? 0)
    }
}

struct CommentPage {
    var items: [CommentItem]
    var cursor: Int
    var hasMore: Bool
    var total: Int?
}

@MainActor
enum CommentsAPI {
    static func page(_ path: String, web: WebController) async -> CommentPage? {
        guard let d = await web.fetchJSON(path), (d["status_code"] as? NSNumber)?.intValue ?? 0 == 0 else { return nil }
        let items = (d["comments"] as? [[String: Any]] ?? []).compactMap(CommentItem.init)
        return CommentPage(items: items, cursor: (d["cursor"] as? NSNumber)?.intValue ?? 0,
                           hasMore: (d["has_more"] as? NSNumber)?.boolValue ?? false, total: (d["total"] as? NSNumber)?.intValue)
    }
    static func comments(video: String, cursor: Int, web: WebController) async -> CommentPage? {
        await page("/api/comment/list/?aid=1988&aweme_id=\(video)&count=20&cursor=\(cursor)", web: web)
    }
    static func replies(video: String, comment: String, cursor: Int, web: WebController) async -> CommentPage? {
        await page("/api/comment/list/reply/?aid=1988&item_id=\(video)&comment_id=\(comment)&count=20&cursor=\(cursor)", web: web)
    }
}

struct CommentsSheet: View {
    let videoID: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var items: [CommentItem] = []
    @State private var cursor = 0
    @State private var hasMore = true
    @State private var total: Int?
    @State private var loading = false
    @State private var failed = false
    @State private var replies: [String: CommentPage] = [:]

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { c in
                    CommentRow(comment: c)
                    ForEach(replies[c.id]?.items ?? []) { r in
                        CommentRow(comment: r).padding(.leading, 44)
                    }
                    let shown = replies[c.id]?.items.count ?? 0
                    if c.replyCount > shown, replies[c.id]?.hasMore ?? true {
                        Button(shown == 0 ? "View \(c.replyCount) \(c.replyCount == 1 ? "reply" : "replies")" : "View more replies") {
                            Task { await loadReplies(c) }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 44)
                    }
                }
                if hasMore && !failed {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .task { await loadMore() }
                        .listRowSeparator(.hidden)
                }
                if failed {
                    VStack(spacing: 10) {
                        Text("Couldn't load comments.").foregroundStyle(.secondary)
                        Button("Try again") { failed = false }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                }
                if !hasMore && items.isEmpty && !failed {
                    Text("No comments yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .listStyle(.plain)
            .navigationTitle(total.map { "\($0.formatted()) comments" } ?? "Comments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(white: 0.07))
        .presentationDragIndicator(.visible)
    }

    private func loadMore() async {
        guard !loading, hasMore else { return }
        loading = true
        defer { loading = false }
        guard let page = await CommentsAPI.comments(video: videoID, cursor: cursor, web: model.web) else { failed = true; return }
        let known = Set(items.map(\.id))
        items += page.items.filter { !known.contains($0.id) }
        cursor = page.cursor
        hasMore = page.hasMore && !page.items.isEmpty
        if let t = page.total { total = t }
    }

    private func loadReplies(_ c: CommentItem) async {
        let current = replies[c.id]
        guard let page = await CommentsAPI.replies(video: videoID, comment: c.id, cursor: current?.cursor ?? 0, web: model.web) else {
            model.toast("Couldn't load replies")
            return
        }
        replies[c.id] = CommentPage(items: (current?.items ?? []) + page.items, cursor: page.cursor,
                                    hasMore: page.hasMore && !page.items.isEmpty, total: nil)
    }
}

struct CommentRow: View {
    let comment: CommentItem
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: comment.avatar) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                Circle().fill(Color(white: 0.2))
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(comment.name.isEmpty ? comment.username : comment.name)
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text(comment.text).font(.subheadline)
                HStack(spacing: 14) {
                    Text(comment.created, format: .relative(presentation: .named))
                    if comment.likes > 0 { Label(comment.likes.formatted(.number.notation(.compactName)), systemImage: "heart") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
#endif
