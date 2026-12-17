
import SwiftData
import Foundation
import os

@Model
final class TaskAttachment {
    
    var id: UUID = UUID()
    
    var originalName: String = ""
    //    var fileName: String = ""
    var contentType: String = ""
    var createdAt: Date = Date()
    var relativePath: String = ""
    
    
    var task: TodoTask?
    
    init(
        originalName: String,
        relativePath: String,
        //        fileName: String ,
        contentType: String,
        task: TodoTask?
    ) {
        self.originalName = originalName
        //        self.fileName = fileName
        self.relativePath = relativePath
        self.contentType = contentType
        self.task = task
    }
}
extension TaskAttachment {
    
    /// Local persistent asset directory.
    ///
    /// This is deliberately independent of iCloud availability. The resolver
    /// uses this directory as its first local source; iCloud remains a
    /// separate fallback/source until the storage write path is migrated.
    static var attachmentsDirectory: URL? {
        AssetDirectoryCoordinator.localDirectory(for: .taskAttachments)
            ?? legacyAttachmentsDirectory()
    }
    
    static func ensureAttachmentsDirectoryForWrite() throws -> URL {
        try AssetDirectoryCoordinator.ensureCanonicalDirectory(
            for: .taskAttachments
        )
    }
    
    static var trashDirectory: URL? {
        FileManager.default
            .urls(
                for: .documentDirectory,
                in: .userDomainMask
            )
            .first?
            .appendingPathComponent(
                "TaskAttachments_Trash",
                isDirectory: true
            )
    }

