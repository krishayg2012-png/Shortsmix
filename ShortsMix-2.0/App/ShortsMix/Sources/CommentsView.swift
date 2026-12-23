import SwiftUI

struct SavedComment: Decodable, Identifiable, Sendable {
    let id: String
    let parent: String?
    let author: String?
    let text: String?
    let timestamp: Double?
    let time_text: String?
    let like_count: Int?
    let is_pinned: Bool?
    let is_uploader: Bool?
}
struct CommentsDoc: Decodable, Sendable {
    let video_id: String?
    let title: String?
    let status: String?
    let comment_count_reported: Int?
    let comments: [SavedComment]?
}
struct CommentThread: Identifiable, Sendable { let comment: SavedComment; let replies: [SavedComment]; var id: String { comment.id } }

enum CommentsLoader {
    static func load(_ videoID: String) async -> (threads: [CommentThread], doc: CommentsDoc?)? {
        await Task.detached(priority: .userInitiated) {
            guard let d = try? Data(contentsOf: AppPaths.commentsFile(videoID), options: .mappedIfSafe),
                  let doc = try? JSONDecoder().decode(CommentsDoc.self, from: d) else { return nil }
            let all = doc.comments ?? []
            var replies: [String: [SavedComment]] = [:]
            var tops: [SavedComment] = []
            let ids = Set(all.map(\.id))
            for c in all {
                if let p = c.parent, p != "root", ids.contains(p) { replies[p, default: []].append(c) } else { tops.append(c) }
            }
            return (tops.map { CommentThread(comment: $0, replies: replies[$0.id] ?? []) }, doc)
        }.value
    }
}

struct CommentsView: View {
    let videoID: String
    let title: String
    @State private var threads: [CommentThread] = []
    @State private var doc: CommentsDoc?
    @State private var loaded = false
    @State private var query = ""
    @State private var scope = Scope.text
    enum Scope: String, CaseIterable { case text = "Text", author = "Author" }

    var filtered: [CommentThread] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return threads }
        func hit(_ c: SavedComment) -> Bool {
            (scope == .text ? c.text : c.author)?.localizedCaseInsensitiveContains(q) ?? false
        }
        return threads.compactMap { t in
            if hit(t.comment) { return t }
            let r = t.replies.filter(hit)
            return r.isEmpty ? nil : CommentThread(comment: t.comment, replies: r)
        }
    }

    var body: some View {
        Group {
            if !loaded { ProgressView() }
            else if threads.isEmpty {
                ContentUnavailableView("No saved comments", systemImage: "text.bubble",
                    description: Text(emptyReason))
            } else {
                List {
                    Section {
                        ForEach(filtered) { t in
                            CommentRow(c: t.comment)
                            ForEach(t.replies) { CommentRow(c: $0).padding(.leading, 36) }
                        }
                    } header: {
                        Text("\(doc?.comments?.count ?? 0) saved comments" + (doc?.status == "partial" ? " (partial – \(doc?.comment_count_reported ?? 0) on YouTube)" : ""))
                    }
                }
                .listStyle(.plain)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search comments")
                .searchScopes($scope) { ForEach(Scope.allCases, id: \.self) { Text($0.rawValue) } }
            }
        }
        .navigationTitle("Comments")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let r = await CommentsLoader.load(videoID) { threads = r.threads; doc = r.doc }
            loaded = true
        }
    }

    var emptyReason: String {
        switch doc?.status {
        case "disabled_or_empty", "none": "Comments were disabled or empty when this Short was downloaded."
        case "error": "Comments could not be retrieved when this Short was downloaded."
        case nil: "No comments file was found for this Short (\(videoID))."
        default: "This Short has no saved comments."
        }
    }
}

/// Read-only: deliberately no like / reply / share / subscribe controls.
struct CommentRow: View {
    let c: SavedComment
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(c.author ?? "Unknown").font(.footnote.weight(.semibold))
                if c.is_uploader == true { Text("Creator").font(.caption2).padding(.horizontal, 5).background(Theme.accent.opacity(0.3), in: Capsule()) }
                if c.is_pinned == true { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary) }
                if let t = timeString { Text("· \(t)").font(.caption).foregroundStyle(.secondary) }
            }
            Text(c.text ?? "").font(.subheadline).textSelection(.enabled)
            if let l = c.like_count, l > 0 { Text("\(l.formatted()) likes").font(.caption2).foregroundStyle(.secondary) }
        }.padding(.vertical, 4)
    }
    var timeString: String? {
        if let ts = c.timestamp { return Date(timeIntervalSince1970: ts).formatted(date: .abbreviated, time: .omitted) }
        return c.time_text
    }
}
