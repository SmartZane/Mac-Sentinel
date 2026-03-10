import Foundation
import OSLog

final class LogManager: LogManaging {
    static let shared = LogManager()

    private let logger = Logger(subsystem: "com.shenzhen.mac-sentinel", category: "app")
    private let queue = DispatchQueue(label: "com.shenzhen.mac-sentinel.log")
    private let logDirectoryURL: URL
    private let logFileURL: URL
    private let timestampFormatter = ISO8601DateFormatter()
    private let retainedLogFileCount = 14

    private init() {
        let logDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("mac_sentinel", isDirectory: true)
            .appendingPathComponent("logs", isDirectory: true)
        self.logDirectoryURL = logDirectory

        try? FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = .current
        dayFormatter.dateFormat = "yyyy-MM-dd"

        let fileName = "app_\(dayFormatter.string(from: Date())).log"
        self.logFileURL = logDirectory.appendingPathComponent(fileName)

        if !FileManager.default.fileExists(atPath: logFileURL.path) {
            _ = FileManager.default.createFile(atPath: logFileURL.path, contents: nil)
        }

        cleanupOldLogs()
    }

    func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        append(level: "INFO", message: message)
    }

    func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        append(level: "ERROR", message: message)
    }

    private func append(level: String, message: String) {
        queue.async {
            let line = "\(self.timestampFormatter.string(from: Date())) [\(level)] \(message)\n"
            guard let handle = try? FileHandle(forWritingTo: self.logFileURL) else { return }
            defer { try? handle.close() }
            do {
                try handle.seekToEnd()
                handle.write(Data(line.utf8))
            } catch {
                self.logger.error("Failed to write log file: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func cleanupOldLogs() {
        guard let fileURLs = try? FileManager.default.contentsOfDirectory(
            at: logDirectoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let dailyLogs = fileURLs
            .filter { $0.lastPathComponent.hasPrefix("app_") && $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        guard dailyLogs.count > retainedLogFileCount else { return }

        for oldFile in dailyLogs.prefix(dailyLogs.count - retainedLogFileCount) {
            try? FileManager.default.removeItem(at: oldFile)
        }
    }
}