    private static func legacyCloudTrashDirectory() -> URL? {
        guard let containerURL = FileManager.default.url(
            forUbiquityContainerIdentifier:
                "iCloud.corradini.armando.NewTask"
        ) else {
            return nil
        }

        return containerURL
            .appendingPathComponent(
                "Documents",
                isDirectory: true
            )
            .appendingPathComponent(
                "TaskAttachments_Trash",
                isDirectory: true
            )
    }


    
    static func trashFileURL(
        trashFileName: String
    ) -> URL? {

        let fm = FileManager.default

        // 1. Canonical local Trash
        if let local = trashDirectory?
            .appendingPathComponent(trashFileName),
           fm.fileExists(atPath: local.path) {
            return local
        }

        // 2. Canonical iCloud Trash
        if let legacy = legacyCloudTrashDirectory()?
            .appendingPathComponent(trashFileName),
           fm.fileExists(atPath: legacy.path) {
            return legacy
        }

        // 3. CloudDocs conflict Trash directories
        for directory in duplicateCloudTrashDirectories() {
            let candidate = directory.appendingPathComponent(trashFileName)

            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        return nil
    }
    

    private static func legacyAttachmentsDirectory() -> URL? {
        guard let directory = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first?.appendingPathComponent(
            "TaskAttachments",
            isDirectory: true
        ) else {
            return nil
        }

        guard FileManager.default.fileExists(atPath: directory.path) else {
            return nil
        }

        return directory
    }

    private static func cloudAttachmentsDirectory() -> URL? {

        guard let containerURL = FileManager.default.url(
            forUbiquityContainerIdentifier: "iCloud.corradini.armando.NewTask"
        ) else {
            return nil
        }

        return containerURL
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("TaskAttachments", isDirectory: true)
    }

    private static func duplicateCloudAttachmentDirectories() -> [URL] {
        guard let containerURL = FileManager.default.url(
            forUbiquityContainerIdentifier: "iCloud.corradini.armando.NewTask"
        ) else {
            return []
        }

        let fm = FileManager.default
        let documents = containerURL.appendingPathComponent("Documents", isDirectory: true)
        guard let items = try? fm.contentsOfDirectory(
            at: documents,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        // CloudDocs may suffix a concurrently-created directory with a number.
        // These are read-only fallback locations; imports always use the canonical
        // TaskAttachments directory.
        return items.filter { url in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                return false
            }
            let name = url.lastPathComponent
            return name.hasPrefix("TaskAttachments ")
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func duplicateCloudTrashDirectories() -> [URL] {
        guard let containerURL = FileManager.default.url(
            forUbiquityContainerIdentifier: "iCloud.corradini.armando.NewTask"
        ) else {
            return []
        }

        let fm = FileManager.default
        let documents = containerURL.appendingPathComponent(
            "Documents",
            isDirectory: true
        )

        guard let items = try? fm.contentsOfDirectory(
            at: documents,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return items.filter { url in
            guard
                (try? url.resourceValues(
                    forKeys: [.isDirectoryKey]
                ))?.isDirectory == true
            else {
                return false
            }

            return url.lastPathComponent.hasPrefix("TaskAttachments_Trash ")
        }
        .sorted {
            $0.lastPathComponent < $1.lastPathComponent
        }
    }
    
    
    
    
    
    private static func resolvedExistingURL(
        relativePath: String
    ) -> URL? {
        let fileManager = FileManager.default

        // 1. Canonical local storage.
        if let localDirectory = attachmentsDirectory {
            let localURL = localDirectory.appendingPathComponent(relativePath)
            if fileManager.fileExists(atPath: localURL.path) {
                return localURL
            }
        }

        // 2. Legacy iCloud storage.
        // The resolver only returns the URL. Downloading remains the
        // responsibility of loadDataAsync().
        if let cloudDirectory = cloudAttachmentsDirectory() {
            let cloudURL = cloudDirectory.appendingPathComponent(relativePath)
            let exists = fileManager.fileExists(atPath: cloudURL.path)

            let values = try? cloudURL.resourceValues(forKeys: [
                .isUbiquitousItemKey,
                .ubiquitousItemDownloadingStatusKey,
                .fileSizeKey
            ])

            let status = values?.ubiquitousItemDownloadingStatus
            let isUbiquitous = values?.isUbiquitousItem ?? false
            let size = values?.fileSize ?? 0

            if isUbiquitous || exists {
                if !exists || status == .notDownloaded {
                    return cloudURL
                }

                if status == .current || status == .downloaded,
                   size > 0 {
                    if let localDirectory = attachmentsDirectory {
                        let localURL = localDirectory.appendingPathComponent(
                            relativePath
                        )

                        if !fileManager.fileExists(atPath: localURL.path) {
                            do {
                                try fileManager.createDirectory(
                                    at: localDirectory,
                                    withIntermediateDirectories: true
                                )

                                let coordinator = NSFileCoordinator()
                                var coordinationError: NSError?
                                var copyError: Error?

                                coordinator.coordinate(
                                    readingItemAt: cloudURL,
                                    options: [],
                                    writingItemAt: localURL,
                                    options: .forReplacing,
                                    error: &coordinationError
                                ) { sourceURL, destinationURL in
                                    do {
                                        try fileManager.copyItem(
                                            at: sourceURL,
                                            to: destinationURL
                                        )
                                    } catch {
                                        copyError = error
                                    }
                                }

                                if let coordinationError {
                                    throw coordinationError
                                }

                                if let copyError {
                                    throw copyError
                                }

                                let localSize =
                                    (try? fileManager.attributesOfItem(
                                        atPath: localURL.path
                                    )[.size] as? NSNumber)?.int64Value ?? 0

                                if localSize > 0 {
                                    return localURL
                                }
                            } catch {
                                // Keep diagnostics useful without exposing
                                // attachment names, paths, or error details.
                                DebugLog.write(
                                    "Attachment resolver: cloud-to-local copy failed"
                                )
                            }
                        } else {
                            return localURL
                        }
                    }

                    return cloudURL
                }

                if exists, size > 0 {
                    return cloudURL
                }
            }
        }

        // CloudDocs conflict directories can contain files referenced by
        // existing SwiftData records. These locations are read-only fallbacks.
        for duplicateDirectory in duplicateCloudAttachmentDirectories() {
            let candidate = duplicateDirectory.appendingPathComponent(relativePath)
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        // 3. Legacy local storage.
        if let legacyURL = legacyAttachmentsDirectory()?
            .appendingPathComponent(relativePath),
           fileManager.fileExists(atPath: legacyURL.path) {
            return legacyURL
        }

        // 4. Trash recovery fallback.
        var trashDirectories: [URL] = []

        if let trashDirectory {
            trashDirectories.append(trashDirectory)
        }

        if let legacyTrashDirectory = legacyCloudTrashDirectory() {
            trashDirectories.append(legacyTrashDirectory)
        }

        trashDirectories.append(contentsOf: duplicateCloudTrashDirectories())

        for directory in trashDirectories {
            guard let recoveredURL = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ).first(where: {
                $0.lastPathComponent.hasSuffix(relativePath)
            }) else {
                continue
            }

            return recoveredURL
        }

        // Keep only a generic failure marker; never include attachment names.
        DebugLog.write("Attachment resolver: file not found")
        return nil
    }

    var isActuallyAvailable: Bool {

        guard let url = fileURL else {
            return false
        }

        let fm = FileManager.default

        guard fm.fileExists(atPath: url.path) else {
            return false
        }

        let size = (try? fm.attributesOfItem(
            atPath: url.path
        )[.size] as? Int64) ?? 0

        guard size > 0 else {
            return false
        }

        return true
    }
    
    var fileURL: URL? {

        Self.resolvedExistingURL(
            relativePath: relativePath
        )
    }
    
    /// Checks every attachment before any task-deletion mutation begins.
    @MainActor
    static func attachmentsAreSafeToDelete(
        _ attachments: [TaskAttachment]
    ) -> Bool {
        attachments.allSatisfy { isSafeToDelete($0) }
    }

    /// A locally complete copy is sufficient for safe deletion. iCloud upload
    /// state is independent: the local file can be recovered from Trash.
    @MainActor
    private static func isSafeToDelete(_ attachment: TaskAttachment) -> Bool {
        guard !attachment.relativePath.isEmpty,
              let localDirectory = attachmentsDirectory else {
            return false
        }

        let fileManager = FileManager.default
        let localURL = localDirectory.appendingPathComponent(
            attachment.relativePath,
            isDirectory: false
        )

        guard fileManager.fileExists(atPath: localURL.path),
              let localAttributes = try? fileManager.attributesOfItem(
                atPath: localURL.path
              ),
              let localSize = localAttributes[.size] as? NSNumber,
              localSize.int64Value > 0 else {
            return false
        }

        return true
    }

    private static func cloudFileIsFullyUploaded(at url: URL) -> Bool {
        let resourceKeys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemIsUploadedKey,
            .ubiquitousItemIsUploadingKey,
            .ubiquitousItemIsDownloadingKey,
            .ubiquitousItemHasUnresolvedConflictsKey
        ]

        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var isReady = false

        coordinator.coordinate(
            readingItemAt: url,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            guard let values = try? coordinatedURL.resourceValues(
                forKeys: resourceKeys
            ) else {
                return
            }

            isReady =
                values.isUbiquitousItem == true &&
                values.ubiquitousItemIsUploaded == true &&
                values.ubiquitousItemIsUploading == false &&
                values.ubiquitousItemIsDownloading == false &&
                values.ubiquitousItemHasUnresolvedConflicts == false
        }

        return coordinationError == nil && isReady
    }

    var fileStatus: FileStatus {
        
        guard let url = fileURL else { return .missing }
        
        let fm = FileManager.default
        
        let exists = fm.fileExists(atPath: url.path)
        
        let values = try? url.resourceValues(forKeys: [
            .ubiquitousItemDownloadingStatusKey
        ])
        
        let status = values?.ubiquitousItemDownloadingStatus
        
        switch status {
            
        case .current:
            return exists ? .ready : .downloading
            
        case .downloaded:
            return exists ? .ready : .downloading
            
        case .notDownloaded:
            return .notDownloaded
            
        default:
            return exists ? .ready : .downloading
        }
    }
    
    
    func deleteFileIfNeeded() throws -> String? {
        guard
            let attachmentsDirectory = Self.attachmentsDirectory,
            Self.isSafeRelativeAssetPath(relativePath)
        else {
            throw CocoaError(.fileNoSuchFile)
        }

        let fm = FileManager.default
        let rootURL = attachmentsDirectory.standardizedFileURL
        let sourceURL = rootURL
            .appendingPathComponent(relativePath, isDirectory: false)
            .standardizedFileURL

        // The resolved source must remain inside the canonical attachment directory.
        let rootPrefix = rootURL.path.hasSuffix("/")
            ? rootURL.path
            : rootURL.path + "/"

        guard sourceURL.path.hasPrefix(rootPrefix) else {
            throw CocoaError(.fileWriteNoPermission)
        }

        // Reject symbolic-link ancestors so a valid-looking relative path cannot
        // redirect the move outside the attachment directory.
        var ancestorURL = rootURL
        let pathComponents = relativePath.split(separator: "/")
        for component in pathComponents.dropLast() {
            ancestorURL.appendPathComponent(String(component), isDirectory: true)
            if fm.fileExists(atPath: ancestorURL.path) {
                let values = try ancestorURL.resourceValues(forKeys: [
                    .isDirectoryKey,
                    .isSymbolicLinkKey
                ])
                guard values.isDirectory == true,
                      values.isSymbolicLink != true else {
                    throw CocoaError(.fileWriteNoPermission)
                }
            }
        }

        if fm.fileExists(atPath: sourceURL.path) {
            let values = try sourceURL.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values.isSymbolicLink != true else {
                throw CocoaError(.fileWriteNoPermission)
            }
        }

        // Se il file non esiste già → nessuna azione
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw CocoaError(.fileWriteNoPermission)
        }

        guard let trashDir = Self.trashDirectory else {
            AppLogger.persistence.fault(
                "Trash directory unavailable. Cleanup aborted."
            )
            throw CocoaError(.fileWriteNoPermission)
        }

        do {
            try fm.createDirectory(
                at: trashDir,
                withIntermediateDirectories: true
            )
        } catch {
            AppLogger.persistence.error(
                "Unable to create TaskAttachments Trash directory: \(error.localizedDescription)"
            )
            throw error
        }
        
        // Nome unico per evitare collisioni
        let uniqueName = UUID().uuidString + "_" + sourceURL.lastPathComponent
        let destinationURL = trashDir.appendingPathComponent(uniqueName)

        let coordinator = NSFileCoordinator()
        var coordError: NSError?
        var result: String? = nil

        coordinator.coordinate(
            writingItemAt: sourceURL,
            options: .forMoving,
            writingItemAt: destinationURL,
            options: .forReplacing,
            error: &coordError
        ) { readURL, writeURL in
            do {
                try fm.moveItem(at: readURL, to: writeURL)

                // 🔥 verifica reale
                let size = (try? fm.attributesOfItem(atPath: writeURL.path)[.size] as? Int64) ?? 0
                if size == 0 {
                    try? fm.removeItem(at: writeURL)
                    throw NSError(domain: "AttachmentImporter", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "Moved file is empty"
                    ])
                }

                result = writeURL.lastPathComponent
            } catch {
                AppLogger.persistence.fault(
                    "Move to Trash failed: \(error.localizedDescription)"
                )

                result = nil
            }
        }

        if let coordError {
            AppLogger.persistence.fault(
                "Attachment file coordination failed: \(coordError.localizedDescription)"
            )
            throw coordError
        }

        guard let result else { throw CocoaError(.fileWriteUnknown) }

        return result
    }
    
    /// Restores a staged attachment to its canonical local path. The operation
    /// is idempotent when the file is already restored and the Trash copy is gone.
    /// It never overwrites an existing destination or follows symlink ancestors.
    static func restoreFileFromTrash(
        trashFileName: String,
        relativePath: String
    ) throws {
        guard !trashFileName.isEmpty,
              !trashFileName.contains("/"),
              !trashFileName.contains("\\"),
              trashFileName != ".",
              trashFileName != "..",
              isSafeRelativeAssetPath(relativePath),
              let attachmentsDirectory = attachmentsDirectory else {
            throw CocoaError(.fileWriteNoPermission)
        }

        let fm = FileManager.default
        let rootURL = attachmentsDirectory.standardizedFileURL
        let destinationURL = rootURL
            .appendingPathComponent(relativePath, isDirectory: false)
            .standardizedFileURL
        let rootPrefix = rootURL.path.hasSuffix("/")
            ? rootURL.path
            : rootURL.path + "/"

        guard destinationURL.path.hasPrefix(rootPrefix) else {
            throw CocoaError(.fileWriteNoPermission)
        }

        guard let sourceURL = trashFileURL(trashFileName: trashFileName)?.standardizedFileURL else {
            // A prior restore may already have completed before a retry.
            if fm.fileExists(atPath: destinationURL.path) {
                return
            }
            throw CocoaError(.fileNoSuchFile)
        }

        if fm.fileExists(atPath: destinationURL.path) {
            throw CocoaError(.fileWriteFileExists)
        }

        var ancestorURL = rootURL
        let components = relativePath.split(separator: "/")
        for component in components.dropLast() {
            ancestorURL.appendPathComponent(String(component), isDirectory: true)
            if fm.fileExists(atPath: ancestorURL.path) {
                let values = try ancestorURL.resourceValues(forKeys: [
                    .isDirectoryKey,
                    .isSymbolicLinkKey
                ])
                guard values.isDirectory == true,
                      values.isSymbolicLink != true else {
                    throw CocoaError(.fileWriteNoPermission)
                }
            } else {
                try fm.createDirectory(
                    at: ancestorURL,
                    withIntermediateDirectories: true
                )
            }
        }

        let sourceValues = try sourceURL.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard sourceValues.isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }

        var coordinationError: NSError?
        var moveError: Error?
        NSFileCoordinator().coordinate(
            writingItemAt: sourceURL,
            options: .forMoving,
            writingItemAt: destinationURL,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedSource, coordinatedDestination in
            do {
                guard !fm.fileExists(atPath: coordinatedDestination.path) else {
                    throw CocoaError(.fileWriteFileExists)
                }
                try fm.moveItem(
                    at: coordinatedSource,
                    to: coordinatedDestination
                )
            } catch {
                moveError = error
            }
        }

        if let coordinationError {
            throw coordinationError
        }
        if let moveError {
            throw moveError
        }

        guard fm.fileExists(atPath: destinationURL.path),
              !fm.fileExists(atPath: sourceURL.path) else {
            throw CocoaError(.fileWriteUnknown)
        }

        AppLogger.persistence.notice(
            "TaskAttachment restored from Trash: \(relativePath)"
        )
    }

