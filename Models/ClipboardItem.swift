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
    let persistToDisk: Bool
    let inMemoryImageData: Data?

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case text
        case imagePath
        case imageWidth
        case imageHeight
        case imageHash
        case fileURLs
        case timestamp
        case isPinned
        case sourceAppName
        case persistToDisk
    }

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
        sourceAppName: String? = nil,
        persistToDisk: Bool = true,
        inMemoryImageData: Data? = nil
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
        self.persistToDisk = persistToDisk
        self.inMemoryImageData = inMemoryImageData
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        type = try container.decode(ClipboardItemType.self, forKey: .type)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        imagePath = try container.decodeIfPresent(String.self, forKey: .imagePath)
        imageWidth = try container.decodeIfPresent(Int.self, forKey: .imageWidth)
        imageHeight = try container.decodeIfPresent(Int.self, forKey: .imageHeight)
        imageHash = try container.decodeIfPresent(String.self, forKey: .imageHash)
        fileURLs = try container.decodeIfPresent([String].self, forKey: .fileURLs)
        timestamp = try container.decode(Date.self, forKey: .timestamp)
        isPinned = try container.decode(Bool.self, forKey: .isPinned)
        sourceAppName = try container.decodeIfPresent(String.self, forKey: .sourceAppName)
        persistToDisk = try container.decodeIfPresent(Bool.self, forKey: .persistToDisk) ?? true
        inMemoryImageData = nil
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
