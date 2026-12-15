import SwiftUI
import AlarmKit
import SwiftData
import UserNotifications
import os

@MainActor
enum ResetAppCommit {
    static func save(
        _ context: ModelContext,
        saveOperation: (() throws -> Void)? = nil
    ) throws {
        if let saveOperation {
            try saveOperation()
        } else {
            try context.save()
        }
    }
}

struct ResetAppView: View {
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @State private var isDeleting = false
    @State private var deletionMessage: String?
    @State private var confirmationText: String = ""
    @State private var lastWasValid: Bool = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                AppGlassBackground()

                List {
                
                // MARK: - Info
                Section {
                    Label {
                        Text("Erase All Data")
                            .font(.headline)
                    } icon: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                    }
                    
                    Text("This will permanently erase all your data from this app and iCloud, including tasks, notes, documents, attachments, checklists, cards, tickets, and vault items. Your data will also be removed from any other devices. This action cannot be undone.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                
                // MARK: - Confirmation
                Section {
                    TextField("Type DELETE", text: Binding(
                        get: { confirmationText },
                        set: { confirmationText = $0.uppercased() }
                    ))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled(true)
                } footer: {
                    Text("Enter DELETE to confirm.")
                }
                
                // MARK: - Action
                Section {
                    Button(role: .destructive) {
                        startDelete()
                    } label: {
                        if isDeleting {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                        } else {
                            Text("Erase All Data")
                        }
                    }
                    .disabled(confirmationText != "DELETE" || isDeleting)
                }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
            .navigationTitle("Erase Data")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: confirmationText) { _, newValue in
                let isValid = newValue == "DELETE"
                if isValid && !lastWasValid {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                lastWasValid = isValid
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
            }
        }
    }
    
    // Reset events are mirrored to the exported diagnostics file and to the
    // unified system log so that a shared diagnostic report contains the full
    // reset timeline.
    @MainActor
    private func logResetNotice(_ message: String) {
        AppLogger.persistence.notice("\(message)")
        DebugLog.write(message)
    }

    @MainActor
    private func logResetDebug(_ message: String) {
        AppLogger.persistence.debug("\(message)")
        DebugLog.write(message)
    }

    @MainActor
    private func logResetError(_ message: String) {
        AppLogger.persistence.error("\(message)")
        DebugLog.write(message)
    }

    @MainActor
    private func logResetFault(_ message: String) {
        AppLogger.persistence.fault("\(message)")
        DebugLog.write(message)
    }

    // 🔥 ENTRY POINT SICURO
    private func startDelete() {

        guard !isDeleting else { return }

        isDeleting = true

        Task { @MainActor in

            defer {
                isDeleting = false
            }

            var currentPhase = "begin"
            let resetStartedAt = Date()

            @MainActor
            func logPhaseStart(_ phase: String) -> Date {
                currentPhase = phase
                logResetNotice("RESET PHASE — \(phase) started")
                return Date()
            }

            @MainActor
            func logPhaseEnd(_ phase: String, startedAt: Date) {
                logResetNotice(
                    "RESET PHASE — \(phase) completed in \(Date().timeIntervalSince(startedAt))s"
                )
            }

            do {
                var phaseStart = logPhaseStart("coordinator begin")
                try PersistenceOperationCoordinator.shared.begin(.reset)
                logPhaseEnd("coordinator begin", startedAt: phaseStart)

                phaseStart = logPhaseStart("directory discovery")
                let resetDirectories = resetDirectories()
                logPhaseEnd("directory discovery", startedAt: phaseStart)

                phaseStart = logPhaseStart("local data deletion and AlarmKit cleanup")
                let didDeleteLocalData = try await deleteAllData(
                    directories: resetDirectories
                )
                logPhaseEnd("local data deletion and AlarmKit cleanup", startedAt: phaseStart)

                phaseStart = logPhaseStart("local database verification")
                try verifyResetState()
                logPhaseEnd("local database verification", startedAt: phaseStart)

                // Core Data + CloudKit mirroring owns the remote deletion.
                // Do not enumerate the Core Data zone's complete change
                // history: that history can be large even when no records
                // remain, and is not a measure of the current zone contents.
                phaseStart = logPhaseStart("CloudKit mirroring settlement")
                try await PersistenceOperationCoordinator.shared.waitForSettlement(
                    requireExport: didDeleteLocalData,
                    directoriesThatMustBeEmpty: resetDirectories
                )
                logPhaseEnd("CloudKit mirroring settlement", startedAt: phaseStart)

                // A successful export plus an empty local store is the
                // completion criterion for the SwiftData-backed reset.
                // Verify again after mirroring in case a remote import raced
                // with the local deletion.
                phaseStart = logPhaseStart("post-mirroring database verification")
                try verifyResetState()
                logPhaseEnd("post-mirroring database verification", startedAt: phaseStart)
                logResetNotice(
                    "☁️ RESET CLOUDKIT — mirroring settled; local store remains empty"
                )

                phaseStart = logPhaseStart("physical file purge")
                try await purgePhysicalFilesUntilEmpty(
                    directories: resetDirectories
                )
                logPhaseEnd("physical file purge", startedAt: phaseStart)

                phaseStart = logPhaseStart("physical storage verification")
                try verifyPhysicalResetState(
                    directories: resetDirectories
                )
                logPhaseEnd("physical storage verification", startedAt: phaseStart)

                deletionMessage = "All data has been deleted successfully."

                PersistenceOperationCoordinator.shared.finish()

                logResetNotice(
                    "RESET COMPLETE — total duration: \(Date().timeIntervalSince(resetStartedAt))s"
                )
                DebugLog.flush()
                isDeleting = false
                dismiss()

            } catch {
                PersistenceOperationCoordinator.shared.finish()

                deletionMessage = error.localizedDescription
                logResetFault(
                    "RESET FAILED — phase: \(currentPhase), elapsed: \(Date().timeIntervalSince(resetStartedAt))s, error: \(error.localizedDescription)"
                )
                DebugLog.flush()

                isDeleting = false
            }
        }
    }