    // MARK: - Delete Cloud Mirror

    enum CloudMirrorDeletionResult: Equatable {
        case deleted
        case alreadyMissing
    }

    enum CloudMirrorDeletionError: LocalizedError {
        case invalidRelativePath(String)
        case cloudDirectoryUnavailable

        var errorDescription: String? {
            switch self {
            case .invalidRelativePath:
                return "The attachment relative path is invalid."
            case .cloudDirectoryUnavailable:
                return "The iCloud attachment directory is unavailable."
            }
        }
    }

    /// Compatibility wrapper for existing callers. New cleanup code should use
    /// deleteCloudMirrorVerified so it can observe and handle failures.
    static func deleteCloudMirror(relativePath: String) {
        guard let cloudDirectory = AssetDirectoryCoordinator.cloudDirectory(
            for: .taskAttachments
        ) else {
            return
        }

        do {
            _ = try deleteCloudMirrorVerified(
                relativePath: relativePath,
                cloudDirectory: cloudDirectory
            )
        } catch {
            AppLogger.persistence.error(
                "Unable to delete TaskAttachment cloud mirror: \(error.localizedDescription)"
            )
        }
    }

    /// Deletes the canonical cloud copy and reports whether it was removed or
    /// was already absent. A missing iCloud container and filesystem failures
    /// are errors, not silent success.
    @discardableResult
    static func deleteCloudMirrorVerified(
        relativePath: String,
        cloudDirectory overrideDirectory: URL? = nil,
        deletionOperation: ((URL) throws -> Void)? = nil
    ) throws -> CloudMirrorDeletionResult {
        guard isSafeRelativeAssetPath(relativePath) else {
            throw CloudMirrorDeletionError.invalidRelativePath(relativePath)
        }

        guard let cloudDirectory = overrideDirectory
                ?? AssetDirectoryCoordinator.cloudDirectory(for: .taskAttachments) else {
            throw CloudMirrorDeletionError.cloudDirectoryUnavailable
        }

        let rootURL = cloudDirectory.standardizedFileURL
        let cloudURL = rootURL
            .appendingPathComponent(relativePath, isDirectory: false)
            .standardizedFileURL
        let rootPrefix = rootURL.path.hasSuffix("/")
            ? rootURL.path
            : rootURL.path + "/"

        guard cloudURL.path.hasPrefix(rootPrefix) else {
            throw CloudMirrorDeletionError.invalidRelativePath(relativePath)
        }

        let fm = FileManager.default
        var ancestorURL = rootURL
        let pathComponents = relativePath.split(separator: "/")
        for component in pathComponents.dropLast() {
            ancestorURL.appendPathComponent(String(component), isDirectory: true)
            if fm.fileExists(atPath: ancestorURL.path) {
                let values = try ancestorURL.resourceValues(forKeys: [
                    .isDirectoryKey,
                    .isSymbolicLinkKey
                ])
                guard values.isDirectory == true,
                      values.isSymbolicLink != true else {
                    throw CloudMirrorDeletionError.invalidRelativePath(relativePath)
                }
            }
        }
        guard fm.fileExists(atPath: cloudURL.path) else {
            return .alreadyMissing
        }

        if let deletionOperation {
            try deletionOperation(cloudURL)
        } else {
            var coordinationError: NSError?
            var deletionError: Error?

            NSFileCoordinator().coordinate(
                writingItemAt: cloudURL,
                options: .forDeleting,
                error: &coordinationError
            ) { coordinatedURL in
                do {
                    if fm.fileExists(atPath: coordinatedURL.path) {
                        try fm.removeItem(at: coordinatedURL)
                    }
                } catch {
                    deletionError = error
                }
            }

            if let coordinationError {
                throw coordinationError
            }
            if let deletionError {
                throw deletionError
            }
        }

        guard !fm.fileExists(atPath: cloudURL.path) else {
            throw CocoaError(.fileWriteUnknown)
        }

        AppLogger.persistence.notice(
            "TaskAttachment cloud mirror deleted: \(relativePath)"
        )
        return .deleted
    }

