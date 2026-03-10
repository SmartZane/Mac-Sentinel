import Foundation

protocol RecordingFolderStoring {
    func loadBookmarkData() -> Data?
    func saveBookmarkData(_ data: Data)
    func clearBookmarkData()
}

final class RecordingFolderStore: RecordingFolderStoring {
    private let defaults: UserDefaults
    private let bookmarkKey: String

    init(defaults: UserDefaults = .standard, bookmarkKey: String = "recordingFolderBookmark") {
        self.defaults = defaults
        self.bookmarkKey = bookmarkKey
    }

    func loadBookmarkData() -> Data? {
        defaults.data(forKey: bookmarkKey)
    }

    func saveBookmarkData(_ data: Data) {
        defaults.set(data, forKey: bookmarkKey)
    }

    func clearBookmarkData() {
        defaults.removeObject(forKey: bookmarkKey)
    }
}
