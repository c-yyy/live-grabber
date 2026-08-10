import Foundation

/// 历史记录条目
struct HistoryItem: Identifiable, Codable {
    let id: UUID
    let platform: Platform
    let title: String
    let author: String?
    let coverURL: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        platform: Platform = .unknown,
        title: String,
        author: String? = nil,
        coverURL: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.platform = platform
        self.title = title
        self.author = author
        self.coverURL = coverURL
        self.createdAt = createdAt
    }

    var timeAgo: String {
        let interval = Date().timeIntervalSince(createdAt)
        if interval < 60 {
            return "刚刚"
        } else if interval < 3600 {
            return "\(Int(interval / 60))分钟前"
        } else if interval < 86400 {
            return "\(Int(interval / 3600))小时前"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "MM-dd HH:mm"
            return formatter.string(from: createdAt)
        }
    }

    // MARK: - Dictionary encoding for UserDefaults

    func toDictionary() -> [String: Any] {
        return [
            "id": id.uuidString,
            "platform": platform.rawValue,
            "title": title,
            "author": author ?? "",
            "coverURL": coverURL ?? "",
            "createdAt": createdAt.timeIntervalSince1970
        ]
    }

    static func fromDictionary(_ dict: [String: Any]) -> HistoryItem? {
        guard let idString = dict["id"] as? String,
              let id = UUID(uuidString: idString),
              let platformString = dict["platform"] as? String,
              let platform = Platform(rawValue: platformString),
              let title = dict["title"] as? String,
              let createdAtInterval = dict["createdAt"] as? TimeInterval else {
            return nil
        }

        let author = dict["author"] as? String
        let cover = dict["coverURL"] as? String
        return HistoryItem(
            id: id,
            platform: platform,
            title: title,
            author: (author?.isEmpty ?? true) ? nil : author,
            coverURL: (cover?.isEmpty ?? true) ? nil : cover,
            createdAt: Date(timeIntervalSince1970: createdAtInterval)
        )
    }
}
