import Foundation

final class RecordingManager: RecordingManaging {
    private let policy: RecordingPolicy
    private var rootDirectory: URL
    private var securityScopedBookmarkData: Data?
    private var activeSecurityScopedURL: URL?

    private(set) var isRecording = false
    private(set) var currentRecordingURL: URL?
    private var isStopRequested = false

    private var startAt: Date?
    private var lastMotionAt: Date?
    private var extensionDeadline: Date?

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let fileFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return formatter
    }()

    init(
        policy: RecordingPolicy = .default,
        rootDirectory: URL = RecordingManager.defaultRootDirectory(),
        securityScopedBookmarkData: Data? = nil
    ) {
        self.policy = policy
        self.rootDirectory = rootDirectory
        self.securityScopedBookmarkData = securityScopedBookmarkData
    }

    static func defaultRootDirectory() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first!
        return movies.appendingPathComponent("mac_sentinel", isDirectory: true)
    }

    var currentRootDirectory: URL {
        rootDirectory
    }

    func updateRootDirectory(_ url: URL, securityScopedBookmarkData: Data?) {
        self.rootDirectory = url
        self.securityScopedBookmarkData = securityScopedBookmarkData
    }

    func handleMotionDetected(at now: Date) -> RecordingAction {
        if isStopRequested {
            return .none
        }

        if !isRecording {
            isRecording = true
            startAt = now
            lastMotionAt = now
            extensionDeadline = now.addingTimeInterval(policy.extensionDuration)
            return .start
        }

        lastMotionAt = now
        if let extensionDeadline {
            self.extensionDeadline = max(extensionDeadline, now.addingTimeInterval(policy.extensionDuration))
        } else {
            self.extensionDeadline = now.addingTimeInterval(policy.extensionDuration)
        }
        return .none
    }

    func handleNoMotionTick(at now: Date) -> RecordingAction {
        guard isRecording,
              !isStopRequested,
              let startAt,
              let lastMotionAt else {
            return .none
        }

        let minimumStopAt = startAt.addingTimeInterval(policy.minimumDuration)
        let extensionStopAt = extensionDeadline ?? minimumStopAt
        let stopEligibleAt = max(minimumStopAt, extensionStopAt)

        let noMotionLongEnough = now.timeIntervalSince(lastMotionAt) >= policy.noMotionStopDuration
        let stopWindowReached = now >= stopEligibleAt

        if noMotionLongEnough && stopWindowReached {
            return stop(reason: .timeout)
        }

        return .none
    }

    func forceStop(reason: StopReason) -> RecordingAction {
        guard isRecording, !isStopRequested else { return .none }
        return stop(reason: reason)
    }

    func prepareRecordingURL(at date: Date) throws -> URL {
        do {
            let baseDirectory = try resolveRootDirectoryForWrite()
            let dayDirectory = baseDirectory.appendingPathComponent(Self.dayFormatter.string(from: date), isDirectory: true)
            try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

            let timestamp = Self.fileFormatter.string(from: date)
            let randomSuffix = String(UUID().uuidString.prefix(8)).lowercased()
            let fileName = "event_\(timestamp)_\(randomSuffix).mov"
            let url = dayDirectory.appendingPathComponent(fileName)

            currentRecordingURL = url
            return url
        } catch {
            stopAccessingSecurityScopedDirectoryIfNeeded()
            throw error
        }
    }

    func markRecordingFinished() {
        stopAccessingSecurityScopedDirectoryIfNeeded()
        isRecording = false
        isStopRequested = false
        startAt = nil
        lastMotionAt = nil
        extensionDeadline = nil
        currentRecordingURL = nil
    }

    private func stop(reason: StopReason) -> RecordingAction {
        isStopRequested = true
        return .stop(reason)
    }

    private func resolveRootDirectoryForWrite() throws -> URL {
        guard let securityScopedBookmarkData else {
            return rootDirectory
        }

        var isStale = false
        let resolvedURL = try URL(
            resolvingBookmarkData: securityScopedBookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )

        if isStale {
            self.securityScopedBookmarkData = try resolvedURL.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }

        if activeSecurityScopedURL == nil {
            guard resolvedURL.startAccessingSecurityScopedResource() else {
                throw NSError(
                    domain: "RecordingManager",
                    code: 2001,
                    userInfo: [NSLocalizedDescriptionKey: "Cannot access selected recording directory."]
                )
            }
            activeSecurityScopedURL = resolvedURL
        }

        return resolvedURL
    }

    private func stopAccessingSecurityScopedDirectoryIfNeeded() {
        guard let activeSecurityScopedURL else { return }
        activeSecurityScopedURL.stopAccessingSecurityScopedResource()
        self.activeSecurityScopedURL = nil
    }
}
