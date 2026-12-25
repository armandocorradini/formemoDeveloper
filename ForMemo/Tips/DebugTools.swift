import Foundation
import AlarmKit
import SwiftData

import UserNotifications
import CloudKit
import SwiftUI

enum DebugTools {
    
    static let testTitle = "TESTTEST"
    
    // MARK: - Generate
    
    static func generateTasks(context: ModelContext, count: Int = 500) {
        let start = Date()
        let calendar = Calendar.current
        let now = Date()
        
        context.autosaveEnabled = false
        defer { context.autosaveEnabled = true }
        
        for i in 0..<count {
            let task = TodoTask(
                title: "\(testTitle)\(i + 1)",
                deadLine: calendar.date(byAdding: .hour, value: i * 24, to: now)
            )
            
            task.isDebugTask = true
            context.insert(task)
        }
        
        try? context.save()
#if DEBUG
        print("✅ Generated \(count) tasks in \(Date().timeIntervalSince(start)) sec")
        
#endif
    }
    
    // MARK: - Complete

    static func completeTasks(context: ModelContext) {
        let start = Date()
        
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate { $0.isDebugTask }
        )
        
        if let tasks = try? context.fetch(descriptor) {
            for task in tasks {
                task.isCompleted = true
                task.completedAt = .now
                task.snoozeUntil = nil
            }
        }
        
        try? context.save()
#if DEBUG
        print("✅ Completed debug tasks in \(Date().timeIntervalSince(start)) sec")
#endif
        
    }
    
    // MARK: - Delete
    static func deleteTasks(context: ModelContext) {
        let start = Date()
        
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate { $0.isDebugTask }
        )
        
        if let tasks = try? context.fetch(descriptor) {
            for task in tasks {
                context.delete(task)
            }
        }
        
        try? context.save()
#if DEBUG
        print("🗑 Deleted tasks in \(Date().timeIntervalSince(start)) sec")
#endif
        
    }
    
    // MARK: - Check
    
    static func hasTestTasks(context: ModelContext) -> Bool {
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate { $0.isDebugTask }
        )

        let count = (try? context.fetchCount(descriptor)) ?? 0
        return count > 0
    }

    static func areTestTasksCompleted(context: ModelContext) -> Bool {
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate { $0.isDebugTask }
        )

        guard let tasks = try? context.fetch(descriptor), !tasks.isEmpty else {
            return false
        }

        return tasks.allSatisfy { $0.isCompleted }
    }

    // MARK: - Reset Preferences
    static func resetPreferences() {
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
            UserDefaults.standard.synchronize()
        }
    }

}

enum DiagnosticsProfile: String, CaseIterable, Identifiable {

    case off
    case standard
    case attachmentAnalysis
    case full
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off:
            return String(localized: "Off")
        case .standard:
            return String(localized: "Standard")
        case .attachmentAnalysis:
            return String(localized: "Attachment Analysis")
        case .full:
            return String(localized: "Full")
        case .custom:
            return String(localized: "Custom")
        }
    }

    var settings: (
        generalSnapshot: Bool,
        storeMigration: Bool,
        attachmentEnvironment: Bool,
        attachmentDatabase: Bool,
        filesystemEnumeration: Bool,
        attachmentIntegrity: Bool
    ) {
        DiagnosticsConfiguration.values(for: self)
    }
}

enum DiagnosticsConfiguration {

    private static let defaults = UserDefaults.standard

    static func bool(
        _ key: String,
        default defaultValue: Bool
    ) -> Bool {

        if defaults.object(forKey: key) == nil {
            return defaultValue
        }

        return defaults.bool(forKey: key)
    }

    static func set(
        _ value: Bool,
        for key: String
    ) {

        defaults.set(value, forKey: key)
    }
    
    static var assetRecoveryDiagnostics: Bool {

        bool(
            "Diag.AssetRecovery",
            default: false
        )

    }
    
    
    
    static func values(
        for profile: DiagnosticsProfile
    ) -> (
        generalSnapshot: Bool,
        storeMigration: Bool,
        attachmentEnvironment: Bool,
        attachmentDatabase: Bool,
        filesystemEnumeration: Bool,
        attachmentIntegrity: Bool
    ) {

        switch profile {

        case .off:

            return (
                false,
                false,
                false,
                false,
                false,
                false
            )

        case .standard:

            return (
                true,
                false,
                false,
                false,
                false,
                false
            )

        case .attachmentAnalysis:

            return (
                true,
                true,
                true,
                true,
                true,
                false
            )

        case .full:

            return (
                true,
                true,
                true,
                true,
                true,
                true
            )

        case .custom:

            return (
                bool("Diag.General", default: true),
                bool("Diag.Migration", default: true),
                bool("Diag.Environment", default: true),
                bool("Diag.Database", default: false),
                bool("Diag.Filesystem", default: false),
                bool("Diag.Integrity", default: false)
            )
        }
    }
    
    static func apply(_ profile: DiagnosticsProfile) {

        switch profile {

        case .off:

            set(false, for: "Diag.General")
            set(false, for: "Diag.Migration")
            set(false, for: "Diag.Environment")
            set(false, for: "Diag.Database")
            set(false, for: "Diag.Filesystem")
            set(false, for: "Diag.Integrity")

        case .standard:

            set(true,  for: "Diag.General")
            set(false,  for: "Diag.Migration")
            set(false,  for: "Diag.Environment")
            set(false, for: "Diag.Database")
            set(false, for: "Diag.Filesystem")
            set(false, for: "Diag.Integrity")

        case .attachmentAnalysis:

            set(true, for: "Diag.General")
            set(true, for: "Diag.Migration")
            set(true, for: "Diag.Environment")
            set(true, for: "Diag.Database")
            set(true, for: "Diag.Filesystem")
            set(false, for: "Diag.Integrity")

        case .full:

            set(true, for: "Diag.General")
            set(true, for: "Diag.Migration")
            set(true, for: "Diag.Environment")
            set(true, for: "Diag.Database")
            set(true, for: "Diag.Filesystem")
            set(true, for: "Diag.Integrity")

        case .custom:
            break
        }
    }
    
    static var currentProfile: DiagnosticsProfile {

        let general      = bool("Diag.General",     default: true)
        let migration    = bool("Diag.Migration",   default: true)
        let environment  = bool("Diag.Environment", default: true)
        let database     = bool("Diag.Database",    default: false)
        let filesystem   = bool("Diag.Filesystem",  default: false)
        let integrity    = bool("Diag.Integrity",   default: false)

        for profile in [
            DiagnosticsProfile.off,
            .standard,
            .attachmentAnalysis,
            .full
        ] {

            let values = values(for: profile)

            if values.generalSnapshot == general &&
               values.storeMigration == migration &&
               values.attachmentEnvironment == environment &&
               values.attachmentDatabase == database &&
               values.filesystemEnumeration == filesystem &&
               values.attachmentIntegrity == integrity {

                return profile
            }
        }

        return .custom
    }
}
enum DiagnosticsOptions {

    private static var profile: DiagnosticsProfile {
        DiagnosticsConfiguration.currentProfile
    }

