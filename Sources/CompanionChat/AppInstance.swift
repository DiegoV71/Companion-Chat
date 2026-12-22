import AppKit
import Darwin

@MainActor
final class AppInstance {
    private static let bundleID = "ru.diegov.companionchat"
    private static let reopenNotification = Notification.Name("\(bundleID).reopen.\(getuid())")
    private static var legacyInstance: NSRunningApplication?

    private let descriptor: Int32
    private var reopenObservation: Observation?

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    deinit {
        Darwin.close(descriptor)
    }

    static func acquire() throws -> AppInstance? {
        legacyInstance = nil
        let files = FileManager.default
        let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
        let directory = support.appendingPathComponent(bundleID, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("instance.lock").path

        let descriptor = Darwin.open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw posixError(errno) }

        var metadata = stat()
        guard Darwin.fstat(descriptor, &metadata) == 0 else {
            let error = posixError(errno)
            Darwin.close(descriptor)
            throw error
        }
        guard (metadata.st_mode & S_IFMT) == S_IFREG, metadata.st_uid == getuid() else {
            Darwin.close(descriptor)
            throw POSIXError(.EPERM)
        }

        var result: Int32
        repeat {
            result = flock(descriptor, LOCK_EX | LOCK_NB)
        } while result == -1 && errno == EINTR
        guard result == 0 else {
            let code = errno
            Darwin.close(descriptor)
            if code == EWOULDBLOCK || code == EAGAIN { return nil }
            throw posixError(code)
        }

        // A build started before the lock was introduced won't hold it.
        if let legacy = olderInstance() {
            legacyInstance = legacy
            Darwin.close(descriptor)
            return nil
        }
        return AppInstance(descriptor: descriptor)
    }

    static func requestExistingWindow() {
        if let legacy = legacyInstance, !legacy.isTerminated, let bundleURL = legacy.bundleURL {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = false
            configuration.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration)
            return
        }
        DistributedNotificationCenter.default().postNotificationName(
            reopenNotification, object: nil, userInfo: nil, deliverImmediately: true
        )
    }

    func observeReopen(_ callback: @escaping @MainActor () -> Void) {
        let center = DistributedNotificationCenter.default()
        let token = center.addObserver(forName: Self.reopenNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { callback() }
        }
        reopenObservation = Observation(token: token)
    }

    private static func olderInstance() -> NSRunningApplication? {
        let current = NSRunningApplication.current
        guard let launchedAt = current.launchDate else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != current.processIdentifier && !$0.isTerminated }
            .filter { $0.launchDate.map { $0 < launchedAt } ?? false }
            .min { ($0.launchDate ?? .distantFuture) < ($1.launchDate ?? .distantFuture) }
    }

    private static func posixError(_ code: Int32) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    // The token is immutable, and removing a notification observer is thread-safe.
    private final class Observation: @unchecked Sendable {
        let token: NSObjectProtocol

        init(token: NSObjectProtocol) {
            self.token = token
        }

        deinit {
            DistributedNotificationCenter.default().removeObserver(token)
        }
    }
}
