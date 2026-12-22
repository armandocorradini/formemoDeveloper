import Foundation
import CoreData
import SwiftData
import os


#if DEBUG
/// Diagnostic-only state machine for correlating CloudKit mirroring events
/// with application lifecycle transitions. It performs no I/O and retains
/// only currently active event identifiers plus aggregate counters.
struct CloudKitRuntimeEventTracker {
    struct ActiveEvent {
        let type: String
        let startDate: Date
    }

    private(set) var activeEvents: [UUID: ActiveEvent] = [:]
    private(set) var startedCount = 0
    private(set) var completedCount = 0
    private(set) var failedCount = 0
    private(set) var lifecyclePhase = "unknown"
    private(set) var lastEventAt: Date?

    mutating func setLifecyclePhase(_ phase: String) {
        lifecyclePhase = phase
    }

    mutating func record(
        identifier: UUID,
        type: String,
        startDate: Date,
        endDate: Date?,
        succeeded: Bool
    ) {
        lastEventAt = endDate ?? startDate
        if endDate != nil {
            // Count only events whose start was observed in this process. This
            // also makes repeated terminal notifications idempotent.
            if activeEvents.removeValue(forKey: identifier) != nil {
                if succeeded { completedCount += 1 } else { failedCount += 1 }
            }
        } else if activeEvents[identifier] == nil {
            activeEvents[identifier] = ActiveEvent(type: type, startDate: startDate)
            startedCount += 1
        }
    }

    var diagnosticSummary: String {
        let active = activeEvents.map { "\($0.key.uuidString):\($0.value.type)" }.sorted().joined(separator: ",")
        return "phase=\(lifecyclePhase) activeCount=\(activeEvents.count) active=[\(active)] started=\(startedCount) completed=\(completedCount) failed=\(failedCount)"
    }
}
#endif

@MainActor
final class PersistenceOperationCoordinator {

    static let shared = PersistenceOperationCoordinator()

    enum Operation: String {
        case reset
        case restore
        case delete
    }

    enum CoordinatorError: LocalizedError {
        case operationAlreadyRunning
        case noOperation
        case cloudKitTimeout(Operation)
        case cloudKitFailure(String)
        case fileSystemNotSettled

        var errorDescription: String? {
            switch self {
            case .operationAlreadyRunning:
                return "Another persistence operation is already in progress."
            case .noOperation:
                return "No persistence operation is active."
            case .cloudKitTimeout(let operation):
                return "\(operation.rawValue.capitalized) could not be completed because CloudKit synchronization did not settle within the allowed time."
            case .cloudKitFailure(let message):
                return "CloudKit synchronization failed: \(message)"
            case .fileSystemNotSettled:
                return "iCloud file storage did not reach a stable state."
            }
        }
    }

    private let quietInterval: TimeInterval = 2
    private let timeout: TimeInterval = 120

    private var cloudKitObserver: NSObjectProtocol?
    private var remoteChangeObserver: NSObjectProtocol?

    private var currentOperation: Operation?
    private var operationStartedAt: Date?

    // Tracks CloudKit events for the lifetime of the app, not only while a
    // reset/restore/delete operation is running. This prevents begin() from
    // losing imports or exports that were already active.
    private var activeCloudKitEvents: Set<UUID> = []
    private var exportCompletedAfterStart = false

    private var lastCloudKitEventAt = Date.distantPast
    private var lastRemoteChangeAt = Date.distantPast
    private var cloudKitFailure: String?

    private struct CloudKitEventSnapshot: Sendable {
        let identifier: UUID
        let isExport: Bool
        let startDate: Date
        let endDate: Date?
        let succeeded: Bool
        let errorMessage: String?
    }

    private init() {}

    /// Install the observers before the persistent container starts mirroring.
    /// The observers do no database work and retain only event identifiers and
    /// timestamps. Call this once during app initialization.
    func startMonitoring() {
        installObservers()
    }

    func begin(_ operation: Operation) throws {
        guard currentOperation == nil else {
            throw CoordinatorError.operationAlreadyRunning
        }

        // Keep activeCloudKitEvents intact: an import/export may have started
        // before this operation and must remain visible to the settlement check.
        installObservers()

        currentOperation = operation
        operationStartedAt = Date()
        exportCompletedAfterStart = false
        cloudKitFailure = nil
        let now = Date()
        lastCloudKitEventAt = now
        lastRemoteChangeAt = now
    }

    func finish() {
        currentOperation = nil
        operationStartedAt = nil
        // Do not clear the app-wide active event set. Monitoring continues
        // between operations so the next begin() sees events already in flight.
        exportCompletedAfterStart = false
        cloudKitFailure = nil
    }

