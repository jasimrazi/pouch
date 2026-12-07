import AppKit
import CryptoKit
import Foundation
import Observation

@MainActor
@Observable
final class ClipboardStore {
    static let maxImageBytes = 20 * 1024 * 1024

    private(set) var items: [ClipboardItem] = []

    let baseDirectoryURL: URL
    let imagesDirectoryURL: URL
    private let historyFileURL: URL
    private let historyLimitProvider: () -> Int

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(
        baseDirectoryURL: URL? = nil,
        historyLimitProvider: @escaping () -> Int = { AppSettings.shared.historyLimit }
    ) {
        let resolvedBase: URL
        if let baseDirectoryURL {
            resolvedBase = baseDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            resolvedBase = appSupport.appendingPathComponent("Pouch", isDirectory: true)
        }

        self.baseDirectoryURL = resolvedBase
        self.imagesDirectoryURL = resolvedBase.appendingPathComponent("images", isDirectory: true)
        self.historyFileURL = resolvedBase.appendingPathComponent("history.json", isDirectory: false)
        self.historyLimitProvider = historyLimitProvider

        ensureDirectoriesExist()
        load()
    }

    var hasUnpinnedItems: Bool {
        items.contains { !$0.isPinned }
    }

    func filteredItems(matching query: String) -> [ClipboardItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return items
        }

