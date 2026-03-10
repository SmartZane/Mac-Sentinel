import Foundation

struct ResolvedRecordingFolder {
    let url: URL
    let bookmarkData: Data
}

protocol RecordingFolderManaging {
    func restoreSavedFolder() throws -> ResolvedRecordingFolder?
    func saveFolder(_ url: URL) throws -> Data
    func clearSavedFolder()
}

final class RecordingFolderManager: RecordingFolderManaging {
    private let folderStore: RecordingFolderStoring
    private let fileManager: FileManager

    init(folderStore: RecordingFolderStoring, fileManager: FileManager = .default) {
        self.folderStore = folderStore
        self.fileManager = fileManager
    }

    func restoreSavedFolder() throws -> ResolvedRecordingFolder? {
        guard let bookmarkData = folderStore.loadBookmarkData() else {
            return nil
        }

        var isStale = false
        let resolvedURL = try URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )

        let refreshedBookmark = isStale
            ? try resolvedURL.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            : bookmarkData

        if isStale {
            folderStore.saveBookmarkData(refreshedBookmark)
        }

        return ResolvedRecordingFolder(url: resolvedURL, bookmarkData: refreshedBookmark)
    }

    func saveFolder(_ url: URL) throws -> Data {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        let bookmarkData = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        folderStore.saveBookmarkData(bookmarkData)
        return bookmarkData
    }

    func clearSavedFolder() {
        folderStore.clearBookmarkData()
    }
}