    @MainActor
    private func verifyResetState() throws {

        let taskCount = try modelContext.fetchCount(
            FetchDescriptor<TodoTask>()
        )

        let attachmentCount = try modelContext.fetchCount(
            FetchDescriptor<TaskAttachment>()
        )

        let recurringAttachmentLinkCount = try modelContext.fetchCount(
            FetchDescriptor<RecurringAttachmentLink>()
        )

        let vaultCount = try modelContext.fetchCount(
            FetchDescriptor<VaultItem>()
        )

        let vaultSecretCount = try modelContext.fetchCount(
            FetchDescriptor<VaultSecret>()
        )

        let loyaltyCardCount = try modelContext.fetchCount(
            FetchDescriptor<LoyaltyCard>()
        )

        let walletAssetCount = try modelContext.fetchCount(
            FetchDescriptor<WalletAsset>()
        )

        let tripCount = try modelContext.fetchCount(
            FetchDescriptor<TripList>()
        )

        let documentAssetCount = try modelContext.fetchCount(
            FetchDescriptor<DocumentAsset>()
        )

        let documentCount = try modelContext.fetchCount(
            FetchDescriptor<DocumentItem>()
        )

        let noteCount = try modelContext.fetchCount(
            FetchDescriptor<Note>()
        )
        
        let deletedItemCount = try modelContext.fetchCount(
            FetchDescriptor<DeletedItem>()
        )

        guard
            taskCount == 0,
            attachmentCount == 0,
            recurringAttachmentLinkCount == 0,
            vaultCount == 0,
            vaultSecretCount == 0,
            loyaltyCardCount == 0,
            walletAssetCount == 0,
            tripCount == 0,
            documentAssetCount == 0,
            documentCount == 0,
            noteCount == 0,
            deletedItemCount == 0
        else {
            throw ResetVerificationError.storeNotEmpty
        }
    }

    private enum ResetVerificationError: LocalizedError {
        case storeNotEmpty
        case physicalStorageNotEmpty

        var errorDescription: String? {
            switch self {
            case .storeNotEmpty:
                return "Reset could not be completed because local storage still contains data."

            case .physicalStorageNotEmpty:
                return "Reset could not be completed because physical storage still contains files."

            }
        }
    }
    