    static var generalSnapshot: Bool {
        profile.settings.generalSnapshot
    }

    static var storeMigration: Bool {
        profile.settings.storeMigration
    }

    static var attachmentEnvironment: Bool {
        profile.settings.attachmentEnvironment
    }

    static var attachmentDatabase: Bool {
        profile.settings.attachmentDatabase
    }

    static var filesystemEnumeration: Bool {
        profile.settings.filesystemEnumeration
    }

    static var attachmentIntegrity: Bool {
        profile.settings.attachmentIntegrity
    }
    static var assetRecoveryDiagnostics: Bool {

        DiagnosticsConfiguration.assetRecoveryDiagnostics

    }
}

enum DebugLog {
    
     static let sessionID = String(UUID().uuidString.prefix(8))
    
    private static let timestampFormatter: ISO8601DateFormatter = {

        let formatter = ISO8601DateFormatter()

        formatter.timeZone = .current

        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]

        return formatter

    }()
    
    static var isEnabled: Bool {
        DiagnosticsConfiguration.currentProfile != .off
    }
    
    private static let logQueue = DispatchQueue(
        label: "ForMemo.Diagnostics"
    )

    /// Waits for all previously queued diagnostic writes to reach the log file.
    static func flush() {
        logQueue.sync {}
    }

    static var logURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ForMemoDiagnostics.log")
    }

    static func sanitizedReportContent() -> String {
        logQueue.sync {
            guard let data = try? Data(contentsOf: logURL) else {
                return ""
            }

            let original = String(decoding: data, as: UTF8.self)
            // Preview is always fail-closed, regardless of the diagnostic profile.
            // Keep the original local log intact; only the preview/export is filtered.
            return DiagnosticsRedactor.standardSafeReport(original)
        }
    }

    static func makeSanitizedExportURL(content: String) -> URL? {
        let safeContent = DiagnosticsRedactor.standardSafeReport(content)
        guard !safeContent.isEmpty else {
            return nil
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemoDiagnostics-\(UUID().uuidString).log")
        do {
            try safeContent.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    static func write(_ message: String) {
        
        let timestamp = timestampFormatter.string(from: Date())
        
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        
        let sanitizedMessage = DiagnosticsRedactor.redact(message)
        if DiagnosticsConfiguration.currentProfile == .standard,
           !DiagnosticsRedactor.isStandardSafeMessage(sanitizedMessage) {
            return
        }

        let line = "[\(timestamp)] [v\(version) (\(build))] \(sanitizedMessage)\n"
        
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(
                atPath: logURL.path,
                contents: nil
            )
        }
        if let attributes = try? FileManager.default.attributesOfItem(
            atPath: logURL.path
        ), let fileSize = attributes[.size] as? Int,
           fileSize > 3_000_000 {

            try? "".write(
                to: logURL,
                atomically: true,
                encoding: .utf8
            )
        }
        if let data = line.data(using: .utf8) {
            
            logQueue.async {
                
                if FileManager.default.fileExists(atPath: logURL.path) {
                    
                    if let handle = try? FileHandle(
                        forUpdating: logURL
                    ) {
                        _ = try? handle.seekToEnd()
                        try? handle.write(contentsOf: data)
                        try? handle.close()
                    }
                    
                } else {
                    try? data.write(to: logURL)
                }
                
                #if DEBUG
                print(line)
                #endif
            }
        }
    }
    
    private static func forensic(_ message: @autoclosure () -> String) {
        write(message())
    }
    

    static func writeCloudKitEvent(_ message: String) {
        write("☁️ CLOUDKIT: \(message)")
    }
    static func writeMigrationEvent(_ message: String) {
        write("🟣 MIGRATION: \(message)")
    }
    static func writeRecoveryEvent(_ message: String) {
        write("🟠 RECOVERY: \(message)")
    }
    static func writeRecoveryWindowStarted() {
        writeRecoveryEvent("🚀 Recovery window started")
    }
    static func writeRecoveryWindowExpired() {
        writeRecoveryEvent("✅ Recovery window expired")
    }
    static func writeFingerprintSkipped(_ title: String) {
        writeRecoveryEvent(
            "Fingerprint skipped"
        )
    }
    static func writeDeletedFingerprintBlocked(_ title: String) {
        writeRecoveryEvent(
            "Deleted fingerprint blocked"
        )
    }
    static func writeAttachmentEvent(_ message: String) {
        write("📎 [ATTACHMENTS] \(message)")
    }
    
    static func writeAttachmentLifecycle(
        action: String,
        attachmentID: String,
        taskID: String? = nil,
        reason: String? = nil
    ) {
        // Keep lifecycle diagnostics useful without recording stable object IDs
        // or free-form reason strings that may contain personal information.
        write("📎 [LIFECYCLE] \(action)")
    }
    
    private static func writeStoreMigrationDiagnostics() {

        guard isEnabled,
              DiagnosticsOptions.storeMigration else {
            return
        }
        
        
        write("")
        write("")
        write("══════════════════════════════════════════")
        write("🔷 STORE MIGRATION DIAGNOSTICS")
        write("══════════════════════════════════════════")

        write("Current Store Exists: \(FileManager.default.fileExists(atPath: Persistence.diagnosticsCurrentStoreURL))")

        let attributes = try? FileManager.default.attributesOfItem(
            atPath: Persistence.diagnosticsCurrentStoreURL
        )

        write("Current Store Size: \(attributes?[.size] ?? 0)")
        write("Migration Engine: v1")

        write("Migration Status: \(StoreMigrationManager.diagnosticsMigrationMarkerExists ? "Completed" : "Pending")")

        write("Current Store: \(Persistence.diagnosticsCurrentStoreURL)")

        write("Using App Group Store: \(Persistence.diagnosticsUsingAppGroupStore ? "YES" : "NO")")

        let appGroupSnapshot = Persistence.diagnosticsAppGroupSnapshot
        write("App Group Container Available: \(appGroupSnapshot.containerAvailable ? "YES" : "NO")")
        write("App Group Root Item Count: \(appGroupSnapshot.rootItemCount.map { String($0) } ?? "Unavailable")")
        write("App Group Store Exists: \(appGroupSnapshot.storeExists ? "YES" : "NO")")
        write("App Group Store Size: \(appGroupSnapshot.storeSize.map { String($0) } ?? "Unavailable")")
        write("App Group Store WAL Exists: \(appGroupSnapshot.walExists ? "YES" : "NO")")
        write("App Group Store SHM Exists: \(appGroupSnapshot.shmExists ? "YES" : "NO")")
        write("App Group Migration Marker Exists: \(appGroupSnapshot.markerExists ? "YES" : "NO")")

        write("Migration Needed: \(StoreMigrationManager.diagnosticsMigrationNeeded ? "YES" : "NO")")

        write("Legacy Store: \(StoreMigrationManager.diagnosticsLegacyStoreExists ? "YES" : "NO")")

        write("App Group Store: \(StoreMigrationManager.diagnosticsAppGroupStoreExists ? "YES" : "NO")")

        write("══════════════════════════════════════════")
    }
    
    private static func writeAttachmentForensics(
        version: String,
        build: String
    ) {
        guard isEnabled,
              DiagnosticsOptions.attachmentDatabase else {
            return
        }
        forensic("🔬 ATTACHMENT FORENSIC SNAPSHOT")
        forensic("📅 Snapshot: \(ISO8601DateFormatter().string(from: Date()))")
        forensic("📱 Version: \(version)")
        forensic("🔨 Build: \(build)")
        forensic("══════════════════════════════════════════")
        
    }
    
    private static func writeGeneralSnapshot(
        context: ModelContext
    ) {

        guard isEnabled,
              DiagnosticsOptions.generalSnapshot else {
            return
        }

        let openStart = Date()

        let openTasks = (try? context.fetchCount(
            FetchDescriptor<TodoTask>(
                predicate: #Predicate { !$0.isCompleted }
            )
        )) ?? 0

        write(
            "⏱️ Open Tasks fetchCount: \(String(format: "%.3f", Date().timeIntervalSince(openStart))) s"
        )

        let completedStart = Date()

        let completedTasks = (try? context.fetchCount(
            FetchDescriptor<TodoTask>(
                predicate: #Predicate { $0.isCompleted }
            )
        )) ?? 0

        write(
            "⏱️ Completed Tasks fetchCount: \(String(format: "%.3f", Date().timeIntervalSince(completedStart))) s"
        )

        write("📊 Open Tasks: \(openTasks)")
        write("📊 Completed Tasks: \(completedTasks)")
    }
    
    
    private static func writeAttachmentEnvironment(
        environment env: AttachmentEnvironment
    ) {

        guard isEnabled,
              DiagnosticsOptions.attachmentEnvironment else {
            return
        }

        forensic("🏠 HOME: [redacted]")
        forensic("📁 DOCUMENTS: [redacted]")

        forensic("☁️ iCloud Available: \(env.cloudContainer == nil ? "NO" : "YES")")
        forensic(
            "☁️ iCloud Container: \(env.cloudContainer == nil ? "Unavailable" : "Available")"
        )

        forensic(
            "☁️ Default Container: \(env.defaultContainer == nil ? "Unavailable" : "Available")"
        )

        forensic("☁️ Explicit == Default: \(env.cloudContainer?.path == env.defaultContainer?.path)")

        forensic(
            "☁️ Cloud Attachments: \(env.cloudAttachments == nil ? "Missing" : "Available")"
        )
        forensic("☁️ Cloud Trash: [redacted]")

        forensic("📂 Legacy Attachments: [redacted]")
        forensic("🗑 Legacy Trash: [redacted]")

        forensic("📎 TaskAttachment.attachmentsDirectory: [redacted]")
        forensic("🗑 TaskAttachment.trashDirectory: [redacted]")

        let bundle = Bundle.main.bundleIdentifier ?? "Unknown"

        let bundleName = bundle.split(separator: ".").last.map(String.init)
            ?? "Unknown"

        forensic("📦 App Identifier: \(bundleName)")
        forensic("📱 Process Name: \(ProcessInfo.processInfo.processName)")

        forensic("🟣 attachmentMigrationVersion: \(UserDefaults.standard.integer(forKey: "attachmentMigrationVersion"))")

        forensic("══════════════════════════════════════════")
    }
    
    private struct AttachmentEnvironment {

        let fm: FileManager

        let documentsDirectory: URL?

        let cloudContainer: URL?

        let defaultContainer: URL?

        let cloudAttachments: URL?

        let cloudTrash: URL?

        let legacyAttachments: URL?

        let legacyTrash: URL?
    }
    
    
    private struct AttachmentDatabaseAnalysis {

        var attachments: [TaskAttachment] = []

        var resolvedCount = 0
        var availableCount = 0

        var localCount = 0
        var cloudCount = 0
        var legacyCount = 0
        var trashCount = 0

        var missingCount = 0
        var nilURLCount = 0
        var fetchSucceeded = false

        var localDatabaseFiles = Set<String>()
    }
    
    
    private struct DocumentAssetsAnalysis {

        var documents = 0

        var assets = 0

        var orphanAssets = 0
        var fetchSucceeded = false

        var filesWithoutRecord = 0

        var recordsWithoutFile = 0
    }

    private struct WalletAssetsAnalysis {

        var cards = 0
        var tickets = 0

        var logos = 0
        var galleryImages = 0

        var totalAssets = 0
        var orphanAssets = 0
        var fetchSucceeded = false

        var filesWithoutRecord: Int? = nil
        var recordsWithoutFile: Int? = nil

        // Aggregate-only filesystem breakdown. No filenames or paths are logged.
        var localWalletFiles: Int? = nil
        var cloudWalletFiles: Int? = nil
        var cloudConflictFiles: Int? = nil
        var legacyLogoFiles: Int? = nil
        var physicalFileCopies: Int? = nil
        var uniquePhysicalFileNames: Int? = nil
        var unmatchedLocalWalletFiles: Int? = nil
        var unmatchedCloudWalletFiles: Int? = nil
        var unmatchedCloudConflictFiles: Int? = nil

        var duplicateLogoReferences = 0
        var duplicateAssetReferences = 0
    }
    
    private static func makeAttachmentEnvironment() -> AttachmentEnvironment {

        let fm = FileManager.default

        let documentsDirectory = fm.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first

        let cloudContainer = fm.url(
            forUbiquityContainerIdentifier: "iCloud.corradini.armando.NewTask"
        )

        let defaultContainer = fm.url(
            forUbiquityContainerIdentifier: nil
        )

        let cloudAttachments = cloudContainer?
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("TaskAttachments", isDirectory: true)

        let cloudTrash = cloudContainer?
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("TaskAttachments_Trash", isDirectory: true)

        let legacyAttachments = documentsDirectory?
            .appendingPathComponent("TaskAttachments", isDirectory: true)

        let legacyTrash = documentsDirectory?
            .appendingPathComponent("TaskAttachments_Trash", isDirectory: true)

        return AttachmentEnvironment(
            fm: fm,
            documentsDirectory: documentsDirectory,
            cloudContainer: cloudContainer,
            defaultContainer: defaultContainer,
            cloudAttachments: cloudAttachments,
            cloudTrash: cloudTrash,
            legacyAttachments: legacyAttachments,
            legacyTrash: legacyTrash
        )

        
        
    }
    
    private static func analyzeAttachmentDatabase(
        context: ModelContext,
        environment env: AttachmentEnvironment
    ) -> AttachmentDatabaseAnalysis {

        var result = AttachmentDatabaseAnalysis()

        guard isEnabled,
              DiagnosticsOptions.attachmentDatabase else {
            return result
        }

        forensic("")
        forensic("══════════════════════════════════════════")
        forensic("📊 ATTACHMENT DATABASE ANALYSIS")
        forensic("══════════════════════════════════════════")

        // Completed tasks retain their attachments too; excluding them could
        // misclassify valid files as orphaned or make the database scan incomplete.
        let allTasks: [TodoTask]
        do {
            allTasks = try context.fetch(FetchDescriptor<TodoTask>())
            result.fetchSucceeded = true
        } catch {
            forensic("Task attachment analysis unavailable: task fetch failed")
            return result
        }

        result.attachments = allTasks.flatMap { $0.attachments ?? [] }
        forensic("Tasks scanned: \(allTasks.count)")
        forensic("Attachment records (all tasks): \(result.attachments.count)")

        guard !result.attachments.isEmpty else {
            return result
        }

        if DiagnosticsOptions.attachmentIntegrity {
            forensic("Per-record attachment metadata omitted for privacy")
        }

        for attachment in result.attachments {

            if attachment.isActuallyAvailable {
                result.availableCount += 1
            }

            guard let fileURL = attachment.fileURL else {
                forensic("❌ Attachment file URL is unavailable")
                
                result.missingCount += 1
                result.nilURLCount += 1
                continue
            }

            result.resolvedCount += 1

            if !FileManager.default.fileExists(atPath: fileURL.path) {
                result.missingCount += 1
            }

            let path = fileURL.standardizedFileURL.path

            if let localDirectory = TaskAttachment.attachmentsDirectory,
               path.hasPrefix(localDirectory.standardizedFileURL.path + "/") {

                forensic("📎 resolved = Local Canonical Attachments")
                result.localCount += 1
                result.localDatabaseFiles.insert(fileURL.lastPathComponent)

            } else if let cloudDirectory = env.cloudAttachments,
                      path.hasPrefix(cloudDirectory.standardizedFileURL.path + "/") {

                forensic("📎 resolved = Cloud Attachments")
                result.cloudCount += 1

            } else if let legacyDirectory = env.legacyAttachments,
                      path.hasPrefix(legacyDirectory.standardizedFileURL.path + "/") {

                forensic("📎 resolved = Legacy Attachments")
                result.legacyCount += 1

            } else if (env.cloudTrash.map { path.hasPrefix($0.standardizedFileURL.path + "/") } ?? false) ||
                      (env.legacyTrash.map { path.hasPrefix($0.standardizedFileURL.path + "/") } ?? false) {

                forensic("📎 resolved = Trash")
                result.trashCount += 1

            } else {

                forensic("📎 resolved = Unknown")

            }
        }

        if DiagnosticsOptions.attachmentIntegrity {

            forensic("")
            forensic("")
            forensic("══════════════════════════════════════════")
            forensic("📈 ATTACHMENT SUMMARY")
            forensic("══════════════════════════════════════════")

            forensic("Records: \(result.attachments.count)")
            forensic("Resolved URLs: \(result.resolvedCount)")
            forensic("Available: \(result.availableCount)")
            forensic("Local canonical: \(result.localCount)")
            forensic("Cloud: \(result.cloudCount)")
            forensic("Legacy: \(result.legacyCount)")
            forensic("Trash: \(result.trashCount)")
            forensic("Missing: \(result.missingCount)")
            forensic("Nil URLs: \(result.nilURLCount)")
            forensic("══════════════════════════════════════════")
        }

        return result
    }
    
    private static func analyzeDocumentAssets(
        context: ModelContext
    ) -> DocumentAssetsAnalysis {

        var result = DocumentAssetsAnalysis()

        guard isEnabled,
              DiagnosticsOptions.attachmentDatabase else {
            return result
        }

        let documentDescriptor = FetchDescriptor<DocumentItem>()
        let assetDescriptor = FetchDescriptor<DocumentAsset>()

        let documents: [DocumentItem]
        let assets: [DocumentAsset]
        do {
            documents = try context.fetch(documentDescriptor)
            assets = try context.fetch(assetDescriptor)
            result.fetchSucceeded = true
        } catch {
            return result
        }

        result.documents = documents.count
        result.assets = assets.count

        result.orphanAssets =
            assets.filter {
                $0.document == nil
            }.count
        
        let fm = FileManager.default

        result.recordsWithoutFile =
            assets.filter {

                guard
                    let url = DocumentAssetStore.fileURL(
                        relativePath: $0.relativePath
                    )
                else {
                    return true
                }

                return !fm.fileExists(
                    atPath: url.path
                )

            }.count
        if let directory = DocumentAssetStore.assetsDirectory,
           let files = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
           ) {

            let databaseFiles = Set(
                assets.map(\.relativePath)
            )

            result.filesWithoutRecord =
                files.filter {
                    !databaseFiles.contains(
                        $0.lastPathComponent
                    )
                }.count
        }
        return result
    }
    
    private static func referencedFileNamesForWallet(
        _ assets: [WalletAsset],
        deletedItems: [DeletedItem]
    ) -> Set<String> {
        var referenced = Set<String>()

        func insertSafeRelativePath(_ relativePath: String?) {
            guard let relativePath,
                  !relativePath.isEmpty,
                  !relativePath.contains("/"),
                  !relativePath.contains("\\"),
                  relativePath != ".",
                  relativePath != ".." else {
                return
            }
            referenced.insert(relativePath)
        }

        for asset in assets {
            insertSafeRelativePath(asset.relativePath)
        }

        // Deleted Wallet assets retain their iCloud mirror for recovery.
        // Legacy deleted-card snapshots may store paths directly on the parent.
        for item in deletedItems {
            switch item.type {
            case "walletAsset":
                insertSafeRelativePath(item.relativePath)
                insertSafeRelativePath(item.loyaltyLogoRelativePath)
                insertSafeRelativePath(item.loyaltyFrontRelativePath)
                insertSafeRelativePath(item.loyaltyBackRelativePath)

            case "loyaltycard":
                insertSafeRelativePath(item.loyaltyLogoRelativePath)
                insertSafeRelativePath(item.loyaltyFrontRelativePath)
                insertSafeRelativePath(item.loyaltyBackRelativePath)

            default:
                break
            }
        }

        return referenced
    }

    private static func analyzeWalletAssets(
        context: ModelContext
    ) -> WalletAssetsAnalysis {

        var result = WalletAssetsAnalysis()

        guard isEnabled,
              DiagnosticsOptions.attachmentDatabase else {
            return result
        }

        let cardDescriptor = FetchDescriptor<LoyaltyCard>()

        let assetDescriptor = FetchDescriptor<WalletAsset>()

        let cards: [LoyaltyCard]
        let assets: [WalletAsset]
        let deletedItems: [DeletedItem]
        do {
            cards = try context.fetch(cardDescriptor)
            assets = try context.fetch(assetDescriptor)
            deletedItems = try context.fetch(FetchDescriptor<DeletedItem>())
            result.fetchSucceeded = true
        } catch {
            // The orphan comparison must fail closed if deleted-item references
            // cannot be read; otherwise recoverable Wallet files look orphaned.
            return result
        }
        
        let assetsByCard = Dictionary(
            grouping: assets
        ) { asset in
            asset.card?.persistentModelID
        }
        
        
        for card in cards {

            let cardAssets =
                assetsByCard[card.persistentModelID] ?? []

            let logoAssets = cardAssets.filter { $0.kind == .logo }
  

            let logoPaths = logoAssets.map(\.relativePath)
            if Set(logoPaths).count != logoPaths.count {
                result.duplicateLogoReferences += 1
            }

            let assetPaths = cardAssets.map(\.relativePath)
            if Set(assetPaths).count != assetPaths.count {
                result.duplicateAssetReferences += 1
            }

        }

        result.cards =
            cards.filter {
                $0.itemType != "ticket"
            }.count

        result.tickets =
            cards.filter {
                $0.itemType == "ticket"
            }.count

        result.logos =
            assets.filter {
                $0.kind == .logo
            }.count

        result.galleryImages =
            assets.filter {
                $0.kind == .gallery
            }.count

        result.totalAssets = assets.count

        result.orphanAssets =
            assets.filter {
                $0.card == nil
            }.count
        let fm = FileManager.default

        let cloudContainer = fm.url(
            forUbiquityContainerIdentifier: "iCloud.corradini.armando.NewTask"
        )

        // A missing iCloud container must not prevent inspection of the local
        // WalletAssets directory. Only the cloud-dependent record check remains
        // unevaluated when iCloud is unavailable.
        if cloudContainer != nil {
            result.recordsWithoutFile = assets.filter { asset in
                let relativePath = asset.relativePath
                // Validate before calling the production resolver: its rejection log
                // includes the rejected value, which must not enter system diagnostics.
                guard !relativePath.isEmpty,
                      !relativePath.contains("/"),
                      !relativePath.contains("\\"),
                      relativePath != ".",
                      relativePath != "..",
                      let url = WalletAssetStore.fileURL(relativePath: relativePath) else {
                    return true
                }
                return !fm.fileExists(atPath: url.path)
            }.count
        }

        var directories: [URL] = []
        var cloudDirectoryEnumerationSucceeded = true
        if let canonical = WalletAssetStore.assetsDirectory {
            directories.append(canonical)
        }
        if let cloudContainer {
            let documents = cloudContainer.appendingPathComponent("Documents", isDirectory: true)
            do {
                let items = try fm.contentsOfDirectory(
                    at: documents,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )
                directories.append(contentsOf: items.filter { directory in
                    guard (try? directory.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                        return false
                    }
                    let name = directory.lastPathComponent
                    return name == "WalletAssets" || name.hasPrefix("WalletAssets ")
                })
            } catch {
                cloudDirectoryEnumerationSucceeded = false
            }
        }
        if let localDocuments = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let legacy = localDocuments.appendingPathComponent("WalletAssets", isDirectory: true)
            if fm.fileExists(atPath: legacy.path) {
                directories.append(legacy)
            }
        }

        var uniqueDirectories: [URL] = []
        var seenPaths = Set<String>()
        for directory in directories {
            if seenPaths.insert(directory.standardizedFileURL.path).inserted {
                uniqueDirectories.append(directory)
            }
        }

        // WalletAsset records store filenames, not directory-specific paths.
        // Keep the original unique-filename comparison for the orphan total,
        // while also counting physical copies by supported directory category.
        let referencedFileNames = referencedFileNamesForWallet(
            assets,
            deletedItems: deletedItems
        )
        var enumeratedFileNames = Set<String>()
        var localFileCount = 0
        var cloudFileCount = 0
        var conflictFileCount = 0
        var unmatchedLocalCount = 0
        var unmatchedCloudCount = 0
        var unmatchedConflictCount = 0

        let localWalletPath = fm.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("WalletAssets", isDirectory: true)
            .standardizedFileURL.path
        let cloudWalletPath = cloudContainer?
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("WalletAssets", isDirectory: true)
            .standardizedFileURL.path

        for directory in uniqueDirectories {
            do {
                let files = try fm.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                )
                let names = Set(files.compactMap { file -> String? in
                    guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
                        return nil
                    }
                    return file.lastPathComponent
                })
                enumeratedFileNames.formUnion(names)
                let unmatched = names.subtracting(referencedFileNames)
                let path = directory.standardizedFileURL.path
                if path == localWalletPath {
                    localFileCount += names.count
                    unmatchedLocalCount += unmatched.count
                } else if path == cloudWalletPath {
                    cloudFileCount += names.count
                    unmatchedCloudCount += unmatched.count
                } else if directory.lastPathComponent.hasPrefix("WalletAssets ") {
                    conflictFileCount += names.count
                    unmatchedConflictCount += unmatched.count
                }
            } catch {
                result.filesWithoutRecord = nil
                return result
            }
        }

        if cloudDirectoryEnumerationSucceeded {
            result.filesWithoutRecord = enumeratedFileNames.subtracting(referencedFileNames).count
        } else {
            result.filesWithoutRecord = nil
        }
        if cloudContainer == nil || !cloudDirectoryEnumerationSucceeded {
            result.recordsWithoutFile = nil
        }
        result.localWalletFiles = localFileCount
        result.cloudWalletFiles = cloudFileCount
        result.cloudConflictFiles = conflictFileCount
        result.uniquePhysicalFileNames = enumeratedFileNames.count
        result.physicalFileCopies = localFileCount + cloudFileCount + conflictFileCount
        result.unmatchedLocalWalletFiles = unmatchedLocalCount
        result.unmatchedCloudWalletFiles = unmatchedCloudCount
        result.unmatchedCloudConflictFiles = unmatchedConflictCount

        let legacyLogoDirectory = fm.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("LoyaltyCardLogos", isDirectory: true)
        if let legacyLogoDirectory,
           let legacyFiles = try? fm.contentsOfDirectory(
                at: legacyLogoDirectory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
           ) {
            result.legacyLogoFiles = legacyFiles.filter {
                (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            }.count
        } else {
            result.legacyLogoFiles = 0
        }

        return result
    }
    
    private static func writeAttachmentIntegrityCheck(
        analysis: AttachmentDatabaseAnalysis,
        environment env: AttachmentEnvironment
    ) {
        guard isEnabled,
              DiagnosticsOptions.filesystemEnumeration else {
            return
        }
        guard analysis.fetchSucceeded else {
            write("Attachment database analysis unavailable; filesystem comparison skipped")
            return
        }

        forensic("")
        forensic("══════════════════════════════════════════")

        write("📂 DATABASE ↔ FILESYSTEM CHECK")
        write("══════════════════════════════════════════")

        write("")
        write("════════════════════════════════════")
        write("DIRECTORY CHECK")
        write("════════════════════════════════════")

        write("attachmentsDirectory:")

        if TaskAttachment.attachmentsDirectory != nil {

            write("Available")

        } else {

            write("Missing")

        }

        write("cloudAttachmentsDirectory:")
        if let cloudDirectory = env.cloudAttachments,
           env.fm.fileExists(atPath: cloudDirectory.path) {
            write("Available")
        } else {
            write("Missing or unavailable")
        }

        guard
            let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
            let files = try? env.fm.contentsOfDirectory(
                at: attachmentsDirectory,
                includingPropertiesForKeys: [.fileSizeKey]
            )
        else {
            write("Unable to enumerate local canonical attachmentsDirectory")
            write("Missing files across all resolved locations: \(analysis.missingCount)")
            return
        }

        write("Files found in local canonical attachmentsDirectory: \(files.count)")
        let filesystemFiles = Set(files.map(\.lastPathComponent))
        let missingLocalFiles = analysis.localDatabaseFiles.subtracting(filesystemFiles)
        let orphanFiles = filesystemFiles.subtracting(analysis.localDatabaseFiles)

        write("Database files resolved to local canonical directory: \(analysis.localDatabaseFiles.count)")
        write("Filesystem files in local canonical directory: \(filesystemFiles.count)")
        write("Missing files across all resolved locations: \(analysis.missingCount)")
        write("Missing local canonical files: \(missingLocalFiles.count)")
        write("Orphan files in local canonical directory: \(orphanFiles.count)")

        let totalSize = files.reduce(Int64.zero) { partial, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return partial + Int64(size)
        }
        let sizeMB = Double(totalSize) / 1_048_576
        write("📎 Attachment Files: \(files.count)")
        write("📎 Attachment Size: \(String(format: "%.1f", sizeMB)) MB")
    }

    private static func writeDocumentAssetsDiagnostics(
        _ analysis: DocumentAssetsAnalysis
    ) {

        guard isEnabled,
              DiagnosticsOptions.attachmentDatabase else {
            return
        }
        guard analysis.fetchSucceeded else {
            forensic("Document asset analysis unavailable: database fetch failed")
            return
        }

        forensic("")
        forensic("══════════════════════════════════════════")
        forensic("📄 DOCUMENT ASSETS")
        forensic("══════════════════════════════════════════")

        forensic("Documents: \(analysis.documents)")
        forensic("Files: \(analysis.assets)")
        forensic("Orphan Assets: \(analysis.orphanAssets)")
        forensic("Files without record: \(analysis.filesWithoutRecord)")
        forensic("Records without file: \(analysis.recordsWithoutFile)")
    }
    
    private static func writeWalletAssetsDiagnostics(
        _ analysis: WalletAssetsAnalysis
    ) {

        guard isEnabled,
              DiagnosticsOptions.attachmentDatabase else {
            return
        }
        guard analysis.fetchSucceeded else {
            forensic("Wallet asset analysis unavailable: database fetch failed")
            return
        }

        forensic("")
        forensic("══════════════════════════════════════════")
        forensic("💳 WALLET ASSETS")
        forensic("══════════════════════════════════════════")

        forensic("Cards: \(analysis.cards)")
        forensic("Tickets: \(analysis.tickets)")
        forensic("Logo Images: \(analysis.logos)")
        forensic("Gallery Images: \(analysis.galleryImages)")
        forensic("Total Images: \(analysis.totalAssets)")
        forensic("Orphan Assets: \(analysis.orphanAssets)")
        forensic("Files without record: \(analysis.filesWithoutRecord.map { String($0) } ?? "Not evaluated (iCloud/filesystem unavailable)")")
        forensic("Records without file: \(analysis.recordsWithoutFile.map { String($0) } ?? "Not evaluated (iCloud unavailable)")")
        forensic("WalletAssets files — local Documents: \(analysis.localWalletFiles.map { String($0) } ?? "Not evaluated")")
        forensic("WalletAssets files — iCloud canonical: \(analysis.cloudWalletFiles.map { String($0) } ?? "Not evaluated")")
        forensic("WalletAssets files — iCloud conflict folders: \(analysis.cloudConflictFiles.map { String($0) } ?? "Not evaluated")")
        forensic("WalletAssets unique filenames across folders: \(analysis.uniquePhysicalFileNames.map { String($0) } ?? "Not evaluated")")
        forensic("WalletAssets physical file copies across folders: \(analysis.physicalFileCopies.map { String($0) } ?? "Not evaluated")")
        forensic("Unmatched files — local Documents: \(analysis.unmatchedLocalWalletFiles.map { String($0) } ?? "Not evaluated")")
        forensic("Unmatched files — iCloud canonical: \(analysis.unmatchedCloudWalletFiles.map { String($0) } ?? "Not evaluated")")
        forensic("Unmatched files — iCloud conflict folders: \(analysis.unmatchedCloudConflictFiles.map { String($0) } ?? "Not evaluated")")
        forensic("Legacy LoyaltyCardLogos files: \(analysis.legacyLogoFiles.map { String($0) } ?? "Not evaluated")")
        forensic("Duplicate Logo References: \(analysis.duplicateLogoReferences)")
        forensic("Duplicate Asset References: \(analysis.duplicateAssetReferences)")
    }
    
    private static func dumpDirectory(
        _ title: String,
        url: URL?,
        environment env: AttachmentEnvironment
    ) {
        
        guard isEnabled,
              DiagnosticsOptions.filesystemEnumeration else {
            return
        }
        
        write("")
        write("📂 \(title)")
        guard let url else {
            write("   Path: [redacted]")
            return
        }
        write("   Path: [redacted]")
        let exists = env.fm.fileExists(atPath: url.path)
        write("   Exists: \(exists ? "YES" : "NO")")
        guard exists else {
            return
        }
        guard let files = try? env.fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [
                .fileSizeKey,
                .contentModificationDateKey,
                .isUbiquitousItemKey,
                .ubiquitousItemDownloadingStatusKey
            ]
        ) else {
            write("   Unable to enumerate directory")
            return
        }
        write("   Files: \(files.count)")
        if files.isEmpty {
            return
        }
        // Aggregate metadata only, no filenames or paths
        var totalSize = 0
        var downloaded = 0
        var notDownloaded = 0
        var current = 0
        var ubiquitousCount = 0
        for file in files {
            let values = try? file.resourceValues(forKeys: [
                .fileSizeKey,
                .isUbiquitousItemKey,
                .ubiquitousItemDownloadingStatusKey
            ])
            totalSize += values?.fileSize ?? 0
            if let isUbiquitous = values?.isUbiquitousItem, isUbiquitous { ubiquitousCount += 1 }
            switch values?.ubiquitousItemDownloadingStatus {
            case .downloaded:
                downloaded += 1
            case .notDownloaded:
                notDownloaded += 1
            case .current:
                current += 1
            default:
                break
            }
        }
        let sizeMB = Double(totalSize) / 1_048_576
        write("   Attachment metadata collected (\(files.count) files, \(String(format: "%.1f", sizeMB)) MB, ubiquitous: \(ubiquitousCount), downloaded: \(downloaded), notDownloaded: \(notDownloaded), current: \(current))")
    }
    
    
    private static func writeAttachmentDiagnostics(
        context: ModelContext,
        environment env: AttachmentEnvironment
    ) {

        writeAttachmentForensics(
            version: Bundle.main.releaseVersionNumber,
            build: Bundle.main.buildVersionNumber
        )

        writeAttachmentEnvironment(
            environment: env
        )

        dumpDirectory(
            "Cloud Attachments",
            url: env.cloudAttachments,
            environment: env
        )

        dumpDirectory(
            "Legacy Attachments",
            url: env.legacyAttachments,
            environment: env
        )

        dumpDirectory(
            "Cloud Trash",
            url: env.cloudTrash,
            environment: env
        )

        dumpDirectory(
            "Legacy Trash",
            url: env.legacyTrash,
            environment: env
        )

        let analysis = analyzeAttachmentDatabase(
            context: context,
            environment: env
        )

        writeAttachmentIntegrityCheck(
            analysis: analysis,
            environment: env
        )
        
        let documentAnalysis = analyzeDocumentAssets(
            context: context
        )

        writeDocumentAssetsDiagnostics(
            documentAnalysis
        )

        let walletAnalysis = analyzeWalletAssets(
            context: context
        )

        writeWalletAssetsDiagnostics(
            walletAnalysis
        )
        
    }
        
    static func writeDatabaseSnapshot(context: ModelContext) {

        guard isEnabled else {
            return
        }

        do {
            let alarms = try AlarmManager.shared.alarms

            let scheduledAlarms = alarms.filter { alarm in
                if case .scheduled = alarm.state {
                    return true
                }
                return false
            }

            write("🔔  🔔  🔔  🔔  AlarmKit alarms: \(scheduledAlarms.count)")
            write("   AlarmKit total: \(alarms.count)")
        } catch {
            write("❌ AlarmKit alarms unavailable: \(error.localizedDescription)")
        }
        let semaphore = DispatchSemaphore(value: 0)

        UNUserNotificationCenter.current()
            .getPendingNotificationRequests { requests in

                write(
                    "🔔 Pending notifications: \(requests.count)"
                )

                var counts: [String: Int] = [:]

                for request in requests {
                    if let type = request.content.userInfo["type"] as? String {
                        counts[type, default: 0] += 1
                    } else if request.identifier.hasPrefix("document.") {
                        counts["documents", default: 0] += 1
                    } else {
                        counts["other", default: 0] += 1
                    }
                }

                let orderedTypes = [
                    ("global", "Global"),
                    ("reminder", "Reminder"),
                    ("deadline", "Deadline"),
                    ("alarmBadge", "Alarm badge"),
                    ("snooze", "Snooze"),
                    ("manualSnooze", "Manual snooze"),
                    ("documents", "Documents"),
                    ("other", "Other")
                ]

                for (key, title) in orderedTypes {
                    write(
                        "   \(title): \(counts[key, default: 0])"
                    )
                }

                semaphore.signal()
            }

        semaphore.wait()

        writeGeneralSnapshot(context: context)

        let env = makeAttachmentEnvironment()

        writeStoreMigrationDiagnostics()

        writeAttachmentDiagnostics(
            context: context,
            environment: env
        )

        if DiagnosticsConfiguration.currentProfile != .standard {
            writeSystemEventHistory()
        }
    }

    private static func writeSystemEventHistory() {



        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]
        
        let statisticsFormatter = DateFormatter()
        statisticsFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        statisticsFormatter.locale = Locale(identifier: "en_US_POSIX")
        statisticsFormatter.timeZone = .current

        let allEvents = SystemEventHistory.all()

        let totalEvents = allEvents.count

        let events = SystemEventHistory.currentSession(
            from: allEvents
        )
        
        write("")
        write("══════════════════════════════════════════")
        write("📊 RECOVERY STATISTICS")
        write("══════════════════════════════════════════")
        write("Automatic Recoveries : \(RecoveryStatistics.automaticRecoveries)")
        write("Manual Recoveries    : \(RecoveryStatistics.manualRecoveries)")
        write("Total Recoveries     : \(RecoveryStatistics.totalRecoveries)")
        write("Last Trigger      : \(RecoveryStatistics.lastTrigger)")
        if let lastRecovery = RecoveryStatistics.lastRecoveryDate {

            write(
                "Last Recovery     : \(statisticsFormatter.string(from: lastRecovery))"
            )

        } else {

            write("Last Recovery     : Never")

        }
        
        write("")
        write("══════════════════════════════════════════")
        write("📋 SYSTEM EVENT HISTORY")
        write("Current Session Events: \(events.count)")
        write("Stored Events: \(totalEvents)")
        write("══════════════════════════════════════════")
        
        
        
        
        guard !events.isEmpty else {
            write("No events recorded during this session.")
            return
        }

        for event in events {

            write("")
            write(formatter.string(from: event.date))
            write("Session : \(event.sessionID)")
            write("Category: \(event.category.rawValue)")
            write("Event   : \(event.event.rawValue)")
            write("Result  : \(event.result.rawValue)")

            if let details = event.details,
               !details.isEmpty {

                write(
                    "Details : \(DiagnosticsRedactor.redact(details))"
                )

            }

            write("────────────────────────────────────────────")
        }

    }
    
    static func ensureLogFileExists() {
        
        guard isEnabled else {
            return
        }
        
        
        if !FileManager.default.fileExists(atPath: logURL.path) {
            
            FileManager.default.createFile(
                atPath: logURL.path,
                contents: nil
            )
            
            write("🚀 Diagnostics initialized")
        }
    }
    static func clear() {
        try? FileManager.default.removeItem(at: logURL)
    }
}
enum CrashDetector {

