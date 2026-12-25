import SwiftData
import SwiftUI
import Foundation
import os
import CloudKit



enum Persistence {
    private static let cloudKitContainerID =
        "iCloud.corradini.armando.NewTask"

    // 🔥 Use the SAME local database path as legacy versions.
    // Local DB is the permanent source of truth.
    private static let legacyStoreURL =
        URL.documentsDirectory.appendingPathComponent("local.store")

    private static func storeURL() -> URL {
        selectedStoreURL()
    }

    private static let appGroupIdentifier = "group.corradini.armando.NewTask"
    
    static var hasICloudIdentity: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }
    

    private static func appGroupStoreURL() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
            .appendingPathComponent("local.store")
    }

    private static func appGroupStoreExists() -> Bool {
        guard let url = appGroupStoreURL() else {
            return false
        }

        return FileManager.default.fileExists(atPath: url.path)
    }

    private static func canUseAppGroupStore() -> Bool {

        guard appGroupStoreExists() else {
            AppLogger.persistence.debug("App Group store is not eligible")
            return false
        }

        guard let marker = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
            .appendingPathComponent(".migration-completed"),
              FileManager.default.fileExists(atPath: marker.path)
        else {
            AppLogger.persistence.debug("Migration marker missing")
            return false
        }

        AppLogger.persistence.debug("App Group store is eligible")

        return true
    }

    private static func selectedStoreURL() -> URL {

        let selectedURL: URL

        if canUseAppGroupStore(),
           let appGroupURL = appGroupStoreURL() {

            selectedURL = appGroupURL

        } else {

            selectedURL = legacyStoreURL
        }

        AppLogger.persistence.error("================================")
        AppLogger.persistence.error("SELECTED STORE: \(selectedURL.path)")
        AppLogger.persistence.error("EXISTS: \(FileManager.default.fileExists(atPath: selectedURL.path))")

        if let attr = try? FileManager.default.attributesOfItem(atPath: selectedURL.path),
           let size = attr[.size] as? NSNumber {

            AppLogger.persistence.error("STORE SIZE: \(size.int64Value)")
        }

        AppLogger.persistence.error("================================")

        return selectedURL
    }
    
    static var diagnosticsCurrentStoreURL: String {
        selectedStoreURL().path
    }

    static var diagnosticsUsingAppGroupStore: Bool {
        guard let appGroupURL = appGroupStoreURL() else {
            return false
        }

        return selectedStoreURL() == appGroupURL
    }

    /// Privacy-safe App Group filesystem snapshot.
    /// Exposes aggregate state only; never returns or logs paths or filenames.
    static var diagnosticsAppGroupSnapshot: (
        containerAvailable: Bool,
        rootItemCount: Int?,
        storeExists: Bool,
        storeSize: Int64?,
        walExists: Bool,
        shmExists: Bool,
        markerExists: Bool
    ) {
        let fm = FileManager.default

        guard let rootURL = fm.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            return (false, nil, false, nil, false, false, false)
        }

        let storeURL = rootURL.appendingPathComponent("local.store")
        let walURL = rootURL.appendingPathComponent("local.store-wal")
        let shmURL = rootURL.appendingPathComponent("local.store-shm")
        let markerURL = rootURL.appendingPathComponent(".migration-completed")

        let storeExists = fm.fileExists(atPath: storeURL.path)
        let storeAttributes: [FileAttributeKey: Any]? = storeExists
            ? try? fm.attributesOfItem(atPath: storeURL.path)
            : nil
        let storeSize = (storeAttributes?[.size] as? NSNumber)?.int64Value

        let rootItemCount = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: nil
        ).count

        return (
            true,
            rootItemCount,
            storeExists,
            storeSize,
            fm.fileExists(atPath: walURL.path),
            fm.fileExists(atPath: shmURL.path),
            fm.fileExists(atPath: markerURL.path)
        )
    }
    
    static let schema = Schema([
        TodoTask.self,
        TaskAttachment.self,
        RecurringAttachmentLink.self,
        DeletedItem.self,
        LoyaltyCard.self,
        WalletAsset.self,
        TripList.self,
        DocumentItem.self,
        DocumentAsset.self,
        VaultItem.self,
        VaultSecret.self,
        Note.self
    ])

    /// Pure policy used to decide whether this container may attach CloudKit.
    /// The local store remains the same regardless of this decision.
    static func shouldUseCloudKit(
        cloudKitEnabled: Bool,
        hasICloudIdentity: Bool
    ) -> Bool {
        cloudKitEnabled && hasICloudIdentity
    }

    static func selectedStoreURLForStartup() -> URL {
        storeURL()
    }

    static func makeModelContainer(
        cloudKitEnabled: Bool
    ) throws -> ModelContainer {
        try makeModelContainer(
            cloudKitEnabled: cloudKitEnabled,
            at: storeURL()
        )
    }

    static func makeModelContainer(
        cloudKitEnabled: Bool,
        at selectedURL: URL
    ) throws -> ModelContainer {

        DebugLog.write(
            cloudKitEnabled
            ? "Persistence initialization started (CloudKit)"
            : "Persistence initialization started (Local)"
        )

        do {
            CrashDetector.setLastEvent(
                cloudKitEnabled
                ? "SwiftData container initialization (CloudKit)"
                : "SwiftData container initialization (Local)"
            )

            #if DEBUG
            // One-shot fault injection for validating the startup recovery screen.
            // Set this preference while the app is running, then relaunch the app.
            let debugFailureKey = "ForMemo.Debug.FailNextPersistenceInitialization"
            if UserDefaults.standard.bool(forKey: debugFailureKey) {
                UserDefaults.standard.set(false, forKey: debugFailureKey)
                throw NSError(
                    domain: "ForMemo.Persistence.Debug",
                    code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            String(localized: LocalizedStringResource(
                                "Persistence.Startup.SimulatedError"
                            ))
                    ]
                )
            }
            #endif

            let useCloudKit = shouldUseCloudKit(
                cloudKitEnabled: cloudKitEnabled,
                hasICloudIdentity: hasICloudIdentity
            )

            let configuration = ModelConfiguration(
                schema: schema,
                url: selectedURL,
                cloudKitDatabase:
                    useCloudKit
                    ? .private(cloudKitContainerID)
                    : .none
            )


            let container = try ModelContainer(

                for: schema,

                configurations: [configuration]

            )
            
            let context = ModelContext(container)
            
            let taskCount = (try? context.fetchCount(
                FetchDescriptor<TodoTask>()
            )) ?? -1

            let vaultCount = (try? context.fetchCount(
                FetchDescriptor<VaultItem>()
            )) ?? -1

            AppLogger.persistence.notice(
                "ModelContainer initial TodoTask count: \(taskCount)"
            )

            AppLogger.persistence.notice(
                "ModelContainer initial VaultItem count: \(vaultCount)"
            )
            
            
            CrashDetector.setLastEvent(
                cloudKitEnabled
                ? "SwiftData container initialized (CloudKit)"
                : "SwiftData container initialized (Local)"
            )


            DebugLog.write(
                cloudKitEnabled
                ? "Persistence initialization completed (CloudKit)"
                : "Persistence initialization completed (Local)"
            )

            return container

        } catch {
            CrashDetector.setLastEvent(
                "SwiftData container initialization failed"
            )

            DebugLog.write(
                "Persistence initialization failed"
            )

            AppLogger.persistence.fault(
                "SwiftData ModelContainer error: \(error.localizedDescription)"
            )

            throw error
        }
    }
}