    @MainActor
    private func verifyPhysicalResetState(
        directories: [URL]
    ) throws {
        let fileManager = FileManager.default

        for directory in directories {
            guard fileManager.fileExists(atPath: directory.path) else {
                continue
            }

            let contents = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: []
            )

            guard contents.isEmpty else {
                throw ResetVerificationError.physicalStorageNotEmpty
            }
        }
    }
    
    @MainActor
    private func purgePhysicalFilesUntilEmpty(
        directories: [URL]
    ) async throws {
        let fileManager = FileManager.default

        for _ in 0..<5 {
            for directory in directories {
                try TaskAttachment.removeAllPhysicalFiles(
                    in: directory
                )
            }

            var hasRemainingContent = false

            for directory in directories {
                guard fileManager.fileExists(atPath: directory.path) else {
                    continue
                }

                let contents = try fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: []
                )

                if !contents.isEmpty {
                    hasRemainingContent = true
                    break
                }
            }

            if !hasRemainingContent {
                return
            }

            try await Task.sleep(for: .milliseconds(500))
        }

        throw ResetVerificationError.physicalStorageNotEmpty
    }
    @MainActor
    private func resetDirectories() -> [URL] {

        let fileManager = FileManager.default
        let names = [
            "TaskAttachments",
            "TaskAttachments_Trash",
            "DocumentAssets",
            "DocumentAssets_Trash",
            "WalletAssets",
            "WalletAssets_Trash"
        ]

        var directories: [URL] = []

        // 1. Canonical iCloud container
        if let containerURL = fileManager.url(
            forUbiquityContainerIdentifier: "iCloud.corradini.armando.NewTask"
        ) {

            let documentsURL = containerURL.appendingPathComponent(
                "Documents",
                isDirectory: true
            )

            for name in names {
                directories.append(
                    documentsURL.appendingPathComponent(
                        name,
                        isDirectory: true
                    )
                )
            }
        }

        // 2. Local app Documents / legacy asset directories.
        // These must also be purged when iCloud is available,
        // because older asset files can still exist here.
        if let localDocumentsURL = fileManager.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first {

            for name in names {
                directories.append(
                    localDocumentsURL.appendingPathComponent(
                        name,
                        isDirectory: true
                    )
                )
            }
        }

        // Deduplicate paths without changing ordering.
        var seen = Set<String>()

        return directories.filter {
            seen.insert(
                $0.standardizedFileURL.path
            ).inserted
        }
    }
    // 🔥 DELETE REALE
    @MainActor
    private func deleteAllData(
        directories: [URL]
    ) async throws -> Bool {

        let center = UNUserNotificationCenter.current()
        var didDeleteLocalData = false
        
        do {
            
            // 🔴 Recurring attachment propagation rules
            let recurringAttachmentLinks = try modelContext.fetch(
                FetchDescriptor<RecurringAttachmentLink>()
            )

            if !recurringAttachmentLinks.isEmpty {
                didDeleteLocalData = true
            }

            for link in recurringAttachmentLinks {
                modelContext.delete(link)
            }

            // 🔴 Attachments
            let attachments = try modelContext.fetch(FetchDescriptor<TaskAttachment>())

            if !attachments.isEmpty {
                didDeleteLocalData = true
            }
            
            for attachment in attachments {

                modelContext.delete(attachment)
            }
            
            // 🔴 Tasks
            let tasks = try modelContext.fetch(FetchDescriptor<TodoTask>())

            if !tasks.isEmpty {
                didDeleteLocalData = true
            }
            
            for task in tasks {
                modelContext.delete(task)
            }
            
            // 🔴 Vault
            let vaultItems = try modelContext.fetch(FetchDescriptor<VaultItem>())

            if !vaultItems.isEmpty {
                didDeleteLocalData = true
            }

            for item in vaultItems {
                modelContext.delete(item)
            }
            
            // 🔴 Vault Secrets
            let vaultSecrets = try modelContext.fetch(
                FetchDescriptor<VaultSecret>()
            )

            if !vaultSecrets.isEmpty {
                didDeleteLocalData = true
            }

            for secret in vaultSecrets {
                modelContext.delete(secret)
            }
            
            
            // 🔴 Loyalty Cards & Tickets
            let loyaltyCards = try modelContext.fetch(
                FetchDescriptor<LoyaltyCard>()
            )

            if !loyaltyCards.isEmpty {
                didDeleteLocalData = true
            }

            for card in loyaltyCards {


                modelContext.delete(card)
            }
            let walletAssets = try modelContext.fetch(
                FetchDescriptor<WalletAsset>()
            )

            if !walletAssets.isEmpty {
                didDeleteLocalData = true
            }

            for asset in walletAssets {
                modelContext.delete(asset)
            }
            
            
            // 🔴 Checklists
            let tripLists = try modelContext.fetch(FetchDescriptor<TripList>())

            if !tripLists.isEmpty {
                didDeleteLocalData = true
            }

            for trip in tripLists {
                modelContext.delete(trip)
            }

            // 🔴 Documents & Document Assets
            let documentAssets = try modelContext.fetch(
                FetchDescriptor<DocumentAsset>()
            )

            if !documentAssets.isEmpty {
                didDeleteLocalData = true
            }

            for asset in documentAssets {
                modelContext.delete(asset)
            }

            let documents = try modelContext.fetch(
                FetchDescriptor<DocumentItem>()
            )

            if !documents.isEmpty {
                didDeleteLocalData = true
            }

            for document in documents {
                modelContext.delete(document)
            }
            
            // 🔴 Notes
            let notes = try modelContext.fetch(
                FetchDescriptor<Note>()
            )

            if !notes.isEmpty {
                didDeleteLocalData = true
            }

            for note in notes {
                modelContext.delete(note)
            }
            
            // 🔴 Recently Deleted
            let deletedItems = try modelContext.fetch(FetchDescriptor<DeletedItem>())

            if !deletedItems.isEmpty {
                didDeleteLocalData = true
            }
            
            for item in deletedItems {
                // Keep Trash files intact until the SwiftData deletion commits.
                // The directories are purged only after the successful save.
                modelContext.delete(item)
            }

            logResetNotice(
                "RESET LOCAL STORE — fetched records: recurringLinks=\(recurringAttachmentLinks.count), attachments=\(attachments.count), tasks=\(tasks.count), vaultItems=\(vaultItems.count), vaultSecrets=\(vaultSecrets.count), loyaltyCards=\(loyaltyCards.count), walletAssets=\(walletAssets.count), trips=\(tripLists.count), documentAssets=\(documentAssets.count), documents=\(documents.count), notes=\(notes.count), deletedItems=\(deletedItems.count)"
            )

            // Commit the complete model reset before touching files, fingerprints,
            // notifications, or AlarmKit. A failed save leaves those resources intact.
            let saveStartedAt = Date()
            logResetNotice("RESET PHASE — SwiftData save started")
            try ResetAppCommit.save(modelContext)
            logResetNotice(
                "RESET PHASE — SwiftData save completed in \(Date().timeIntervalSince(saveStartedAt))s"
            )

            DeletedFingerprintStore.clearAll()

            center.removeAllPendingNotificationRequests()
            center.removeAllDeliveredNotifications()

            let alarmCleanupStartedAt = Date()
            logResetNotice("RESET ALARMKIT — orphan cleanup started")
            await ForMemoAlarmManager.shared.removeOrphanedAlarms(tasks: [])
            logResetNotice(
                "RESET ALARMKIT — orphan cleanup returned in \(Date().timeIntervalSince(alarmCleanupStartedAt))s"
            )

            // Physical cleanup is post-commit and may be retried by the reset
            // verification/purge phase if a provider temporarily refuses access.
            for directory in directories {
                let directoryCleanupStartedAt = Date()
                logResetNotice(
                    "RESET FILES — cleanup started: \(directory.lastPathComponent)"
                )
                do {
                    try TaskAttachment.removeAllPhysicalFiles(in: directory)
                    logResetNotice(
                        "RESET FILES — cleanup completed: \(directory.lastPathComponent), duration=\(Date().timeIntervalSince(directoryCleanupStartedAt))s"
                    )
                } catch {
                    logResetError(
                        "Reset committed, but physical cleanup will be retried for \(directory.lastPathComponent): \(error.localizedDescription)"
                    )
                }
            }

            // 🔴 Badge. A badge-service error must not turn an already
            // committed reset into a reported persistence failure.
            do {
                try await center.setBadgeCount(0)
            } catch {
                let message = "RESET NOTIFICATIONS — reset committed, but the app badge could not be cleared: \(error.localizedDescription)"
                AppLogger.notifications.error("\(message)")
                DebugLog.write(message)
            }

            // 🔴 Refresh
            NotificationManager.shared.refresh(force: true)

            return didDeleteLocalData
            
        } catch {
            modelContext.rollback()
            deletionMessage = "Error deleting data: \(error.localizedDescription)"
            logResetFault(
                "Failed to delete data: \(error.localizedDescription)"
            )
            throw error
        }

    }
}