        return items.filter { item in
            switch item.type {
            case .text:
                return item.text?.localizedCaseInsensitiveContains(trimmed) == true
            case .file:
                return item.fileURLs?.contains(where: {
                    URL(fileURLWithPath: $0).lastPathComponent.localizedCaseInsensitiveContains(trimmed)
                }) == true
            case .image:
                return false
            }
        }
    }

    func addText(_ text: String, sourceAppName: String?, timestamp: Date = Date()) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let candidate = ClipboardItem(
            type: .text,
            text: text,
            timestamp: timestamp,
            sourceAppName: sourceAppName
        )
        insertOrPromote(candidate)
    }

    func addImage(
        pngData: Data,
        width: Int,
        height: Int,
        sourceAppName: String?,
        timestamp: Date = Date(),
        persistToDisk: Bool = true
    ) {
        guard !pngData.isEmpty else {
            return
        }
        if persistToDisk && pngData.count > Self.maxImageBytes {
            return
        }

        let hash = sha256Hex(for: pngData)
        if let existingIndex = items.firstIndex(where: { $0.type == .image && $0.imageHash == hash }) {
            let existing = items.remove(at: existingIndex)
            let promoted = ClipboardItem(
                id: existing.id,
                type: .image,
                imagePath: existing.imagePath,
                imageWidth: existing.imageWidth ?? width,
                imageHeight: existing.imageHeight ?? height,
                imageHash: hash,
                timestamp: timestamp,
                isPinned: existing.isPinned,
                sourceAppName: sourceAppName ?? existing.sourceAppName,
                persistToDisk: existing.persistToDisk,
                inMemoryImageData: existing.inMemoryImageData
            )
            items.insert(promoted, at: 0)
            normalizeAndPersist()
            return
        }

        let id = UUID()
        let item: ClipboardItem
        if persistToDisk {
            let filename = "\(id.uuidString).png"
            let destinationURL = imagesDirectoryURL.appendingPathComponent(filename, isDirectory: false)

            ensureDirectoriesExist()
            do {
                try pngData.write(to: destinationURL, options: .atomic)
            } catch {
                return
            }

            item = ClipboardItem(
                id: id,
                type: .image,
                imagePath: filename,
                imageWidth: width,
                imageHeight: height,
                imageHash: hash,
                timestamp: timestamp,
                sourceAppName: sourceAppName,
                persistToDisk: true
            )
        } else {
            item = ClipboardItem(
                id: id,
                type: .image,
                imagePath: nil,
                imageWidth: width,
                imageHeight: height,
                imageHash: hash,
                timestamp: timestamp,
                sourceAppName: sourceAppName,
                persistToDisk: false,
                inMemoryImageData: pngData
            )
        }

        items.insert(item, at: 0)
        normalizeAndPersist()
    }

    func addFiles(_ urls: [URL], sourceAppName: String?, timestamp: Date = Date()) {
        let paths = urls.map(\.path).filter { !$0.isEmpty }
        guard !paths.isEmpty else { return }

        let candidate = ClipboardItem(
            type: .file,
            fileURLs: paths,
            timestamp: timestamp,
            sourceAppName: sourceAppName
        )
        insertOrPromote(candidate)
    }

    func togglePin(for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isPinned.toggle()
        normalizeAndPersist()
    }

    func deleteItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        deleteImageFile(for: removed)
        save()
    }

    func clearUnpinned() {
        let unpinned = items.filter { !$0.isPinned }
        for item in unpinned {
            deleteImageFile(for: item)
        }
        items.removeAll { !$0.isPinned }
        save()
    }

    func enforceHistoryLimit() {
        normalizeAndPersist()
    }

    func imageURL(for item: ClipboardItem) -> URL? {
        guard item.type == .image, let imagePath = item.imagePath else {
            return nil
        }
        return imagesDirectoryURL.appendingPathComponent(imagePath, isDirectory: false)
    }

    func imageData(for item: ClipboardItem) -> Data? {
        if let inMemoryImageData = item.inMemoryImageData {
            return inMemoryImageData
        }
        guard let url = imageURL(for: item) else { return nil }
        return try? Data(contentsOf: url)
    }

    // MARK: - Private

    private func insertOrPromote(_ candidate: ClipboardItem) {
        if let existingIndex = items.firstIndex(where: { $0.matchesContent(of: candidate) }) {
            let existing = items.remove(at: existingIndex)
            let promoted = ClipboardItem(
                id: existing.id,
                type: existing.type,
                text: existing.text,
                imagePath: existing.imagePath,
                imageWidth: existing.imageWidth,
                imageHeight: existing.imageHeight,
                imageHash: existing.imageHash,
                fileURLs: existing.fileURLs,
                timestamp: candidate.timestamp,
                isPinned: existing.isPinned,
                sourceAppName: candidate.sourceAppName ?? existing.sourceAppName,
                persistToDisk: existing.persistToDisk,
                inMemoryImageData: existing.inMemoryImageData
            )
            items.insert(promoted, at: 0)
        } else {
            items.insert(candidate, at: 0)
        }
        normalizeAndPersist()
    }

    private func normalizeAndPersist() {
        let limit = max(1, historyLimitProvider())

        let pinned = items
            .filter(\.isPinned)
            .sorted { $0.timestamp > $1.timestamp }

        var unpinned = items
            .filter { !$0.isPinned }
            .sorted { $0.timestamp > $1.timestamp }

        if unpinned.count > limit {
            let evicted = unpinned.suffix(from: limit)
            for item in evicted {
                deleteImageFile(for: item)
            }
            unpinned = Array(unpinned.prefix(limit))
        }

        items = pinned + unpinned
        save()
    }

    private func ensureDirectoriesExist() {
        let fm = FileManager.default
        try? fm.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: imagesDirectoryURL, withIntermediateDirectories: true)
    }

    private func deleteImageFile(for item: ClipboardItem) {
        guard let url = imageURL(for: item) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: historyFileURL.path) else {
            items = []
            return
        }

        do {
            let data = try Data(contentsOf: historyFileURL)
            let decoded = try decoder.decode([ClipboardItem].self, from: data)
            items = decoded.filter { item in
                if item.type == .image {
                    guard let url = imageURL(for: item) else { return false }
                    return FileManager.default.fileExists(atPath: url.path)
                }
                return true
            }
            normalizeOrderOnly()
        } catch {
            items = []
        }
    }

    private func normalizeOrderOnly() {
        let pinned = items.filter(\.isPinned).sorted { $0.timestamp > $1.timestamp }
        let unpinned = items.filter { !$0.isPinned }.sorted { $0.timestamp > $1.timestamp }
        items = pinned + unpinned
    }

    private func save() {
        ensureDirectoriesExist()
        do {
            let persistableItems = items.filter(\.persistToDisk)
            let data = try encoder.encode(persistableItems)
            try data.write(to: historyFileURL, options: .atomic)
        } catch {
            // Avoid crashing if disk write fails transiently
        }
    }

    private func sha256Hex(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