    func waitForSettlement(
        requireExport: Bool,
        expectedFiles: [URL] = [],
        directoriesThatMustBeEmpty: [URL] = []
    ) async throws {

        guard let operation = currentOperation,
              let startedAt = operationStartedAt else {
            throw CoordinatorError.noOperation
        }

        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {

            try Task.checkCancellation()

            if let cloudKitFailure {
                throw CoordinatorError.cloudKitFailure(cloudKitFailure)
            }

            let cloudKitQuiet =
                activeCloudKitEvents.isEmpty &&
                Date().timeIntervalSince(lastCloudKitEventAt) >= quietInterval &&
                Date().timeIntervalSince(lastRemoteChangeAt) >= quietInterval

            let exportReady =
                !requireExport || exportCompletedAfterStart

            let filesReady = fileSystemIsSettled(
                expectedFiles: expectedFiles,
                directoriesThatMustBeEmpty: directoriesThatMustBeEmpty
            )

            if exportReady && cloudKitQuiet && filesReady {
                AppLogger.persistence.notice(
                    "Persistence operation \(operation.rawValue) settled after \(Date().timeIntervalSince(startedAt))s"
                )
                return
            }

            try await Task.sleep(for: .milliseconds(250))
        }

        if !fileSystemIsSettled(
            expectedFiles: expectedFiles,
            directoriesThatMustBeEmpty: directoriesThatMustBeEmpty
        ) {
            throw CoordinatorError.fileSystemNotSettled
        }

        let cloudKitQuietFor = Date().timeIntervalSince(lastCloudKitEventAt)
        let remoteChangeQuietFor = Date().timeIntervalSince(lastRemoteChangeAt)
        AppLogger.persistence.error(
            "Persistence operation \(operation.rawValue) timed out: activeCloudKitEvents=\(self.activeCloudKitEvents.count), exportCompleted=\(self.exportCompletedAfterStart), cloudKitQuietFor=\(String(format: "%.2f", cloudKitQuietFor))s, remoteChangeQuietFor=\(String(format: "%.2f", remoteChangeQuietFor))s"
        )
        throw CoordinatorError.cloudKitTimeout(operation)
    }

    private func installObservers() {
        if cloudKitObserver == nil {
            cloudKitObserver = NotificationCenter.default.addObserver(
                forName: NSPersistentCloudKitContainer.eventChangedNotification,
                object: nil,
                queue: .main
            ) { notification in
                guard
                    let event = notification.userInfo?[
                        NSPersistentCloudKitContainer.eventNotificationUserInfoKey
                    ] as? NSPersistentCloudKitContainer.Event
                else {
                    return
                }

                let snapshot = CloudKitEventSnapshot(
                    identifier: event.identifier,
                    isExport: event.type == .export,
                    startDate: event.startDate,
                    endDate: event.endDate,
                    succeeded: event.succeeded,
                    errorMessage: event.error?.localizedDescription
                )

                Task { @MainActor in
                    PersistenceOperationCoordinator.shared.consumeCloudKitEvent(snapshot)
                }
            }
        }

        if remoteChangeObserver == nil {
            remoteChangeObserver = NotificationCenter.default.addObserver(
                forName: .NSPersistentStoreRemoteChange,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    PersistenceOperationCoordinator.shared.recordRemoteChange()
                }
            }
        }
    }

    private func recordRemoteChange() {
        guard currentOperation != nil else {
            return
        }

        lastRemoteChangeAt = Date()
    }

    private func consumeCloudKitEvent(
        _ event: CloudKitEventSnapshot
    ) {
        // Maintain the active set continuously, including when no explicit
        // persistence operation is running.
        if event.endDate == nil {
            activeCloudKitEvents.insert(event.identifier)
        } else {
            activeCloudKitEvents.remove(event.identifier)
        }

        guard let operationStartedAt,
              currentOperation != nil else {
            return
        }

        lastCloudKitEventAt = Date()

        let eventOverlapsOperation =
            event.startDate >= operationStartedAt ||
            (event.endDate.map { $0 >= operationStartedAt } ?? false)

        guard eventOverlapsOperation else {
            return
        }

        // Only an export that began after the local deletion can satisfy the
        // reset's export requirement. An export already in flight at begin()
        // must not certify the newly-created deletions.
        if event.isExport,
           event.startDate >= operationStartedAt,
           event.endDate != nil,
           event.succeeded {
            exportCompletedAfterStart = true
        }

        if event.endDate != nil,
           !event.succeeded {
            cloudKitFailure =
                event.errorMessage
                ?? "CloudKit event \(event.identifier) failed."
        }
    }

    private func fileSystemIsSettled(
        expectedFiles: [URL],
        directoriesThatMustBeEmpty: [URL]
    ) -> Bool {

        let fileManager = FileManager.default

        for directory in directoriesThatMustBeEmpty {

            guard fileManager.fileExists(atPath: directory.path) else {
                continue
            }

            guard
                let contents = try? fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: []
                )
            else {
                return false
            }

            if !contents.isEmpty {
                return false
            }
        }

        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemIsUploadedKey,
            .ubiquitousItemIsUploadingKey,
            .ubiquitousItemIsDownloadingKey,
            .ubiquitousItemHasUnresolvedConflictsKey
        ]

        for url in expectedFiles {

            guard fileManager.fileExists(atPath: url.path) else {
                return false
            }

            guard let values = try? url.resourceValues(forKeys: keys) else {
                return false
            }

            guard values.ubiquitousItemIsUploading != true,
                  values.ubiquitousItemIsDownloading != true,
                  values.ubiquitousItemHasUnresolvedConflicts != true
            else {
                return false
            }

            if values.isUbiquitousItem == true,
               values.ubiquitousItemIsUploaded != true {
                return false
            }
        }

        return true
    }

}