    static func isSafeRelativeAssetPath(_ relativePath: String) -> Bool {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.contains("\0") else {
            return false
        }

        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        return !components.isEmpty &&
            components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." } &&
            !relativePath.contains("\\")
    }

    static func removeAllPhysicalFiles(
        in directory: URL?
    ) throws {

        guard let directory else {
            return
        }

        let fm = FileManager.default

        guard fm.fileExists(atPath: directory.path) else {
            return
        }

        func removeContents(of directory: URL) throws {

            let items = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: []
            )

            for itemURL in items {

                let values = try itemURL.resourceValues(
                    forKeys: [.isDirectoryKey]
                )

                if values.isDirectory == true {

                    // Prima eliminiamo ricorsivamente il contenuto.
                    try removeContents(of: itemURL)

                }

                let coordinator = NSFileCoordinator()
                var coordinationError: NSError?
                var deletionError: Error?

                coordinator.coordinate(
                    writingItemAt: itemURL,
                    options: .forDeleting,
                    error: &coordinationError
                ) { coordinatedURL in

                    do {
                        if fm.fileExists(atPath: coordinatedURL.path) {
                            try fm.removeItem(at: coordinatedURL)
                        }
                    } catch {
                        deletionError = error
                    }
                }

                if let coordinationError {
                    throw coordinationError
                }

                if let deletionError {
                    throw deletionError
                }
            }
        }

