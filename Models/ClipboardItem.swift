import Foundation

enum ClipboardItemType: String, Codable, Sendable {
    case text
    case image
    case file
}

struct ClipboardItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let type: ClipboardItemType
    let text: String?
    let imagePath: String?
    let imageWidth: Int?
    let imageHeight: Int?
    let imageHash: String?
    let fileURLs: [String]?
    var timestamp: Date
    var isPinned: Bool
    let sourceAppName: String?

    init(
        id: UUID = UUID(),
        type: ClipboardItemType,
        text: String? = nil,
        imagePath: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        imageHash: String? = nil,
        fileURLs: [String]? = nil,
        timestamp: Date = Date(),
        isPinned: Bool = false,
        sourceAppName: String? = nil
    ) {
        self.id = id
        self.type = type
        self.text = text
        self.imagePath = imagePath
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.imageHash = imageHash
        self.fileURLs = fileURLs
        self.timestamp = timestamp
        self.isPinned = isPinned
        self.sourceAppName = sourceAppName
    }

    func matchesContent(of other: ClipboardItem) -> Bool {
        guard type == other.type else { return false }
        switch type {
        case .text:
            return text == other.text
        case .image:
            guard let hash = imageHash, let otherHash = other.imageHash else {
                return false
            }
            return hash == otherHash
        case .file:
            return fileURLs == other.fileURLs
        }
    }

    var fileURLObjects: [URL] {
        (fileURLs ?? []).map { URL(fileURLWithPath: $0) }
    }
}