    private static let activeKey = "appWasRunning"
    private static let lastEventKey = "lastAppEvent"

    static func setLastEvent(_ event: String) {
        UserDefaults.standard.set(
            DiagnosticsRedactor.redact(event),
            forKey: lastEventKey
        )
    }

    static func lastEvent() -> String {
        DiagnosticsRedactor.redact(
            UserDefaults.standard.string(forKey: lastEventKey) ?? "Unknown"
        )
    }

    static func markLaunchStarted() {

        if detectPreviousCrash() {
            DebugLog.write(
                "⚠️ Previous session terminated unexpectedly"
            )

            DebugLog.write(
                "💥 Last event: \(lastEvent())"
            )
        }

        UserDefaults.standard.set(
            true,
            forKey: activeKey
        )
    }

    static func markLaunchCompleted() {

        UserDefaults.standard.set(
            false,
            forKey: activeKey
        )
    }

    static func detectPreviousCrash() -> Bool {

        UserDefaults.standard.bool(
            forKey: activeKey
        )
    }
}
struct ExportDiagnosticsView: View {
    @Environment(\.modelContext)
    private var modelContext
    
    @State private var logExists = false
    @State private var logContent = ""
    @State private var exportURL: URL?
    @State private var refreshID = UUID()
    @State private var versionTapCount = 0
    