        try removeContents(of: directory)
    }
    
    
}


extension TaskAttachment {
    
    func loadDataAsync() async -> Data? {
        guard let url = fileURL else {
            return nil
        }

        let fm = FileManager.default

        try? fm.startDownloadingUbiquitousItem(at: url)

        // 🔥 Wait real materialization
        for _ in 0..<40 {

            let exists = fm.fileExists(atPath: url.path)

            let values = try? url.resourceValues(forKeys: [
                .ubiquitousItemDownloadingStatusKey
            ])

            let status = values?.ubiquitousItemDownloadingStatus

            if exists && (status == .current || status == .downloaded || status == nil) {
                break
            }

            try? await Task.sleep(nanoseconds: 200_000_000)
        }

        guard fm.fileExists(atPath: url.path) else {
            return nil
        }

        guard let data = try? Data(contentsOf: url),
              !data.isEmpty else {

            return nil
        }
        return data
    }
}


extension TaskAttachment {
    
    var shortDisplayName: String {
        
        let url = URL(fileURLWithPath: originalName)
        
        let name = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        
        let maxLength = 8
        
        if name.count <= maxLength {
            return ext.isEmpty ? name : "\(name).\(ext)"
        }
        
        let prefix = name.prefix(7)
        let suffix = name.suffix(4)
        
        let shortened = "\(prefix)…\(suffix)"
        
        return ext.isEmpty ? shortened : "\(shortened).\(ext)"
    }
}
enum FileStatus {
    case missing
    case notDownloaded
    case downloading
    case ready
}


// MARK: - Trash Helpers

extension TaskAttachment {
    
    @MainActor
    static func createDeletedAttachmentRecord(
        from attachment: TaskAttachment,
        in context: ModelContext
    ) {
        let item = DeletedItem(type: "attachment")
        
        item.taskID = attachment.task?.id
        item.fileName = attachment.originalName
        item.relativePath = attachment.relativePath
        item.trashFileName = nil // will be set AFTER move
        
        context.insert(item)
    }
}



extension TaskAttachment {
    
    static var previewMock: TaskAttachment {
        TaskAttachment(
            originalName: "preview.jpg",
            relativePath: "preview.jpg",
            contentType: "image/jpeg",
            task: nil
        )
    }
}