    @State private var developerMode = false
    
    @AppStorage("DiagnosticsProfile")
    private var diagnosticsProfile: String = DiagnosticsProfile.standard.rawValue
    
    
    
    private func refreshDiagnostics() {
        DebugLog.flush()
        logExists = FileManager.default.fileExists(
            atPath: DebugLog.logURL.path
        )
        if logExists {
            let content = DebugLog.sanitizedReportContent()
            let maxLength = 50000
            logContent = content.count > maxLength
                ? String(content.suffix(maxLength))
                : content
            exportURL = DebugLog.makeSanitizedExportURL(content: content)
        } else {
            logContent = ""
            exportURL = nil
        }
        refreshID = UUID()
    }
    
    var body: some View {
        List {
            
            Section("Diagnostics") {
                
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
                let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
                
                LabeledContent("App Version") {

                    Text("\(version) (\(build))")
                        .onTapGesture {

                            versionTapCount += 1

                            guard versionTapCount >= 10 else {
                                return
                            }

                            developerMode = true
                        }
                }
                
                HStack {
                    Text("Support")
                        .foregroundStyle(.primary)

                    Text("formemo.app@gmail.com")
                        .foregroundStyle(.blue)
                }
                
                Text("The diagnostics report is filtered before display and export. File names, file paths, task and attachment identifiers, and known personal fields are removed; technical events and aggregate counts may remain.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                
                // Share only the privacy-filtered temporary report, never the source log.
                if let exportURL {
                    ShareLink(
                        item: exportURL,
                        preview: SharePreview(
                            "ForMemo Diagnostics",
                            image: Image(systemName: "waveform.path.ecg.magnifyingglass")
                        )
                    ) {
                        Label(
                            "Export Diagnostics Log",
                            systemImage: "square.and.arrow.up"
                        )
                    }
                } else {
                    Label("Diagnostics Export Unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                
                if logExists {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            "Diagnostics Preview",
                            systemImage: "doc.text.magnifyingglass"
                        )
                        .font(.headline)

                        Text("The preview shows the latest 50,000 characters of the filtered report. The exported report contains the full filtered log.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        ScrollView {
                            Text(String(logContent.prefix(50000)))
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 400)
                    }
                }
        
            }
            
            if developerMode {

                Section("Developer Diagnostics") {

                    Picker(
                        "Diagnostics Profile",
                        selection: $diagnosticsProfile
                    ) {

                        ForEach(
                            DiagnosticsProfile.allCases.filter {
                                $0 != .custom || diagnosticsProfile == DiagnosticsProfile.custom.rawValue
                            }
                        ) { profile in

                            Text(profile.title)
                                .tag(profile.rawValue)
                        }
                    }
                    .onChange(of: diagnosticsProfile) { _, newValue in

                        guard let profile = DiagnosticsProfile(
                            rawValue: newValue
                        ) else {
                            return
                        }

                        DiagnosticsConfiguration.apply(profile)
                        diagnosticsProfile = DiagnosticsConfiguration.currentProfile.rawValue
                    }
                        
                    Toggle(
                        "General Snapshot",
                        isOn: Binding(
                            get: { DiagnosticsOptions.generalSnapshot },
                            set: { newValue in
                                DiagnosticsConfiguration.set(
                                    newValue,
                                    for: "Diag.General"
                                )

                                diagnosticsProfile = DiagnosticsConfiguration.currentProfile.rawValue
                            }
                        )
                    )

                    Toggle(
                        "Store Migration",
                        isOn: Binding(
                            get: { DiagnosticsOptions.storeMigration },
                            set: { newValue in

                                DiagnosticsConfiguration.set(
                                    newValue,
                                    for: "Diag.Migration"
                                )

                                diagnosticsProfile = DiagnosticsConfiguration.currentProfile.rawValue
                            }
                        )
                    )

                    Toggle(
                        "Attachment Environment",
                        isOn: Binding(
                            get: { DiagnosticsOptions.attachmentEnvironment },
                            set: { newValue in

                                DiagnosticsConfiguration.set(
                                    newValue,
                                    for: "Diag.Environment"
                                )

                                diagnosticsProfile = DiagnosticsConfiguration.currentProfile.rawValue
                            }
                        )
                    )

                    Toggle(
                        "Database Analysis",
                        isOn: Binding(
                            get: { DiagnosticsOptions.attachmentDatabase },
                            set: { newValue in

                                DiagnosticsConfiguration.set(
                                    newValue,
                                    for: "Diag.Database"
                                )

                                diagnosticsProfile = DiagnosticsConfiguration.currentProfile.rawValue
                            }
                        )
                    )

                    Toggle(
                        "Filesystem Enumeration",
                        isOn: Binding(
                            get: { DiagnosticsOptions.filesystemEnumeration },
                            set: { newValue in

                                DiagnosticsConfiguration.set(
                                    newValue,
                                    for: "Diag.Filesystem"
                                )

                                diagnosticsProfile = DiagnosticsConfiguration.currentProfile.rawValue

                            }
                        )
                    )

                    Toggle(
                        "Attachment Integrity",
                        isOn: Binding(
                            get: { DiagnosticsOptions.attachmentIntegrity },
                            set: { newValue in

                                DiagnosticsConfiguration.set(
                                    newValue,
                                    for: "Diag.Integrity"
                                )

                                diagnosticsProfile = DiagnosticsConfiguration.currentProfile.rawValue
                            }
                        )
                    )
                    
                    Toggle(
                        "Asset Recovery Diagnostics",
                        isOn: Binding(
                            get: {
                                DiagnosticsOptions.assetRecoveryDiagnostics
                            },
                            set: { newValue in

                                DiagnosticsConfiguration.set(
                                    newValue,
                                    for: "Diag.AssetRecovery"
                                )

                            }
                        )
                    )
                    
                    Button(role: .destructive) {
                        DebugLog.clear()
                        logExists = false
                        logContent = ""
                        exportURL = nil
                        refreshID = UUID()
                    } label: {
                        Label(
                            "Clear Diagnostics Log",
                            systemImage: "trash"
                        )
                    }

                    Button(role: .destructive) {
                        RecoveryStatistics.reset()
                        refreshID = UUID()
                    } label: {
                        Label(
                            "Reset Recovery Statistics",
                            systemImage: "arrow.counterclockwise"
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent(
                            "Automatic Recoveries",
                            value: "\(RecoveryStatistics.automaticRecoveries)"
                        )

                        LabeledContent(
                            "Manual Recoveries",
                            value: "\(RecoveryStatistics.manualRecoveries)"
                        )

                        LabeledContent(
                            "Total Recoveries",
                            value: "\(RecoveryStatistics.totalRecoveries)"
                        )
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    
                    Button {

                        DebugLog.write("══════════════════════════════════════════")
                        DebugLog.write("")
                        DebugLog.write("")
                        DebugLog.write("══════════════════════════════════════════")
                        DebugLog.write("📋 MANUAL DIAGNOSTICS")
                        DebugLog.write("Manual diagnostics requested")
                        DebugLog.write("══════════════════════════════════════════")
                        DebugLog.write("══════════════════════════════════════════")

                        DebugLog.writeDatabaseSnapshot(
                            context: modelContext
                        )

                        refreshDiagnostics()

                    } label: {

                        Label(
                            "Generate Diagnostics Now",
                            systemImage: "arrow.clockwise.circle"
                        )
                    }
                    
                    
                }
            }
            
            
        }
        .id(refreshID)
        .navigationTitle("Diagnostics")
        .contentMargins(.bottom, 70, for: .scrollContent)
        .onAppear {
            DebugLog.ensureLogFileExists()

            if DebugLog.isEnabled {

                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    DebugLog.writeDatabaseSnapshot(context: modelContext)
                    refreshDiagnostics()
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.didBecomeActiveNotification
            )
        ) { _ in

            if DebugLog.isEnabled {

                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    DebugLog.writeDatabaseSnapshot(context: modelContext)
                    refreshDiagnostics()
                }
            }

        }
        .onDisappear {

            developerMode = false
            versionTapCount = 0
        }
        
    }
}

private extension Bundle {

    var releaseVersionNumber: String {
        infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    var buildVersionNumber: String {
        infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }
}


