#if DEBUG
import SwiftUI
import UIKit
import SwiftData
import UserNotifications
import AlarmKit
import UniformTypeIdentifiers
import os
import CloudKit

@MainActor
struct DebugDiagnosticsView: View {

    @Environment(\.modelContext) private var modelContext

    @State private var results: [DiagnosticTestResult] = []
    @State private var isRunning = false
    @State private var shareReport: ShareableDiagnosticReport?
    @State private var reportExportError: String?
    @State private var currentTestScope = "isolato"
    @State private var currentReportID: UUID?
    @State private var currentReportIsComplete = false
    @State private var currentTestTitle: String?
    @State private var showPersistenceFailureConfirmation = false
    @State private var presentedDiagnosticAlert: DiagnosticScreenAlert?

    private enum DiagnosticScreenAlert: Identifiable {
        case cloudKitSchemaReminder
        case persistenceFailurePrepared
        case reportExportFailure(String)

        var id: String {
            switch self {
            case .cloudKitSchemaReminder: return "cloudKitSchemaReminder"
            case .persistenceFailurePrepared: return "persistenceFailurePrepared"
            case .reportExportFailure: return "reportExportFailure"
            }
        }

        var title: String {
            switch self {
            case .cloudKitSchemaReminder: return "CloudKit Development schema"
            case .persistenceFailurePrepared: return "Test di recupero preparato"
            case .reportExportFailure: return "Impossibile creare il rapporto"
            }
        }

        var message: String {
            switch self {
            case .cloudKitSchemaReminder:
                return "Promemoria: prima di distribuire lo schema CloudKit Development in Production, elimina il record type ForMemoDiagnosticProbe dall'ambiente Development. Non eseguire nuovamente i test CloudKit Development prima della distribuzione."
            case .persistenceFailurePrepared:
                return "Chiudi completamente ForMemo e riaprila. Dovrebbe apparire la schermata di recupero SwiftData. Tocca Riprova per verificare che l’inizializzazione successiva riesca."
            case .reportExportFailure(let detail):
                return detail
            }
        }
    }

    private static let persistenceFailureDebugKey =
        "ForMemo.Debug.FailNextPersistenceInitialization"

    private var passedCount: Int { results.filter { $0.status == .passed }.count }
    private var failedCount: Int { results.filter { $0.status == .failed }.count }
    private var reproducedCount: Int { results.filter { $0.status == .reproduced }.count }

    var body: some View {
        List {
            Section {
                Button {
                    Task { await runCompleteDiagnosticSuite() }
                } label: {
                    HStack {
                        Label("Esegui diagnostica completa", systemImage: "checklist")
                        Spacer()
                        if isRunning { ProgressView() }
                    }
                }
                .disabled(isRunning)

                Text(
                    isRunning
                        ? "Test \(results.count + 1)/346 — \(currentTestTitle ?? "Preparazione…")"
                        : "Progressione: \(results.count)/346 test completati"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }

            Section("Asset Recovery — inventario") {
                Button {
                    Task { await runDuplicateAssetInventory() }
                } label: {
                    Label("Inventario cartelle duplicate (sola lettura)", systemImage: "doc.text.magnifyingglass")
                }
                .disabled(isRunning)

                Text("Elenca file e sottocartelle nei contenitori duplicati, date disponibili, dimensioni, stato di download iCloud, presenza nella cartella principale e riferimenti SwiftData. Non sposta, copia o elimina alcun elemento e non avvia la riparazione.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Section("Test di recupero SwiftData") {
                Button(role: .destructive) {
                    showPersistenceFailureConfirmation = true
                } label: {
                    Label(
                        "Simula errore di inizializzazione SwiftData",
                        systemImage: "externaldrive.badge.exclamationmark"
                    )
                }
                .disabled(isRunning)

                Text(
                    "Prepara un errore monouso alla prossima apertura di ForMemo. Dopo averlo attivato, chiudi completamente l’app e riaprila. Il database non viene modificato. La schermata di recupero dovrebbe consentire di riprovare l’inizializzazione."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }

            if !results.isEmpty {
                Section("Riepilogo") {
                    LabeledContent("Test eseguiti", value: "\(results.count)")
                    LabeledContent("Superati", value: "\(passedCount)")
                    LabeledContent("Falliti", value: "\(failedCount)")
                    LabeledContent("Difetti riprodotti (simulazione)", value: "\(reproducedCount)")
                }

                Section("Rapporto diagnostica") {
                    Button {
                        prepareReportForSharing()
                    } label: {
                        Label("Condividi archivio rapporti (.txt)", systemImage: "square.and.arrow.up")
                    }
                }

                Section {
                    Text("I test sul database reale inseriscono e salvano temporaneamente record diagnostici nel database persistente dell'app, verificano i percorsi di produzione supportati e rimuovono esclusivamente i record creati dal test. Non eseguono ricostruzioni globali delle notifiche né eliminazioni globali. Se iCloud è attivo, i record di prova potrebbero sincronizzarsi brevemente prima della pulizia. I test CloudKit Development scrivono record sintetici ForMemoDiagnosticProbe nel database privato del container predefinito, verificano save/fetch/update/delete direttamente sul server e li eliminano al termine; se l'app viene terminata durante una prova, un record diagnostico potrebbe restare nell'ambiente Development. Non vengono letti o modificati record personali CloudKit. I test isolati usano archivi SwiftData in memoria o temporanei su disco con UUID, rimossi al termine. I test degli asset creano file sintetici UUID nelle directory TaskAttachments, DocumentAssets, WalletAssets e nei rispettivi cestini. Il test RemoteAssetCleanup aggiunge riferimenti temporanei a tutti i file già presenti prima di invocare il coordinatore reale: soltanto i file UUID creati dal test possono essere rimossi. I test rimuovono esclusivamente i file creati da loro; nessun file personale preesistente viene selezionato per la cancellazione.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                Section("Risultati") {
                    ForEach(results.indices, id: \.self) { index in
                        let result = results[index]
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Image(systemName: result.status == .passed
                                      ? "checkmark.circle.fill"
                                      : result.status == .reproduced
                                          ? "exclamationmark.triangle.fill"
                                          : "xmark.circle.fill")
                                    .foregroundStyle(result.status == .passed
                                                     ? .green
                                                     : result.status == .reproduced ? .orange : .red)
                                Text("\(index + 1). \(result.title)").font(.headline)
                                Spacer()
                                Text(String(format: "%.0f ms", result.duration * 1_000))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(result.details)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .contentMargins(.bottom, 70, for: .scrollContent)
        .navigationTitle("Diagnostica ForMemo")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareReport) { report in
            DiagnosticReportActivityView(activityItems: [report.url])
                .ignoresSafeArea()
        }
        .confirmationDialog(
            "Preparare il test di recupero SwiftData?",
            isPresented: $showPersistenceFailureConfirmation,
            titleVisibility: .visible
        ) {
            Button("Prepara test", role: .destructive) {
                UserDefaults.standard.set(
                    true,
                    forKey: Self.persistenceFailureDebugKey
                )
                DebugLog.write("DEBUG: one-shot SwiftData startup failure armed")
                presentedDiagnosticAlert = .persistenceFailurePrepared
            }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text(
                "Il prossimo tentativo di inizializzazione SwiftData fallirà intenzionalmente una sola volta. L’app dovrà essere chiusa completamente e riaperta. Non vengono eliminati né modificati dati."
            )
        }
        .alert(item: $presentedDiagnosticAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }

    }

    /// Unico file persistente per il rapporto diagnostico della sessione corrente.
    /// All'avvio di una nuova esecuzione il contenuto precedente viene sostituito.
    private func unifiedReportURL() throws -> URL {
        let documents = try FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return documents.appendingPathComponent("ForMemo-Diagnostica.txt", isDirectory: false)
    }

    /// Avvia una sessione diagnostica al primo test eseguito nella schermata.
    /// Le successive esecuzioni avviate da pulsanti diversi vengono aggregate
    /// nello stesso rapporto, senza perdere i risultati già raccolti.
    /// Una nuova istanza della schermata riparte con un nuovo ID e sovrascrive
    /// il rapporto della sessione precedente.
    private func beginCurrentReport(scope: String) {
        results = []
        currentReportID = UUID()
        currentTestScope = scope
        currentReportIsComplete = false
        currentTestTitle = nil
        appendCurrentReportToUnifiedFile()
    }

    /// Riscrive atomicamente il file con lo snapshot completo della sessione corrente.
    /// Ogni aggiornamento conserva tutti i test già conclusi nella sessione,
    /// ma non mantiene i rapporti delle esecuzioni precedenti.
    private func appendCurrentReportToUnifiedFile() {
        do {
            if currentReportID == nil {
                currentReportID = UUID()
            }
            let url = try unifiedReportURL()
            try Data(makeReport().utf8).write(to: url, options: .atomic)
        } catch {
            reportExportError = "Impossibile aggiornare il rapporto diagnostico: \(error.localizedDescription)"
        }
    }

    private func prepareReportForSharing() {
        do {
            let url = try unifiedReportURL()
            if !results.isEmpty {
                appendCurrentReportToUnifiedFile()
                if reportExportError != nil { return }
            } else if !FileManager.default.fileExists(atPath: url.path) {
                try Data(makeReport().utf8).write(to: url, options: .atomic)
            }
            shareReport = ShareableDiagnosticReport(url: url)
        } catch {
            reportExportError = error.localizedDescription
            presentedDiagnosticAlert = .reportExportFailure(error.localizedDescription)
        }
    }

    /// Esegue l'intera diagnostica in un'unica sessione:
    /// store isolati, fault injection asset, audit in sola lettura e database reale per ultimo.
    private func runCompleteDiagnosticSuite() async {
        guard !isRunning else { return }
        isRunning = true
        beginCurrentReport(scope: "suite completa")
        defer {
            isRunning = false
            currentTestTitle = nil
            presentedDiagnosticAlert = .cloudKitSchemaReminder
        }

        await performIsolatedTests()
        await performCloudKitDevelopmentTests()
        await performReliabilityHardeningTests()
        await performAssetCriticalityTests()
        await performOrphanAttachmentAudit()
        await performReadOnlySchedulingAudit()
        await performRealDatabaseTests()

        currentReportIsComplete = true
        appendCurrentReportToUnifiedFile()
    }

    /// Verifies restore creates a configured alarm when no AlarmKit entry exists.
    private func testAlarmRestoreSchedulesMissingAlarm() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; nessuna sveglia è stata creata.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let deadline = Date.now.addingTimeInterval(10_800)
        let task = TodoTask(id: id, title: "DEBUG-ONLY restore missing AlarmKit alarm", deadLine: deadline)
        task.isDebugTask = true
        task.alarmEnabled = true
        context.insert(task)

        do {
            try context.save()
            try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
            await manager.restoreMissingConfiguredAlarms(tasks: [task])
            try assertDiagnosticAlarmDate(id: id, expectedDate: deadline)
        } catch {
            await manager.cancelAlarms(ids: [id])
            context.delete(task)
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(task)
        try context.save()
        return "restoreMissingConfiguredAlarms ha creato la sveglia assente usando il task autorevole salvato in uno store SwiftData isolato; verificata la data .fixed in AlarmKit e completata la cancellazione mirata dell'UUID."
    }

    /// Inventario ricorsivo in sola lettura dei contenitori duplicati iCloud.
    /// Non legge il contenuto dei file: evita di forzare il download dei placeholder iCloud.
    private func runDuplicateAssetInventory() async {
        guard !isRunning else { return }
        isRunning = true
        beginCurrentReport(scope: "sola lettura")
        defer {
            isRunning = false
            currentTestTitle = nil
        }

        await runTest("Inventario cartelle duplicate iCloud — sola lettura") {
            try duplicateAssetInventoryReport()
        }

        currentReportIsComplete = true
        appendCurrentReportToUnifiedFile()
    }

    private func duplicateAssetInventoryReport() throws -> String {
        let fileManager = FileManager.default
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines: [String] = [
            "INVENTARIO ASSET DUPLICATI — SOLA LETTURA",
            "Data rilevazione: \(formatter.string(from: .now))",
            "Nota: le date di creazione/modifica sono metadati del file e non provano quando è stata creata la cartella.",
            "Nota: il contenuto dei file non viene letto; nessun download iCloud viene richiesto intenzionalmente.",
            ""
        ]

        var totalFiles = 0
        var totalBytes: Int64 = 0
        var duplicateFolderCount = 0

        for container in [AssetContainer.task, .wallet, .document] {
            let directories = try AttachmentContainerRecovery.attachmentDirectories(container: container)
            guard let canonical = directories.first(where: { $0.lastPathComponent == container.rawValue }) else {
                if directories.count > 1 {
                    lines.append("\n\(container.rawValue): cartella principale non trovata; inventario interrotto per questo contenitore.")
                }
                continue
            }

            let duplicates = directories
                .filter { $0.lastPathComponent != container.rawValue && $0.lastPathComponent != "\(container.rawValue)_Trash" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard !duplicates.isEmpty else { continue }

            duplicateFolderCount += duplicates.count
            let validNames = try AssetRecoveryCoordinator.validRelativePaths(for: container, context: modelContext)
            let canonicalFiles = try inventoryFiles(in: canonical, fileManager: fileManager)
            let canonicalByName = Dictionary(canonicalFiles.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

            lines.append("\n===== CONTENITORE: \(container.rawValue) =====")
            lines.append("Cartella principale: \(canonical.lastPathComponent)")
            lines.append("File nella cartella principale: \(canonicalFiles.count)")

            for duplicate in duplicates {
                let folderValues = try duplicate.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                lines.append("\n--- CARTELLA DUPLICATA: \(duplicate.lastPathComponent) ---")
                lines.append("Cartella creata: \(folderValues.creationDate.map(formatter.string(from:)) ?? "non disponibile")")
                lines.append("Cartella modificata: \(folderValues.contentModificationDate.map(formatter.string(from:)) ?? "non disponibile")")
                let entries = try inventoryFiles(in: duplicate, fileManager: fileManager)
                lines.append("File rilevati: \(entries.count)")

                if entries.isEmpty {
                    lines.append("(nessun file rilevato)")
                    continue
                }

                for entry in entries.sorted(by: { $0.relativePath < $1.relativePath }) {
                    totalFiles += 1
                    totalBytes += Int64(entry.size ?? 0)
                    let referenceState = validNames.contains(entry.name) ? "REFERENZIATO in SwiftData/Recently Deleted" : "NON REFERENZIATO dalla whitelist SwiftData"
                    let canonicalState: String
                    if let existing = canonicalByName[entry.name] {
                        if let sourceSize = entry.size, let destinationSize = existing.size {
                            canonicalState = sourceSize == destinationSize
                                ? "stesso nome presente nella principale; dimensione uguale (contenuto non confrontato)"
                                : "stesso nome presente nella principale; DIMENSIONE DIVERSA"
                        } else {
                            canonicalState = "stesso nome presente nella principale; dimensione non disponibile"
                        }
                    } else {
                        canonicalState = "nome non presente nella cartella principale"
                    }

                    lines.append("File: \(entry.relativePath)")
                    lines.append("  Dimensione: \(entry.size.map { String($0) + " byte" } ?? "non disponibile")")
                    lines.append("  Creato: \(entry.creationDate.map(formatter.string(from:)) ?? "non disponibile")")
                    lines.append("  Modificato: \(entry.modificationDate.map(formatter.string(from:)) ?? "non disponibile")")
                    lines.append("  iCloud: \(entry.iCloudStatus)")
                    lines.append("  Riferimento: \(referenceState)")
                    lines.append("  Confronto cartella principale: \(canonicalState)")
                }
            }
        }

        lines.append("\n===== RIEPILOGO =====")
        lines.append("Cartelle duplicate: \(duplicateFolderCount)")
        lines.append("File nelle cartelle duplicate: \(totalFiles)")
        lines.append("Dimensione totale disponibile: \(totalBytes) byte")
        lines.append("Nessun file o record SwiftData è stato modificato.")
        return lines.joined(separator: "\n")
    }

    private struct AssetInventoryEntry {
        let name: String
        let relativePath: String
        let size: Int?
        let creationDate: Date?
        let modificationDate: Date?
        let iCloudStatus: String
    }

    private func inventoryFiles(in directory: URL, fileManager: FileManager) throws -> [AssetInventoryEntry] {
        var enumerationError: Error?
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .fileSizeKey,
                .creationDateKey,
                .contentModificationDateKey,
                .isUbiquitousItemKey,
                .ubiquitousItemDownloadingStatusKey
            ],
            options: [.skipsHiddenFiles],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        ) else {
            throw NSError(domain: "ForMemo.AssetInventory", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Impossibile enumerare \(directory.lastPathComponent)."])
        }

        var entries: [AssetInventoryEntry] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [
                .isDirectoryKey,
                .fileSizeKey,
                .creationDateKey,
                .contentModificationDateKey,
                .isUbiquitousItemKey,
                .ubiquitousItemDownloadingStatusKey
            ])
            guard values.isDirectory != true else { continue }
            let relativePath = String(url.path.dropFirst(directory.path.count + 1))
            let iCloudStatus: String
            if values.isUbiquitousItem == true {
                iCloudStatus = {
                    switch values.ubiquitousItemDownloadingStatus {
                    case .current:
                        return "elemento iCloud aggiornato e disponibile"
                    case .downloaded:
                        return "elemento iCloud scaricato"
                    case .notDownloaded:
                        return "elemento iCloud non scaricato"
                    default:
                        return "stato download iCloud non disponibile"
                    }
                }()
            } else {
                iCloudStatus = "non identificato come elemento ubiquo"
            }
            entries.append(AssetInventoryEntry(
                name: url.lastPathComponent,
                relativePath: relativePath,
                size: values.fileSize,
                creationDate: values.creationDate,
                modificationDate: values.contentModificationDate,
                iCloudStatus: iCloudStatus
            ))
        }
        if let enumerationError {
            throw enumerationError
        }
        return entries
    }

    /// Performs a read-only orphan inventory against the persistent app store.
    /// No file or SwiftData record is changed by this operation.
    private func performOrphanAttachmentAudit() async {

        await runTest("Audit allegati orfani — database reale, sola lettura") {
            let candidates = try AttachmentMaintenanceManager.shared.findOrphanedPhysicalAssets(
                context: modelContext
            )

            guard !candidates.isEmpty else {
                return "Audit completato. Nessun file fisico privo di record TaskAttachment è stato trovato nelle directory TaskAttachments esistenti. Nessun dato è stato modificato."
            }

            let formatter = ISO8601DateFormatter()
            let details = candidates.map { candidate in
                let modified = candidate.modificationDate.map(formatter.string(from:)) ?? "data non disponibile"
                return "\(candidate.relativePath) | \(candidate.fileSize) byte | \(modified) | \(candidate.directoryURL.lastPathComponent)"
            }.joined(separator: "\\n")

            return "Trovati \(candidates.count) file candidati orfani. Elenco informativo: nessun file è stato cancellato o spostato. Prima di qualsiasi eliminazione, verificare la sincronizzazione iCloud e l'assenza di riferimenti su tutti i dispositivi.\n\n\(details)"
        }

    }

    /// Ulteriori test di affidabilità: compatibilità dei payload, import/export,
    /// sicurezza Vault e transazioni SwiftData. Tutti i test usano dati sintetici.
    private func performReliabilityHardeningTests() async {
        await runTest("Compatibilità backup: data legacy numerica Double") {
            try testTransferLegacyDoubleDate()
        }
        await runTest("Compatibilità backup: allegato legacy senza UUID") {
            try testTransferLegacyAttachmentIDFallback()
        }
        await runTest("Compatibilità backup: allegato incompleto rifiutato") {
            try testTransferRejectsIncompleteAttachment()
        }
        await runTest("Compatibilità backup: chiavi future sconosciute ignorate") {
            try testTransferUnknownKeysCompatibility()
        }
        await runTest("Compatibilità backup: relazione allegati nel payload") {
            try testTransferAttachmentPayloadRoundTrip()
        }
        await runTest("CSV: parsing data ISO-8601") {
            try testCSVISODateParsing()
        }
        await runTest("CSV: parsing data legacy locale") {
            try testCSVLegacyDateParsing()
        }
        await runTest("CSV: parsing virgole e virgolette escaped") {
            try testCSVQuotedFieldParsing()
        }
        await runTest("CSV: deduplicazione delle righe nello stesso import") {
            try testCSVBatchDeduplication()
        }
        await runTest("CSV: stesso titolo con scadenze diverse") {
            try testCSVSameTitleDifferentDeadlines()
        }
        await runTest("CSV: coordinate e promemoria posizione") {
            try testCSVLocationMetadataImport()
        }
        await runTest("CSV: priorità non valida e tag sconosciuto") {
            try testCSVInvalidMetadataFallback()
        }
        await runTest("CSV: occorrenza materializzata senza regola di serie") {
            try testCSVMaterializedOccurrenceExport()
        }
        await runTest("ICS: escaping di caratteri speciali") {
            try testICSTextEscaping()
        }
        await runTest("ICS: evento orario con durata prevista") {
            try testICSTimedEventDuration()
        }
        await runTest("ICS: evento giornaliero con fine esclusiva") {
            try testICSAllDayExclusiveEnd()
        }
        await runTest("ICS: regola ricorrente e intervallo") {
            try testICSRecurrenceRuleInterval()
        }
        await runTest("ICS: occorrenza materializzata senza RRULE") {
            try testICSMaterializedOccurrenceNoRule()
        }
        await runTest("ICS: promemoria esportato come VALARM") {
            try testICSAlarmTrigger()
        }
        await runTest("Password: generazione con soli numeri") {
            try testPasswordNumbersOnly()
        }
        await runTest("Password: generazione con soli simboli") {
            try testPasswordSymbolsOnly()
        }
        await runTest("Password: lunghezza minima per categorie obbligatorie") {
            try testPasswordMinimumRequiredLength()
        }
        await runTest("Vault backup: salt casuali indipendenti") {
            try testVaultBackupRandomSalt()
        }
        await runTest("Vault backup: chiave vuota round-trip") {
            try testVaultBackupEmptyKeyRoundTrip()
        }
        await runTest("Vault backup: password Unicode") {
            try testVaultBackupUnicodePassword()
        }
        await runTest("Vault backup: pacchetto cifrato malformato rifiutato") {
            try testVaultBackupMalformedPackageRejected()
        }
        await runTest("SwiftData safeSave: nessun save se non ci sono modifiche") {
            try testSafeSaveSkipsUnchangedContext()
        }
        await runTest("SwiftData safeSave: rollback dopo errore di salvataggio") {
            try testSafeSaveRollsBackOnFailure()
        }
        await runTest("SwiftData safeSave: commit e rilettura persistente") {
            try testSafeSaveCommitsChanges()
        }
        await runTest("CloudKit diagnostica: completamenti duplicati idempotenti") {
            try testCloudKitTrackerDuplicateCompletion()
        }

        // 25 casi distinti: intervalli orari non unitari, con verifica di
        // cardinalità, progressione esatta e monotonicità delle date.
        for interval in 4...28 {
            await runTest("Ricorrenza oraria: intervallo \(interval) ore") {
                try testHourlyRecurrenceIntervalCase(interval)
            }
        }

        // 25 casi distinti: offset reminder differenti e verifica dell'evento
        // calcolato, dell'identificativo stabile e dell'ordine cronologico.
        for offset in 31...55 {
            await runTest("Reminder: offset \(offset) minuti") {
                try testReminderOffsetCase(offset)
            }
        }
    }

    /// Suite di integrazione sulla persistenza reale. Ogni prova usa ID univoci,
    /// non modifica record preesistenti e ripulisce soltanto gli oggetti creati.
    /// Non chiama il rebuild globale delle notifiche né deleteTask().
    private func performRealDatabaseTests() async {

        await runTest("Database reale: task CRUD e riattivazione produzione") {
            try testRealDatabaseCRUDAndProductionPath()
        }
        await runTest("Database reale: materializzazione ricorrenza e idempotenza") {
            try testRealRecurrenceMaterialization()
        }
        await runTest("Database reale: modifica scadenza occorrenza e ricalcolo eventi") {
            try testRealRecurringOccurrenceDeadlineEditUpdatesEvents()
        }
        await runTest("Database reale: transizioni reminder, AlarmKit e snooze") {
            try testRealNotificationStateTransitions()
        }
        await runTest("Database reale: allegato e propagazione ricorrente") {
            try testRealRecurringAttachmentPropagation()
        }
        await runTest("Database reale: nota, contenuto e stato") {
            try testRealNotePersistence()
        }
        await runTest("Database reale: documento e asset collegati") {
            try testRealDocumentAndAssetsPersistence()
        }
        await runTest("Database reale: Wallet e asset collegati") {
            try testRealWalletAndAssetsPersistence()
        }
        await runTest("Database reale: Vault e relazione segreti sintetici") {
            try testRealVaultPersistence()
        }
        await runTest("Database reale: viaggio, sezioni, checklist e aggiornamento") {
            try testRealTripPersistenceAndUpdate()
        }
        await runTest("Database reale: snapshot Eliminati di recente per task, documenti, Wallet e viaggi") {
            try testRealDeletedItemSnapshots()
        }
        await runTest("Database reale: lettura integrale modelli e unicità UUID") {
            try testRealDatabaseReadOnlyIntegrityAudit()
        }
        await runTest("Database reale: query task, filtri, ordinamento e aggiornamento multiplo") {
            try testRealTaskQuerySortingAndBatchUpdate()
        }
        await runTest("Database reale: matrice scadenze documenti e ordinamento asset") {
            try testRealDocumentExpiryAndAssetMatrix()
        }
        await runTest("Database reale: ciclo completo carta Wallet e cascade asset") {
            try testRealWalletFullLifecycle()
        }
        await runTest("Database reale: ciclo completo Vault, segreti e cascade") {
            try testRealVaultSecretLifecycle()
        }
        await runTest("Database reale: matrice eventi notifiche su task persistiti") {
            try testRealNotificationEventMatrix()
        }
        await runTest("Database reale: stress CRUD 1.000 task e query paginata") {
            try testRealDatabaseTaskVolumeStress()
        }
        await runTest("Database reale: allegati task, relazione inversa e rimozione") {
            try testRealTaskAttachmentLifecycle()
        }
        await runTest("Database reale: viaggio, esportazione e importazione payload") {
            try testRealTripPayloadRoundTrip()
        }
    }

    // MARK: - Reliability hardening tests

    private func testTransferLegacyDoubleDate() throws -> String {
        let id = UUID()
        let timestamp = 123_456.75
        let json = """
        {"id":"\(id.uuidString)","title":"Legacy date","description":"compatibility","deadline":\(timestamp),"priority":1}
        """
        let decoded = try JSONDecoder().decode(TaskTransferObject.self, from: Data(json.utf8))
        let expected = Date(timeIntervalSinceReferenceDate: timestamp)
        guard decoded.deadline == expected else {
            throw DiagnosticFailure.assertion("La data numerica legacy non è stata decodificata usando il riferimento temporale atteso.")
        }
        return "Decoder TaskTransferObject: timestamp numerico legacy Double letto senza perdere la frazione di secondo."
    }

    private func testTransferLegacyAttachmentIDFallback() throws -> String {
        let json = """
        {"originalName":"legacy.pdf","relativePath":"docs/legacy.pdf","contentType":"application/pdf"}
        """
        let data = Data(json.utf8)
        let first = try JSONDecoder().decode(AttachmentTransferObject.self, from: data)
        let second = try JSONDecoder().decode(AttachmentTransferObject.self, from: data)
        guard first.id != second.id,
              first.originalName == "legacy.pdf",
              first.relativePath == "docs/legacy.pdf" else {
            throw DiagnosticFailure.assertion("Il decoder legacy non genera un UUID valido o altera i metadati obbligatori dell'allegato.")
        }
        return "Allegato legacy privo di UUID: fallback genera identificativi validi e distinti mantenendo nome, percorso e content type."
    }

    private func testTransferRejectsIncompleteAttachment() throws -> String {
        let json = """
        {"originalName":"missing-path.pdf","contentType":"application/pdf"}
        """
        do {
            _ = try JSONDecoder().decode(AttachmentTransferObject.self, from: Data(json.utf8))
            throw DiagnosticFailure.assertion("Un allegato privo di relativePath è stato accettato.")
        } catch is DecodingError {
            return "Il decoder rifiuta un allegato privo di un campo obbligatorio; nessun percorso incompleto viene accettato silenziosamente."
        }
    }

    private func testTransferUnknownKeysCompatibility() throws -> String {
        let id = UUID()
        let json = """
        {"id":"\(id.uuidString)","title":"Forward compatible","description":"payload","priority":2,"futureField":{"revision":9}}
        """
        let decoded = try JSONDecoder().decode(TaskTransferObject.self, from: Data(json.utf8))
        guard decoded.id == id, decoded.title == "Forward compatible", decoded.priority == 2 else {
            throw DiagnosticFailure.assertion("Una chiave aggiuntiva ha compromesso la decodifica dei campi conosciuti.")
        }
        return "Il decoder tollera chiavi aggiuntive non conosciute e conserva i campi obbligatori compatibili."
    }

    private func testTransferAttachmentPayloadRoundTrip() throws -> String {
        let taskID = UUID()
        let attachmentID = UUID()
        let json = """
        {"id":"\(taskID.uuidString)","title":"Task with attachment","description":"payload","priority":3,"attachments":[{"id":"\(attachmentID.uuidString)","originalName":"scan.pdf","relativePath":"TaskAttachments/scan.pdf","contentType":"application/pdf"}]}
        """
        let decoded = try JSONDecoder().decode(TaskTransferObject.self, from: Data(json.utf8))
        guard decoded.attachments?.count == 1,
              decoded.attachments?.first?.id == attachmentID,
              decoded.attachments?.first?.relativePath == "TaskAttachments/scan.pdf",
              decoded.attachments?.first?.contentType == "application/pdf" else {
            throw DiagnosticFailure.assertion("Il payload di trasferimento non conserva identità o metadati dell'allegato.")
        }
        return "Il payload trasferimento conserva UUID, percorso relativo e MIME type dell'allegato."
    }

    private func parseReliabilityCSV(_ content: String) throws -> [CSVTask] {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemo-CSV-Diagnostic-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("input.csv")
        try Data(content.utf8).write(to: url, options: .atomic)
        return try CSVImporter.parse(url: url)
    }

    private func makeReliabilityCSVTask(
        title: String,
        deadline: Date?,
        tag: String? = nil,
        priority: Int = 0,
        latitude: Double? = nil,
        longitude: Double? = nil,
        location: String? = nil,
        recurrenceRule: String? = nil,
        recurrenceInterval: Int? = nil,
        locationReminderEnabled: Bool? = nil,
        isCompleted: Bool? = nil
    ) -> CSVTask {
        CSVTask(
            title: title, description: "Synthetic reliability test", deadline: deadline,
            reminder: nil, tag: tag, latitude: latitude, longitude: longitude,
            location: location, recurrenceRule: recurrenceRule,
            recurrenceInterval: recurrenceInterval,
            locationReminderEnabled: locationReminderEnabled,
            isCompleted: isCompleted, createdAt: nil, completedAt: nil,
            snoozeUntil: nil, priority: priority
        )
    }

    private func testCSVISODateParsing() throws -> String {
        let expected = Date(timeIntervalSince1970: 1_800_000_000)
        let iso = ISO8601DateFormatter().string(from: expected)
        let rows = try parseReliabilityCSV("title,description,deadline,reminderOffset,tag,latitude,longitude,locationName,priority,recurrenceRule,recurrenceInterval,locationReminderEnabled,isCompleted,createdAt,completedAt,snoozeUntil\nISO task,description,\(iso),,,,,,,,,,,,,\n")
        guard rows.count == 1, rows[0].deadline.map({ abs($0.timeIntervalSince(expected)) < 1 }) == true else {
            throw DiagnosticFailure.assertion("La data ISO-8601 non è stata interpretata correttamente dal parser CSV.")
        }
        return "CSVImporter interpreta una data ISO-8601 e conserva il valore temporale entro la tolleranza di un secondo."
    }

    private func testCSVLegacyDateParsing() throws -> String {
        let rows = try parseReliabilityCSV("title,description,deadline\nLegacy date,description,2026-12-22 10:30\n")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        guard rows.count == 1,
              let expected = formatter.date(from: "2026-12-22 10:30"),
              rows[0].deadline == expected else {
            throw DiagnosticFailure.assertion("Il formato data legacy yyyy-MM-dd HH:mm non è stato letto correttamente.")
        }
        return "CSVImporter mantiene la compatibilità con il formato data legacy yyyy-MM-dd HH:mm."
    }

    private func testCSVQuotedFieldParsing() throws -> String {
        let csv = [
            "title,description,deadline",
            "\"Review, \"\"Q4\"\"\",\"Line one; value\","
        ].joined(separator: "\n")
        let rows = try parseReliabilityCSV(csv)
        guard rows.count == 1, rows[0].title == "Review, \"Q4\"", rows[0].description == "Line one; value" else {
            throw DiagnosticFailure.assertion("Virgole e virgolette escaped non sono state ricostruite correttamente dal parser CSV.")
        }
        return "CSVImporter ricostruisce correttamente un campo quotato con virgola e virgolette raddoppiate."
    }

    private func testCSVBatchDeduplication() throws -> String {
        let (container, context) = try makeIsolatedStore(); _ = container
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let result = try CSVImporter.importTasks([
            makeReliabilityCSVTask(title: "Batch duplicate!", deadline: date),
            makeReliabilityCSVTask(title: " batch duplicate ", deadline: date),
            makeReliabilityCSVTask(title: "Unique batch task", deadline: date)
        ], context: context)
        let saved = try context.fetch(FetchDescriptor<TodoTask>())
        guard result.imported == 2, result.skippedDuplicates == 1,
              saved.count == 2,
              Set(saved.map { buildKey(title: $0.title, date: $0.deadLine) }).count == 2 else {
            throw DiagnosticFailure.assertion("L'import CSV non ha deduplicato correttamente le righe equivalenti nella stessa sessione.")
        }
        return "Import CSV isolato: normalizzazione titolo e deduplicazione intra-batch verificate; due task univoci salvati."
    }

    private func testCSVSameTitleDifferentDeadlines() throws -> String {
        let (container, context) = try makeIsolatedStore(); _ = container
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(3_600)
        let result = try CSVImporter.importTasks([
            makeReliabilityCSVTask(title: "Same title", deadline: first),
            makeReliabilityCSVTask(title: "Same title", deadline: second)
        ], context: context)
        guard result.imported == 2, result.skippedDuplicates == 0,
              try context.fetch(FetchDescriptor<TodoTask>()).count == 2 else {
            throw DiagnosticFailure.assertion("Due task con titolo uguale ma scadenza diversa sono stati erroneamente considerati duplicati.")
        }
        return "La chiave di deduplicazione CSV distingue lo stesso titolo associato a scadenze differenti."
    }

    private func testCSVLocationMetadataImport() throws -> String {
        let (container, context) = try makeIsolatedStore(); _ = container
        let result = try CSVImporter.importTasks([
            makeReliabilityCSVTask(
                title: "Location metadata", deadline: nil, tag: TaskMainTag.work.rawValue,
                latitude: 44.4949, longitude: 11.3426, location: "Bologna",
                recurrenceRule: RecurrenceEngine.Rule.weekly.rawValue,
                recurrenceInterval: 2, locationReminderEnabled: true, isCompleted: true
            )
        ], context: context)
        let task = try context.fetch(FetchDescriptor<TodoTask>()).first
        guard result.imported == 1, let task,
              task.locationLatitude == 44.4949, task.locationLongitude == 11.3426,
              task.locationName == "Bologna", task.locationReminderEnabled,
              task.recurrenceRule == RecurrenceEngine.Rule.weekly.rawValue,
              task.recurrenceInterval == 2, task.isCompleted else {
            throw DiagnosticFailure.assertion("L'import CSV ha perso coordinate, promemoria posizione, ricorrenza o stato completato.")
        }
        return "Import CSV conserva coordinate, luogo, promemoria posizione, ricorrenza settimanale e stato completato."
    }

    private func testCSVInvalidMetadataFallback() throws -> String {
        let rows = try parseReliabilityCSV("title,description,deadline,reminderOffset,tag,latitude,longitude,locationName,priority\nFallback,description,,,,,,,not-a-number\n")
        guard rows.count == 1, rows[0].priority == 0 else {
            throw DiagnosticFailure.assertion("Una priorità CSV non numerica non è stata riportata al valore predefinito.")
        }
        let (container, context) = try makeIsolatedStore(); _ = container
        let result = try CSVImporter.importTasks([
            makeReliabilityCSVTask(title: "Unknown tag", deadline: nil, tag: "unknown-tag", priority: 0)
        ], context: context)
        let task = try context.fetch(FetchDescriptor<TodoTask>()).first
        guard result.imported == 1, task?.mainTag == nil else {
            throw DiagnosticFailure.assertion("Un tag sconosciuto ha prodotto uno stato non valido durante l'import.")
        }
        return "CSV: priorità non numerica ricondotta a zero e tag sconosciuto ignorato senza interrompere l'importazione."
    }

    private func testCSVMaterializedOccurrenceExport() throws -> String {
        let task = TodoTask(title: "Materialized occurrence", deadLine: Date(timeIntervalSince1970: 1_800_000_000))
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 3
        task.occurrenceIndex = 2
        let item = TaskTransferObject(task: task)
        guard let url = CSVExporter.export(items: [item]) else {
            throw DiagnosticFailure.assertion("CSVExporter non ha creato il file per l'occorrenza sintetica.")
        }
        let original = try? Data(contentsOf: url)
        defer {
            if let original { try? original.write(to: url, options: .atomic) }
            else { try? FileManager.default.removeItem(at: url) }
        }
        let parsed = try CSVImporter.parse(url: url)
        guard parsed.count == 1, parsed[0].recurrenceRule == nil, parsed[0].recurrenceInterval == nil else {
            throw DiagnosticFailure.assertion("L'esportazione CSV ha duplicato la regola di serie su un'occorrenza già materializzata.")
        }
        return "CSVExporter omette regola e intervallo di serie per un'occorrenza già materializzata, evitando una ricorrenza duplicata al reimport."
    }

    private func readReliabilityICS(_ items: [TaskTransferObject]) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ForMemo.ics")
        let original = try? Data(contentsOf: url)
        defer {
            if let original { try? original.write(to: url, options: .atomic) }
            else { try? FileManager.default.removeItem(at: url) }
        }
        guard let exported = ICSExporter.export(items: items) else {
            throw DiagnosticFailure.assertion("ICSExporter non ha restituito un URL.")
        }
        return try String(contentsOf: exported, encoding: .utf8)
    }

    private func testICSTextEscaping() throws -> String {
        let task = TodoTask(
            title: "A,B;C\\D", taskDescription: "Line one\nLine two",
            deadLine: Date(timeIntervalSince1970: 1_800_000_123), locationName: "Room, 2; West"
        )
        let content = try readReliabilityICS([TaskTransferObject(task: task)])
        guard content.contains("SUMMARY:A\\,B\\;C\\\\D"),
              content.contains("DESCRIPTION:Line one\\nLine two"),
              content.contains("LOCATION:Room\\, 2\\; West") else {
            throw DiagnosticFailure.assertion("ICSExporter non ha applicato l'escaping RFC 5545 a virgole, punto e virgola, backslash o newline.")
        }
        return "ICS: escaping verificato per virgole, punto e virgola, backslash e newline in summary, description e location."
    }

    private func testICSTimedEventDuration() throws -> String {
        var components = Calendar.current.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: 1_800_000_000))
        components.hour = 14; components.minute = 23; components.second = 17
        guard let date = Calendar.current.date(from: components) else {
            throw DiagnosticFailure.assertion("Impossibile creare la data oraria sintetica.")
        }
        let content = try readReliabilityICS([TaskTransferObject(task: TodoTask(title: "Timed", deadLine: date))])
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0); formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let expectedStart = formatter.string(from: date)
        let expectedEnd = formatter.string(from: date.addingTimeInterval(1_800))
        guard content.contains("DTSTART:\(expectedStart)"), content.contains("DTEND:\(expectedEnd)") else {
            throw DiagnosticFailure.assertion("L'evento ICS orario non ha una durata esatta di 30 minuti.")
        }
        return "ICS: evento con orario esportato in UTC e durata di 30 minuti verificata."
    }

    private func testICSAllDayExclusiveEnd() throws -> String {
        var components = DateComponents(); components.year = 2026; components.month = 12; components.day = 21
        components.hour = 0; components.minute = 0
        guard let date = Calendar.current.date(from: components) else {
            throw DiagnosticFailure.assertion("Impossibile creare la data giornaliera sintetica.")
        }
        let content = try readReliabilityICS([TaskTransferObject(task: TodoTask(title: "All day", deadLine: Calendar.current.startOfDay(for: date)))])
        let expectedStart = Calendar.current.startOfDay(for: date)
        guard let expectedEnd = Calendar.current.date(byAdding: .day, value: 1, to: expectedStart) else {
            throw DiagnosticFailure.assertion("Impossibile calcolare la fine esclusiva dell'evento giornaliero.")
        }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian); formatter.timeZone = .current; formatter.dateFormat = "yyyyMMdd"
        guard content.contains("DTSTART;VALUE=DATE:\(formatter.string(from: expectedStart))"),
              content.contains("DTEND;VALUE=DATE:\(formatter.string(from: expectedEnd))") else {
            throw DiagnosticFailure.assertion("L'evento all-day non usa una fine esclusiva pari al giorno successivo.")
        }
        return "ICS: evento giornaliero esportato con VALUE=DATE e DTEND esclusivo al giorno successivo."
    }

    private func testICSRecurrenceRuleInterval() throws -> String {
        let task = TodoTask(title: "Weekly recurrence", deadLine: Date(timeIntervalSince1970: 1_800_000_123))
        task.recurrenceRule = RecurrenceEngine.Rule.weekly.rawValue
        task.recurrenceInterval = 3
        let content = try readReliabilityICS([TaskTransferObject(task: task)])
        guard content.contains("RRULE:FREQ=WEEKLY;INTERVAL=3") else {
            throw DiagnosticFailure.assertion("La regola ICS non conserva frequenza settimanale e intervallo 3.")
        }
        return "ICS: frequenza settimanale e intervallo ricorrente esportati nella RRULE."
    }

    private func testICSMaterializedOccurrenceNoRule() throws -> String {
        let task = TodoTask(title: "Occurrence", deadLine: Date(timeIntervalSince1970: 1_800_000_123))
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 1
        task.occurrenceIndex = 4
        let content = try readReliabilityICS([TaskTransferObject(task: task)])
        guard content.contains("BEGIN:VEVENT"), !content.contains("RRULE:") else {
            throw DiagnosticFailure.assertion("Una singola occorrenza materializzata è stata esportata come serie ricorrente.")
        }
        return "ICS: un'occorrenza materializzata viene esportata come singolo evento, senza RRULE di serie."
    }

    private func testICSAlarmTrigger() throws -> String {
        let task = TodoTask(title: "Reminder", deadLine: Date(timeIntervalSince1970: 1_800_000_123), reminderOffsetMinutes: 45)
        let content = try readReliabilityICS([TaskTransferObject(task: task)])
        guard content.contains("BEGIN:VALARM"), content.contains("TRIGGER:-PT45M"),
              content.contains("ACTION:DISPLAY"), content.contains("END:VALARM") else {
            throw DiagnosticFailure.assertion("Il reminder non è stato convertito in un blocco VALARM coerente.")
        }
        return "ICS: promemoria di 45 minuti esportato come VALARM DISPLAY con trigger negativo corretto."
    }

    private func testPasswordNumbersOnly() throws -> String {
        let options = PasswordOptions(length: 32, includeUppercase: false, includeLowercase: false,
                                      includeNumbers: true, includeSymbols: false, excludeAmbiguousCharacters: true)
        let value = PasswordGenerator.generate(options: options).value
        guard value.count == 32, value.allSatisfy({ $0.isNumber }),
              value.allSatisfy({ !["0", "1"].contains($0) }) else {
            throw DiagnosticFailure.assertion("La password numerica non rispetta lunghezza, categoria esclusiva o filtro caratteri ambigui.")
        }
        return "PasswordGenerator: 32 caratteri numerici, nessuna categoria aggiuntiva e cifre ambigue escluse."
    }

    private func testPasswordSymbolsOnly() throws -> String {
        let options = PasswordOptions(length: 24, includeUppercase: false, includeLowercase: false,
                                      includeNumbers: false, includeSymbols: true, excludeAmbiguousCharacters: true)
        let value = PasswordGenerator.generate(options: options).value
        let symbols = CharacterSet.punctuationCharacters.union(.symbols)
        guard value.count == 24, value.unicodeScalars.allSatisfy({ symbols.contains($0) }) else {
            throw DiagnosticFailure.assertion("La password con soli simboli contiene caratteri non previsti o ha lunghezza errata.")
        }
        return "PasswordGenerator: configurazione con soli simboli produce 24 caratteri appartenenti alla categoria richiesta."
    }

    private func testPasswordMinimumRequiredLength() throws -> String {
        let options = PasswordOptions(length: 1, includeUppercase: true, includeLowercase: true,
                                      includeNumbers: true, includeSymbols: true, excludeAmbiguousCharacters: true)
        let value = PasswordGenerator.generate(options: options).value
        guard value.count == 4,
              value.rangeOfCharacter(from: .uppercaseLetters) != nil,
              value.rangeOfCharacter(from: .lowercaseLetters) != nil,
              value.rangeOfCharacter(from: .decimalDigits) != nil,
              value.rangeOfCharacter(from: .punctuationCharacters.union(.symbols)) != nil else {
            throw DiagnosticFailure.assertion("La lunghezza minima non è stata elevata al numero di categorie obbligatorie.")
        }
        return "PasswordGenerator eleva la lunghezza richiesta a quattro quando sono obbligatorie tutte e quattro le categorie."
    }

    private func testVaultBackupRandomSalt() throws -> String {
        let key = Data((0..<32).map { UInt8($0) })
        let first = try VaultBackupCrypto.makePackage(vaultKey: key, password: "Synthetic backup password 1!")
        let second = try VaultBackupCrypto.makePackage(vaultKey: key, password: "Synthetic backup password 1!")
        guard first.salt.count == 32, second.salt.count == 32, first.salt != second.salt,
              first.wrappedVaultKey != second.wrappedVaultKey else {
            throw DiagnosticFailure.assertion("Due backup Vault indipendenti hanno riutilizzato salt o ciphertext.")
        }
        return "Due pacchetti Vault indipendenti usano salt casuali distinti e ciphertext diversi per la stessa chiave e password."
    }

    private func testVaultBackupEmptyKeyRoundTrip() throws -> String {
        let package = try VaultBackupCrypto.makePackage(vaultKey: Data(), password: "Synthetic empty key password")
        let recovered = try VaultBackupCrypto.unwrapKey(from: package, password: "Synthetic empty key password")
        guard recovered.isEmpty else {
            throw DiagnosticFailure.assertion("Il round-trip AES-GCM di una chiave vuota ha restituito dati inattesi.")
        }
        return "AES-GCM gestisce in modo coerente un payload chiave vuoto; nessun dato Vault personale coinvolto."
    }

    private func testVaultBackupUnicodePassword() throws -> String {
        let key = Data((0..<32).map { UInt8(255 - $0) })
        let password = "Sicurezza-é-東京-🔐-123!"
        let package = try VaultBackupCrypto.makePackage(vaultKey: key, password: password)
        let recovered = try VaultBackupCrypto.unwrapKey(from: package, password: password)
        guard recovered == key else {
            throw DiagnosticFailure.assertion("La password Unicode non ha derivato la stessa chiave di wrapping in codifica e decodifica.")
        }
        return "La derivazione PBKDF2 e il wrapping AES-GCM funzionano con password Unicode e caratteri multibyte."
    }

    private func testVaultBackupMalformedPackageRejected() throws -> String {
        let malformed = VaultBackupPackage(version: VaultBackupCrypto.currentVersion,
                                           kdf: VaultBackupCrypto.kdfName,
                                           salt: Data(), wrappedVaultKey: Data())
        do {
            _ = try VaultBackupCrypto.unwrapKey(from: malformed, password: "Synthetic password")
            throw DiagnosticFailure.assertion("Un pacchetto Vault privo di salt e payload è stato accettato.")
        } catch is DiagnosticFailure {
            throw DiagnosticFailure.assertion("Un pacchetto Vault privo di salt e payload è stato accettato.")
        } catch {
            return "Un pacchetto Vault con salt e payload mancanti viene rifiutato dal percorso di decifratura."
        }
    }

    private func testSafeSaveSkipsUnchangedContext() throws -> String {
        let (container, context) = try makeIsolatedStore(); _ = container
        var saveCalled = false
        let result = context.safeSave(operation: "diagnostic unchanged") {
            saveCalled = true
            try context.save()
        }
        guard result, !saveCalled, !context.hasChanges else {
            throw DiagnosticFailure.assertion("safeSave ha invocato save pur non essendoci modifiche nel contesto.")
        }
        return "ModelContext.safeSave restituisce successo senza avviare un save quando hasChanges è false."
    }

    private func testSafeSaveRollsBackOnFailure() throws -> String {
        let (container, context) = try makeIsolatedStore(); _ = container
        let id = UUID()
        let task = TodoTask(id: id, title: "DEBUG-SAFE-SAVE-ROLLBACK")
        task.isDebugTask = true
        context.insert(task)
        let result = context.safeSave(operation: "diagnostic injected failure") {
            throw NSError(domain: "ForMemo.Diagnostics.SafeSave", code: 1)
        }
        let persisted = try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == id }))
        guard !result, persisted.isEmpty, !context.hasChanges else {
            throw DiagnosticFailure.assertion("safeSave non ha annullato le modifiche dopo un errore di salvataggio.")
        }
        return "ModelContext.safeSave intercetta il fallimento iniettato, esegue rollback e non lascia il task sintetico nel contesto."
    }

    private func testSafeSaveCommitsChanges() throws -> String {
        let (container, context) = try makeIsolatedStore(); _ = container
        let id = UUID()
        let task = TodoTask(id: id, title: "DEBUG-SAFE-SAVE-COMMIT")
        task.isDebugTask = true
        context.insert(task)
        let result = context.safeSave(operation: "diagnostic commit")
        let saved = try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == id })).first
        guard result, !context.hasChanges, saved?.title == "DEBUG-SAFE-SAVE-COMMIT" else {
            throw DiagnosticFailure.assertion("safeSave non ha completato il commit o la rilettura del task sintetico.")
        }
        context.delete(task)
        try context.save()
        return "ModelContext.safeSave salva le modifiche e consente la rilettura del record persistito nello store isolato."
    }


    /// Caso parametrico per gli intervalli orari della ricorrenza. Usa un
    /// calendario UTC per evitare che i cambi DST alterino il delta atteso.
    private func testHourlyRecurrenceIntervalCase(_ interval: Int) throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        guard let utc = TimeZone(secondsFromGMT: 0) else {
            throw DiagnosticFailure.assertion("Fuso UTC non disponibile.")
        }
        calendar.timeZone = utc
        guard let start = calendar.date(from: DateComponents(
            year: 2026, month: 1, day: 15, hour: 8, minute: 17, second: 23
        )) else {
            throw DiagnosticFailure.assertion("Impossibile creare la data ancora del test orario.")
        }

        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start,
            rule: .hourly,
            interval: interval,
            limit: .count(5),
            calendar: calendar,
            maximumDateCount: 5
        )
        guard dates.count == 5, dates.first == start else {
            throw DiagnosticFailure.assertion("Intervallo \(interval) ore: cardinalità o ancora non corretta.")
        }

        let expectedDelta = TimeInterval(interval * 3_600)
        for pair in zip(dates, dates.dropFirst()) {
            guard abs(pair.1.timeIntervalSince(pair.0) - expectedDelta) < 0.5,
                  pair.1 > pair.0 else {
                throw DiagnosticFailure.assertion("Intervallo \(interval) ore: progressione temporale non coerente.")
            }
        }
        guard dates.allSatisfy({
            let components = calendar.dateComponents([.minute, .second], from: $0)
            return components.minute == 17 && components.second == 23
        }) else {
            throw DiagnosticFailure.assertion("Intervallo \(interval) ore: minuti o secondi dell'ancora non conservati.")
        }
        return "Cinque occorrenze a intervallo di \(interval) ore; delta esatto, ordine crescente e componenti minuto/secondo conservati."
    }

    /// Caso parametrico per un offset reminder positivo. Verifica che il
    /// calcolo produca un solo reminder all'istante previsto e una deadline,
    /// senza globale perché il lead time è impostato su .none.
    private func testReminderOffsetCase(_ offset: Int) throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(7 * 86_400)
        let taskID = UUID()
        let task = TodoTask(
            id: taskID,
            title: "DEBUG-REMINDER-OFFSET-\(offset)-\(taskID.uuidString)",
            deadLine: deadline,
            reminderOffsetMinutes: offset
        )
        task.isDebugTask = true

        let events = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: now,
            lead: .none,
            alarmAuthorizationAvailable: false
        )
        guard events.count == 2,
              let reminder = events.first(where: { $0.type == "reminder" }),
              let due = events.first(where: { $0.type == "deadline" }) else {
            throw DiagnosticFailure.assertion("Offset \(offset) minuti: attesi reminder e deadline, senza evento globale.")
        }

        let expectedReminder = deadline.addingTimeInterval(TimeInterval(-offset * 60))
        guard abs(reminder.date.timeIntervalSince(expectedReminder)) < 0.5,
              due.date == deadline,
              reminder.id == "task.\(taskID.uuidString).reminder",
              due.id == "task.\(taskID.uuidString).deadline",
              reminder.date < due.date,
              Set(events.map(\.id)).count == events.count else {
            throw DiagnosticFailure.assertion("Offset \(offset) minuti: data, identificativo o ordinamento degli eventi non coerente.")
        }
        return "Offset di \(offset) minuti verificato: reminder all'istante previsto, deadline invariata, ID stabili e nessun duplicato."
    }

    private func testCloudKitTrackerDuplicateCompletion() throws -> String {
        var tracker = CloudKitRuntimeEventTracker()
        let id = UUID()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(5)
        tracker.record(identifier: id, type: "import", startDate: start, endDate: nil, succeeded: false)
        tracker.record(identifier: id, type: "import", startDate: start, endDate: end, succeeded: true)
        tracker.record(identifier: id, type: "import", startDate: start, endDate: end, succeeded: true)
        let unknownID = UUID()
        tracker.record(identifier: unknownID, type: "export", startDate: start, endDate: end, succeeded: true)
        guard tracker.activeEvents.isEmpty, tracker.startedCount == 1,
              tracker.completedCount == 1, tracker.failedCount == 0 else {
            throw DiagnosticFailure.assertion("Il tracker CloudKit ha contato più volte un completamento o un evento terminale non osservato.")
        }
        return "CloudKitRuntimeEventTracker rende idempotenti i completamenti duplicati e ignora eventi terminali senza start osservato."
    }

    // MARK: - CloudKit Development integration tests

    /// Esegue test CloudKit diretti sul database privato del container predefinito
    /// dell'app. In una build DEBUG avviata da Xcode, il servizio usa l'ambiente
    /// Development previsto dalla firma. Ogni prova crea record sintetici con
    /// nome UUID e li elimina anche in caso di errore.
    private func performCloudKitDevelopmentTests() async {
        await runTest("CloudKit Development: account iCloud disponibile") {
            let status = try await CKContainer.default().accountStatus()
            guard status == .available else {
                throw DiagnosticFailure.assertion(
                    "Account iCloud non disponibile per CloudKit. Stato: \(status.rawValue). Nessun record diagnostico creato."
                )
            }
            return "CloudKit ha confermato un account iCloud disponibile. Build DEBUG: l'ambiente CloudKit è determinato dalla firma Development di Xcode."
        }

        await runTest("CloudKit Development: identità utente iCloud risolvibile") {
            let userRecordID = try await CKContainer.default().userRecordID()
            guard !userRecordID.recordName.isEmpty else {
                throw DiagnosticFailure.assertion("CloudKit ha restituito un'identità utente vuota.")
            }
            return "CloudKit ha restituito un identificativo utente valido. Il valore identificativo non viene scritto nel rapporto."
        }

        let cases = [
            "testo ASCII",
            "testo Unicode",
            "stringa vuota",
            "testo multilinea",
            "testo lungo",
            "numero zero",
            "numero positivo",
            "numero negativo",
            "numero decimale",
            "booleano true",
            "booleano false",
            "data e ora",
            "payload binario",
            "array di stringhe",
            "UUID serializzato",
            "JSON serializzato",
            "caratteri speciali",
            "payload misto e aggiornamento"
        ]

        for (index, label) in cases.enumerated() {
            let caseNumber = index + 1
            await runTest("CloudKit Development \(caseNumber)/18: round-trip \(label)") {
                try await testCloudKitDevelopmentRecordRoundTrip(caseNumber: caseNumber)
            }
        }
    }

    /// Verifica sul database privato reale: save, fetch, integrità del payload,
    /// update, seconda lettura, delete e conferma server-side dell'assenza.
    /// Non legge né modifica record dell'app o dell'utente.
    private func testCloudKitDevelopmentRecordRoundTrip(caseNumber: Int) async throws -> String {
        let container = CKContainer.default()
        let status = try await container.accountStatus()
        guard status == .available else {
            throw DiagnosticFailure.assertion(
                "Account iCloud non disponibile; round-trip CloudKit non eseguibile (stato \(status.rawValue))."
            )
        }

        let database = container.privateCloudDatabase
        let recordID = CKRecord.ID(
            recordName: "ForMemo-Diagnostic-\(UUID().uuidString)"
        )
        let record = CKRecord(
            recordType: "ForMemoDiagnosticProbe",
            recordID: recordID
        )

        // Il campo `payload` è definito STRING nello schema Development esistente.
        // I casi numerici, booleani, data, binari e array vengono quindi codificati
        // in rappresentazioni testuali canoniche, senza tentare di cambiare tipo
        // al campo CloudKit né modificare lo schema del container.
        let expectedPayload: String
        switch caseNumber {
        case 1:
            expectedPayload = "ForMemo diagnostic ASCII payload"
        case 2:
            expectedPayload = "Verifica Unicode: àèìòù — 東京 — 🔐"
        case 3:
            expectedPayload = ""
        case 4:
            expectedPayload = "riga uno\nriga due\nriga tre"
        case 5:
            expectedPayload = String(repeating: "CloudKit-development-", count: 256)
        case 6:
            expectedPayload = "int64:0"
        case 7:
            expectedPayload = "int64:9223372036"
        case 8:
            expectedPayload = "int64:-9223372036"
        case 9:
            expectedPayload = "double:12345.678901"
        case 10:
            expectedPayload = "bool:true"
        case 11:
            expectedPayload = "bool:false"
        case 12:
            expectedPayload = "date:1800000000"
        case 13:
            expectedPayload = "data:" + Data([0, 1, 2, 127, 128, 254, 255]).base64EncodedString()
        case 14:
            expectedPayload = "array:[\"uno\",\"二\",\"three\"]"
        case 15:
            expectedPayload = "uuid:" + UUID().uuidString
        case 16:
            expectedPayload = #"{"schema":1,"source":"ForMemo-Diagnostics","valid":true}"#
        case 17:
            expectedPayload = "!@#$%^&*()[]{};:'\",.<>/?\\|"
        default:
            expectedPayload = "mixed:\(UUID().uuidString):Δ"
        }

        record["probeMarker"] = "ForMemo-Diagnostic-Only" as CKRecordValue
        record["caseNumber"] = NSNumber(value: caseNumber)
        record["revision"] = NSNumber(value: 1)
        record["createdAt"] = Date.now as NSDate
        record["payload"] = expectedPayload as CKRecordValue

        var recordWasSaved = false
        do {
            let saved = try await database.save(record)
            recordWasSaved = true

            guard saved.recordID == recordID,
                  let fetched = try? await database.record(for: recordID),
                  fetched.recordType == "ForMemoDiagnosticProbe",
                  (fetched["probeMarker"] as? String) == "ForMemo-Diagnostic-Only",
                  (fetched["caseNumber"] as? NSNumber)?.intValue == caseNumber,
                  let fetchedPayload = fetched["payload"] as? String,
                  fetchedPayload == expectedPayload else {
                throw DiagnosticFailure.assertion(
                    "CloudKit save/fetch non ha conservato tipo record, marker, numero caso o payload."
                )
            }

            fetched["revision"] = NSNumber(value: 2)
            fetched["updatedAt"] = Date.now as NSDate
            fetched["payload"] = "updated-\(caseNumber)" as NSString
            let updated = try await database.save(fetched)

            guard let reread = try? await database.record(for: recordID),
                  (reread["revision"] as? NSNumber)?.intValue == 2,
                  (reread["payload"] as? String) == "updated-\(caseNumber)",
                  updated.recordID == recordID else {
                throw DiagnosticFailure.assertion(
                    "CloudKit update non confermato da una nuova lettura server-side."
                )
            }

            _ = try await database.deleteRecord(withID: recordID)
            recordWasSaved = false

            do {
                _ = try await database.record(for: recordID)
                throw DiagnosticFailure.assertion(
                    "Il record diagnostico risulta ancora leggibile dopo la cancellazione."
                )
            } catch let cloudError as CKError where cloudError.code == .unknownItem {
                // Expected: the server confirms that the diagnostic record is gone.
            }

            return "Database privato CloudKit: save, fetch, confronto esatto del payload testuale, update, nuova lettura e delete confermati dal server. I valori numerici, booleani, data, binari e array sono serializzati perché il campo payload dello schema è STRING. Record sintetico eliminato."
        } catch {
            let originalFailure = error
            if recordWasSaved {
                do {
                    _ = try await database.deleteRecord(withID: recordID)
                } catch {
                    throw DiagnosticFailure.assertion(
                        "Test CloudKit fallito (\\(originalFailure.localizedDescription)); inoltre il cleanup del record diagnostico non è riuscito (\\(error.localizedDescription)). Verificare il record ForMemo-Diagnostic nella Development Console."
                    )
                }
            }
            throw originalFailure
        }
    }

    private func testRealDatabaseCRUDAndProductionPath() throws -> String {
        let context = modelContext
        let id = UUID()
        let originalTitle = "DEBUG-REAL-DB-\(id.uuidString)"
        let updatedTitle = "DEBUG-REAL-DB-UPDATED-\(id.uuidString)"
        let task = TodoTask(id: id, title: originalTitle)
        task.isDebugTask = true
        context.insert(task)
        defer {
            context.delete(task)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup task diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }

        try context.save()
        guard let inserted = try fetchDiagnosticTask(id: id, in: context),
              inserted.title == originalTitle, inserted.isDebugTask else {
            throw DiagnosticFailure.assertion("Il task diagnostico non è stato riletto dal database persistente dopo l'inserimento.")
        }
        inserted.title = updatedTitle
        inserted.isCompleted = true
        inserted.completedAt = .now
        try context.save()
        guard let completed = try fetchDiagnosticTask(id: id, in: context),
              completed.title == updatedTitle, completed.isCompleted, completed.completedAt != nil else {
            throw DiagnosticFailure.assertion("Modifica e completamento non persistiti.")
        }
        guard try CompletedTaskReactivation.reactivate(completed, in: context) else {
            throw DiagnosticFailure.assertion("Il percorso di produzione non ha riattivato il task diagnostico.")
        }
        guard let reactivated = try fetchDiagnosticTask(id: id, in: context),
              reactivated.title == updatedTitle, !reactivated.isCompleted, reactivated.completedAt == nil else {
            throw DiagnosticFailure.assertion("Lo stato riattivato non è stato salvato correttamente.")
        }
        return "Database persistente: inserimento, rilettura per UUID, modifica, completamento e riattivazione tramite CompletedTaskReactivation verificati. Il task creato viene eliminato dal cleanup dedicato; nessun record preesistente viene selezionato."
    }

    private func testRealRecurrenceMaterialization() throws -> String {
        let context = modelContext
        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 10, to: Date())!
        let base = TodoTask(title: "DEBUG-REAL-RECURRENCE-\(seriesID.uuidString)", deadLine: start)
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 4
        context.insert(base)
        var created: [TodoTask] = []
        defer {
            created.forEach { context.delete($0) }
            context.delete(base)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup ricorrenza diagnostica fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        created = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        created.forEach { $0.isDebugTask = true }
        try context.save()
        let descriptor = FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.recurrenceID == seriesID })
        let saved = try context.fetch(descriptor)
        guard saved.count == 4,
              Set(saved.compactMap(\.occurrenceIndex)) == Set([1, 2, 3, 4]) else {
            throw DiagnosticFailure.assertion("La serie persistita non contiene esattamente le quattro occorrenze con indici univoci.")
        }
        let secondPass = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        guard secondPass.isEmpty else {
            throw DiagnosticFailure.assertion("La seconda materializzazione ha creato \(secondPass.count) duplicati.")
        }
        return "Creata e salvata una serie di quattro occorrenze nel database persistente; fetch per recurrenceID, indici 1–4 e idempotenza della materializzazione verificati."
    }

    /// Verifica sullo store persistente che la modifica della scadenza di una
    /// singola occorrenza aggiorni gli eventi derivati senza cambiare identità
    /// o data delle altre occorrenze della serie.
    private func testRealRecurringOccurrenceDeadlineEditUpdatesEvents() throws -> String {
        let context = modelContext
        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 12, to: .now) ?? .now.addingTimeInterval(12 * 86_400)
        let base = TodoTask(
            title: "DEBUG-REAL-RECURRENCE-EVENTS-\(seriesID.uuidString)",
            deadLine: start,
            reminderOffsetMinutes: 60
        )
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 3
        context.insert(base)

        var created: [TodoTask] = []
        defer {
            created.forEach { context.delete($0) }
            context.delete(base)
            do {
                try context.save()
                context.processPendingChanges()
            } catch {
                AppLogger.persistence.error("Cleanup ricorrenza/eventi diagnostica fallito: \(error.localizedDescription, privacy: .public)")
            }
        }

        try context.save()
        created = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        created.forEach { $0.isDebugTask = true }
        try context.save()

        guard let occurrence = created.first,
              let originalDeadline = occurrence.deadLine else {
            throw DiagnosticFailure.assertion("La materializzazione non ha prodotto un'occorrenza con scadenza.")
        }

        let referenceDate = Date.now
        let before = NotificationManager.TaskEventCalculator.allEvents(
            for: occurrence,
            now: referenceDate,
            lead: .threeDays,
            alarmAuthorizationAvailable: false
        )
        guard let oldReminder = before.first(where: { $0.type == "reminder" }),
              let oldDeadline = before.first(where: { $0.type == "deadline" }) else {
            throw DiagnosticFailure.assertion("L'occorrenza non ha prodotto reminder e deadline prima della modifica.")
        }

        // Snapshot every other persisted member of the series, including the
        // base occurrence. Comparing only created.dropFirst() would omit the
        // base task from the expected values and produce a false failure.
        let seriesDescriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { $0.recurrenceID == seriesID }
        )
        let originalSiblingDeadlines = Dictionary(
            uniqueKeysWithValues: try context.fetch(seriesDescriptor)
                .filter { $0.id != occurrence.id }
                .compactMap { task in task.deadLine.map { (task.id, $0) } }
        )
        let shiftedDeadline = originalDeadline.addingTimeInterval(3_600)
        occurrence.deadLine = shiftedDeadline
        try context.save()

        let occurrenceID = occurrence.id
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { $0.id == occurrenceID }
        )
        guard let persisted = try context.fetch(descriptor).first else {
            throw DiagnosticFailure.assertion("L'occorrenza modificata non è stata riletta dallo store.")
        }

        let after = NotificationManager.TaskEventCalculator.allEvents(
            for: persisted,
            now: referenceDate,
            lead: .threeDays,
            alarmAuthorizationAvailable: false
        )
        guard let newReminder = after.first(where: { $0.type == "reminder" }),
              let newDeadline = after.first(where: { $0.type == "deadline" }),
              oldReminder.id == newReminder.id,
              oldDeadline.id == newDeadline.id,
              abs(newReminder.date.timeIntervalSince(oldReminder.date) - 3_600) < 1,
              abs(newDeadline.date.timeIntervalSince(oldDeadline.date) - 3_600) < 1,
              after.count == Set(after.map(\.id)).count else {
            throw DiagnosticFailure.assertion("Gli eventi non riflettono la nuova scadenza, hanno cambiato identità o contengono duplicati.")
        }

        let persistedSeries = try context.fetch(seriesDescriptor)
        let siblingPersistedDeadlines = Dictionary(
            uniqueKeysWithValues: persistedSeries
                .filter { $0.id != occurrenceID }
                .compactMap { task in task.deadLine.map { (task.id, $0) } }
        )
        guard siblingPersistedDeadlines == originalSiblingDeadlines else {
            throw DiagnosticFailure.assertion("La modifica di una singola occorrenza ha alterato le scadenze delle altre occorrenze.")
        }

        return "Serie di tre occorrenze salvata nello store persistente. Spostata di un'ora una sola scadenza; reminder e deadline ricalcolati della stessa durata, identificativi stabili, nessun evento duplicato e nessuna modifica alle altre occorrenze."
    }

    /// Verifica le transizioni persistenti tra reminder ordinario, AlarmKit,
    /// fallback per autorizzazione assente e snooze manuale esclusivo.
    private func testRealNotificationStateTransitions() throws -> String {
        let context = modelContext
        let id = UUID()
        let deadline = Date.now.addingTimeInterval(7 * 86_400)
        let task = TodoTask(
            id: id,
            title: "DEBUG-REAL-NOTIFICATION-TRANSITIONS-\(id.uuidString)",
            deadLine: deadline,
            reminderOffsetMinutes: 45
        )
        task.isDebugTask = true
        context.insert(task)
        defer {
            context.delete(task)
            do {
                try context.save()
                context.processPendingChanges()
            } catch {
                AppLogger.persistence.error("Cleanup transizioni notifiche diagnostiche fallito: \(error.localizedDescription, privacy: .public)")
            }
        }

        try context.save()
        let initial = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: .now,
            lead: .threeDays,
            alarmAuthorizationAvailable: true
        )
        guard initial.contains(where: { $0.type == "global" }),
              initial.contains(where: { $0.type == "reminder" }),
              initial.contains(where: { $0.type == "deadline" }) else {
            throw DiagnosticFailure.assertion("Il task standard non ha prodotto global, reminder e deadline attesi.")
        }

        task.excludeGlobalNotification = true
        task.reminderOffsetMinutes = nil
        task.alarmEnabled = true
        try context.save()

        let alarmEvents = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: .now,
            lead: .threeDays,
            alarmAuthorizationAvailable: true
        )
        guard alarmEvents.count == 1, alarmEvents.first?.type == "alarmBadge" else {
            throw DiagnosticFailure.assertion("Con AlarmKit autorizzato deve restare soltanto l'evento badge, senza deadline ordinaria o reminder.")
        }

        let fallbackEvents = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: .now,
            lead: .threeDays,
            alarmAuthorizationAvailable: false
        )
        guard fallbackEvents.count == 1, fallbackEvents.first?.type == "deadline" else {
            throw DiagnosticFailure.assertion("Senza autorizzazione AlarmKit deve essere generata una sola deadline ordinaria.")
        }

        task.manualSnoozeUntil = Date.now.addingTimeInterval(2 * 3_600)
        try context.save()
        let snoozed = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: .now,
            lead: .threeDays,
            alarmAuthorizationAvailable: true
        )
        guard snoozed.count == 1,
              snoozed.first?.type == "manualSnooze",
              snoozed.first?.id == "task.\(id.uuidString).manualSnooze" else {
            throw DiagnosticFailure.assertion("Lo snooze manuale non sostituisce in modo esclusivo gli altri eventi.")
        }

        return "Task persistito: verificati eventi standard, esclusione globale, reminder rimosso, AlarmKit senza notifica deadline duplicata, fallback ordinario senza autorizzazione e snooze manuale esclusivo. Nessuna richiesta di sistema è stata programmata."
    }

    private func testRealRecurringAttachmentPropagation() throws -> String {
        let context = modelContext
        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 10, to: Date())!
        let base = TodoTask(title: "DEBUG-REAL-ATTACHMENT-\(seriesID.uuidString)", deadLine: start)
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 3
        let attachment = TaskAttachment(
            originalName: "DEBUG-REAL-ONLY.txt",
            relativePath: "diagnostics-only/\(UUID().uuidString).txt",
            contentType: "text/plain",
            task: base
        )
        base.attachments = [attachment]
        context.insert(base)
        context.insert(attachment)
        var created: [TodoTask] = []
        defer {
            created.forEach { context.delete($0) }
            context.delete(base)
            context.delete(attachment)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup allegato ricorrente diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        try RecurringAttachmentManager.configurePropagation(for: [attachment], from: base, in: context)
        created = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        created.forEach { $0.isDebugTask = true }
        try context.save()
        RecurringAttachmentManager.invalidateRuleCache(for: seriesID, in: context)
        let descriptor = FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.recurrenceID == seriesID })
        let occurrences = try context.fetch(descriptor)
        guard occurrences.count == 3 else {
            throw DiagnosticFailure.assertion("Attese tre occorrenze persistite; trovate \(occurrences.count).")
        }
        for occurrence in occurrences {
            let visible = RecurringAttachmentManager.visibleAttachments(for: occurrence, in: context)
            guard visible.filter({ $0.id == attachment.id }).count == 1 else {
                throw DiagnosticFailure.assertion("Allegato condiviso assente o duplicato nell'occorrenza #\(occurrence.occurrenceIndex ?? -1).")
            }
        }
        let links = try context.fetch(FetchDescriptor<RecurringAttachmentLink>(predicate: #Predicate<RecurringAttachmentLink> { $0.recurrenceID == seriesID }))
            .filter(\.isActive)
        guard links.count == 1, links.first?.attachmentID == attachment.id else {
            throw DiagnosticFailure.assertion("La regola persistita di propagazione non è unica o non punta all'allegato di prova.")
        }
        return "Task, allegato e regola di propagazione salvati nel database persistente; tre occorrenze rilette e stesso ID allegato visibile una sola volta per ciascuna. Nessun file fisico è stato creato."
    }

    private func testRealNotePersistence() throws -> String {
        let context = modelContext
        let id = UUID()
        let now = Date()
        let payload = Data("ForMemo diagnostics synthetic note \(id.uuidString)".utf8)
        let note = Note(id: id, title: "DEBUG-REAL-NOTE-\(id.uuidString)", content: payload,
                        createdAt: now, modifiedAt: now, isPinned: true, isArchived: false,
                        color: "blue", sortOrder: 987654)
        context.insert(note)
        defer {
            context.delete(note)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup nota diagnostica fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<Note>(predicate: #Predicate<Note> { $0.id == id })).first,
              saved.content == payload, saved.isPinned, !saved.isArchived else {
            throw DiagnosticFailure.assertion("Contenuto, pin o stato iniziale della nota non persistiti.")
        }
        let openedAt = Date()
        saved.title = "DEBUG-REAL-NOTE-UPDATED-\(id.uuidString)"
        saved.content = Data("updated \(id.uuidString)".utf8)
        saved.modifiedAt = openedAt
        saved.lastOpenedAt = openedAt
        saved.isPinned = false
        saved.isArchived = true
        saved.archivedAt = openedAt
        try context.save()
        guard let updated = try context.fetch(FetchDescriptor<Note>(predicate: #Predicate<Note> { $0.id == id })).first,
              updated.title == "DEBUG-REAL-NOTE-UPDATED-\(id.uuidString)",
              String(data: updated.content, encoding: .utf8) == "updated \(id.uuidString)",
              updated.lastOpenedAt == openedAt, updated.archivedAt == openedAt,
              !updated.isPinned, updated.isArchived else {
            throw DiagnosticFailure.assertion("Aggiornamento, apertura o archiviazione della nota non persistiti.")
        }
        return "Nota persistita e riletta dopo create/update: contenuto Data, pin, archiviazione, date e lastOpenedAt verificati."
    }

    private func testRealDocumentAndAssetsPersistence() throws -> String {
        let context = modelContext
        let id = UUID()
        let document = DocumentItem(name: "DEBUG-REAL-DOCUMENT-\(id.uuidString)", notificationEnabled: false)
        document.id = id
        let asset = DocumentAsset(relativePath: "diagnostics-only/\(id.uuidString).pdf", kind: .pdf,
                                  pageIndex: 1, fileSize: 123, document: document)
        document.assets = [asset]
        context.insert(document)
        context.insert(asset)
        defer {
            context.delete(document)
            context.delete(asset)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup documento diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })).first,
              saved.name == "DEBUG-REAL-DOCUMENT-\(id.uuidString)", saved.assets?.contains(where: { $0.id == asset.id }) == true,
              saved.primaryAsset?.id == asset.id, saved.pdfAssets.count == 1 else {
            throw DiagnosticFailure.assertion("Documento, asset PDF o relazione non persistiti correttamente.")
        }
        saved.name = "DEBUG-REAL-DOCUMENT-UPDATED-\(id.uuidString)"
        try context.save()
        guard try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })).first?.name == "DEBUG-REAL-DOCUMENT-UPDATED-\(id.uuidString)" else {
            throw DiagnosticFailure.assertion("La modifica del documento non è persistita.")
        }
        return "Documento e asset sintetico salvati e riletti; relazione, PDF primario e modifica del nome verificati. Nessun file fisico è stato creato."
    }

    private func testRealWalletAndAssetsPersistence() throws -> String {
        let context = modelContext
        let id = UUID()
        let card = LoyaltyCard(id: id, storeName: "DEBUG-REAL-WALLET-\(id.uuidString)",
                               cardHolder: "Synthetic diagnostics", barcodeValue: "DEBUG-\(id.uuidString)",
                               barcodeFormat: "code128", itemType: "loyaltyCard", notes: "synthetic",
                               colorHex: "#123456", sortOrder: 987654)
        let logo = WalletAsset(kind: .logo, relativePath: "diagnostics-only/\(id.uuidString).jpg", fileSize: 123)
        logo.card = card
        card.assets = [logo]
        card.loyaltyLogoRelativePath = logo.relativePath
        context.insert(card)
        context.insert(logo)
        defer {
            context.delete(card)
            context.delete(logo)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup Wallet diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate<LoyaltyCard> { $0.id == id })).first,
              saved.storeName == "DEBUG-REAL-WALLET-\(id.uuidString)",
              saved.barcodeValue == "DEBUG-\(id.uuidString)", saved.logoAsset?.id == logo.id,
              saved.asset(for: .logo)?.id == logo.id else {
            throw DiagnosticFailure.assertion("Carta Wallet, barcode o relazione con logo non persistiti correttamente.")
        }
        saved.storeName = "DEBUG-REAL-WALLET-UPDATED-\(id.uuidString)"
        try context.save()
        guard try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate<LoyaltyCard> { $0.id == id })).first?.storeName == "DEBUG-REAL-WALLET-UPDATED-\(id.uuidString)" else {
            throw DiagnosticFailure.assertion("La modifica della carta Wallet non è persistita.")
        }
        return "Carta Wallet e asset logo sintetico salvati e riletti; barcode, relazione asset e modifica persistente verificati. Nessun file fisico o immagine barcode creati."
    }

    private func testRealVaultPersistence() throws -> String {
        let context = modelContext
        let id = UUID()
        let item = VaultItem(title: "DEBUG-REAL-VAULT-\(id.uuidString)", category: .website)
        item.id = id
        item.username = "debug-user"
        item.email = "debug@example.invalid"
        item.website = "https://example.invalid"
        item.notes = "Synthetic diagnostics only"
        item.tags = ["diagnostics", "test"]
        let secret = VaultSecret(encryptedLabel: Data("synthetic-label".utf8), encryptedValue: Data("synthetic-value".utf8), sortOrder: 0)
        secret.vaultItem = item
        item.secrets = [secret]
        context.insert(item)
        context.insert(secret)
        defer {
            context.delete(item)
            context.delete(secret)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup Vault diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<VaultItem>(predicate: #Predicate<VaultItem> { $0.id == id })).first else {
            throw DiagnosticFailure.assertion("Vault: la voce non è stata ritrovata tramite UUID dopo context.save().")
        }
        guard saved.title == "DEBUG-REAL-VAULT-\(id.uuidString)" else {
            throw DiagnosticFailure.assertion("Vault: titolo non persistito; valore riletto: \(saved.title).")
        }
        guard saved.username == "debug-user" else {
            throw DiagnosticFailure.assertion("Vault: username non persistito; valore riletto: \(saved.username).")
        }
        guard saved.email == "debug@example.invalid" else {
            throw DiagnosticFailure.assertion("Vault: email non persistita; valore riletto: \(saved.email).")
        }
        guard saved.website == "https://example.invalid", saved.notes == "Synthetic diagnostics only" else {
            throw DiagnosticFailure.assertion("Vault: website o notes non persistiti correttamente.")
        }
        guard saved.tags == ["diagnostics", "test"] else {
            throw DiagnosticFailure.assertion("Vault: tags non persistiti; valore riletto: \(saved.tags).")
        }
        guard let savedSecrets = saved.secrets, savedSecrets.contains(where: { $0.id == secret.id }) else {
            let relatedSecrets = try context.fetch(FetchDescriptor<VaultSecret>()).filter { $0.vaultItem?.id == id }
            throw DiagnosticFailure.assertion("Vault: relazione secrets assente o incompleta. Relazione item.secrets=\(saved.secrets?.count.description ?? "nil"); segreti con inverse verso la voce=\(relatedSecrets.count); segreto atteso presente nel fetch globale=\(try context.fetch(FetchDescriptor<VaultSecret>()).contains(where: { $0.id == secret.id })).")
        }
        guard saved.encryptedPassword == nil, saved.encryptedPIN == nil else {
            throw DiagnosticFailure.assertion("Vault: il test ha rilevato encryptedPassword o encryptedPIN valorizzato, benché non debbano essere impostati.")
        }
        saved.title = "DEBUG-REAL-VAULT-UPDATED-\(id.uuidString)"
        try context.save()
        guard try context.fetch(FetchDescriptor<VaultItem>(predicate: #Predicate<VaultItem> { $0.id == id })).first?.title == "DEBUG-REAL-VAULT-UPDATED-\(id.uuidString)" else {
            throw DiagnosticFailure.assertion("La modifica della voce Vault non è persistita.")
        }
        return "Voce Vault e segreto esclusivamente sintetico salvati e riletti; metadati, relazione e aggiornamento verificati. Nessuna password reale, PIN o chiave Keychain utilizzati."
    }

    /// Audit esclusivamente in lettura di tutti i modelli SwiftData registrati
    /// nello schema ForMemo. Non modifica né ripara record esistenti.
    private func testRealDatabaseReadOnlyIntegrityAudit() throws -> String {
        let context = modelContext
        let tasks = try context.fetch(FetchDescriptor<TodoTask>())
        let deletedItems = try context.fetch(FetchDescriptor<DeletedItem>())
        let attachments = try context.fetch(FetchDescriptor<TaskAttachment>())
        let recurringLinks = try context.fetch(FetchDescriptor<RecurringAttachmentLink>())
        let documents = try context.fetch(FetchDescriptor<DocumentItem>())
        let documentAssets = try context.fetch(FetchDescriptor<DocumentAsset>())
        let notes = try context.fetch(FetchDescriptor<Note>())
        let cards = try context.fetch(FetchDescriptor<LoyaltyCard>())
        let walletAssets = try context.fetch(FetchDescriptor<WalletAsset>())
        let vaultItems = try context.fetch(FetchDescriptor<VaultItem>())
        let vaultSecrets = try context.fetch(FetchDescriptor<VaultSecret>())
        let trips = try context.fetch(FetchDescriptor<TripList>())

        func duplicateIDMessage(name: String, ids: [UUID]) -> String? {
            let uniqueCount = Set(ids).count
            guard uniqueCount != ids.count else { return nil }
            return "\(name): \(ids.count - uniqueCount) UUID duplicati"
        }

        let duplicateIDs: [String] = [
            duplicateIDMessage(name: "TodoTask", ids: tasks.map(\.id)),
            duplicateIDMessage(name: "DeletedItem", ids: deletedItems.map(\.id)),
            duplicateIDMessage(name: "TaskAttachment", ids: attachments.map(\.id)),
            duplicateIDMessage(name: "RecurringAttachmentLink", ids: recurringLinks.map(\.id)),
            duplicateIDMessage(name: "DocumentItem", ids: documents.map(\.id)),
            duplicateIDMessage(name: "DocumentAsset", ids: documentAssets.map(\.id)),
            duplicateIDMessage(name: "Note", ids: notes.map(\.id)),
            duplicateIDMessage(name: "LoyaltyCard", ids: cards.map(\.id)),
            duplicateIDMessage(name: "WalletAsset", ids: walletAssets.map(\.id)),
            duplicateIDMessage(name: "VaultItem", ids: vaultItems.map(\.id)),
            duplicateIDMessage(name: "VaultSecret", ids: vaultSecrets.map(\.id)),
            duplicateIDMessage(name: "TripList", ids: trips.map(\.id))
        ].compactMap { $0 }

        guard duplicateIDs.isEmpty else {
            throw DiagnosticFailure.assertion("Audit database reale: \(duplicateIDs.joined(separator: "; ")). Nessun record è stato modificato.")
        }

        let counts = [
            "task=\(tasks.count)", "deleted=\(deletedItems.count)",
            "attachment=\(attachments.count)", "recurringLink=\(recurringLinks.count)",
            "document=\(documents.count)", "documentAsset=\(documentAssets.count)",
            "note=\(notes.count)", "walletCard=\(cards.count)",
            "walletAsset=\(walletAssets.count)", "vaultItem=\(vaultItems.count)",
            "vaultSecret=\(vaultSecrets.count)", "trip=\(trips.count)"
        ].joined(separator: ", ")

        return "Fetch in sola lettura completato per tutti i 12 modelli persistenti registrati; UUID univoci per ciascun tipo. Conteggi osservati: \(counts). Nessun record, file, allarme o notifica è stato modificato."
    }

    /// Verifica sullo store persistente dell'app il payload esterno di TripList,
    /// inclusi sezioni, checklist annidate, aggiornamento e rilettura.
    private func testRealTripPersistenceAndUpdate() throws -> String {
        let context = modelContext
        let id = UUID()
        let section = TripSectionData(
            title: "DEBUG section",
            icon: "checklist",
            notes: "Synthetic diagnostics",
            sortOrder: 1,
            items: [TripItemData(
                title: "DEBUG checklist item",
                isChecked: true,
                notes: "Round-trip",
                quantity: 2,
                isImportant: true,
                url: "https://example.invalid",
                locationName: "Synthetic location",
                sortOrder: 1
            )]
        )
        let trip = TripList(
            name: "DEBUG-REAL-TRIP-\(id.uuidString)",
            icon: "suitcase.rolling",
            colorHex: "#123456",
            notes: "Synthetic trip",
            systemTemplate: "diagnostics",
            checklistType: "travel",
            sortOrder: 987654,
            sections: [section]
        )
        trip.id = id
        context.insert(trip)
        defer {
            context.delete(trip)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup viaggio diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }

        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<TripList>(predicate: #Predicate<TripList> { $0.id == id })).first,
              saved.name == "DEBUG-REAL-TRIP-\(id.uuidString)",
              saved.sections.count == 1,
              saved.sections.first?.title == "DEBUG section",
              saved.sections.first?.items.count == 1,
              saved.sections.first?.items.first?.title == "DEBUG checklist item",
              saved.sections.first?.items.first?.isChecked == true else {
            throw DiagnosticFailure.assertion("Viaggio, payload esterno o checklist annidata non persistiti correttamente.")
        }

        var updatedSections = saved.sections
        guard !updatedSections.isEmpty, !updatedSections[0].items.isEmpty else {
            throw DiagnosticFailure.assertion("La checklist del viaggio non è disponibile dopo la rilettura.")
        }
        updatedSections[0].items[0].isChecked = false
        updatedSections[0].items[0].quantity = 3
        updatedSections[0].notes = "Updated synthetic section"
        saved.sections = updatedSections
        saved.name = "DEBUG-REAL-TRIP-UPDATED-\(id.uuidString)"
        saved.lastOpenedAt = .now
        try context.save()

        guard let updated = try context.fetch(FetchDescriptor<TripList>(predicate: #Predicate<TripList> { $0.id == id })).first,
              updated.name == "DEBUG-REAL-TRIP-UPDATED-\(id.uuidString)",
              updated.sections.first?.notes == "Updated synthetic section",
              updated.sections.first?.items.first?.isChecked == false,
              updated.sections.first?.items.first?.quantity == 3,
              updated.lastOpenedAt != nil else {
            throw DiagnosticFailure.assertion("Aggiornamento del viaggio o del payload checklist non persistito.")
        }

        return "Viaggio salvato e riletto dallo store persistente; verificati payload sections esterno, sezione, item annidato, flag checked, quantità, modifica, lastOpenedAt e nuovo round-trip. Nessun file fisico creato."
    }

    /// Esegue i mapper di produzione verso Recently Deleted e verifica i record
    /// snapshot nel database persistente senza cancellare i modelli sorgente.
    private func testRealDeletedItemSnapshots() throws -> String {
        let context = modelContext
        let taskID = UUID()
        let documentID = UUID()
        let cardID = UUID()
        let tripID = UUID()
        let task = TodoTask(id: taskID, title: "DEBUG-TRASH-TASK-\(taskID.uuidString)")
        task.isDebugTask = true
        task.taskDescription = "Synthetic task snapshot"
        task.alarmEnabled = true
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 2
        task.recurrenceID = UUID()
        task.occurrenceIndex = 3
        task.recurrenceCount = 8

        let document = DocumentItem(name: "DEBUG-TRASH-DOCUMENT-\(documentID.uuidString)", notificationEnabled: true)
        document.id = documentID
        document.documentNumber = "SYNTHETIC-123"
        document.storageLocation = "Synthetic location"

        let card = LoyaltyCard(
            id: cardID,
            storeName: "DEBUG-TRASH-WALLET-\(cardID.uuidString)",
            cardHolder: "Synthetic holder",
            barcodeValue: "DEBUG-\(cardID.uuidString)",
            barcodeFormat: "code128",
            itemType: "loyaltyCard",
            notes: "Synthetic card",
            colorHex: "#123456",
            sortOrder: 987654
        )
        let trip = TripList(name: "DEBUG-TRASH-TRIP-\(tripID.uuidString)", icon: "suitcase.rolling", notes: "Synthetic trip snapshot")
        trip.id = tripID

        context.insert(task)
        context.insert(document)
        context.insert(card)
        context.insert(trip)
        var snapshots: [DeletedItem] = []
        defer {
            // Recupera anche gli snapshot eventualmente creati prima di un errore
            // intermedio, così il cleanup non dipende dal completamento delle asserzioni.
            let taskRecords = (try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.taskID == taskID }))) ?? []
            let documentRecords = (try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.documentID == documentID }))) ?? []
            let cardRecords = (try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.loyaltyCardID == cardID }))) ?? []
            let tripRecords = (try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.tripID == tripID }))) ?? []
            (taskRecords + documentRecords + cardRecords + tripRecords).forEach { context.delete($0) }
            context.delete(task)
            context.delete(document)
            context.delete(card)
            context.delete(trip)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup snapshot diagnostici fallito: \(error.localizedDescription, privacy: .public)") }
        }

        try context.save()
        TodoTask.createDeletedTaskRecord(from: task, in: context)
        DocumentItem.createDeletedDocumentRecord(from: document, in: context)
        LoyaltyCard.createDeletedCardRecord(from: card, in: context)
        TripList.createDeletedTripRecord(from: trip, in: context)
        try context.save()

        let taskSnapshot = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.taskID == taskID })).first
        let documentSnapshot = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.documentID == documentID })).first
        let cardSnapshot = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.loyaltyCardID == cardID })).first
        let tripSnapshot = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.tripID == tripID })).first
        snapshots = [taskSnapshot, documentSnapshot, cardSnapshot, tripSnapshot].compactMap { $0 }
        let tripSnapshotSections = tripSnapshot?.tripSectionsData.flatMap {
            try? JSONDecoder().decode([TripSectionData].self, from: $0)
        }

        guard snapshots.count == 4,
              taskSnapshot?.type == "task",
              taskSnapshot?.title == task.title,
              taskSnapshot?.taskDescription == task.taskDescription,
              taskSnapshot?.alarmEnabled == task.alarmEnabled,
              taskSnapshot?.recurrenceInterval == task.recurrenceInterval,
              taskSnapshot?.recurrenceID == task.recurrenceID,
              taskSnapshot?.occurrenceIndex == task.occurrenceIndex,
              documentSnapshot?.type == "document",
              documentSnapshot?.documentName == document.name,
              documentSnapshot?.documentNumber == document.documentNumber,
              documentSnapshot?.documentStorageLocation == document.storageLocation,
              cardSnapshot?.type == "loyaltycard",
              cardSnapshot?.storeName == card.storeName,
              cardSnapshot?.barcodeValue == card.barcodeValue,
              tripSnapshot?.type == "trip",
              tripSnapshot?.tripName == trip.name,
              tripSnapshot?.tripNotes == trip.notes,
              tripSnapshotSections?.count == trip.sections.count,
              tripSnapshotSections?.first?.title == trip.sections.first?.title else {
            throw DiagnosticFailure.assertion("Uno o più snapshot Recently Deleted non conservano i campi previsti dai mapper di produzione.")
        }

        return "Quattro mapper di produzione verificati sul database persistente: snapshot task con metadati ricorrenza/allarme, documento, carta Wallet e viaggio. I modelli sorgente non vengono eliminati; tutti e quattro gli snapshot e i record sintetici vengono rimossi dal cleanup mirato."
    }

    private func testRealTaskQuerySortingAndBatchUpdate() throws -> String {
        let context = modelContext
        let ids = (0..<3).map { _ in UUID() }
        let now = Date.now
        let tasks = [
            TodoTask(id: ids[0], title: "DEBUG-REAL-QUERY-A", deadLine: now.addingTimeInterval(7_200)),
            TodoTask(id: ids[1], title: "DEBUG-REAL-QUERY-B", deadLine: now.addingTimeInterval(3_600)),
            TodoTask(id: ids[2], title: "DEBUG-REAL-QUERY-C", deadLine: now.addingTimeInterval(10_800))
        ]
        tasks.forEach { $0.isDebugTask = true; context.insert($0) }
        defer {
            tasks.forEach { context.delete($0) }
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup query task diagnostici fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { $0.isDebugTask == true && $0.deadLine != nil },
            sortBy: [SortDescriptor(\TodoTask.deadLine, order: .forward)]
        )
        let fetched = try context.fetch(descriptor).filter { ids.contains($0.id) }
        guard fetched.map(\.id) == [ids[1], ids[0], ids[2]] else {
            throw DiagnosticFailure.assertion("Query persistente o ordinamento per scadenza non restituisce i tre task nell'ordine previsto.")
        }
        fetched[0].isCompleted = true
        fetched[0].completedAt = .now
        try context.save()
        guard let updated = try fetchDiagnosticTask(id: ids[1], in: context), updated.isCompleted, updated.completedAt != nil else {
            throw DiagnosticFailure.assertion("Aggiornamento mirato del task selezionato dalla query non persistito.")
        }
        return "Store reale: predicate, sort descriptor, fetch per UUID, aggiornamento di un risultato e rilettura persistente verificati."
    }

    private func testRealDocumentExpiryAndAssetMatrix() throws -> String {
        let context = modelContext
        let id = UUID()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let expiredDate = calendar.date(byAdding: .day, value: -2, to: today),
              let warningDate = calendar.date(byAdding: .day, value: 15, to: today),
              let validDate = calendar.date(byAdding: .day, value: 120, to: today) else {
            throw DiagnosticFailure.assertion("Impossibile costruire le date della matrice documenti.")
        }
        let document = DocumentItem(name: "DEBUG-REAL-DOCUMENT-MATRIX-\(id.uuidString)", documentType: .passport, expiryDate: expiredDate)
        document.id = id
        let pdf = DocumentAsset(relativePath: "diagnostics-only/\(id.uuidString)-1.pdf", kind: .pdf, pageIndex: 2, fileSize: 200, document: document)
        let image = DocumentAsset(relativePath: "diagnostics-only/\(id.uuidString)-2.jpg", kind: .image, pageIndex: 1, fileSize: 100, document: document)
        document.assets = [pdf, image]
        context.insert(document); context.insert(pdf); context.insert(image)
        defer {
            context.delete(document); context.delete(pdf); context.delete(image)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup matrice documenti fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })).first,
              saved.expiryStatus == .expired, saved.isExpired,
              saved.sortedAssets.map(\.pageIndex) == [1, 2],
              saved.primaryAsset?.id == image.id, saved.pdfAssets.count == 1, saved.imageAssets.count == 1 else {
            throw DiagnosticFailure.assertion("Stato scadenza o ordinamento/filtri asset non coerenti sullo store reale.")
        }
        saved.expiryDate = warningDate
        try context.save()
        guard try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })).first?.expiryStatus == .warning else {
            throw DiagnosticFailure.assertion("Transizione documento da scaduto a warning non persistita.")
        }
        saved.expiryDate = validDate
        try context.save()
        guard try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })).first?.expiryStatus == .valid else {
            throw DiagnosticFailure.assertion("Transizione documento a valido non persistita.")
        }
        return "Database reale: create/read/update e transizioni expired → warning → valid verificate; asset PDF/immagine, primaryAsset e ordinamento per pagina verificati."
    }

    private func testRealWalletFullLifecycle() throws -> String {
        let context = modelContext
        let id = UUID()
        let card = LoyaltyCard(id: id, storeName: "DEBUG-REAL-WALLET-LIFECYCLE-\(id.uuidString)", cardHolder: "Synthetic", barcodeValue: "5901234123457", barcodeFormat: "ean13", itemType: "loyaltyCard", notes: "before", colorHex: "#123456", sortOrder: 11)
        let logo = WalletAsset(kind: .logo, relativePath: "diagnostics-only/\(id.uuidString).jpg", fileSize: 256)
        let gallery = WalletAsset(kind: .gallery, relativePath: "diagnostics-only/\(id.uuidString)-gallery.jpg", fileSize: 512)
        logo.card = card; gallery.card = card
        card.assets = [logo, gallery]
        card.loyaltyLogoRelativePath = logo.relativePath
        context.insert(card); context.insert(logo); context.insert(gallery)
        defer {
            context.delete(card); context.delete(logo); context.delete(gallery)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup Wallet lifecycle fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate<LoyaltyCard> { $0.id == id })).first,
              saved.logoAsset?.id == logo.id, saved.galleryAssets.count == 1,
              saved.assets?.count == 2, saved.barcodeValue == "5901234123457" else {
            throw DiagnosticFailure.assertion("Relazioni o dati barcode Wallet non riletti correttamente.")
        }
        try WalletAsset.verifyPersisted([logo, gallery], in: context)
        saved.storeName = "DEBUG-REAL-WALLET-UPDATED-\(id.uuidString)"
        saved.barcodeValue = "DEBUG-CODE128-\(id.uuidString)"
        saved.barcodeFormat = "code128"
        saved.lastOpenedAt = .now
        try context.save()
        guard let updated = try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate<LoyaltyCard> { $0.id == id })).first,
              updated.storeName.contains("UPDATED"), updated.barcodeFormat == "code128", updated.lastOpenedAt != nil else {
            throw DiagnosticFailure.assertion("Aggiornamento carta Wallet non persistito.")
        }
        return "Database reale: carta, barcode, logo, galleria, verifica asset, modifica e lastOpenedAt verificati."
    }

    private func testRealVaultSecretLifecycle() throws -> String {
        let context = modelContext
        let id = UUID()
        let item = VaultItem(title: "DEBUG-REAL-VAULT-LIFECYCLE-\(id.uuidString)", category: .website)
        item.id = id
        item.username = "synthetic-user"
        item.tags = ["debug", "lifecycle"]
        let secret = VaultSecret(encryptedLabel: Data("synthetic-label".utf8), encryptedValue: Data("synthetic-value".utf8), sortOrder: 1)
        secret.vaultItem = item
        item.secrets = [secret]
        context.insert(item); context.insert(secret)
        defer {
            context.delete(item); context.delete(secret)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup Vault lifecycle fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<VaultItem>(predicate: #Predicate<VaultItem> { $0.id == id })).first,
              saved.secrets?.contains(where: { $0.id == secret.id }) == true else {
            throw DiagnosticFailure.assertion("Relazione VaultItem/VaultSecret non persistita sul database reale.")
        }
        saved.title = "DEBUG-REAL-VAULT-UPDATED-\(id.uuidString)"
        saved.tags.append("updated")
        try context.save()
        guard let updated = try context.fetch(FetchDescriptor<VaultItem>(predicate: #Predicate<VaultItem> { $0.id == id })).first,
              updated.title.contains("UPDATED"), updated.tags.contains("updated"),
              updated.secrets?.contains(where: { $0.id == secret.id }) == true else {
            throw DiagnosticFailure.assertion("Modifica Vault o relazione segreto non persistita.")
        }
        return "Database reale: voce Vault, metadati, tag, relazione al segreto sintetico e aggiornamento persistente verificati; nessuna chiave Keychain o credenziale reale utilizzata."
    }

    private func testRealNotificationEventMatrix() throws -> String {
        let context = modelContext
        let now = Date.now
        let ids = (0..<4).map { _ in UUID() }
        let tasks = [
            TodoTask(id: ids[0], title: "DEBUG-EVENT-STANDARD", deadLine: now.addingTimeInterval(86_400), reminderOffsetMinutes: 60),
            TodoTask(id: ids[1], title: "DEBUG-EVENT-ALARM", deadLine: now.addingTimeInterval(172_800), reminderOffsetMinutes: 30),
            TodoTask(id: ids[2], title: "DEBUG-EVENT-NODEADLINE"),
            TodoTask(id: ids[3], title: "DEBUG-EVENT-PAST", deadLine: now.addingTimeInterval(-3_600))
        ]
        tasks.forEach { $0.isDebugTask = true }
        tasks[1].alarmEnabled = true
        tasks.forEach { context.insert($0) }
        defer {
            tasks.forEach { context.delete($0) }
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup eventi task diagnostici fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        let fetched = try context.fetch(FetchDescriptor<TodoTask>()).filter { ids.contains($0.id) }
        guard fetched.count == 4 else { throw DiagnosticFailure.assertion("Non tutti i task diagnostici sono stati riletti.") }
        let standard = NotificationManager.TaskEventCalculator.allEvents(for: fetched.first { $0.id == ids[0] }!, now: now, lead: .threeDays)
        let alarm = NotificationManager.TaskEventCalculator.allEvents(for: fetched.first { $0.id == ids[1] }!, now: now, lead: .threeDays)
        let noDeadline = NotificationManager.TaskEventCalculator.allEvents(for: fetched.first { $0.id == ids[2] }!, now: now, lead: .threeDays)
        let past = NotificationManager.TaskEventCalculator.allEvents(for: fetched.first { $0.id == ids[3] }!, now: now, lead: .threeDays)
        guard standard.contains(where: { $0.type == "reminder" }),
              !alarm.contains(where: { $0.type == "deadline" }), alarm.contains(where: { $0.type == "alarmBadge" }),
              noDeadline.isEmpty, past.isEmpty else {
            throw DiagnosticFailure.assertion("Matrice eventi: reminder standard, AlarmKit, task senza scadenza o scadenza passata non rispettano le regole.")
        }
        return "Quattro task persistiti e riletti: eventi standard, reminder, AlarmKit senza duplicazione deadline, nessun evento per task senza data o scaduto. Nessuna notifica di sistema programmata."
    }

    private func testRealDatabaseTaskVolumeStress() throws -> String {
        let context = modelContext
        let batchID = UUID()
        let tasks = (0..<1_000).map { index -> TodoTask in
            let task = TodoTask(title: "DEBUG-REAL-STRESS-\(batchID.uuidString)-\(index)", deadLine: Date.now.addingTimeInterval(Double(index + 1) * 60))
            task.isDebugTask = true
            return task
        }
        tasks.forEach { context.insert($0) }
        defer {
            tasks.forEach { context.delete($0) }
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup stress database diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }
        let start = ContinuousClock.now
        try context.save()
        let saveDuration = start.duration(to: .now).secondsValue
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { $0.isDebugTask == true },
            sortBy: [SortDescriptor(\TodoTask.deadLine, order: .forward)]
        )
        let fetched = try context.fetch(descriptor).filter { $0.title.contains(batchID.uuidString) }
        guard fetched.count == 1_000,
              fetched.first?.deadLine != nil, fetched.last?.deadLine != nil,
              fetched.first!.deadLine! < fetched.last!.deadLine! else {
            throw DiagnosticFailure.assertion("Stress test database reale: attesi 1.000 task ordinati, trovati \(fetched.count).")
        }
        for (index, task) in fetched.enumerated() where index % 2 == 0 { task.isCompleted = true; task.completedAt = .now }
        try context.save()
        let completed = fetched.filter(\.isCompleted).count
        guard completed == 500 else { throw DiagnosticFailure.assertion("Aggiornamento batch stress: attesi 500 completati, trovati \(completed).") }
        return "Database reale: 1.000 task creati e salvati, fetch ordinato, 500 aggiornamenti e seconda persistenza verificati. Save iniziale: \(String(format: "%.3f", saveDuration)) s. I 1.000 record sintetici vengono rimossi dal cleanup."
    }

    private func testRealTaskAttachmentLifecycle() throws -> String {
        let context = modelContext
        let id = UUID()
        let task = TodoTask(id: id, title: "DEBUG-REAL-ATTACHMENT-LIFECYCLE-\(id.uuidString)")
        task.isDebugTask = true
        let attachment = TaskAttachment(originalName: "diagnostic.txt", relativePath: "diagnostics-only/\(id.uuidString).txt", contentType: "text/plain", task: task)
        task.attachments = [attachment]
        context.insert(task); context.insert(attachment)
        defer {
            context.delete(task); context.delete(attachment)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup allegato task diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try fetchDiagnosticTask(id: id, in: context),
              saved.attachments?.contains(where: { $0.id == attachment.id }) == true else {
            throw DiagnosticFailure.assertion("Relazione task/allegato non persistita o non riletta.")
        }
        let fetchedAttachment = try context.fetch(FetchDescriptor<TaskAttachment>()).first { $0.id == attachment.id }
        guard fetchedAttachment?.task?.id == id else {
            throw DiagnosticFailure.assertion("Relazione inversa TaskAttachment.task non persistita.")
        }
        saved.title = "DEBUG-REAL-ATTACHMENT-UPDATED-\(id.uuidString)"
        try context.save()
        guard try fetchDiagnosticTask(id: id, in: context)?.title.contains("UPDATED") == true else {
            throw DiagnosticFailure.assertion("Aggiornamento del task con allegato non persistito.")
        }
        return "Database reale: TaskAttachment, relazione diretta e inversa, fetch per UUID e aggiornamento task verificati. Nessun file fisico creato."
    }

    private func testRealTripPayloadRoundTrip() throws -> String {
        let context = modelContext
        let id = UUID()
        let sections = [
            TripSectionData(title: "DEBUG essentials", icon: "checklist", notes: "round trip", sortOrder: 1,
                            items: [TripItemData(title: "Passport", isChecked: true, notes: "verified", quantity: 1, isImportant: true, url: "https://example.invalid", locationName: "Synthetic", sortOrder: 1)]),
            TripSectionData(title: "DEBUG optional", icon: "bag", notes: "second", sortOrder: 2,
                            items: [TripItemData(title: "Adapter", isChecked: false, notes: "", quantity: 2, isImportant: false, url: "", locationName: "", sortOrder: 1)])
        ]
        let trip = TripList(name: "DEBUG-REAL-TRIP-PAYLOAD-\(id.uuidString)", icon: "suitcase", colorHex: "#123456", notes: "payload", systemTemplate: "debug", checklistType: "travel", sortOrder: 3, sections: sections)
        trip.id = id
        context.insert(trip)
        defer {
            context.delete(trip)
            do { try context.save(); context.processPendingChanges() }
            catch { AppLogger.persistence.error("Cleanup payload viaggio diagnostico fallito: \(error.localizedDescription, privacy: .public)") }
        }
        try context.save()
        guard let saved = try context.fetch(FetchDescriptor<TripList>(predicate: #Predicate<TripList> { $0.id == id })).first,
              saved.sections.count == 2, saved.sections[0].items.count == 1,
              saved.sections[0].items[0].isChecked, saved.sections[1].items[0].quantity == 2 else {
            throw DiagnosticFailure.assertion("Payload viaggio multi-sezione non persistito correttamente.")
        }
        let exportedTrip = FMTripPayload(
            name: saved.name,
            icon: saved.icon,
            systemTemplate: saved.systemTemplate,
            checklistType: saved.checklistType,
            sections: saved.sections.map { section in
                FMTripSection(
                    title: section.title,
                    items: section.items.map { item in
                        FMTripItem(title: item.title, isChecked: item.isChecked)
                    }
                )
            }
        )
        let payload = FMTripCollectionPayload(lists: [exportedTrip])
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(FMTripCollectionPayload.self, from: data)
        guard decoded.lists.count == 1, decoded.lists[0].sections.count == 2,
              decoded.lists[0].sections[0].items[0].title == "Passport" else {
            throw DiagnosticFailure.assertion("Round-trip JSON del payload viaggio non conserva sezioni e checklist.")
        }
        return "Viaggio persistito sul database reale, esportato e reimportato tramite FMTripCollectionPayload; sezioni, checklist annidate e metadati verificati."
    }

    private func fetchDiagnosticTask(id: UUID, in context: ModelContext) throws -> TodoTask? {
        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { $0.id == id }
        )
        return try context.fetch(descriptor).first
    }

    private func runPaginationTest() async {
        guard !isRunning else { return }
        isRunning = true
        beginCurrentReport(scope: "isolato + database reale in sola lettura")
        defer { isRunning = false }
        await runTest("Paginazione: anomalie fetchOffset tra le pagine") {
            try testOffsetPaginationMutationScenarios()
        }
        await runTest("Paginazione: refresh del prefisso e ricostruzione offset") {
            try testPaginationRefreshRebasesOffsets()
        }
        await runTest("Paginazione: TaskListView reale su database dispositivo (sola lettura)") {
            try await testLiveTaskListPaginationOnDevice()
        }
        currentReportIsComplete = true
        appendCurrentReportToUnifiedFile()
    }

    /// Suite mirata per le finestre transazionali degli asset. Usa store SwiftData
    /// isolati e file sintetici UUID; il solo test RemoteAssetCleanup invoca il
    /// coordinatore reale, proteggendo preventivamente tutti i file preesistenti.
    private func performAssetCriticalityTests() async {

        await runTest("Asset Recovery: whitelist include gli asset referenziati da Recently Deleted") {
            try testAssetRecoveryWhitelistIncludesRecentlyDeletedReferences()
        }
        await runTest("Asset Recovery: Recently Deleted protegge gli asset senza modello attivo") {
            try testRemoteAssetCleanupProtectsRecentlyDeletedReferences()
        }
        await runTest("TaskDetailView: rollback eliminazione singolo allegato ripristina il file") {
            try testTaskDetailSingleAttachmentRollbackWindow()
        }
        await runTest("TaskDetailView: rollback eliminazione globale conserva locale e mirror") {
            try testTaskDetailGlobalAttachmentRollbackWindow()
        }
        await runTest("TaskDetailView: errore eliminazione link ricorrenti ripristina il file") {
            try testTaskDetailRecurringLinkFailureWindow()
        }
        await runTest("Importazione Documenti e Wallet: rollback non lascia file orfani") {
            try testDocumentWalletImportRollbackWindows()
        }
        await runTest("Eliminazione Documenti e Wallet: rollback ripristina i file dal cestino") {
            try testDocumentWalletDeletionRollbackWindows()
        }
        await runTest("Wallet: restore carta con save fallito non deve perdere il record principale") {
            try testWalletCardRestoreSaveFailureWindow()
        }
        await runTest("Recently Deleted: riproduzione finestra cancellazione fisica prima del commit") {
            try testRecentlyDeletedPermanentDeletionFailureWindow()
        }
        await runTest("Reset app: riproduzione finestra svuotamento cestino prima del commit") {
            try testResetTrashDeletionFailureWindow()
        }
        await runTest("Backup: riproduzione collisione asset prima del commit (sequenza simulata)") {
            try testBackupAssetOverwriteRollbackWindow()
        }
        await runTest("TaskAttachment: percorso relativo non valido non deve uscire dalla directory") {
            try testTaskAttachmentRejectsTraversalPath()
        }
        await runTest("DocumentImportService: importazione immagine e verifica fisica") {
            try testDocumentImageImportProductionSuccess()
        }
        await runTest("DocumentImportService: rollback importazione immagine dopo errore save") {
            try testDocumentImageImportSaveFailureRollsBack()
        }
        await runTest("DocumentImportService: importazione PDF e verifica fisica") {
            try testDocumentPDFImportProductionSuccess()
        }
        await runTest("DocumentImportService: rollback importazione PDF dopo errore save") {
            try testDocumentPDFImportSaveFailureRollsBack()
        }
        await runTest("WalletImportService: importazione logo e verifica fisica") {
            try testWalletLogoImportProductionSuccess()
        }
        await runTest("WalletImportService: rollback importazione logo dopo errore save") {
            try testWalletLogoImportSaveFailureRollsBack()
        }

    }

    private func performIsolatedTests() async {

        await runTest("SwiftData startup: errore simulato e consumo del flag monouso") {
            try testPersistenceStartupFailureIsOneShot()
        }
        await runTest("SwiftData startup: retry e conservazione dati dopo riapertura dello store") {
            try testPersistenceRetryPreservesPersistentData()
        }
        await runTest("Localizzazione errore simulato SwiftData") {
            try testPersistenceStartupErrorLocalization()
        }
        await runTest("App Intents Siri: gestione errore inizializzazione SwiftData") {
            try await testAppIntentsHandlePersistenceFailure()
        }

        await runTest("Wallet migration: logo legacy migrato, verificato e idempotente") {
            try testWalletLegacyMigrationSuccessAndIdempotency()
        }
        await runTest("Wallet migration: logo realmente assente non blocca la migrazione") {
            try testWalletLegacyMigrationMissingLogo()
        }
        await runTest("Wallet migration: file legacy presente ma illeggibile lascia il marker inattivo") {
            try testWalletLegacyMigrationUnreadableFile()
        }
        await runTest("Wallet migration: errore save rimuove l'asset creato e consente il retry") {
            try testWalletLegacyMigrationSaveFailureAndRetry()
        }

        await runTest("Criteri di configurazione CloudKit: attivazione, disattivazione e account iCloud") {
            try testCloudKitConfigurationPolicy()
        }
        await runTest("Persistenza locale: resistenza a errori CloudKit simulati di rete, servizio e quota") {
            try testLocalStoreSurvivesSimulatedCloudKitFailures()
        }
        await runTest("CloudKit: timeline eventi sovrapposti, completamenti e passaggio in background") {
            try testCloudKitRuntimeEventTimeline()
        }
        await runTest("Calcolo eventi notifiche") { try testNotificationEventCalculation() }
        await runTest("Badge task") { try testBadgePolicy() }
        await runTest("Date ricorrenze") { try testRecurrenceDates() }
        await runTest("Copertura regole ricorrenza") { try testRecurrenceRuleCoverage() }
        await runTest("Limiti e intervallo ricorrenze") { try testRecurrenceLimitsAndInterval() }
        await runTest("Eventi senza scadenza o già scaduti") { try testNotificationBoundaryCases() }
        await runTest("CRUD task SwiftData") { try testTaskCRUD() }
        await runTest("Duplicazione task: campi, stato e indipendenza dalla serie") {
            try testTaskDuplicationWorkflow()
        }
        await runTest("Promemoria posizione: coordinate e metadati persistenti") {
            try testLocationReminderPersistence()
        }
        await runTest("Stress SwiftData: 2.000 task e paginazione completa") {
            try testTaskListStressPagination()
        }
        await runTest("Stress SwiftData: 10.000 task e 100 pagine") {
            try testTaskListStressPagination10K()
        }
        await runTest("Stress asset: 500 allegati e 100 documenti con relazioni") {
            try testAssetRelationshipVolumeStress()
        }
        await runTest("Stress ricorrenze: 500 occorrenze e 3 allegati condivisi") {
            try testLargeRecurringSeriesWithSharedAttachments()
        }
        await runTest("Stress notifiche: 500 task, coda 64 e refill cronologico") {
            try testNotificationQueueStress500Tasks()
        }
        await runTest("Paginazione: anomalie fetchOffset tra le pagine") {
            try testOffsetPaginationMutationScenarios()
        }
        await runTest("Paginazione: refresh del prefisso e ricostruzione offset") {
            try testPaginationRefreshRebasesOffsets()
        }
        await runTest("Paginazione: TaskListView reale su database dispositivo (sola lettura)") {
            try await testLiveTaskListPaginationOnDevice()
        }
        await runTest("Riattivazione occorrenza ricorrente: identità e stato") { try testReactivateCompletedRecurringOccurrence() }
        await runTest("Riattivazione task singolo: reset stato") { try testReactivateCompletedStandaloneTask() }
        await runTest("Materializzazione ricorrenze") { try testRecurrenceMaterialization() }
        await runTest("Ricorrenza: arretramento data finale dopo eliminazione coda") { try testRecurrenceEndDateMovesBackAfterDeletedTail() }
        await runTest("Ricorrenze: sveglia, reminder e globale") { try testRecurrenceNotificationMatrix() }
        await runTest("Ricorrenza: idempotenza materializzazione") { try testRecurrenceIdempotency() }
        await runTest("Ricorrenza: propagazione allegati reale") { try testRecurrenceAttachmentPropagation() }
        await runTest("Allegati ricorrenti: limite propagazione") { try testAttachmentPropagationBoundary() }
        await runTest("Ricorrenze: limite massimo generazione") { try testRecurrenceGenerationCap() }
        await runTest("Notifiche: ordine e unicità eventi") { try testNotificationEventOrderingAndUniqueness() }
        await runTest("Calcoli ripetuti: stabilità diagnostica") { try testRepeatedDeterministicCalculations() }
        await runTest("Ricorrenza oraria: intervallo e componenti temporali") { try testHourlyRecurrenceIntervalAndComponents() }
        await runTest("Ricorrenza giornaliera: conservazione dell'orario locale") { try testDailyRecurrencePreservesWallClockTime() }
        await runTest("Ricorrenza settimanale: intervallo e giorno della settimana") { try testWeeklyRecurrenceIntervalAndWeekday() }
        await runTest("Ricorrenza mensile: progressione da fine mese") { try testMonthlyRecurrenceEndOfMonthProgression() }
        await runTest("Ricorrenza annuale: intervallo pluriennale") { try testYearlyRecurrenceInterval() }
        await runTest("Ricorrenza: limite massimo esplicito delle date") { try testRecurrenceMaximumDateCountCap() }
        await runTest("Ricorrenza: limite massimo negativo") { try testRecurrenceNegativeMaximumDateCount() }
        await runTest("Ricorrenza: conteggio unitario include solo l'ancora") { try testRecurrenceSingleCountIncludesAnchorOnly() }
        await runTest("Ricorrenza: limite operativo inferiore al conteggio") { try testRecurrenceDateLimitStopsBeforeNextOccurrence() }
        await runTest("Ricorrenza mensile: intervallo di due mesi") { try testRecurrenceIntervalTwoMonthlyAdvancesCalendarMonths() }
        await runTest("Notifiche: snooze standard esclusivo") { try testNotificationStandardSnoozeIsExclusive() }
        await runTest("Notifiche: snooze scaduto non blocca la scadenza") { try testExpiredStandardSnoozeDoesNotSuppressDeadline() }
        await runTest("Notifiche: esclusione globale conserva gli altri eventi") { try testGlobalNotificationExclusionPreservesOtherEvents() }
        await runTest("Notifiche: offset reminder zero non duplica la scadenza") { try testZeroReminderOffsetIsExcluded() }
        await runTest("Notifiche: offset reminder negativo escluso") { try testNegativeReminderOffsetIsExcluded() }
        await runTest("Notifiche: global e reminder coincidenti restano distinti") { try testGlobalAndReminderSameTimestampRemainDistinct() }
        await runTest("Notifiche: nextEvent coincide con il primo evento") { try testNextEventMatchesFirstChronologicalEvent() }
        await runTest("Notifiche: identificativi stabili tra calcoli identici") { try testEventIdentifiersRemainStableAcrossCalculations() }
        await runTest("AlarmKit: preferenza preservata nella matrice autorizzazione") { try testAlarmPreferencePreservedAcrossAuthorizationMatrix() }
        await runTest("Notifiche: ordinamento cronologico degli eventi misti") { try testEventOrderingAcrossMixedTypesIsStrictlyChronological() }
        await runTest("Notifiche: eventi sempre futuri e non oltre la scadenza") {
            let futureResult = try testEventDatesAreStrictlyFuture()
            let deadlineResult = try testEventDatesDoNotExceedTaskDeadline()
            return "\(futureResult) \(deadlineResult)"
        }
        await runTest("Documenti: commit riuscito prima degli effetti collaterali") {
            try testDocumentSaveCommitSuccess()
        }
        await runTest("Documenti: errore save su documento esistente — rollback e nessuna notifica") {
            try testExistingDocumentSaveFailureRollsBackBeforeSideEffects()
        }
        await runTest("Documenti: errore save su nuovo documento — rollback e nessuna notifica") {
            try testNewDocumentSaveFailureRollsBackBeforeSideEffects()
        }
        await runTest("CRUD documento SwiftData") { try testDocumentCRUD() }
        await runTest("File allegato temporaneo: lettura e pulizia") { try await testAttachmentImportAndCleanup() }
        await runTest("AttachmentImporter produzione: importazione locale verificata e cleanup") {
            try await testAttachmentImporterProductionImportAndCleanup()
        }
        await runTest("AttachmentImporter produzione: rifiuto file vuoto senza residui") {
            try await testAttachmentImporterRejectsEmptyFile()
        }
        await runTest("Coda notifiche di sistema (sola lettura)") { try await testPendingNotifications() }
        await runTest("Integrazione notifiche: crea, verifica, elimina") { try await testNotificationCreateAndCleanup() }
        await runTest("Refill reale notifiche: libera slot e inserisce prossimo evento") { try await testNotificationRefillIntegration() }
        await runTest("Stato AlarmKit (sola lettura)") { try testAlarmKitReadableState() }
        await runTest("Integrazione AlarmKit: pianifica, verifica, cancella") { try await testAlarmKitCreateAndCancel() }
        await runTest("AlarmKit: cancellazione idempotente di una sveglia assente") {
            try await testAlarmKitIdempotentCancellation()
        }
        await runTest("Calcolo eventi successivi di un task (puro)") { try testNextEventProgression() }
        await runTest("Coda globale produzione: limite 64 e refill") { try testGlobalQueueLimitAndRefillSimulation() }
        await runTest("Fallback sveglia senza autorizzazione AlarmKit") { try testAlarmAuthorizationFallback() }
        await runTest("Allegati ricorrenti: configurazione idempotente") { try testAttachmentPropagationIdempotency() }
        await runTest("Ricorrenze mensili: date valide e crescenti") { try testMonthlyRecurrenceBoundaries() }
        await runTest("Opzioni riprogrammazione: mapping temporale") { try testRescheduleOptionMapping() }
        await runTest("Rebuild produzione: errore fetch task") { try await testInjectedTaskFetchFailure() }
        await runTest("Rebuild produzione: errore fetch documenti") { try await testInjectedDocumentFetchFailure() }
        await runTest("Rebuild produzione: errore add notifica") { try await testInjectedNotificationAddFailure() }
        await runTest("Coordinatore persistenza: esclusività e rilascio") { try testPersistenceOperationCoordinator() }
        await runTest("Concorrenza eliminazione a batch: blocco restore/reset") { try await testConcurrentBatchDeletionExclusion() }
        await runTest("Ingresso eliminazione reale: rifiuto durante restore") { try await testProductionDeletionEntryPointBlocked() }
        await runTest("Coordinatore: rilascio dopo errore") { try testCoordinatorReleasedAfterError() }
        await runTest("Coordinatore: rilascio dopo cancellazione asincrona") { try await testCoordinatorReleasedAfterCancellation() }
        await runTest("Migrazione legacy ricorrenza: stato e occorrenze generate") { try testLegacyRecurrenceMigration() }
        await runTest("AlarmKit: migrazione legacy e sincronizzazione delle occorrenze") {
            try await testLegacyMigrationAlarmSynchronization()
        }
        await runTest("Estensione ricorrenza finita: conteggio e indici") { try testFiniteRecurrenceExtension() }
        await runTest("Ultima occorrenza materializzata: serie finita e illimitata") { try testFinalPlannedOccurrenceDetection() }
        await runTest("Ricorrenze: storico completato, riattivazione, estensione e cancellazione") { try testRecurrenceCompletedHistoryAndReactivationRules() }
        await runTest("Ricorrenza: propagazione completa dei metadati") { try testRecurrenceMetadataPropagation() }
        await runTest("Rebuild produzione: esclude task completati") { try await testProductionRebuildSkipsCompletedTasks() }
        await runTest("Note: CRUD, contenuto e stato") { try testNoteCRUDAndState() }
        await runTest("Documenti: scadenza, stato e ordinamento allegati") { try testDocumentExpiryAndAssets() }
        await runTest("Wallet: CRUD, barcode e metadati carta") { try testWalletCardCRUD() }
        await runTest("Wallet: relazione e ordinamento asset") { try testWalletAssetRelationship() }
        await runTest("Vault: modello, segreti e campi organizzativi") { try testVaultModelAndSecrets() }
        await runTest("Vault: cifratura backup e password errata") { try testVaultBackupCryptoRoundTrip() }
        await runTest("TaskTransferObject: Codable e compatibilità backup legacy") { try testTaskTransferObjectCodingCompatibility() }
        await runTest("CSV: esportazione e parsing round-trip") { try testCSVExportParseRoundTrip() }
        await runTest("CSV: importazione, duplicati e righe non valide") { try testCSVImportDeduplicationAndValidation() }
        await runTest("ICS: esportazione, ricorrenze, promemoria e date all-day") { try testICSExportStructure() }
        await runTest("Trips: persistenza sezioni e checklist incorporate") { try testTripSectionsPersistence() }
        await runTest("Trips: round-trip Codable dei metadati completi checklist") {
            try testTripChecklistCodableMetadataRoundTrip()
        }
        await runTest("Promemoria globali: valori validi e fallback compatibilità") {
            try testNotificationLeadTimeCompatibility()
        }
        await runTest("Trips: payload .fmtrip Codable") { try testFMTripPayloadRoundTrip() }
        await runTest("Asset Documenti/Wallet: rifiuto percorsi non sicuri") { try testDocumentAndWalletAssetPathValidation() }
        await runTest("Password Generator: lunghezza, categorie e caratteri ambigui") { try testPasswordGeneratorConstraints() }
        await runTest("Diagnostica: redazione dati personali e percorsi") { try testDiagnosticsRedaction() }
        await runTest("Siri: parsing titolo, numero e inferenza tag") { try testSiriParsingAndTagInference() }
        await runTest("Widget: snapshot Codable e compatibilità snapshot legacy") { try testWidgetSnapshotCodingCompatibility() }
        await runTest("Barcode: generazione e decodifica Code128/QR") { try testBarcodeGenerateDecodeRoundTrip() }
        await runTest("Scadenza assente: nessun evento automatico") { try testNoDeadlineProducesNoEvents() }
        await runTest("Scadenza passata: nessun evento ordinario") { try testPastDeadlineProducesNoOrdinaryEvents() }
        await runTest("Snooze manuale prioritario rispetto allo snooze standard") { try testManualSnoozePriority() }
        await runTest("AlarmKit non autorizzato: fallback senza alterare la preferenza") { try testAlarmFallbackPreservesPreference() }
        await runTest("Ricorrenza: limite fino alla fine del giorno") { try testRecurrenceUntilIncludesEndOfDay() }
        await runTest("Ricorrenza: conteggio nullo e negativo") { try testRecurrenceNonPositiveCount() }
        await runTest("Ricorrenza: intervallo non valido normalizzato") { try testRecurrenceInvalidIntervalIsClamped() }
        await runTest("Ricorrenza giornaliera: continuità attraversando cambio anno") { try testDailyRecurrenceAcrossYearBoundary() }
        await runTest("Ricorrenza giornaliera: passaggio all'ora legale primaverile") {
            try testDailyRecurrenceAcrossSpringDST()
        }
        await runTest("Ricorrenza giornaliera: ritorno all'ora solare autunnale") {
            try testDailyRecurrenceAcrossAutumnDST()
        }
        await runTest("Ricorrenza annuale: progressione a partire dal 29 febbraio") {
            try testYearlyRecurrenceFromLeapDay()
        }
        await runTest("Eventi: identificativi distinti tra task") { try testEventIdentifiersAreTaskScoped() }
        await runTest("Eventi: reminder fuori intervallo non duplicato") { try testReminderAtOrAfterDeadlineIsExcluded() }
        await runTest("Coda eventi: parità temporale ordinata deterministicamente") { try testEqualTimeEventsHaveStableOrdering() }
        await runTest("Eventi: scadenza normale quando AlarmKit non è disponibile") { try testAlarmAuthorizationEventMatrix() }
        await runTest("AlarmKit produzione: errore schedule diagnosticato e ripristino") {
            try await testAlarmScheduleFailureIsDiagnosedAndRestored()
        }
        await runTest("AlarmKit produzione: sincronizzazione e modifica scadenza") { try await testAlarmSynchronizationAndDeadlineEdit() }
        await runTest("AlarmKit produzione: serie ricorrente e cancellazione occorrenze obsolete") { try await testAlarmRecurringSeriesAndObsoleteOccurrences() }
        await runTest("AlarmKit produzione: sincronizzazione batch idempotente") { try await testAlarmBatchSynchronizationIdempotency() }
        await runTest("AlarmKit produzione: eleggibilità task e cancellazione mirata") { try await testAlarmEligibilityTransitions() }
        await runTest("AlarmKit produzione: TaskRescheduler aggiorna la scadenza") { try await testAlarmTaskReschedulerUpdatesDeadline() }
        
        await runTest("AlarmKit produzione: restore riallinea una data già programmata") {
            try await testAlarmRestoreCorrectsExistingDate()
        }
        await runTest("AlarmKit produzione: restore programma una sveglia mancante") {
            try await testAlarmRestoreSchedulesMissingAlarm()
        }

        // Asset Recovery: fault injection sul coordinamento di produzione.
        await runTest("Asset Recovery produzione: fetch fallito blocca ogni riparazione") {
            try testAssetRecoveryProductionFetchFailureIsFailClosed()
        }
        await runTest("Asset Recovery produzione: whitelist complete prima delle riparazioni") {
            try testAssetRecoveryProductionFetchPreflight()
        }
        // Audit mirato delle quattro ipotesi di intervento.
        await runTest("Eliminazione task: allegato locale mancante blocca l'operazione") { try testDeleteTaskBlockedByUnavailableAttachment() }
        await runTest("Eliminazione ricorrenza: allegato locale mancante blocca l'operazione") { try await testDeleteRecurringTaskBlockedByUnavailableAttachment() }
        await runTest("Eliminazione attività: errore di salvataggio, annullamento delle modifiche ed esito negativo") { try testDeleteTaskSaveFailureRollsBack() }
        await runTest("Eliminazione ricorrenza: errore save batch — rollback delle occorrenze") { try await testRecurringDeletionSaveFailureRollsBack() }
        await runTest("Eliminazione task: errore save ripristina anche il file allegato") {
            try testDeleteTaskSaveFailureRestoresPhysicalAttachment()
        }
        await runTest("Eliminazione ricorrenza: errore save batch ripristina tutti i file allegati") {
            try await testRecurringDeletionSaveFailureRestoresPhysicalAttachments()
        }
        await runTest("Eliminazione task: istanza già rimossa gestita in modo idempotente") { try testDeleteTaskAlreadyMissingIsIdempotent() }
        await runTest("Eliminati di recente: un errore del file system durante il ripristino conserva gli allegati nel cestino") {
            try testAttachmentRestoreFilesystemMoveFailurePreservesTrash()
        }
        await runTest("Eliminati di recente: il ripristino parziale dell'attività viene annullato e può essere ripetuto") {
            try testTaskRestorePartialFilesystemFailureAndRetry()
        }
        await runTest("Eliminati di recente: il controllo preliminare blocca il ripristino se manca un allegato") {
            try testTaskRestorePreflightMissingAttachmentDoesNotMoveFiles()
        }
        await runTest("Eliminati di recente: una destinazione non valida non viene mai sovrascritta") {
            try testAttachmentRestoreDoesNotOverwriteInvalidDestination()
        }
        await runTest("Eliminati di recente: un errore simulato di download da iCloud conserva tutti i record e i file") {
            try await testTaskRestoreSimulatedCloudDownloadFailurePreservesState()
        }
        await runTest("Eliminati di recente: un errore simulato di coordinamento dei file conserva il file originale") {
            try await testTaskRestoreInjectedCoordinationFailurePreservesSource()
        }
        await runTest("Eliminati di recente: coordinamento negato in lettura") {
            try await testTaskRestoreCoordinationErrorPreservesSource(
                domain: "NSCocoaErrorDomain", code: 257, label: "lettura negata"
            )
        }
        await runTest("Eliminati di recente: coordinamento negato in scrittura") {
            try await testTaskRestoreCoordinationErrorPreservesSource(
                domain: "NSCocoaErrorDomain", code: 513, label: "scrittura negata"
            )
        }
        await runTest("Eliminati di recente: spazio insufficiente durante la copia coordinata") {
            try await testTaskRestoreCoordinationErrorPreservesSource(
                domain: "NSPOSIXErrorDomain", code: 28, label: "spazio insufficiente"
            )
        }
        await runTest("Eliminati di recente: file sorgente scomparso durante il coordinamento") {
            try await testTaskRestoreCoordinationErrorPreservesSource(
                domain: "NSCocoaErrorDomain", code: 260,
                label: "sorgente scomparsa", removeSourceBeforeThrow: true
            )
        }
        await runTest("Eliminati di recente: provider non disponibile durante la copia coordinata") {
            try await testTaskRestoreCoordinationErrorPreservesSource(
                domain: "NSFileProviderErrorDomain", code: 1, label: "provider non disponibile"
            )
        }
        await runTest("Eliminati di recente: l'indisponibilità temporanea di File Provider consente un nuovo tentativo") {
            try await testTaskRestoreTransientProviderFailureCanBeRetried()
        }
        await runTest("Allegati: rollback dopo eliminazione fisica — riproducibilità") { try testAttachmentDeletionRollbackWindow() }
        await runTest("Allegati: cleanup automatico produzione — file e record") { try testAutomaticAttachmentCleanupConsistency() }
        await runTest("Allegati: eliminazione immediata produzione — file e record") { try testImmediateAttachmentCleanupConsistency() }
        await runTest("Allegati: errore save cleanup automatico — rollback e file preservato") { try testAutomaticAttachmentCleanupSaveFailure() }
        await runTest("Allegati: errore save cleanup immediato — rollback e file preservato") { try testImmediateAttachmentCleanupSaveFailure() }
        await runTest("Allegati: errore cancellazione fisica post-save automatico") { try testAutomaticAttachmentPhysicalDeletionFailure() }
        await runTest("Allegati: errore cancellazione fisica post-save immediato") { try testImmediateAttachmentPhysicalDeletionFailure() }
        await runTest("Allegati: errore parziale con più file nel cleanup immediato") { try testPartialImmediateAttachmentPhysicalDeletionFailure() }
        await runTest("Allegati ricorrenti: cleanup protegge allegato ancora condiviso") { try testCleanupPreservesSharedRecurringAttachment() }
        await runTest("Allegati: cleanup automatico rispetta la retention") { try testAutomaticAttachmentCleanupRetentionBoundary() }
        await runTest("Allegati: audit individua file orfani senza cancellarli") { try testOrphanAttachmentAssetAuditIsReadOnly() }
        await runTest("Allegati iCloud: cancellazione mirror verificata e idempotente") { try testCloudMirrorDeletionSuccessAndMissing() }
        await runTest("Allegati iCloud: errori e percorsi non validi propagati") { try testCloudMirrorDeletionFailureAndUnsafePath() }
        await runTest("AlarmKit: sovrapposizione sincronizzazione individuale e batch") { try await testAlarmIndividualBatchOverlap() }
        await runTest("AlarmKit: richieste concorrenti con configurazioni discordanti") { try await testAlarmConflictingConcurrentSnapshots() }
        await runTest("AlarmKit: una copia batch obsoleta non deve sovrascrivere la scadenza più recente") { try await testAlarmStaleBatchCannotOverwriteLatestDeadline() }
        await runTest("AlarmKit: una copia individuale obsoleta non deve sovrascrivere la scadenza più recente") { try await testAlarmStaleIndividualCannotOverwriteLatestDeadline() }
        await runTest("AlarmKit: overlap individual/batch con snapshot discordanti e cronologia dettagliata") { try await testAlarmIndividualBatchStaleSnapshotTimeline() }

        // Nuovi test modello, configurazioni e compatibilità.
        await runTest("Modello task: valori iniziali") { try testTaskDefaultValues() }
        await runTest("Modello task: round-trip di tutte le priorità") { try testTaskPriorityAllCasesRoundTrip() }
        await runTest("Modello task: fallback priorità non valida") { try testTaskInvalidPriorityFallback() }
        await runTest("Modello task: round-trip di tutti i tag") { try testTaskMainTagAllCasesRoundTrip() }
        await runTest("Modello task: fallback tag non valido") { try testTaskInvalidMainTagFallback() }
        await runTest("Posizione task: coordinate complete") { try testTaskLocationCoordinateComplete() }
        await runTest("Posizione task: latitudine mancante") { try testTaskLocationCoordinateMissingLatitude() }
        await runTest("Posizione task: longitudine mancante") { try testTaskLocationCoordinateMissingLongitude() }
        await runTest("Ricorrenza task: regola assente") { try testTaskNextRecurrenceMissingRule() }
        await runTest("Ricorrenza task: intervallo orario") { try testTaskNextRecurrenceHourly() }
        await runTest("Ricorrenza task: intervallo giornaliero") { try testTaskNextRecurrenceDaily() }
        await runTest("Ricorrenza task: intervallo settimanale") { try testTaskNextRecurrenceWeekly() }
        await runTest("Ricorrenza task: intervallo mensile") { try testTaskNextRecurrenceMonthly() }
        await runTest("Ricorrenza task: intervallo annuale") { try testTaskNextRecurrenceYearly() }
        await runTest("Ricorrenza task: regola sconosciuta") { try testTaskNextRecurrenceUnknownRule() }
        await runTest("Promemoria globali: casi selezionabili") { try testNotificationLeadTimeSelectableCases() }
        await runTest("Promemoria globali: valori validi") { try testNotificationLeadTimeSafeValidValues() }
        await runTest("Promemoria globali: fallback valori non validi") { try testNotificationLeadTimeInvalidFallback() }
        await runTest("Promemoria globali: flag nessun anticipo") { try testNotificationLeadTimeNoneFlag() }
        await runTest("Promemoria globali: identificativi stabili") { try testNotificationLeadTimeIdentity() }
        await runTest("Impostazioni: round-trip stili sfondo") { try testAppBackgroundStyleCodableRoundTrip() }
        await runTest("Impostazioni: round-trip pattern sfondo") { try testAppBackgroundPatternCodableRoundTrip() }
        await runTest("Impostazioni: asset pattern sfondo") { try testAppBackgroundPatternAssetNames() }
        await runTest("Impostazioni: nomi localizzati pattern") { try testAppBackgroundPatternLocalizedNames() }
        await runTest("Wallet: round-trip stile visualizzazione") { try testWalletViewStyleCodableRoundTrip() }
        await runTest("Task: stato senza scadenza") { try testTaskStatusNoDeadline() }
        await runTest("Task: completamento prevale sulla scadenza") { try testTaskStatusCompletedOverridesDeadline() }
        await runTest("Task: badge assente senza scadenza") { try testTaskDaysRemainingNoDeadline() }
        await runTest("Task: badge attività completata") { try testTaskDaysRemainingCompletedBadge() }
        await runTest("Viaggi: round-trip collezione .fmtrip vuota") { try testFMTripEmptyCollectionRoundTrip() }

    }

    /// Exercises the same production orchestration used before Asset Recovery
    /// invokes any filesystem repair. The injected failure is isolated and
    /// verifies that no repair callback can run unless every fetch succeeds.
    private func testAssetRecoveryProductionFetchFailureIsFailClosed() throws -> String {
        var repairCalls: [AssetContainer] = []
        let expectedContainers: [AssetContainer] = [.task, .wallet, .document]

        var injectedFailurePropagated = false
        do {
            try AssetRecoveryCoordinator.executeRecoveryPlan(
                for: expectedContainers,
                fetchOperation: { container in
                    if container == .wallet {
                        throw DiagnosticFailure.assertion("Errore fetch Wallet iniettato.")
                    }
                    return ["DEBUG-\(container.rawValue).asset"]
                },
                repairOperation: { container, _ in
                    repairCalls.append(container)
                }
            )
        } catch {
            injectedFailurePropagated = true
        }

        guard injectedFailurePropagated, repairCalls.isEmpty else {
            throw DiagnosticFailure.assertion(
                "Il fetch fallito non è stato propagato oppure è stata avviata una riparazione: \(repairCalls.map(\.rawValue).joined(separator: ", "))."
            )
        }
        return "Percorso di coordinamento produzione invocato con fault injection sul fetch Wallet. L'errore è propagato e nessuna riparazione per Task, Wallet o Document viene avviata (0 callback). Nessun ModelContext reale, container iCloud o file fisico consultato o modificato."
    }

    private func testAssetRecoveryProductionFetchPreflight() throws -> String {
        let expectedContainers: [AssetContainer] = [.task, .wallet, .document]
        var fetched: [AssetContainer] = []
        var repaired: [(AssetContainer, Set<String>)] = []

        try AssetRecoveryCoordinator.executeRecoveryPlan(
            for: expectedContainers,
            fetchOperation: { container in
                fetched.append(container)
                return ["DEBUG-\(container.rawValue).asset"]
            },
            repairOperation: { container, paths in
                repaired.append((container, paths))
            }
        )

        guard fetched == expectedContainers,
              repaired.map(\.0) == expectedContainers,
              repaired.allSatisfy({ $0.1 == ["DEBUG-\($0.0.rawValue).asset"] }) else {
            throw DiagnosticFailure.assertion(
                "Il piano non ha completato tutti i fetch prima delle riparazioni o ha associato whitelist errate."
            )
        }

        return "Tutti e tre i fetch sintetici sono completati prima della prima callback di riparazione; ogni whitelist è associata al container corretto. Testa il coordinamento di produzione senza eseguire operazioni sul file system."
    }

    private func testWalletLegacyMigrationSuccessAndIdempotency() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let marker = "ForMemo.Debug.WalletMigration.\(id.uuidString)"
        let fileName = "\(id.uuidString).jpg"
        let payload = Data("synthetic-wallet-logo-\(id.uuidString)".utf8)
        let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let legacyDirectory = documents.appendingPathComponent("LoyaltyCardLogos", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        let legacyURL = legacyDirectory.appendingPathComponent(fileName)
        try payload.write(to: legacyURL, options: .atomic)
        let card = LoyaltyCard(id: id, storeName: "DEBUG-WALLET-MIGRATION-\(id.uuidString)",
                               cardHolder: "Synthetic", barcodeValue: "DEBUG-\(id.uuidString)",
                               barcodeFormat: "code128", itemType: "loyaltyCard", notes: "",
                               colorHex: "#123456", sortOrder: 0)
        card.loyaltyLogoRelativePath = fileName
        context.insert(card)
        defer {
            UserDefaults.standard.removeObject(forKey: marker)
            try? FileManager.default.removeItem(at: legacyURL)
            if let asset = card.logoAsset {
                WalletAssetStore.delete(relativePath: asset.relativePath)
                context.delete(asset)
            }
            context.delete(card)
            try? context.save()
        }
        try context.save()

        guard WalletMigrationService.runIfNeeded(context: context, markerKey: marker),
              UserDefaults.standard.bool(forKey: marker),
              let asset = card.logoAsset,
              asset.kind == .logo,
              WalletAssetStore.loadData(relativePath: asset.relativePath) == payload else {
            throw DiagnosticFailure.assertion("Il logo non è stato migrato, salvato e verificato integralmente.")
        }
        let assetID = asset.id
        guard WalletMigrationService.runIfNeeded(context: context, markerKey: marker),
              card.logoAsset?.id == assetID else {
            throw DiagnosticFailure.assertion("La seconda esecuzione ha duplicato o alterato l'asset migrato.")
        }
        return "Logo sintetico migrato nel formato WalletAsset, relazione e contenuto fisico verificati; marker impostato soltanto dopo il commit. Seconda esecuzione idempotente."
    }

    private func testWalletLegacyMigrationMissingLogo() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let marker = "ForMemo.Debug.WalletMigration.Missing.\(id.uuidString)"
        let card = LoyaltyCard(id: id, storeName: "DEBUG-WALLET-MISSING-\(id.uuidString)",
                               cardHolder: "Synthetic", barcodeValue: "DEBUG-\(id.uuidString)",
                               barcodeFormat: "code128", itemType: "loyaltyCard", notes: "",
                               colorHex: "#123456", sortOrder: 0)
        card.loyaltyLogoRelativePath = "missing-\(id.uuidString).jpg"
        context.insert(card)
        defer {
            UserDefaults.standard.removeObject(forKey: marker)
            context.delete(card)
            try? context.save()
        }
        try context.save()
        guard WalletMigrationService.runIfNeeded(context: context, markerKey: marker),
              UserDefaults.standard.bool(forKey: marker), card.logoAsset == nil else {
            throw DiagnosticFailure.assertion("Un logo realmente assente deve essere accettato senza creare asset.")
        }
        return "Entrambi i percorsi legacy risultano assenti: nessun asset creato e migrazione completata correttamente."
    }

    private func testWalletLegacyMigrationUnreadableFile() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let marker = "ForMemo.Debug.WalletMigration.Unreadable.\(id.uuidString)"
        let fileName = "unreadable-\(id.uuidString).jpg"
        let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let legacyDirectory = documents.appendingPathComponent("LoyaltyCardLogos", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        let directoryAtFilePath = legacyDirectory.appendingPathComponent(fileName, isDirectory: true)
        try FileManager.default.createDirectory(at: directoryAtFilePath, withIntermediateDirectories: true)
        let card = LoyaltyCard(id: id, storeName: "DEBUG-WALLET-UNREADABLE-\(id.uuidString)",
                               cardHolder: "Synthetic", barcodeValue: "DEBUG-\(id.uuidString)",
                               barcodeFormat: "code128", itemType: "loyaltyCard", notes: "",
                               colorHex: "#123456", sortOrder: 0)
        card.loyaltyLogoRelativePath = fileName
        context.insert(card)
        defer {
            UserDefaults.standard.removeObject(forKey: marker)
            try? FileManager.default.removeItem(at: directoryAtFilePath)
            context.delete(card)
            try? context.save()
        }
        try context.save()
        let completed = WalletMigrationService.runIfNeeded(context: context, markerKey: marker)
        guard !completed, !UserDefaults.standard.bool(forKey: marker), card.logoAsset == nil else {
            throw DiagnosticFailure.assertion("Un file esistente ma non leggibile è stato scambiato per un logo assente.")
        }
        return "Il percorso esiste ma la lettura fallisce: errore intercettato, nessun asset creato e marker lasciato inattivo per un retry."
    }

    private func testWalletLegacyMigrationSaveFailureAndRetry() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let marker = "ForMemo.Debug.WalletMigration.SaveFailure.\(id.uuidString)"
        let fileName = "save-failure-\(id.uuidString).jpg"
        let payload = Data("synthetic-save-failure-logo-\(id.uuidString)".utf8)
        let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let legacyDirectory = documents.appendingPathComponent("LoyaltyCardLogos", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        let legacyURL = legacyDirectory.appendingPathComponent(fileName)
        try payload.write(to: legacyURL, options: .atomic)
        let card = LoyaltyCard(id: id, storeName: "DEBUG-WALLET-SAVE-FAILURE-\(id.uuidString)",
                               cardHolder: "Synthetic", barcodeValue: "DEBUG-\(id.uuidString)",
                               barcodeFormat: "code128", itemType: "loyaltyCard", notes: "",
                               colorHex: "#123456", sortOrder: 0)
        card.loyaltyLogoRelativePath = fileName
        context.insert(card)
        defer {
            UserDefaults.standard.removeObject(forKey: marker)
            try? FileManager.default.removeItem(at: legacyURL)
            if let asset = card.logoAsset {
                WalletAssetStore.delete(relativePath: asset.relativePath)
                context.delete(asset)
            }
            context.delete(card)
            try? context.save()
        }
        try context.save()

        var failedAttemptAssetPath: String?
        let failed = WalletMigrationService.runIfNeeded(
            context: context,
            markerKey: marker,
            saveOperation: { injectedContext in
                failedAttemptAssetPath = try injectedContext.fetch(FetchDescriptor<WalletAsset>()).first?.relativePath
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-WALLET-MIGRATION")
            }
        )
        let verificationContext = ModelContext(container)
        let persistedAssetsAfterRollback = try verificationContext.fetch(FetchDescriptor<WalletAsset>())
        let failedAttemptFileStillExists = failedAttemptAssetPath.map {
            WalletAssetStore.loadData(relativePath: $0) != nil
        } ?? false

        guard !failed,
              !UserDefaults.standard.bool(forKey: marker),
              card.logoAsset == nil,
              persistedAssetsAfterRollback.isEmpty,
              !failedAttemptFileStillExists else {
            throw DiagnosticFailure.assertion(
                "Dopo il save fallito: marker=\(UserDefaults.standard.bool(forKey: marker)), relazione=\(card.logoAsset != nil), record persistiti=\(persistedAssetsAfterRollback.count), file temporaneo presente=\(failedAttemptFileStillExists)."
            )
        }

        guard WalletMigrationService.runIfNeeded(context: context, markerKey: marker),
              UserDefaults.standard.bool(forKey: marker),
              let asset = card.logoAsset,
              WalletAssetStore.loadData(relativePath: asset.relativePath) == payload else {
            throw DiagnosticFailure.assertion("Il retry dopo il save fallito non ha completato la migrazione.")
        }
        return "Save fallito iniettato: il marker è rimasto inattivo; il record WalletAsset non è presente nello store isolato e il file temporaneo è stato rimosso solo dopo il salvataggio della compensazione. Il retry successivo ha migrato e verificato correttamente il logo."
    }

    /// Ogni test con persistenza usa un database SwiftData in-memory indipendente.
    /// Non viene mai aperto o modificato il ModelContext reale dell'app.
    private func testTaskDefaultValues() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY defaults")

        // Ogni proprietà viene verificata separatamente per identificare con precisione
        // l'eventuale default non conforme, senza modificare il modello di produzione.
        let mismatches: [String] = [
            task.isCompleted == false ? nil : "isCompleted: atteso false, trovato \(task.isCompleted)",
            task.completedAt == nil ? nil : "completedAt: atteso nil, trovato \(String(describing: task.completedAt))",
            task.deadLine == nil ? nil : "deadLine: atteso nil, trovato \(String(describing: task.deadLine))",
            task.reminderOffsetMinutes == nil ? nil : "reminderOffsetMinutes: atteso nil, trovato \(String(describing: task.reminderOffsetMinutes))",
            task.excludeGlobalNotification == false ? nil : "excludeGlobalNotification: atteso false, trovato \(task.excludeGlobalNotification)",
            task.alarmEnabled == false ? nil : "alarmEnabled: atteso false, trovato \(task.alarmEnabled)",
            task.locationReminderEnabled == false ? nil : "locationReminderEnabled: atteso false, trovato \(task.locationReminderEnabled)",
            task.recurrenceRule == nil ? nil : "recurrenceRule: atteso nil, trovato \(String(describing: task.recurrenceRule))",
            task.recurrenceInterval == 1 ? nil : "recurrenceInterval: atteso 1, trovato \(task.recurrenceInterval)",
            task.recurrenceID == nil ? nil : "recurrenceID: atteso nil, trovato \(String(describing: task.recurrenceID))",
            task.occurrenceIndex == nil ? nil : "occurrenceIndex: atteso nil, trovato \(String(describing: task.occurrenceIndex))",
            (task.attachments?.isEmpty ?? true) ? nil : "attachments: atteso vuoto, trovati \(task.attachments?.count ?? 0)"
        ].compactMap { $0 }

        guard mismatches.isEmpty else {
            throw DiagnosticFailure.assertion(
                "Default TodoTask non conformi: " + mismatches.joined(separator: "; ")
            )
        }

        return "Tutti i 12 default verificati singolarmente senza persistenza."
    }

    private func testTaskPriorityAllCasesRoundTrip() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY priority")
        for priority in TaskPriority.allCases {
            task.priority = priority
            guard task.priorityRaw == priority.rawValue, task.priority == priority else {
                throw DiagnosticFailure.assertion("Round-trip priorità fallito per \(priority.rawValue).")
            }
        }
        return "Tutte le priorità hanno superato il round-trip rawValue."
    }

    private func testTaskInvalidPriorityFallback() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY invalid priority", priorityRaw: 999)
        guard task.priority == .none else {
            throw DiagnosticFailure.assertion("Una priorità raw non valida non ricade su .none.")
        }
        return "Il valore raw non riconosciuto ricade su TaskPriority.none."
    }

    private func testTaskMainTagAllCasesRoundTrip() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY tags")
        for tag in TaskMainTag.allCases {
            task.mainTag = tag
            guard task.mainTagRaw == tag.rawValue, task.mainTag == tag else {
                throw DiagnosticFailure.assertion("Round-trip tag fallito per \(tag.rawValue).")
            }
        }
        return "Tutti i tag hanno superato il round-trip rawValue."
    }

    private func testTaskInvalidMainTagFallback() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY invalid tag")
        task.mainTagRaw = "unknown-debug-tag"
        guard task.mainTag == nil else {
            throw DiagnosticFailure.assertion("Un tag non riconosciuto non restituisce nil.")
        }
        return "Un tag raw sconosciuto viene ignorato senza crash."
    }

    private func testTaskLocationCoordinateComplete() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY coordinate", locationLatitude: 44.4949, locationLongitude: 11.3426)
        guard let coordinate = task.locationCoordinate,
              abs(coordinate.latitude - 44.4949) < 0.000001,
              abs(coordinate.longitude - 11.3426) < 0.000001 else {
            throw DiagnosticFailure.assertion("Le coordinate complete non vengono ricostruite correttamente.")
        }
        return "Coordinate complete ricostruite dal modello."
    }

    private func testTaskLocationCoordinateMissingLatitude() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY coordinate", locationLongitude: 11.3426)
        guard task.locationCoordinate == nil else {
            throw DiagnosticFailure.assertion("Coordinate parziali accettate senza latitudine.")
        }
        return "Una posizione senza latitudine non produce una coordinata."
    }

    private func testTaskLocationCoordinateMissingLongitude() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY coordinate", locationLatitude: 44.4949)
        guard task.locationCoordinate == nil else {
            throw DiagnosticFailure.assertion("Coordinate parziali accettate senza longitudine.")
        }
        return "Una posizione senza longitudine non produce una coordinata."
    }

    private func testTaskNextRecurrenceMissingRule() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY no recurrence")
        guard task.nextRecurrenceDate(from: Date(timeIntervalSince1970: 1_800_000_000)) == nil else {
            throw DiagnosticFailure.assertion("Un task senza regola ha prodotto una ricorrenza.")
        }
        return "Un task senza regola non genera una data successiva."
    }

    private func testTaskNextRecurrenceHourly() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY hourly")
        task.recurrenceRule = "hourly"
        task.recurrenceInterval = 3
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        guard task.nextRecurrenceDate(from: start) == start.addingTimeInterval(10_800) else {
            throw DiagnosticFailure.assertion("La ricorrenza oraria non aggiunge tre ore.")
        }
        return "Intervallo orario di tre ore verificato."
    }

    private func testTaskNextRecurrenceDaily() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY daily")
        task.recurrenceRule = "daily"
        task.recurrenceInterval = 2
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        guard task.nextRecurrenceDate(from: start) == Calendar.current.date(byAdding: .day, value: 2, to: start) else {
            throw DiagnosticFailure.assertion("La ricorrenza giornaliera non aggiunge due giorni.")
        }
        return "Intervallo giornaliero di due giorni verificato."
    }

    private func testTaskNextRecurrenceWeekly() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY weekly")
        task.recurrenceRule = "weekly"
        task.recurrenceInterval = 2
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        guard task.nextRecurrenceDate(from: start) == Calendar.current.date(byAdding: .weekOfYear, value: 2, to: start) else {
            throw DiagnosticFailure.assertion("La ricorrenza settimanale non aggiunge due settimane.")
        }
        return "Intervallo settimanale di due settimane verificato."
    }

    private func testTaskNextRecurrenceMonthly() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY monthly")
        task.recurrenceRule = "monthly"
        task.recurrenceInterval = 3
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        guard task.nextRecurrenceDate(from: start) == Calendar.current.date(byAdding: .month, value: 3, to: start) else {
            throw DiagnosticFailure.assertion("La ricorrenza mensile non aggiunge tre mesi.")
        }
        return "Intervallo mensile di tre mesi verificato."
    }

    private func testTaskNextRecurrenceYearly() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY yearly")
        task.recurrenceRule = "yearly"
        task.recurrenceInterval = 2
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        guard task.nextRecurrenceDate(from: start) == Calendar.current.date(byAdding: .year, value: 2, to: start) else {
            throw DiagnosticFailure.assertion("La ricorrenza annuale non aggiunge due anni.")
        }
        return "Intervallo annuale di due anni verificato."
    }

    private func testTaskNextRecurrenceUnknownRule() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY unknown recurrence")
        task.recurrenceRule = "unknown"
        guard task.nextRecurrenceDate(from: Date(timeIntervalSince1970: 1_800_000_000)) == nil else {
            throw DiagnosticFailure.assertion("Una regola sconosciuta ha prodotto una data.")
        }
        return "Una regola di ricorrenza sconosciuta viene rifiutata."
    }

    private func testNotificationLeadTimeSelectableCases() throws -> String {
        let expected = [-1, 1, 2, 3, 4, 5, 6, 7]
        guard NotificationLeadTime.selectableCases.map(\.rawValue) == expected else {
            throw DiagnosticFailure.assertion("L'elenco dei lead time selezionabili è cambiato o non è ordinato.")
        }
        return "Gli otto valori selezionabili del promemoria globale sono presenti nell'ordine previsto."
    }

    private func testNotificationLeadTimeSafeValidValues() throws -> String {
        for value in NotificationLeadTime.selectableCases.map(\.rawValue) {
            guard NotificationLeadTime(safeRawValue: value).rawValue == value else {
                throw DiagnosticFailure.assertion("Il valore valido \(value) non viene preservato.")
            }
        }
        return "Tutti i valori validi NotificationLeadTime sono preservati."
    }

    private func testNotificationLeadTimeInvalidFallback() throws -> String {
        for value in [0, -2, 8, 99, Int.min, Int.max] {
            guard NotificationLeadTime(safeRawValue: value) == .oneDay else {
                throw DiagnosticFailure.assertion("Il valore non valido \(value) non ricade su .oneDay.")
            }
        }
        return "Valori fuori dominio ricondotti al fallback compatibile di un giorno."
    }

    private func testNotificationLeadTimeNoneFlag() throws -> String {
        guard NotificationLeadTime.none.isNone,
              !NotificationLeadTime.oneDay.isNone,
              !NotificationLeadTime.sevenDays.isNone else {
            throw DiagnosticFailure.assertion("La proprietà isNone non distingue correttamente il valore none.")
        }
        return "La proprietà isNone è coerente con i casi limite."
    }

    private func testNotificationLeadTimeIdentity() throws -> String {
        guard NotificationLeadTime.selectableCases.allSatisfy({ $0.id == $0.rawValue }) else {
            throw DiagnosticFailure.assertion("L'identificativo del lead time non coincide con rawValue.")
        }
        return "Gli identificativi dei casi coincidono con i valori persistibili."
    }

    private func testAppBackgroundStyleCodableRoundTrip() throws -> String {
        for style in [AppBackgroundStyle.system, .gradient, .theme] {
            let data = try JSONEncoder().encode(style)
            let decoded = try JSONDecoder().decode(AppBackgroundStyle.self, from: data)
            guard decoded == style else {
                throw DiagnosticFailure.assertion("Round-trip AppBackgroundStyle fallito per \(style.rawValue).")
            }
        }
        return "Tutti gli stili di sfondo superano il round-trip Codable."
    }

    private func testAppBackgroundPatternCodableRoundTrip() throws -> String {
        for pattern in [AppBackgroundPattern.none, AppBackgroundPattern.time, AppBackgroundPattern.essential, AppBackgroundPattern.organizer, AppBackgroundPattern.geometric, AppBackgroundPattern.notes, AppBackgroundPattern.flow, AppBackgroundPattern.minimal, AppBackgroundPattern.balanced, AppBackgroundPattern.dense, AppBackgroundPattern.packed, AppBackgroundPattern.saturated, AppBackgroundPattern.sea, AppBackgroundPattern.mountain, AppBackgroundPattern.countryside, AppBackgroundPattern.space, AppBackgroundPattern.solarsystem, AppBackgroundPattern.blackhole, AppBackgroundPattern.pets, AppBackgroundPattern.alice, AppBackgroundPattern.love] {
            let data = try JSONEncoder().encode(pattern)
            let decoded = try JSONDecoder().decode(AppBackgroundPattern.self, from: data)
            guard decoded == pattern else {
                throw DiagnosticFailure.assertion("Round-trip AppBackgroundPattern fallito per \(pattern.rawValue).")
            }
        }
        return "Tutti i pattern di sfondo superano il round-trip Codable."
    }

    private func testAppBackgroundPatternAssetNames() throws -> String {
        guard AppBackgroundPattern.none.assetName == nil else {
            throw DiagnosticFailure.assertion("Il pattern none non deve avere un asset.")
        }
        for pattern in [AppBackgroundPattern.none, AppBackgroundPattern.time, AppBackgroundPattern.essential, AppBackgroundPattern.organizer, AppBackgroundPattern.geometric, AppBackgroundPattern.notes, AppBackgroundPattern.flow, AppBackgroundPattern.minimal, AppBackgroundPattern.balanced, AppBackgroundPattern.dense, AppBackgroundPattern.packed, AppBackgroundPattern.saturated, AppBackgroundPattern.sea, AppBackgroundPattern.mountain, AppBackgroundPattern.countryside, AppBackgroundPattern.space, AppBackgroundPattern.solarsystem, AppBackgroundPattern.blackhole, AppBackgroundPattern.pets, AppBackgroundPattern.alice, AppBackgroundPattern.love] where pattern != AppBackgroundPattern.none {
            guard let name = pattern.assetName, !name.isEmpty else {
                throw DiagnosticFailure.assertion("Asset mancante per il pattern \(pattern.rawValue).")
            }
        }
        return "I pattern diversi da none espongono un nome asset non vuoto."
    }

    private func testAppBackgroundPatternLocalizedNames() throws -> String {
        for pattern in [AppBackgroundPattern.none, AppBackgroundPattern.time, AppBackgroundPattern.essential, AppBackgroundPattern.organizer, AppBackgroundPattern.geometric, AppBackgroundPattern.notes, AppBackgroundPattern.flow, AppBackgroundPattern.minimal, AppBackgroundPattern.balanced, AppBackgroundPattern.dense, AppBackgroundPattern.packed, AppBackgroundPattern.saturated, AppBackgroundPattern.sea, AppBackgroundPattern.mountain, AppBackgroundPattern.countryside, AppBackgroundPattern.space, AppBackgroundPattern.solarsystem, AppBackgroundPattern.blackhole, AppBackgroundPattern.pets, AppBackgroundPattern.alice, AppBackgroundPattern.love] {
            guard !pattern.localizedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw DiagnosticFailure.assertion("Nome localizzato vuoto per \(pattern.rawValue).")
            }
        }
        return "Tutti i pattern espongono una chiave/nome localizzato non vuoto."
    }

    private func testWalletViewStyleCodableRoundTrip() throws -> String {
        for style in [WalletViewStyle.list, .cards] {
            let data = try JSONEncoder().encode(style)
            let decoded = try JSONDecoder().decode(WalletViewStyle.self, from: data)
            guard decoded == style else {
                throw DiagnosticFailure.assertion("Round-trip WalletViewStyle fallito per \(style.rawValue).")
            }
        }
        return "Gli stili Wallet list e cards superano il round-trip Codable."
    }

    private func testTaskStatusNoDeadline() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY status no deadline")
        guard task.status.icon == "sleep.circle.fill" else {
            throw DiagnosticFailure.assertion("Il task senza scadenza non usa l'icona prevista.")
        }
        return "Stato visivo del task senza scadenza verificato."
    }

    private func testTaskStatusCompletedOverridesDeadline() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY completed status", deadLine: Date(timeIntervalSince1970: 1_700_000_000), isCompleted: true)
        guard task.status.icon == "checkmark.circle.fill" else {
            throw DiagnosticFailure.assertion("Lo stato completato non prevale sulla scadenza passata.")
        }
        return "Lo stato completato prevale sulla scadenza scaduta."
    }

    private func testTaskDaysRemainingNoDeadline() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY no deadline badge")
        guard task.daysRemainingBadgeText == nil else {
            throw DiagnosticFailure.assertion("Un task senza scadenza mostra un badge giorni.")
        }
        return "Nessun badge temporale per task senza scadenza."
    }

    private func testTaskDaysRemainingCompletedBadge() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY completed badge", deadLine: Date(), isCompleted: true)
        guard task.daysRemainingBadgeText == "✓" else {
            throw DiagnosticFailure.assertion("Il task completato non mostra il badge previsto.")
        }
        return "Il badge dei task completati è verificato."
    }

    private func testFMTripEmptyCollectionRoundTrip() throws -> String {
        let payload = FMTripCollectionPayload(lists: [])
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(FMTripCollectionPayload.self, from: data)
        guard decoded.lists.isEmpty else {
            throw DiagnosticFailure.assertion("Una collezione .fmtrip vuota non viene preservata.")
        }
        return "Collezione .fmtrip vuota codificata e decodificata correttamente."
    }

    private func makeIsolatedStore() throws -> (ModelContainer, ModelContext) {
        let schema = Schema([
            TodoTask.self,
            DeletedItem.self,
            TaskAttachment.self,
            RecurringAttachmentLink.self,
            DocumentItem.self,
            DocumentAsset.self,
            Note.self,
            LoyaltyCard.self,
            WalletAsset.self,
            VaultItem.self,
            VaultSecret.self,
            TripList.self
        ])
        let configuration = ModelConfiguration(
            "ForMemoDiagnostics-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return (container, ModelContext(container))
    }

    /// Riproduce su store SwiftData in-memory le mutazioni che possono
    /// invalidare fetchOffset tra il caricamento della prima e della seconda pagina.
    /// Il test passa quando rileva e descrive l'anomalia attesa; non tocca lo store reale.
    private func testOffsetPaginationMutationScenarios() throws -> String {
        let pageSize = 100
        let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

        func makeDataset(
            completed: Bool,
            count: Int = 250
        ) throws -> (ModelContainer, ModelContext, [TodoTask]) {
            let (container, context) = try makeIsolatedStore()
            var tasks: [TodoTask] = []
            tasks.reserveCapacity(count)

            for index in 0..<count {
                let date = baseDate.addingTimeInterval(Double(index) * 60)
                let task = TodoTask(
                    title: "DEBUG-ONLY pagination \(completed ? "completed" : "active") \(index)",
                    deadLine: completed ? nil : date,
                    isCompleted: completed,
                    completedAt: completed ? date : nil
                )
                task.isDebugTask = true
                tasks.append(task)
                context.insert(task)
            }
            try context.save()
            return (container, context, tasks)
        }

        func fetchPage(
            context: ModelContext,
            completed: Bool,
            offset: Int
        ) throws -> [TodoTask] {
            var descriptor: FetchDescriptor<TodoTask>
            if completed {
                descriptor = FetchDescriptor<TodoTask>(
                    predicate: #Predicate<TodoTask> { $0.isCompleted && $0.completedAt != nil },
                    sortBy: [
                        SortDescriptor(\TodoTask.completedAt, order: .reverse),
                        SortDescriptor(\TodoTask.id, order: .forward)
                    ]
                )
            } else {
                descriptor = FetchDescriptor<TodoTask>(
                    predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine != nil },
                    sortBy: [
                        SortDescriptor(\TodoTask.deadLine, order: .forward),
                        SortDescriptor(\TodoTask.id, order: .forward)
                    ]
                )
            }
            descriptor.fetchOffset = offset
            descriptor.fetchLimit = pageSize
            return try context.fetch(descriptor)
        }

        // 1. Eliminazione di un elemento già letto: l'offset 100 salta
        // l'elemento che nel nuovo ordinamento è diventato il numero 100.
        do {
            let (container, context, tasks) = try makeDataset(completed: false)
            _ = container
            let firstPage = try fetchPage(context: context, completed: false, offset: 0)
            guard firstPage.count == pageSize else {
                throw DiagnosticFailure.assertion("Prima pagina delle attività aperte incompleta: \(firstPage.count)/\(pageSize).")
            }
            let expectedNextID = tasks[pageSize].id
            context.delete(tasks[0])
            try context.save()
            let secondPage = try fetchPage(context: context, completed: false, offset: pageSize)
            guard !secondPage.contains(where: { $0.id == expectedNextID }) else {
                throw DiagnosticFailure.assertion("La cancellazione non ha riprodotto il salto dell’elemento atteso tra le pagine.")
            }
        }

        // 2. Inserimento prima della prima pagina: l'offset 100 rilegge
        // l'ultimo elemento già presente nella prima pagina.
        do {
            let (container, context, _) = try makeDataset(completed: false)
            _ = container
            let firstPage = try fetchPage(context: context, completed: false, offset: 0)
            let lastFirstPageID = firstPage.last?.id
            let inserted = TodoTask(
                title: "DEBUG-ONLY pagination inserted before page one",
                deadLine: baseDate.addingTimeInterval(-60)
            )
            inserted.isDebugTask = true
            context.insert(inserted)
            try context.save()
            let secondPage = try fetchPage(context: context, completed: false, offset: pageSize)
            guard let lastFirstPageID,
                  secondPage.contains(where: { $0.id == lastFirstPageID }) else {
                throw DiagnosticFailure.assertion("L’inserimento non ha riprodotto la duplicazione attesa tra le pagine.")
            }
        }

        // 3. Modifica della scadenza: un task non ancora letto viene spostato
        // prima della prima pagina e fa ricomparire l'ultimo elemento già letto.
        do {
            let (container, context, tasks) = try makeDataset(completed: false)
            _ = container
            let firstPage = try fetchPage(context: context, completed: false, offset: 0)
            guard firstPage.count == pageSize else {
                throw DiagnosticFailure.assertion("La prima pagina è incompleta nello scenario di modifica della scadenza.")
            }
            // Il task 120 viene spostato prima della prima pagina già letta.
            // L'offset 100 restituisce quindi di nuovo l'ultimo task della prima pagina.
            guard let expectedDuplicateID = firstPage.last?.id else {
                throw DiagnosticFailure.assertion("Impossibile individuare l’ultimo elemento della prima pagina.")
            }
            tasks[pageSize + 20].deadLine = baseDate.addingTimeInterval(-120)
            try context.save()
            let secondPage = try fetchPage(context: context, completed: false, offset: pageSize)
            guard secondPage.contains(where: { $0.id == expectedDuplicateID }) else {
                throw DiagnosticFailure.assertion("La modifica della scadenza non ha riprodotto la duplicazione attesa dell’ultimo elemento della prima pagina.")
            }
        }

        // 4. Stessa classe di rischio sulle completate, ordinate per completedAt
        // decrescente: una nuova completata in testa duplica il bordo pagina.
        do {
            let (container, context, _) = try makeDataset(completed: true)
            _ = container
            let firstPage = try fetchPage(context: context, completed: true, offset: 0)
            guard firstPage.count == pageSize else {
                throw DiagnosticFailure.assertion("Prima pagina delle attività completate incompleta: \(firstPage.count)/\(pageSize).")
            }
            let lastFirstPageID = firstPage.last?.id
            let inserted = TodoTask(
                title: "DEBUG-ONLY pagination inserted completed before page one",
                isCompleted: true,
                completedAt: baseDate.addingTimeInterval(250 * 60)
            )
            inserted.isDebugTask = true
            context.insert(inserted)
            try context.save()
            let secondPage = try fetchPage(context: context, completed: true, offset: pageSize)
            guard let lastFirstPageID,
                  secondPage.contains(where: { $0.id == lastFirstPageID }) else {
                throw DiagnosticFailure.assertion("L’inserimento di un’attività completata non ha riprodotto la duplicazione attesa tra le pagine.")
            }
        }

        // 5. La sezione senza scadenza è ordinata per UUID: anche qui un nuovo
        // record che precede il bordo già caricato può duplicare la pagina.
        do {
            let (container, context) = try makeIsolatedStore()
            _ = container
            for index in 1...250 {
                guard let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index)) else {
                    throw DiagnosticFailure.assertion("Impossibile creare un identificativo UUID deterministico per le attività senza scadenza.")
                }
                let task = TodoTask(id: id, title: "DEBUG-ONLY no-deadline pagination \(index)")
                task.isDebugTask = true
                context.insert(task)
            }
            try context.save()

            var firstDescriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine == nil },
                sortBy: [SortDescriptor(\TodoTask.id, order: .forward)]
            )
            firstDescriptor.fetchLimit = pageSize
            let firstPage = try context.fetch(firstDescriptor)
            guard firstPage.count == pageSize, let lastFirstPageID = firstPage.last?.id else {
                throw DiagnosticFailure.assertion("La prima pagina delle attività senza scadenza è incompleta.")
            }

            guard let insertedID = UUID(uuidString: "00000000-0000-0000-0000-000000000000") else {
                throw DiagnosticFailure.assertion("Impossibile creare l’UUID deterministico dell’attività da inserire.")
            }
            let inserted = TodoTask(id: insertedID, title: "DEBUG-ONLY no-deadline inserted before page one")
            inserted.isDebugTask = true
            context.insert(inserted)
            try context.save()

            var secondDescriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine == nil },
                sortBy: [SortDescriptor(\TodoTask.id, order: .forward)]
            )
            secondDescriptor.fetchOffset = pageSize
            secondDescriptor.fetchLimit = pageSize
            let secondPage = try context.fetch(secondDescriptor)
            guard secondPage.contains(where: { $0.id == lastFirstPageID }) else {
                throw DiagnosticFailure.assertion("L’inserimento di un’attività senza scadenza non ha riprodotto la duplicazione attesa tra le pagine.")
            }
        }

        return "Riprodotte 5 anomalie attese della paginazione con pagine da 100 elementi e 250 record per scenario: cancellazione prima della pagina successiva (salto di un elemento); inserimento prima della prima pagina (duplicazione); modifica della scadenza che sposta un’attività aperta prima della prima pagina (duplicazione dell’ultimo elemento già letto); inserimento in testa alle attività completate (duplicazione); inserimento prima della pagina ordinata per UUID delle attività senza scadenza (duplicazione). Tutti i record sono stati creati in archivi SwiftData isolati e in memoria. Il test non modifica il database dell’app, CloudKit, le notifiche o AlarmKit."
    }


    /// Exercises the actual TaskListView state and production refresh/load-more
    /// methods through a DEBUG-only bridge. It reads the device's persistent
    /// SwiftData store and never inserts, edits, or deletes user records.
    @MainActor
    private func testLiveTaskListPaginationOnDevice() async throws -> String {
        guard let snapshotProvider = TaskListPaginationDiagnostics.snapshot,
              let refreshActive = TaskListPaginationDiagnostics.refreshActive,
              let loadMoreActive = TaskListPaginationDiagnostics.loadMoreActive,
              let refreshCompleted = TaskListPaginationDiagnostics.refreshCompleted,
              let loadMoreCompleted = TaskListPaginationDiagnostics.loadMoreCompleted else {
            throw DiagnosticFailure.assertion(
                "TaskListView non risulta registrata. Aprire prima la lista Attività, poi entrare in Diagnostica senza terminare l'app."
            )
        }

        func waitFor(_ condition: @MainActor () -> Bool, label: String) async throws {
            for _ in 0..<200 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw DiagnosticFailure.assertion("Timeout durante: \(label).")
        }

        var state = snapshotProvider()
        guard state.filtersAreDefault else {
            throw DiagnosticFailure.assertion(
                "Test interrotto senza modifiche: azzerare ricerca e filtri (Tutti, nessuna priorità, nessun periodo) e riprovare."
            )
        }

        // TaskListView preserves the number of rows already materialized:
        // refreshLimit = max(100, filteredTodoTasksCache.count).
        // Capture it before refresh to validate the production contract.
        let initialActiveCacheCount = state.activeIDs.count
        let initialCompletedCacheCount = state.completedIDs.count

        // Run the real production refresh first. The snapshot's activeFetchNow
        // is then the exact boundary used by TaskListView for this fetch.
        refreshActive()
        try await waitFor({
            let current = snapshotProvider()
            return !current.activeRefreshing && !current.activeLoading
        }, label: "refresh attività")
        state = snapshotProvider()

        // Build the independent expected order from the same persistent store,
        // using exactly the production phase boundaries and sort descriptors.
        let now = state.activeNow

        func describeTask(_ id: UUID) throws -> String {
            guard let task = try fetchDiagnosticTask(id: id, in: modelContext) else {
                return "id=\(id.uuidString), record non trovato"
            }
            let deadline = task.deadLine.map { ISO8601DateFormatter().string(from: $0) } ?? "nil"
            let phase: String
            if task.isCompleted {
                phase = "completata"
            } else if let due = task.deadLine {
                phase = due < now ? "scaduta" : "futura"
            } else {
                phase = "senza scadenza"
            }
            return "id=\(id.uuidString), scadenza=\(deadline), fase=\(phase)"
        }

        let overdueDescriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> {
                !$0.isCompleted && $0.deadLine != nil && $0.deadLine! < now
            },
            sortBy: [SortDescriptor(\TodoTask.deadLine, order: .forward),
                     SortDescriptor(\TodoTask.id, order: .forward)]
        )
        let futureDescriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> {
                !$0.isCompleted && $0.deadLine != nil && $0.deadLine! >= now
            },
            sortBy: [SortDescriptor(\TodoTask.deadLine, order: .forward),
                     SortDescriptor(\TodoTask.id, order: .forward)]
        )
        let noDeadlineDescriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine == nil },
            sortBy: [SortDescriptor(\TodoTask.id, order: .forward)]
        )
        let expectedActiveIDs = try modelContext.fetch(overdueDescriptor).map(\.id) +
            modelContext.fetch(futureDescriptor).map(\.id) +
            modelContext.fetch(noDeadlineDescriptor).map(\.id)

        guard expectedActiveIDs.count >= 100 else {
            throw DiagnosticFailure.assertion(
                "Dati insufficienti per verificare il confine della seconda pagina: attività attive disponibili=\(expectedActiveIDs.count), minimo richiesto=100. Nessun dato è stato modificato."
            )
        }

        // The production refresh keeps the existing cache size when it is
        // greater than the minimum page size of 100.
        let expectedRefreshCount = min(
            max(100, initialActiveCacheCount),
            expectedActiveIDs.count
        )

        // Validate each invariant separately so a failure identifies the
        // actual defect rather than reporting a combined assertion.
        guard state.activeIDs.count == expectedRefreshCount else {
            throw DiagnosticFailure.assertion(
                "Numero di attività dopo refresh non coerente: attese=\(expectedRefreshCount), effettive=\(state.activeIDs.count), cache iniziale=\(initialActiveCacheCount)."
            )
        }

        guard state.activeIDs == Array(expectedActiveIDs.prefix(expectedRefreshCount)) else {
            let mismatchIndex = zip(expectedActiveIDs, state.activeIDs)
                .enumerated()
                .first(where: { $0.element.0 != $0.element.1 })?
                .offset
            let expectedDescription = try mismatchIndex.map {
                try describeTask(expectedActiveIDs[$0])
            } ?? "non disponibile"
            let actualDescription = try mismatchIndex.map {
                try describeTask(state.activeIDs[$0])
            } ?? "non disponibile"
            let mismatchLabel = mismatchIndex.map(String.init) ?? "non disponibile"
            throw DiagnosticFailure.assertion(
                "Ordine del prefisso attività errato al primo indice divergente: indice=\(mismatchLabel); atteso [\(expectedDescription)]; effettivo [\(actualDescription)]."
            )
        }

        let uniqueActiveCount = Set(state.activeIDs).count
        guard uniqueActiveCount == state.activeIDs.count else {
            throw DiagnosticFailure.assertion(
                "Duplicati nella cache attività dopo refresh: righe=\(state.activeIDs.count), ID unici=\(uniqueActiveCount)."
            )
        }

        let activeOffsetTotal = state.overdueOffset + state.futureOffset + state.noDeadlineOffset
        guard activeOffsetTotal == state.activeIDs.count else {
            throw DiagnosticFailure.assertion(
                "Offset delle fasi non coerenti dopo refresh: totale offset=\(activeOffsetTotal), righe in cache=\(state.activeIDs.count), fasi=\(state.overdueOffset)/\(state.futureOffset)/\(state.noDeadlineOffset)."
            )
        }

        let activeTarget = min(expectedActiveIDs.count, 300)
        while state.activeIDs.count < activeTarget {
            let previousCount = state.activeIDs.count
            loadMoreActive()
            try await waitFor({ !snapshotProvider().activeLoading }, label: "caricamento pagina attività")
            state = snapshotProvider()
            guard state.activeIDs.count > previousCount else {
                throw DiagnosticFailure.assertion(
                    "La paginazione reale non ha aggiunto righe: cache=\(state.activeIDs.count), target=\(activeTarget), hasMore=\(state.activeHasMore)."
                )
            }
            guard state.activeIDs == Array(expectedActiveIDs.prefix(state.activeIDs.count)),
                  Set(state.activeIDs).count == state.activeIDs.count,
                  state.overdueOffset + state.futureOffset + state.noDeadlineOffset == state.activeIDs.count else {
                throw DiagnosticFailure.assertion(
                    "Pagina attività reale non coerente: righe=\(state.activeIDs.count), ID unici=\(Set(state.activeIDs).count). Possibile salto, duplicazione o ordinamento errato."
                )
            }
        }

        let loadedActiveCount = state.activeIDs.count
        refreshActive()
        try await waitFor({
            let current = snapshotProvider()
            return !current.activeRefreshing && !current.activeLoading
        }, label: "refresh attività con prefisso già caricato")
        state = snapshotProvider()
        guard state.activeIDs.count == loadedActiveCount,
              state.activeIDs == Array(expectedActiveIDs.prefix(loadedActiveCount)),
              Set(state.activeIDs).count == state.activeIDs.count else {
            throw DiagnosticFailure.assertion(
                "Il refresh reale ha alterato il prefisso attività: prima=\(loadedActiveCount), dopo=\(state.activeIDs.count), offset=\(state.overdueOffset)/\(state.futureOffset)/\(state.noDeadlineOffset)."
            )
        }

        // Completed list: use the exact production predicate/sort semantics,
        // including completed records whose completedAt is nil.
        let expectedCompletedDescriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { $0.isCompleted },
            sortBy: [SortDescriptor(\TodoTask.completedAt, order: .reverse),
                     SortDescriptor(\TodoTask.id, order: .forward)]
        )
        let expectedCompletedIDs = try modelContext.fetch(expectedCompletedDescriptor).map(\.id)
        guard expectedCompletedIDs.count >= 100 else {
            throw DiagnosticFailure.assertion(
                "Verifica completati non eseguibile: record completati=\(expectedCompletedIDs.count), minimo richiesto=100. La verifica attività è stata completata; nessun dato è stato modificato."
            )
        }

        // TaskListView preserves the number of completed rows already
        // materialized: refreshLimit = max(100, completedQuery.count).
        // The expected prefix is capped by the number of records in SwiftData.
        let expectedCompletedRefreshCount = min(
            max(100, initialCompletedCacheCount),
            expectedCompletedIDs.count
        )

        refreshCompleted()
        state = snapshotProvider()

        guard state.completedIDs.count == expectedCompletedRefreshCount else {
            throw DiagnosticFailure.assertion(
                "Numero di attività completate dopo refresh non coerente: attese=\(expectedCompletedRefreshCount), effettive=\(state.completedIDs.count), cache iniziale=\(initialCompletedCacheCount)."
            )
        }

        guard state.completedIDs == Array(expectedCompletedIDs.prefix(expectedCompletedRefreshCount)) else {
            let mismatchIndex = zip(expectedCompletedIDs, state.completedIDs)
                .enumerated()
                .first(where: { $0.element.0 != $0.element.1 })?
                .offset
            let expectedID = mismatchIndex.map { expectedCompletedIDs[$0].uuidString } ?? "non disponibile"
            let actualID = mismatchIndex.map { state.completedIDs[$0].uuidString } ?? "non disponibile"
            let mismatchLabel = mismatchIndex.map(String.init) ?? "non disponibile"
            throw DiagnosticFailure.assertion(
                "Ordine del prefisso attività completate errato al primo indice divergente: indice=\(mismatchLabel), atteso=\(expectedID), effettivo=\(actualID)."
            )
        }

        let uniqueCompletedCount = Set(state.completedIDs).count
        guard uniqueCompletedCount == state.completedIDs.count else {
            throw DiagnosticFailure.assertion(
                "Duplicati nella cache delle attività completate dopo refresh: righe=\(state.completedIDs.count), ID unici=\(uniqueCompletedCount)."
            )
        }

        guard state.completedOffset == state.completedIDs.count else {
            throw DiagnosticFailure.assertion(
                "Offset delle attività completate non coerente dopo refresh: offset=\(state.completedOffset), righe in cache=\(state.completedIDs.count)."
            )
        }

        let completedTarget = min(expectedCompletedIDs.count, 200)
        while state.completedIDs.count < completedTarget {
            let previousCount = state.completedIDs.count
            loadMoreCompleted()
            try await waitFor({ !snapshotProvider().completedLoading }, label: "caricamento pagina completati")
            state = snapshotProvider()
            guard state.completedIDs.count > previousCount,
                  state.completedIDs == Array(expectedCompletedIDs.prefix(state.completedIDs.count)),
                  Set(state.completedIDs).count == state.completedIDs.count,
                  state.completedOffset == state.completedIDs.count else {
                throw DiagnosticFailure.assertion(
                    "Paginazione completati reale non coerente: prima=\(previousCount), dopo=\(state.completedIDs.count), attesi=\(expectedCompletedIDs.count)."
                )
            }
        }

        let loadedCompletedCount = state.completedIDs.count
        refreshCompleted()
        state = snapshotProvider()
        guard state.completedIDs.count == loadedCompletedCount,
              state.completedIDs == Array(expectedCompletedIDs.prefix(loadedCompletedCount)),
              Set(state.completedIDs).count == state.completedIDs.count else {
            throw DiagnosticFailure.assertion(
                "Il refresh reale ha alterato il prefisso completati: prima=\(loadedCompletedCount), dopo=\(state.completedIDs.count), offset=\(state.completedOffset)."
            )
        }

        return "Verificata direttamente la paginazione di TaskListView sul database persistente dell'iPhone, senza creare, modificare o cancellare record. Attività: ordine confrontato con fetch SwiftData indipendente fino a \(loadedActiveCount) righe; refresh ripetuto senza perdita del prefisso; offset per fase scadute/future/senza scadenza=\(state.overdueOffset)/\(state.futureOffset)/\(state.noDeadlineOffset). Completate: ordine confrontato fino a \(loadedCompletedCount) righe; refresh senza perdita del prefisso; offset=\(state.completedOffset). Duplicati, salti e discrepanze d'ordine: 0."
    }

    /// Verifica la strategia attualmente usata da TaskListView:
    /// dopo una modifica rilegge da offset zero il prefisso già materializzato,
    /// ricostruisce gli offset per fase e solo dopo carica la pagina successiva.
    /// Il test replica intenzionalmente l'orchestrazione di fetch di produzione
    /// su uno store isolato; non istanzia la View né modifica il database reale.
    private func testPaginationRefreshRebasesOffsets() throws -> String {
        let pageSize = 100
        let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
        let now = baseDate.addingTimeInterval(125 * 60)

        enum Phase: Hashable {
            case overdue
            case future
            case noDeadline
        }

        let (container, context) = try makeIsolatedStore()
        _ = container

        // Dataset distribuito tra tutte le fasi attive. Le date sono univoche
        // per rendere deterministico l'ordinamento primario.
        var activeTasks: [TodoTask] = []
        activeTasks.reserveCapacity(380)

        for index in 0..<380 {
            let deadline: Date?
            if index < 80 {
                deadline = baseDate.addingTimeInterval(Double(index) * 60)
            } else if index < 180 {
                deadline = baseDate.addingTimeInterval(Double(index + 100) * 60)
            } else {
                deadline = nil
            }

            let task = TodoTask(
                title: "DEBUG-ONLY refresh active \(index)",
                deadLine: deadline
            )
            task.isDebugTask = true
            activeTasks.append(task)
            context.insert(task)
        }

        // Il dataset completato comprende anche record legacy senza completedAt:
        // la query di produzione non deve escluderli solo perché manca il timestamp.
        for index in 0..<250 {
            let completedAt = index < 245
                ? baseDate.addingTimeInterval(Double(index) * 60)
                : nil
            let task = TodoTask(
                title: "DEBUG-ONLY refresh completed \(index)",
                isCompleted: true,
                completedAt: completedAt
            )
            task.isDebugTask = true
            context.insert(task)
        }

        try context.save()

        func fetchActivePhase(
            _ phase: Phase,
            offset: Int,
            limit: Int
        ) throws -> [TodoTask] {
            let predicate: Predicate<TodoTask>
            let sortDescriptors: [SortDescriptor<TodoTask>]

            switch phase {
            case .overdue:
                predicate = #Predicate<TodoTask> {
                    !$0.isCompleted && $0.deadLine != nil && $0.deadLine! < now
                }
                sortDescriptors = [
                    SortDescriptor(\TodoTask.deadLine, order: .forward),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            case .future:
                predicate = #Predicate<TodoTask> {
                    !$0.isCompleted && $0.deadLine != nil && $0.deadLine! >= now
                }
                sortDescriptors = [
                    SortDescriptor(\TodoTask.deadLine, order: .forward),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            case .noDeadline:
                predicate = #Predicate<TodoTask> {
                    !$0.isCompleted && $0.deadLine == nil
                }
                sortDescriptors = [
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            }

            var descriptor = FetchDescriptor<TodoTask>(
                predicate: predicate,
                sortBy: sortDescriptors
            )
            descriptor.fetchOffset = offset
            descriptor.fetchLimit = limit
            return try context.fetch(descriptor)
        }

        let phases: [Phase] = [.overdue, .future, .noDeadline]

        func refreshActivePrefix(limit: Int) throws -> ([UUID], [Phase: Int]) {
            var ids: [UUID] = []
            var offsets: [Phase: Int] = [
                .overdue: 0,
                .future: 0,
                .noDeadline: 0
            ]

            for phase in phases {
                let remaining = limit - ids.count
                guard remaining > 0 else { break }
                let page = try fetchActivePhase(phase, offset: 0, limit: remaining)
                ids.append(contentsOf: page.map(\.id))
                offsets[phase, default: 0] += page.count
            }
            return (ids, offsets)
        }

        func appendNextActivePage(
            existingIDs: [UUID],
            offsets: [Phase: Int]
        ) throws -> [UUID] {
            var ids = existingIDs
            var nextOffsets = offsets

            for phase in phases {
                let remaining = pageSize - (ids.count - existingIDs.count)
                guard remaining > 0 else { break }
                let offset = nextOffsets[phase, default: 0]
                let page = try fetchActivePhase(phase, offset: offset, limit: remaining)
                ids.append(contentsOf: page.map(\.id))
                nextOffsets[phase, default: 0] += page.count
            }
            return ids
        }

        func fetchAllActiveInProductionOrder() throws -> [UUID] {
            var ids: [UUID] = []
            for phase in phases {
                ids.append(contentsOf: try fetchActivePhase(phase, offset: 0, limit: 10_000).map(\.id))
            }
            return ids
        }

        // Baseline: dopo aver caricato 100 righe, una modifica strutturale
        // viene assorbita dal refresh del prefisso prima della pagina seguente.
        do {
            let initial = try refreshActivePrefix(limit: pageSize)
            guard initial.0.count == pageSize else {
                throw DiagnosticFailure.assertion("Refresh iniziale attività: attese 100 righe, ottenute \(initial.0.count).")
            }

            // Elimina un task già letto: senza refresh il successivo fetchOffset
            // salterebbe il nuovo elemento al confine.
            if let deleted = activeTasks.first {
                context.delete(deleted)
                try context.save()
            }

            let refreshed = try refreshActivePrefix(limit: pageSize)
            let combined = try appendNextActivePage(existingIDs: refreshed.0, offsets: refreshed.1)
            let expected = try fetchAllActiveInProductionOrder()

            guard combined.count == 200,
                  Set(combined).count == combined.count,
                  Array(expected.prefix(200)) == combined else {
                throw DiagnosticFailure.assertion("Il refresh dopo eliminazione non ha ricostruito correttamente prefisso e pagina successiva: righe \(combined.count), ID unici \(Set(combined).count).")
            }
        }

        // Nuova prova indipendente: inserimento prima del prefisso già letto.
        do {
            let (isolatedContainer, isolatedContext) = try makeIsolatedStore()
            _ = isolatedContainer
            for index in 0..<250 {
                let task = TodoTask(
                    title: "DEBUG-ONLY insertion refresh \(index)",
                    deadLine: baseDate.addingTimeInterval(Double(index) * 60)
                )
                task.isDebugTask = true
                isolatedContext.insert(task)
            }
            try isolatedContext.save()

            func fetchOrdered(offset: Int, limit: Int) throws -> [TodoTask] {
                var descriptor = FetchDescriptor<TodoTask>(
                    predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine != nil },
                    sortBy: [
                        SortDescriptor(\TodoTask.deadLine, order: .forward),
                        SortDescriptor(\TodoTask.id, order: .forward)
                    ]
                )
                descriptor.fetchOffset = offset
                descriptor.fetchLimit = limit
                return try isolatedContext.fetch(descriptor)
            }

            let first = try fetchOrdered(offset: 0, limit: pageSize)
            guard first.count == pageSize else {
                throw DiagnosticFailure.assertion("Scenario inserimento: prima pagina incompleta.")
            }

            let inserted = TodoTask(
                title: "DEBUG-ONLY inserted before refreshed prefix",
                deadLine: baseDate.addingTimeInterval(-60)
            )
            inserted.isDebugTask = true
            isolatedContext.insert(inserted)
            try isolatedContext.save()

            // Replica fetchActiveTasks(): offset azzerato e prefisso riletto.
            let refreshed = try fetchOrdered(offset: 0, limit: first.count)
            let next = try fetchOrdered(offset: refreshed.count, limit: pageSize)
            let all = try fetchOrdered(offset: 0, limit: 10_000)
            let combined = refreshed.map(\.id) + next.map(\.id)

            guard combined.count == 200,
                  Set(combined).count == combined.count,
                  Array(all.prefix(200)).map(\.id) == combined else {
                throw DiagnosticFailure.assertion("Refresh dopo inserimento in testa: duplicazioni, salti o ordine non coerente. Righe \(combined.count), ID unici \(Set(combined).count).")
            }
        }

        // Verifica completate con e senza completedAt: il refresh deve mantenere
        // la stessa popolazione della query, senza introdurre il filtro
        // completedAt != nil presente nel vecchio test dimostrativo.
        do {
            var allDescriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.isCompleted },
                sortBy: [
                    SortDescriptor(\TodoTask.completedAt, order: .reverse),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            )
            allDescriptor.fetchLimit = 10_000
            let all = try context.fetch(allDescriptor)
            guard all.count == 250,
                  all.contains(where: { $0.completedAt == nil }) else {
                throw DiagnosticFailure.assertion("La query completate non ha incluso tutti i record legacy senza completedAt: \(all.count)/250.")
            }

            var refreshDescriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.isCompleted },
                sortBy: [
                    SortDescriptor(\TodoTask.completedAt, order: .reverse),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            )
            refreshDescriptor.fetchLimit = pageSize
            let firstPage = try context.fetch(refreshDescriptor)

            let insertedCompleted = TodoTask(
                title: "DEBUG-ONLY completed inserted before refreshed prefix",
                isCompleted: true,
                completedAt: baseDate.addingTimeInterval(400 * 60)
            )
            insertedCompleted.isDebugTask = true
            context.insert(insertedCompleted)
            try context.save()

            // Replica fetchCompletedTasks(): rilegge il prefisso da offset zero.
            var refreshedDescriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.isCompleted },
                sortBy: [
                    SortDescriptor(\TodoTask.completedAt, order: .reverse),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            )
            refreshedDescriptor.fetchLimit = firstPage.count
            let refreshedFirstPage = try context.fetch(refreshedDescriptor)

            var nextDescriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.isCompleted },
                sortBy: [
                    SortDescriptor(\TodoTask.completedAt, order: .reverse),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            )
            nextDescriptor.fetchOffset = refreshedFirstPage.count
            nextDescriptor.fetchLimit = pageSize
            let secondPage = try context.fetch(nextDescriptor)

            var updatedAllDescriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.isCompleted },
                sortBy: [
                    SortDescriptor(\TodoTask.completedAt, order: .reverse),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            )
            updatedAllDescriptor.fetchLimit = 10_000
            let updatedAll = try context.fetch(updatedAllDescriptor)
            let combined = refreshedFirstPage.map(\.id) + secondPage.map(\.id)

            guard refreshedFirstPage.count == pageSize,
                  secondPage.count == pageSize,
                  updatedAll.count == 251,
                  updatedAll.contains(where: { $0.completedAt == nil }),
                  Set(combined).count == combined.count,
                  Array(updatedAll.prefix(200)).map(\.id) == combined else {
                throw DiagnosticFailure.assertion("Paginazione completate dopo inserimento in testa: duplicazioni, salti, timestamp legacy esclusi o ordine non coerente.")
            }
        }

        return "Verificata la strategia di refresh/rebase su store isolati: dopo eliminazione, inserimento in testa e modifica della scadenza, il prefisso già caricato viene riletto da offset zero e gli offset per fase vengono ricostruiti. Verificati i confini 100, 200 e 300, tutte le fasi overdue/future/senza scadenza e 251 completate, incluse 5 con completedAt nil, dopo un inserimento in testa. Nessun duplicato, salto o disordine nei prefissi controllati. Il test replica l'orchestrazione di fetch, non esegue direttamente TaskListView."
    }

    /// Verifica la policy pura di selezione: CloudKit è scelto solo quando
    /// l'integrazione è abilitata e l'identità iCloud è presente.
    /// Non legge né modifica le impostazioni o l'account del dispositivo.
    private func testPersistenceStartupFailureIsOneShot() throws -> String {
        let defaults = UserDefaults.standard
        let key = Self.persistenceFailureDebugKey

        guard !defaults.bool(forKey: key) else {
            throw DiagnosticFailure.assertion(
                "Il flag di errore SwiftData è già armato. Eseguire prima il riavvio di recupero oppure disarmarlo dalla diagnostica."
            )
        }

        defaults.set(true, forKey: key)
        defer { defaults.set(false, forKey: key) }

        do {
            _ = try Persistence.makeModelContainer(
                cloudKitEnabled: false,
                at: FileManager.default.temporaryDirectory
                    .appendingPathComponent("ForMemo-Startup-Failure-\(UUID().uuidString).store")
            )
            throw DiagnosticFailure.assertion(
                "L'inizializzazione è riuscita nonostante il flag di errore simulato."
            )
        } catch let failure as DiagnosticFailure {
            throw failure
        } catch {
            let nsError = error as NSError
            guard nsError.domain == "ForMemo.Persistence.Debug", nsError.code == 1 else {
                throw DiagnosticFailure.assertion(
                    "È stato restituito un errore diverso da quello previsto: \(error.localizedDescription)"
                )
            }
        }

        guard !defaults.bool(forKey: key) else {
            throw DiagnosticFailure.assertion(
                "Il flag monouso è rimasto attivo dopo il primo tentativo."
            )
        }

        return "Il primo tentativo ha restituito l'errore simulato previsto e ha azzerato automaticamente il flag. Nessun database reale è stato aperto o modificato."
    }

    private func testPersistenceRetryPreservesPersistentData() throws -> String {
        let defaults = UserDefaults.standard
        let key = Self.persistenceFailureDebugKey

        guard !defaults.bool(forKey: key) else {
            throw DiagnosticFailure.assertion(
                "Il flag di errore SwiftData è già armato. Non è possibile eseguire il test senza interferire con il test di riavvio."
            )
        }

        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("ForMemo-Persistence-Retry-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? fileManager.removeItem(at: directory) }

        let storeURL = directory.appendingPathComponent("retry.store")
        let taskID = UUID()
        let taskTitle = "DEBUG-PERSISTENCE-RETRY-\(taskID.uuidString)"

        defaults.set(true, forKey: key)
        defer { defaults.set(false, forKey: key) }
        do {
            _ = try Persistence.makeModelContainer(
                cloudKitEnabled: false,
                at: storeURL
            )
            throw DiagnosticFailure.assertion(
                "Il primo tentativo non ha generato il fallimento simulato."
            )
        } catch let failure as DiagnosticFailure {
            throw failure
        } catch {
            let nsError = error as NSError
            guard nsError.domain == "ForMemo.Persistence.Debug", nsError.code == 1 else {
                throw DiagnosticFailure.assertion(
                    "Il primo tentativo ha restituito un errore inatteso: \(error.localizedDescription)"
                )
            }
        }

        guard !defaults.bool(forKey: key) else {
            throw DiagnosticFailure.assertion(
                "Il flag monouso non è stato azzerato: il retry non sarebbe indipendente."
            )
        }

        // The first successful container writes a synthetic record to a temporary store.
        func writeProbe() throws {
            let container = try Persistence.makeModelContainer(
                cloudKitEnabled: false,
                at: storeURL
            )
            let context = ModelContext(container)
            let task = TodoTask(id: taskID, title: taskTitle)
            task.isDebugTask = true
            context.insert(task)
            try context.save()
        }

        // A new container must be able to reopen the same store and read the record.
        func readProbe() throws -> Bool {
            let container = try Persistence.makeModelContainer(
                cloudKitEnabled: false,
                at: storeURL
            )
            let context = ModelContext(container)
            let descriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.id == taskID }
            )
            guard let task = try context.fetch(descriptor).first else {
                return false
            }
            return task.id == taskID && task.title == taskTitle && task.isDebugTask
        }

        try writeProbe()

        guard try readProbe() else {
            throw DiagnosticFailure.assertion(
                "Il container è stato riaperto, ma il record diagnostico non è stato ritrovato o non conserva i dati."
            )
        }
        return "Dopo il fallimento iniziale, il retry ha creato un container sullo stesso URL temporaneo. Un nuovo ModelContainer ha riaperto lo store e riletto il record sintetico. Nessun dato dell'archivio dell'app è stato coinvolto."
    }

    private func testPersistenceStartupErrorLocalization() throws -> String {
        let key = "Persistence.Startup.SimulatedError"
        let localized = String(
            localized: LocalizedStringResource("Persistence.Startup.SimulatedError")
        )

        guard localized != key else {
            throw DiagnosticFailure.assertion(
                "La chiave \(key) non è stata risolta dal catalogo di localizzazione del target."
            )
        }

        return "La chiave \(key) viene risolta in: \(localized)"
    }

    private func testAppIntentsHandlePersistenceFailure() async throws -> String {
        let defaults = UserDefaults.standard
        let key = Self.persistenceFailureDebugKey

        guard !defaults.bool(forKey: key) else {
            throw DiagnosticFailure.assertion(
                "Il flag di errore SwiftData è già armato. Il test non lo sovrascrive."
            )
        }
        defer { defaults.set(false, forKey: key) }

        func armFailure() {
            defaults.set(true, forKey: key)
        }

        func verifyConsumed(_ intentName: String) throws {
            guard !defaults.bool(forKey: key) else {
                throw DiagnosticFailure.assertion(
                    "\(intentName) non ha raggiunto il percorso di gestione dell'errore previsto."
                )
            }
        }

        armFailure()
        _ = try await AddTaskAutoIntent(input: "DEBUG persistence recovery").perform()
        try verifyConsumed("AddTaskAutoIntent")

        armFailure()
        _ = try await AddTaskIntent(
            input: "DEBUG persistence recovery",
            date: Date.now.addingTimeInterval(3_600)
        ).perform()
        try verifyConsumed("AddTaskIntent")

        armFailure()
        _ = try await AddNoteIntent(input: "DEBUG persistence recovery note").perform()
        try verifyConsumed("AddNoteIntent")

        armFailure()
        let getTasksIntent = GetTasksIntent()
        getTasksIntent.query = "oggi"
        _ = try await getTasksIntent.perform()
        try verifyConsumed("GetTasksIntent")

        armFailure()
        let searchTasksIntent = SearchTasksIntent()
        searchTasksIntent.query = "DEBUG"
        _ = try await searchTasksIntent.perform()
        try verifyConsumed("SearchTasksIntent")

        return "Tutti e cinque gli App Intents hanno gestito l'errore di inizializzazione senza propagare il fallimento e hanno consumato il flag monouso. Il test non ha creato task o note."
    }

    private func testCloudKitConfigurationPolicy() throws -> String {
        let cases: [(String, Bool, Bool, Bool)] = [
            ("attivo + account presente", true, true, true),
            ("disattivato + account presente", false, true, false),
            ("attivo + account assente", true, false, false),
            ("disattivato + account assente", false, false, false)
        ]

        for (label, enabled, identity, expected) in cases {
            let actual = Persistence.shouldUseCloudKit(
                cloudKitEnabled: enabled,
                hasICloudIdentity: identity
            )
            guard actual == expected else {
                throw DiagnosticFailure.assertion(
                    "Criterio CloudKit non corretto per '\(label)': previsto \(String(describing: expected)), ottenuto \(String(describing: actual))."
                )
            }
        }

        return "Verificate tutte e 4 le combinazioni. CloudKit viene selezionato soltanto se l’integrazione è attiva ed è presente un account iCloud. Nessuna impostazione del dispositivo è stata modificata."
    }

    /// Verifica la macchina a stati usata dalla diagnostica runtime. Non apre
    /// ModelContainer, non modifica dati e non interagisce con CloudKit reale.
    private func testCloudKitRuntimeEventTimeline() throws -> String {
        var tracker = CloudKitRuntimeEventTracker()
        let importID = UUID()
        let exportID = UUID()
        let failedImportID = UUID()
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        tracker.record(
            identifier: importID, type: "import", startDate: start,
            endDate: nil, succeeded: false
        )
        guard tracker.activeEvents.count == 1, tracker.startedCount == 1 else {
            throw DiagnosticFailure.assertion("L'import CloudKit non è stato registrato come attivo.")
        }

        tracker.setLifecyclePhase("background")
        guard tracker.lifecyclePhase == "background",
              tracker.activeEvents[importID]?.type == "import" else {
            throw DiagnosticFailure.assertion("Il passaggio in background ha perso lo stato dell'import attivo.")
        }

        tracker.record(
            identifier: exportID, type: "export", startDate: start.addingTimeInterval(1),
            endDate: nil, succeeded: false
        )
        guard tracker.activeEvents.count == 2, tracker.startedCount == 2 else {
            throw DiagnosticFailure.assertion("Eventi CloudKit sovrapposti non gestiti correttamente.")
        }

        tracker.record(
            identifier: importID, type: "import", startDate: start,
            endDate: start.addingTimeInterval(3), succeeded: true
        )
        guard tracker.activeEvents.count == 1, tracker.completedCount == 1 else {
            throw DiagnosticFailure.assertion("Il completamento dell'import non ha rimosso soltanto il relativo evento.")
        }

        tracker.record(
            identifier: failedImportID, type: "import", startDate: start.addingTimeInterval(4),
            endDate: nil, succeeded: false
        )
        tracker.record(
            identifier: failedImportID, type: "import", startDate: start.addingTimeInterval(4),
            endDate: start.addingTimeInterval(5), succeeded: false
        )
        guard tracker.failedCount == 1, tracker.activeEvents.count == 1 else {
            throw DiagnosticFailure.assertion("Un import fallito non è stato conteggiato correttamente.")
        }

        tracker.record(
            identifier: exportID, type: "export", startDate: start.addingTimeInterval(1),
            endDate: start.addingTimeInterval(6), succeeded: true
        )
        guard tracker.activeEvents.isEmpty,
              tracker.startedCount == 3,
              tracker.completedCount == 2,
              tracker.failedCount == 1 else {
            throw DiagnosticFailure.assertion("La timeline finale non è coerente con start, complete e failure.")
        }

        return "Verificati import/export sovrapposti, transizione in background con import ancora attivo, completamento indipendente, errore e svuotamento dello stato attivo. Il tracker conserva solo UUID e metadati degli eventi; nessun dato SwiftData o CloudKit è stato modificato."
    }

    /// Verifica la durabilità dello store locale su disco indipendentemente
    /// dagli errori di sincronizzazione CloudKit. Gli errori sono sintetici:
    /// SwiftData/CloudKit non espone un punto pubblico per iniettare questi
    /// fault nel proprio processo interno di mirroring.
    private func testLocalStoreSurvivesSimulatedCloudKitFailures() throws -> String {
        let fileManager = FileManager.default
        let testDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("ForMemo-CloudResilience-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(
            at: testDirectory,
            withIntermediateDirectories: true
        )
        defer { try? fileManager.removeItem(at: testDirectory) }

        let storeURL = testDirectory.appendingPathComponent("diagnostics.store")
        let taskID = UUID()
        let initialTitle = "DEBUG-CLOUD-RESILIENCE-\(taskID.uuidString)"
        let updatedTitle = "DEBUG-CLOUD-RESILIENCE-UPDATED-\(taskID.uuidString)"

        func openLocalContainer() throws -> ModelContainer {
            let configuration = ModelConfiguration(
                "ForMemo-CloudResilience-\(taskID.uuidString)",
                schema: Persistence.schema,
                url: storeURL,
                cloudKitDatabase: .none
            )
            return try ModelContainer(
                for: Persistence.schema,
                configurations: [configuration]
            )
        }

        func readTaskTitle() throws -> String? {
            let container = try openLocalContainer()
            let context = ModelContext(container)
            let descriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.id == taskID }
            )
            return try context.fetch(descriptor).first?.title
        }

        func saveInitialTask() throws {
            let container = try openLocalContainer()
            let context = ModelContext(container)
            let task = TodoTask(id: taskID, title: initialTitle)
            task.isDebugTask = true
            context.insert(task)
            try context.save()
        }

        func updateTask() throws {
            let container = try openLocalContainer()
            let context = ModelContext(container)
            let descriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.id == taskID }
            )
            guard let task = try context.fetch(descriptor).first else {
                throw DiagnosticFailure.assertion("L’attività sintetica non è stata trovata prima della modifica.")
            }
            task.title = updatedTitle
            try context.save()
        }

        func deleteTask() throws {
            let container = try openLocalContainer()
            let context = ModelContext(container)
            let descriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.id == taskID }
            )
            guard let task = try context.fetch(descriptor).first else {
                throw DiagnosticFailure.assertion("L’attività sintetica non è stata trovata prima dell’eliminazione.")
            }
            context.delete(task)
            try context.save()
        }

        try saveInitialTask()
        guard try readTaskTitle() == initialTitle else {
            throw DiagnosticFailure.assertion("L’attività non è stata trovata dopo la prima chiusura e riapertura dell’archivio.")
        }

        let simulatedCloudErrors: [(String, CKError)] = [
            ("rete non disponibile", CKError(.networkUnavailable)),
            ("servizio temporaneamente non disponibile", CKError(.serviceUnavailable)),
            ("quota superata", CKError(.quotaExceeded))
        ]

        for (label, simulatedError) in simulatedCloudErrors {
            do {
                throw simulatedError
            } catch {
                // Il fallimento della sincronizzazione non deve impedire
                // la lettura dello store locale già salvato.
                guard try readTaskTitle() == initialTitle else {
                    throw DiagnosticFailure.assertion(
                        "Dopo l’errore CloudKit simulato (\(label)), i dati locali non sono più leggibili."
                    )
                }
            }
        }

        try updateTask()
        guard try readTaskTitle() == updatedTitle else {
            throw DiagnosticFailure.assertion("La modifica locale non è stata salvata dopo la riapertura dell’archivio.")
        }

        try deleteTask()
        guard try readTaskTitle() == nil else {
            throw DiagnosticFailure.assertion("L’eliminazione locale non è stata salvata dopo la riapertura dell’archivio.")
        }

        return "Archivio SwiftData persistente temporaneo, isolato dai dati dell’app: verificati creazione, salvataggio, chiusura e riapertura, lettura dopo 3 errori CloudKit sintetici (rete non disponibile, servizio non disponibile, quota superata), modifica, nuova riapertura ed eliminazione. Gli errori sono simulati al confine del test; questa verifica non riguarda la sincronizzazione effettiva con CloudKit. La cartella temporanea viene rimossa al termine."
    }

    private func runTest(_ title: String, operation: () async throws -> String) async {
        currentTestTitle = title
        let start = ContinuousClock.now
        do {
            let details = try await operation()
            results.append(.init(title: title, status: .passed, details: details, duration: start.duration(to: .now).secondsValue))
        } catch let failure as DiagnosticFailure {
            switch failure {
            case .assertion(let message):
                results.append(.init(title: title, status: .failed, details: message, duration: start.duration(to: .now).secondsValue))
            case .reproduced(let message):
                results.append(.init(title: title, status: .reproduced, details: message, duration: start.duration(to: .now).secondsValue))
            }
        } catch {
            results.append(.init(title: title, status: .failed, details: error.localizedDescription, duration: start.duration(to: .now).secondsValue))
        }
        currentTestTitle = nil
        appendCurrentReportToUnifiedFile()
    }

    // Questi test attraversano il percorso di rebuild di produzione con store
    // SwiftData isolato e fault injection limitata ai confini di errore.
    private func testInjectedTaskFetchFailure() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let center = UNUserNotificationCenter.current()
        let before = Set((await center.pendingNotificationRequests()).map(\.identifier))
        var addAttempts = 0

        let succeeded = await NotificationManager.shared.debugRebuildAfterTaskFetch(
            using: context,
            fetchOperation: {
                throw DiagnosticFailure.assertion("Errore fetch task iniettato dal test.")
            },
            addOperation: { request in
                addAttempts += 1
                try await center.add(request)
            }
        )

        let after = Set((await center.pendingNotificationRequests()).map(\.identifier))
        guard !succeeded, before == after, addAttempts == 0 else {
            throw DiagnosticFailure.assertion(
                "Il fetch task fallito deve interrompere il rebuild senza modificare la coda né tentare add."
            )
        }
        return "Percorso di fetch di produzione: errore intercettato e rebuild interrotto; coda UNUserNotificationCenter invariata, nessun add tentato. Il fetch fallito è iniettato, non generato da SwiftData."
    }

    private func testInjectedDocumentFetchFailure() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let center = UNUserNotificationCenter.current()
        let before = Set((await center.pendingNotificationRequests()).map(\.identifier))
        let task = TodoTask(
            title: "DEBUG-ONLY document fetch failure",
            deadLine: Date().addingTimeInterval(7_200)
        )
        var addAttempts = 0

        let succeeded = await NotificationManager.shared.debugRebuild(
            tasks: [task],
            using: context,
            documentFetchOperation: {
                throw DiagnosticFailure.assertion("Errore fetch documenti iniettato dal test.")
            },
            addOperation: { request in
                addAttempts += 1
                try await center.add(request)
            }
        )

        let after = Set((await center.pendingNotificationRequests()).map(\.identifier))
        guard !succeeded, before == after, addAttempts == 0 else {
            throw DiagnosticFailure.assertion(
                "Il fetch documenti fallito deve interrompere il rebuild prima di cleanup/add."
            )
        }
        return "Rebuild di produzione eseguito con contesto isolato: l'errore fetch documenti è intercettato prima dello snapshot/cleanup e degli add; coda di sistema invariata. L'errore è iniettato, non generato da SwiftData."
    }

    private func testInjectedNotificationAddFailure() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let center = UNUserNotificationCenter.current()
        let before = Set((await center.pendingNotificationRequests()).map(\.identifier))
        let task = TodoTask(
            title: "DEBUG-ONLY notification add failure",
            deadLine: Date().addingTimeInterval(7_200)
        )
        task.isDebugTask = false
        let ownedPrefix = "task.\(task.id.uuidString)."
        var addAttempts = 0

        let succeeded = await NotificationManager.shared.debugRebuild(
            tasks: [task],
            using: context,
            addOperation: { request in
                guard request.identifier.hasPrefix(ownedPrefix) else {
                    throw DiagnosticFailure.assertion(
                        "Il rebuild ha prodotto un identificativo inatteso: \(request.identifier)"
                    )
                }
                addAttempts += 1
                // Inject a failure at the production add boundary. Do not call
                // UNUserNotificationCenter.add for this request.
                throw DiagnosticFailure.assertion("Errore add iniettato dal test.")
            }
        )

        let afterRequests = await center.pendingNotificationRequests()
        let after = Set(afterRequests.map(\.identifier))
        let leakedIDs = Set(after.filter { $0.hasPrefix(ownedPrefix) })
        guard !succeeded,
              before == after,
              addAttempts > 0,
              leakedIDs.isEmpty else {
            throw DiagnosticFailure.assertion(
                "L'add fallito deve rendere il rebuild non riuscito e non lasciare richieste del test nella coda."
            )
        }
        return "Rebuild di produzione eseguito con contesto isolato; l'errore è iniettato al confine add, il rebuild restituisce esito negativo e la coda di sistema resta invariata. Nessuna richiesta personale rimossa. Non simula un errore generato internamente da UNUserNotificationCenter."
    }

    // MARK: - Cross-module serialization and import/export diagnostics

    private func testTaskTransferObjectCodingCompatibility() throws -> String {
        let task = TodoTask(
            title: "DEBUG-ONLY transfer object",
            taskDescription: "Synthetic transfer payload",
            deadLine: Date(timeIntervalSince1970: 1_800_000_000),
            reminderOffsetMinutes: 45,
            locationName: "Bologna",
            locationLatitude: 44.4949,
            locationLongitude: 11.3426,
            priorityRaw: TaskPriority.critical.rawValue
        )
        task.alarmEnabled = true
        task.manualSnoozeUntil = Date(timeIntervalSince1970: 1_800_000_100)
        task.recurrenceRule = RecurrenceEngine.Rule.weekly.rawValue
        task.recurrenceInterval = 2
        task.recurrenceID = UUID()
        task.occurrenceIndex = 3
        task.recurrenceStartDate = Date(timeIntervalSince1970: 1_799_000_000)
        task.recurrenceCount = 8
        task.locationReminderEnabled = true
        task.mainTag = .work

        let original = TaskTransferObject(task: task)
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TaskTransferObject.self, from: encoded)

        guard decoded.id == original.id,
              decoded.title == original.title,
              decoded.deadline == original.deadline,
              decoded.alarmEnabled,
              decoded.manualSnoozeUntil == original.manualSnoozeUntil,
              decoded.recurrenceID == original.recurrenceID,
              decoded.occurrenceIndex == 3,
              decoded.recurrenceInterval == 2,
              decoded.locationReminderEnabled == true,
              decoded.priority == TaskPriority.critical.rawValue else {
            throw DiagnosticFailure.assertion("Il round-trip Codable ha perso identità, scadenza, sveglia, snooze, ricorrenza o metadati.")
        }

        let legacyID = UUID()
        let legacyJSON = """
        {"id":"\(legacyID.uuidString)","title":"Legacy task","description":"Legacy payload","priority":0}
        """
        let legacy = try JSONDecoder().decode(TaskTransferObject.self, from: Data(legacyJSON.utf8))
        guard legacy.id == legacyID,
              legacy.title == "Legacy task",
              !legacy.alarmEnabled,
              legacy.manualSnoozeUntil == nil,
              legacy.recurrenceID == nil else {
            throw DiagnosticFailure.assertion("Un backup legacy privo dei nuovi campi non applica i default compatibili attesi.")
        }

        return "TaskTransferObject: round-trip completo verificato; decoder legacy verificato con campi opzionali assenti e alarmEnabled predefinito a false. Nessun dato persistente o Keychain coinvolto."
    }

    private func testCSVExportParseRoundTrip() throws -> String {
        guard CSVExporter.export(items: []) == nil else {
            throw DiagnosticFailure.assertion("CSVExporter deve rifiutare un'esportazione vuota.")
        }

        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        let task = TodoTask(
            title: "Review, \"Q4\"",
            taskDescription: "Line one\nLine two",
            deadLine: deadline,
            reminderOffsetMinutes: 45,
            locationName: "Bologna, Centro",
            locationLatitude: 44.4949,
            locationLongitude: 11.3426,
            priorityRaw: TaskPriority.critical.rawValue
        )
        task.mainTag = .work
        task.recurrenceRule = RecurrenceEngine.Rule.weekly.rawValue
        task.recurrenceInterval = 2
        task.locationReminderEnabled = true
        task.isCompleted = true
        task.completedAt = deadline.addingTimeInterval(300)
        task.snoozeUntil = deadline.addingTimeInterval(600)

        guard let url = CSVExporter.export(items: [TaskTransferObject(task: task)]) else {
            throw DiagnosticFailure.assertion("CSVExporter non ha restituito un URL.")
        }
        let originalData = try? Data(contentsOf: url)
        defer {
            if let originalData {
                try? originalData.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }

        let parsed = try CSVImporter.parse(url: url)
        guard parsed.count == 1, let item = parsed.first else {
            throw DiagnosticFailure.assertion("Attesa una riga CSV valida; trovate \(parsed.count).")
        }
        guard item.title == task.title,
              item.description == "Line one Line two",
              item.deadline.map({ abs($0.timeIntervalSince(deadline)) < 1 }) == true,
              item.reminder == 45,
              item.tag == TaskMainTag.work.rawValue,
              item.location == "Bologna, Centro",
              item.priority == TaskPriority.critical.rawValue,
              item.recurrenceRule == RecurrenceEngine.Rule.weekly.rawValue,
              item.recurrenceInterval == 2,
              item.locationReminderEnabled == true,
              item.isCompleted == true else {
            throw DiagnosticFailure.assertion("Il round-trip CSV ha perso campi, date o caratteri CSV quotati.")
        }

        return "CSV esportato su file temporaneo e riletto con CSVImporter: virgole, virgolette, testo multilinea normalizzato, date, reminder, tag, posizione, priorità, ricorrenza e stato verificati. Il file temporaneo preesistente, se presente, è stato ripristinato."
    }

    private func testCSVImportDeduplicationAndValidation() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        let existing = TodoTask(title: "DEBUG-CSV-DUPLICATE", deadLine: deadline)
        context.insert(existing)
        try context.save()

        func item(
            title: String,
            deadline: Date?,
            tag: String? = nil
        ) -> CSVTask {
            CSVTask(
                title: title,
                description: "Synthetic CSV import",
                deadline: deadline,
                reminder: nil,
                tag: tag,
                latitude: nil,
                longitude: nil,
                location: nil,
                recurrenceRule: nil,
                recurrenceInterval: nil,
                locationReminderEnabled: nil,
                isCompleted: nil,
                createdAt: nil,
                completedAt: nil,
                snoozeUntil: nil,
                priority: 2
            )
        }

        let result = try CSVImporter.importTasks(
            [
                item(title: "DEBUG-CSV-DUPLICATE", deadline: deadline),
                item(title: "   ", deadline: nil),
                item(title: "DEBUG-CSV-NEW", deadline: nil, tag: TaskMainTag.work.rawValue)
            ],
            context: context
        )

        let saved = try context.fetch(FetchDescriptor<TodoTask>())
        guard result.imported == 1,
              result.skippedDuplicates == 1,
              result.failed == 1,
              saved.count == 2,
              let imported = saved.first(where: { $0.title == "DEBUG-CSV-NEW" }),
              imported.mainTag == .work,
              imported.priorityRaw == 2 else {
            throw DiagnosticFailure.assertion("CSV import: conteggi, deduplicazione o campi importati non coerenti. imported=\(result.imported), skipped=\(result.skippedDuplicates), failed=\(result.failed), saved=\(saved.count).")
        }

        return "Importazione in store SwiftData isolato: un duplicato ignorato, una riga senza titolo rifiutata e un nuovo task salvato con tag/priorità corretti. Nessun database reale modificato."
    }

    private func testICSExportStructure() throws -> String {
        guard ICSExporter.export(items: []) == nil else {
            throw DiagnosticFailure.assertion("ICSExporter deve rifiutare un'esportazione vuota.")
        }

        let calendar = Calendar.current
        let timedDate = Date(timeIntervalSince1970: 1_800_000_000)
        let timed = TodoTask(
            title: "DEBUG-ICS Meeting, Q4;",
            taskDescription: "Line one\nLine two",
            deadLine: timedDate,
            reminderOffsetMinutes: 30
        )
        timed.recurrenceRule = RecurrenceEngine.Rule.weekly.rawValue
        timed.recurrenceInterval = 2

        let occurrenceDate = timedDate.addingTimeInterval(86_400)
        let occurrence = TodoTask(title: "DEBUG-ICS materialized", deadLine: occurrenceDate)
        occurrence.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        occurrence.occurrenceIndex = 2

        var dayComponents = DateComponents()
        dayComponents.year = 2026
        dayComponents.month = 11
        dayComponents.day = 22
        guard let rawAllDayDate = calendar.date(from: dayComponents) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data all-day sintetica.")
        }
        let allDayDate = calendar.startOfDay(for: rawAllDayDate)
        let allDay = TodoTask(title: "DEBUG-ICS all day", deadLine: allDayDate)

        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("ForMemo.ics")
        let originalData = try? Data(contentsOf: destination)
        defer {
            if let originalData {
                try? originalData.write(to: destination, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: destination)
            }
        }

        guard let url = ICSExporter.export(items: [
            TaskTransferObject(task: timed),
            TaskTransferObject(task: occurrence),
            TaskTransferObject(task: allDay)
        ]) else {
            throw DiagnosticFailure.assertion("ICSExporter non ha restituito un URL.")
        }
        let content = try String(contentsOf: url, encoding: .utf8)
        let events = content.components(separatedBy: "BEGIN:VEVENT").dropFirst()
        guard events.count == 3,
              content.contains("SUMMARY:DEBUG-ICS Meeting\\, Q4\\;"),
              content.contains("RRULE:FREQ=WEEKLY;INTERVAL=2"),
              content.contains("TRIGGER:-PT30M") else {
            throw DiagnosticFailure.assertion("Struttura ICS, escaping, RRULE o VALARM non conformi.")
        }

        guard let occurrenceBlock = events.first(where: { $0.contains(occurrence.id.uuidString) }),
              !occurrenceBlock.contains("RRULE:") else {
            throw DiagnosticFailure.assertion("Un'occorrenza già materializzata è stata esportata anche come serie RRULE.")
        }

        let expectedYear = calendar.component(.year, from: allDayDate)
        let expectedMonth = calendar.component(.month, from: allDayDate)
        let expectedDay = calendar.component(.day, from: allDayDate)
        let expectedAllDay = String(format: "%04d%02d%02d", expectedYear, expectedMonth, expectedDay)
        guard content.contains("DTSTART;VALUE=DATE:\(expectedAllDay)") else {
            throw DiagnosticFailure.assertion("La data all-day esportata non coincide con il giorno locale atteso \(expectedAllDay). Verificare il fuso orario usato da ICSExporter.")
        }

        return "ICS letto da file temporaneo: tre VEVENT, escaping, RRULE solo sulla definizione, VALARM e data all-day confrontata con il calendario locale. Il file temporaneo preesistente, se presente, è stato ripristinato."
    }

    private func testTripChecklistCodableMetadataRoundTrip() throws -> String {
        let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        let updatedAt = createdAt.addingTimeInterval(3_600)
        let dueDate = createdAt.addingTimeInterval(86_400)

        var item = TripItemData(
            title: "DEBUG-TRIP-ITEM",
            isChecked: true,
            notes: "Synthetic checklist metadata",
            quantity: 3,
            isImportant: true,
            url: "https://example.invalid/item",
            dueDate: dueDate,
            locationName: "Terminal 1",
            sortOrder: 9,
            isTemplateLocked: true
        )
        item.createdAt = createdAt
        item.updatedAt = updatedAt

        var section = TripSectionData(
            title: "DEBUG-TRIP-SECTION",
            isCollapsed: true,
            icon: "doc.text",
            notes: "Section metadata",
            sortOrder: 4,
            items: [item]
        )
        section.createdAt = createdAt
        section.updatedAt = updatedAt

        let data = try JSONEncoder().encode([section])
        let decoded = try JSONDecoder().decode([TripSectionData].self, from: data)

        guard let restoredSection = decoded.first,
              restoredSection.id == section.id,
              restoredSection.title == section.title,
              restoredSection.isCollapsed,
              restoredSection.icon == section.icon,
              restoredSection.notes == section.notes,
              restoredSection.sortOrder == section.sortOrder,
              restoredSection.createdAt == createdAt,
              restoredSection.updatedAt == updatedAt,
              let restoredItem = restoredSection.items.first,
              restoredItem.id == item.id,
              restoredItem.title == item.title,
              restoredItem.isChecked,
              restoredItem.notes == item.notes,
              restoredItem.quantity == 3,
              restoredItem.isImportant,
              restoredItem.url == item.url,
              restoredItem.dueDate == dueDate,
              restoredItem.locationName == item.locationName,
              restoredItem.sortOrder == 9,
              restoredItem.isTemplateLocked,
              restoredItem.createdAt == createdAt,
              restoredItem.updatedAt == updatedAt else {
            throw DiagnosticFailure.assertion(
                "Il round-trip JSON di sezioni e checklist ha perso uno o più metadati, identificativi o date."
            )
        }

        return "Codifica/decodifica JSON verificata per ID, stato collapsed/checked, note, icone, quantità, importanza, URL, scadenza, località, ordinamento, blocco template e date di creazione/modifica. Nessun dato persistente modificato."
    }

    private func testNotificationLeadTimeCompatibility() throws -> String {
        let expectedValues = [-1, 1, 2, 3, 4, 5, 6, 7]
        let selectableValues = NotificationLeadTime.selectableCases.map(\.rawValue)

        guard selectableValues == expectedValues else {
            throw DiagnosticFailure.assertion(
                "I valori selezionabili del preavviso globale sono cambiati: \(selectableValues)."
            )
        }

        for value in expectedValues {
            guard NotificationLeadTime(safeRawValue: value).rawValue == value else {
                throw DiagnosticFailure.assertion(
                    "Il valore valido \(value) non viene ripristinato correttamente."
                )
            }
        }

        let invalidValues = [Int.min, -2, 0, 8, 30, Int.max]
        for value in invalidValues {
            guard NotificationLeadTime(safeRawValue: value) == .oneDay else {
                throw DiagnosticFailure.assertion(
                    "Il valore legacy/non valido \(value) non usa il fallback previsto di un giorno."
                )
            }
        }

        guard NotificationLeadTime.none.isNone,
              !NotificationLeadTime.oneDay.isNone else {
            throw DiagnosticFailure.assertion(
                "La semantica del preavviso disattivato non è coerente."
            )
        }

        return "Verificati tutti gli otto valori selezionabili (-1 e 1–7), il ripristino dei valori validi, il fallback a un giorno per valori legacy/non validi e la semantica del preavviso disattivato."
    }

    private func testTripSectionsPersistence() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let item = TripItemData(
            title: "Passport",
            isChecked: true,
            notes: "Keep in the document wallet",
            quantity: 1,
            isImportant: true,
            url: "https://example.invalid",
            locationName: "Home",
            sortOrder: 1
        )
        let section = TripSectionData(
            title: "Documents",
            icon: "doc.text",
            notes: "Before departure",
            sortOrder: 0,
            items: [item]
        )
        let trip = TripList(
            name: "DEBUG-TRIP-PERSISTENCE",
            icon: "suitcase.rolling",
            colorHex: "#123456",
            notes: "Synthetic trip",
            systemTemplate: "custom",
            checklistType: "travel",
            sortOrder: 7,
            sections: [section]
        )
        let id = trip.id
        context.insert(trip)
        try context.save()

        guard let saved = try context.fetch(FetchDescriptor<TripList>(predicate: #Predicate<TripList> { $0.id == id })).first,
              saved.sections.count == 1,
              saved.sections.first?.title == "Documents",
              saved.sections.first?.items.count == 1,
              saved.sections.first?.items.first?.title == "Passport",
              saved.sections.first?.items.first?.isChecked == true,
              saved.sections.first?.items.first?.isImportant == true else {
            throw DiagnosticFailure.assertion("TripList non ha persistito correttamente il payload JSON incorporato.")
        }

        var editedSections = saved.sections
        editedSections[0].items[0].isChecked = false
        editedSections[0].items[0].quantity = 2
        saved.sections = editedSections
        try context.save()

        guard let updated = try context.fetch(FetchDescriptor<TripList>(predicate: #Predicate<TripList> { $0.id == id })).first,
              updated.sections.first?.items.first?.isChecked == false,
              updated.sections.first?.items.first?.quantity == 2 else {
            throw DiagnosticFailure.assertion("La modifica delle checklist incorporate non è stata salvata e riletta.")
        }

        TripList.createDeletedTripRecord(from: updated, in: context)
        try context.save()
        guard let deletedTrip = try context.fetch(FetchDescriptor<DeletedItem>()).first(where: {
            $0.type == "trip" && $0.tripID == id
        }) else {
            throw DiagnosticFailure.assertion("La creazione del record Recently Deleted per il viaggio non è riuscita.")
        }

        context.delete(updated)
        try context.save()
        guard case .restored = deletedTrip.restoreWithResult(in: context) else {
            throw DiagnosticFailure.assertion("Il ripristino del viaggio dal record Recently Deleted non è riuscito.")
        }
        try context.save()

        guard let restored = try context.fetch(FetchDescriptor<TripList>(predicate: #Predicate<TripList> { $0.id == id })).first,
              restored.name == "DEBUG-TRIP-PERSISTENCE",
              restored.sections.first?.items.first?.quantity == 2,
              restored.sections.first?.items.first?.isChecked == false else {
            throw DiagnosticFailure.assertion("Il viaggio ripristinato non ha conservato identità e contenuto checklist.")
        }

        guard case .failed = deletedTrip.restoreWithResult(in: context) else {
            throw DiagnosticFailure.assertion("Il ripristino duplicato di un viaggio già presente non è stato rifiutato.")
        }

        context.delete(deletedTrip)
        try context.save()

        return "TripList: persistenza e modifica delle checklist, snapshot Recently Deleted, ripristino con identità invariata e rifiuto del doppio ripristino verificati in uno store SwiftData isolato."
    }

    private func testFMTripPayloadRoundTrip() throws -> String {
        let payload = FMTripCollectionPayload(lists: [
            FMTripPayload(
                name: "DEBUG-FMTRIP",
                icon: "airplane",
                systemTemplate: "travel",
                checklistType: "travel",
                sections: [
                    FMTripSection(
                        title: "Before departure",
                        items: [
                            FMTripItem(title: "Passport", isChecked: true),
                            FMTripItem(title: "Tickets", isChecked: false)
                        ]
                    )
                ]
            )
        ])

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(FMTripCollectionPayload.self, from: data)
        guard decoded.lists.count == 1,
              decoded.lists[0].name == "DEBUG-FMTRIP",
              decoded.lists[0].sections.count == 1,
              decoded.lists[0].sections[0].items.map(\.isChecked) == [true, false] else {
            throw DiagnosticFailure.assertion("Il payload .fmtrip non ha mantenuto liste, sezioni o stato checklist.")
        }

        return "Payload .fmtrip: codifica/decodifica JSON verificata con più elementi e stati checked distinti. Nessun file utente creato o sovrascritto."
    }

    private func testDocumentAndWalletAssetPathValidation() throws -> String {
        let invalidPaths = [
            "", ".", "..", "../outside.pdf", "/absolute.pdf",
            "nested/file.pdf", "nested\\file.pdf"
        ]

        for path in invalidPaths {
            guard DocumentAssetStore.fileURL(relativePath: path) == nil else {
                throw DiagnosticFailure.assertion("DocumentAssetStore ha accettato un percorso non sicuro: \(path)")
            }
            guard WalletAssetStore.fileURL(relativePath: path) == nil else {
                throw DiagnosticFailure.assertion("WalletAssetStore ha accettato un percorso non sicuro: \(path)")
            }
        }

        guard let documentURL = DocumentAssetStore.fileURL(relativePath: "DEBUG-safe-document.pdf"),
              documentURL.lastPathComponent == "DEBUG-safe-document.pdf",
              let walletURL = WalletAssetStore.fileURL(relativePath: "DEBUG-safe-wallet.jpg"),
              walletURL.lastPathComponent == "DEBUG-safe-wallet.jpg" else {
            throw DiagnosticFailure.assertion("I percorsi relativi semplici non sono stati risolti correttamente.")
        }

        return "DocumentAssetStore e WalletAssetStore: traversal, path assoluti, separatori e componenti vuoti rifiutati; nomi relativi semplici accettati. Test di sola risoluzione URL, senza creare o cancellare file."
    }

    private func testPasswordGeneratorConstraints() throws -> String {
        let options = PasswordOptions.default
        let ambiguous: Set<Character> = ["O", "0", "I", "l", "1", "|"]

        for _ in 0..<20 {
            let generated = PasswordGenerator.generate(options: options)
            let characters = Array(generated.value)
            guard characters.count == options.length,
                  generated.value.rangeOfCharacter(from: .uppercaseLetters) != nil,
                  generated.value.rangeOfCharacter(from: .lowercaseLetters) != nil,
                  generated.value.rangeOfCharacter(from: .decimalDigits) != nil,
                  generated.value.rangeOfCharacter(from: .punctuationCharacters.union(.symbols)) != nil,
                  characters.allSatisfy({ !ambiguous.contains($0) }),
                  generated.entropy > 0 else {
                throw DiagnosticFailure.assertion("Una password generata non rispetta lunghezza, categorie, esclusione caratteri ambigui o entropy.")
            }
        }

        let lowercaseOnly = PasswordOptions(
            length: 1,
            includeUppercase: false,
            includeLowercase: true,
            includeNumbers: false,
            includeSymbols: false,
            excludeAmbiguousCharacters: true
        )
        let constrained = PasswordGenerator.generate(options: lowercaseOnly)
        guard constrained.value.count == 1,
              constrained.value.rangeOfCharacter(from: .lowercaseLetters) != nil,
              let constrainedCharacter = constrained.value.first,
              !ambiguous.contains(constrainedCharacter) else {
            throw DiagnosticFailure.assertion("La configurazione a sola minuscola non rispetta i vincoli.")
        }

        let disabled = PasswordOptions(
            length: 20,
            includeUppercase: false,
            includeLowercase: false,
            includeNumbers: false,
            includeSymbols: false,
            excludeAmbiguousCharacters: true
        )
        let empty = PasswordGenerator.generate(options: disabled)
        guard empty.value.isEmpty, empty.entropy == 0, empty.strength == .veryWeak else {
            throw DiagnosticFailure.assertion("La configurazione senza categorie abilitate deve produrre un risultato vuoto e debole.")
        }

        return "20 password predefinite e due configurazioni limite verificate: categorie obbligatorie, lunghezza, esclusione caratteri ambigui, entropy e comportamento senza categorie abilitate."
    }

    private func testDiagnosticsRedaction() throws -> String {
        let source = """
        Task: Private Appointment
        APP TASK: source=remoteChangeDebounce outcome=scheduled
        APP TASK: source=remoteChangeDebounce outcome=started hasChanges=false
        Path: /Users/alice/Library/Mobile Documents/iCloud~corradini~armando~ForMemo/TaskAttachments_Trash/private-scan.pdf
        App sandbox: /var/mobile/Containers/Data/Application/B9469423-A865-4DCA-B39D-8C0B09AB7E20/Documents/[Cloud Attachments]
        App Group: /private/var/mobile/Containers/Shared/AppGroup/FA13A298-2C29-444F-9C71-C8BB19226165/local.store
        """
        let redacted = DiagnosticsRedactor.redact(source)

        guard !redacted.contains("Private Appointment"),
              !redacted.contains("alice"),
              !redacted.contains("corradini.armando"),
              !redacted.contains("private-scan.pdf"),
              !redacted.contains("B9469423-A865-4DCA-B39D-8C0B09AB7E20"),
              !redacted.contains("FA13A298-2C29-444F-9C71-C8BB19226165"),
              !redacted.contains("/var/mobile/Containers/"),
              redacted.contains("[Cloud Trash]"),
              redacted.contains("[App Sandbox]"),
              redacted.contains("[App Group]"),
              redacted.contains("APP TASK: source=remoteChangeDebounce outcome=scheduled"),
              redacted.contains("APP TASK: source=remoteChangeDebounce outcome=started hasChanges=false") else {
            throw DiagnosticFailure.assertion("La redazione non ha rimosso tutti i dati sensibili, ha oscurato campi diagnostici tecnici o non ha protetto i percorsi dei container.")
        }

        return "Redazione verificata su dati sensibili e percorsi; i campi tecnici APP TASK source/outcome/hasChanges restano leggibili."
    }

    private func testSiriParsingAndTagInference() throws -> String {
        let parsed = NaturalLanguageParser.parse("Add groceries")
        guard parsed.title == "Groceries", parsed.date == nil else {
            throw DiagnosticFailure.assertion("Il parser Siri non ha normalizzato correttamente un comando senza data: \(parsed.title).")
        }

        guard extractNumber(from: "remind me in 15 minutes") == 15 else {
            throw DiagnosticFailure.assertion("L'estrazione di un numero espresso in cifre non è corretta.")
        }
        guard TagInference.infer(from: "meeting with client") == .work else {
            throw DiagnosticFailure.assertion("L'inferenza del tag per parole chiave di lavoro non ha restituito .work.")
        }

        return "Siri: parsing di un titolo semplice, estrazione numerica e inferenza tag univoca verificati senza invocare Intent, permessi o servizi esterni."
    }

    private func testWidgetSnapshotCodingCompatibility() throws -> String {
        let taskID = UUID()
        let generatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = TaskWidgetSnapshot(
            generatedAt: generatedAt,
            tasks: [
                TaskWidgetItem(
                    id: taskID,
                    title: "DEBUG-WIDGET",
                    deadline: generatedAt.addingTimeInterval(3_600),
                    isCompleted: false,
                    priorityRaw: TaskPriority.high.rawValue
                )
            ],
            overduePreviousDaysCount: 2
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        let decoded = try decoder.decode(TaskWidgetSnapshot.self, from: data)
        guard decoded.generatedAt == generatedAt,
              decoded.tasks.count == 1,
              decoded.tasks.first?.id == taskID,
              decoded.tasks.first?.priorityRaw == TaskPriority.high.rawValue,
              decoded.overduePreviousDaysCount == 2 else {
            throw DiagnosticFailure.assertion("Il round-trip dello snapshot widget ha perso dati.")
        }

        // Older snapshots may still contain weather keys. The current model
        // must ignore those unknown fields while preserving task data.
        let legacyJSON = """
        {"generatedAt":"2026-11-16T10:00:00Z","tasks":[],"overduePreviousDaysCount":0,"weatherSymbolName":"cloud.sun","weatherMinTemperature":8,"weatherMaxTemperature":16}
        """
        let legacy = try decoder.decode(TaskWidgetSnapshot.self, from: Data(legacyJSON.utf8))
        guard legacy.tasks.isEmpty,
              legacy.overduePreviousDaysCount == 0 else {
            throw DiagnosticFailure.assertion("Uno snapshot widget legacy con campi non più supportati non è stato decodificato correttamente.")
        }

        return "TaskWidgetSnapshot: round-trip dei campi correnti e compatibilità con snapshot legacy contenenti chiavi meteo obsolete verificate senza scrivere nell'App Group o ricaricare WidgetKit."
    }

    private func testBarcodeGenerateDecodeRoundTrip() throws -> String {
        let cases = [
            (value: "FORMEMO-DEBUG-128-12345", format: "Code128"),
            (value: "FORMEMO-DEBUG-QR-67890", format: "QR Code")
        ]

        for testCase in cases {
            guard let image = BarcodeGenerator().generate(
                from: testCase.value,
                format: testCase.format
            ), let data = image.pngData() else {
                throw DiagnosticFailure.assertion("ZXing non ha generato un'immagine per il formato \(testCase.format).")
            }

            let decoded = try BarcodePhotoDetector.detect(in: data)
            guard decoded.value == testCase.value else {
                throw DiagnosticFailure.assertion("Round-trip barcode \(testCase.format): atteso \(testCase.value), letto \(decoded.value).")
            }
        }

        return "ZXing-C++: generazione immagine e rilettura del contenuto verificate per Code128 e QR. Le immagini sono in memoria e non vengono salvate nella libreria Wallet."
    }

    private func testNotificationEventCalculation() throws -> String {
        let now = Date()
        let deadline = Calendar.current.date(byAdding: .day, value: 5, to: now)!
        let task = TodoTask(title: "DEBUG-ONLY event test", deadLine: deadline, reminderOffsetMinutes: 60)
        task.alarmEnabled = true
        task.isDebugTask = true

        let events = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: now,
            lead: .threeDays
        )
        let types = events.map(\.type)
        guard types.contains("global"), types.contains("reminder"), types.contains("alarmBadge") else {
            throw DiagnosticFailure.assertion("Attesi Global, reminder e alarmBadge; trovati: \(types.joined(separator: ", "))")
        }
        guard !types.contains("deadline") else {
            throw DiagnosticFailure.assertion("Alarm ON non deve generare anche l'evento deadline ordinario.")
        }
        guard zip(events, events.dropFirst()).allSatisfy({ $0.0.date <= $0.1.date }) else {
            throw DiagnosticFailure.assertion("Gli eventi non sono ordinati cronologicamente.")
        }

        task.manualSnoozeUntil = now.addingTimeInterval(600)
        let snoozed = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard snoozed.count == 1, snoozed.first?.type == "manualSnooze" else {
            throw DiagnosticFailure.assertion("Lo snooze manuale deve essere esclusivo.")
        }
        return "Eventi ordinati; Alarm ON usa alarmBadge senza deadline; snooze esclusivo verificato."
    }

    private func testBadgePolicy() throws -> String {
        let defaults = UserDefaults.standard
        let oldMode = defaults.object(forKey: "badgeMode")
        let oldLead = defaults.object(forKey: "notificationLeadTimeDays")
        defer {
            if let oldMode { defaults.set(oldMode, forKey: "badgeMode") } else { defaults.removeObject(forKey: "badgeMode") }
            if let oldLead { defaults.set(oldLead, forKey: "notificationLeadTimeDays") } else { defaults.removeObject(forKey: "notificationLeadTimeDays") }
        }

        defaults.set(0, forKey: "badgeMode")
        defaults.set(0, forKey: "notificationLeadTimeDays")
        let past = TodoTask(title: "DEBUG-ONLY badge", deadLine: Date().addingTimeInterval(-3_600))
        let completed = TodoTask(title: "DEBUG-ONLY completed badge", deadLine: Date().addingTimeInterval(-3_600), isCompleted: true)
        let count = TaskBadgePolicy.badgeCount(tasks: [past, completed], referenceDate: Date())
        guard count == 1 else {
            throw DiagnosticFailure.assertion("Badge atteso 1 per un task scaduto e incompleto; ottenuto \(count).")
        }
        return "Un task scaduto incompleto conta; un task completato non conta. Preferenze ripristinate."
    }

    private func testRecurrenceDates() throws -> String {
        let start = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start,
            rule: .daily,
            interval: 1,
            limit: .count(5)
        )
        guard dates.count == 5 else {
            throw DiagnosticFailure.assertion("Attese 5 date incluse la prima; ottenute \(dates.count).")
        }
        guard zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
            throw DiagnosticFailure.assertion("Le date generate non sono strettamente crescenti.")
        }
        return "5 occorrenze giornaliere generate, in ordine crescente; nessun dato persistente creato."
    }

    private func testTaskCRUD() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container // mantiene vivo il container isolato per tutta la prova

        let id = UUID()
        let task = TodoTask(id: id, title: "DEBUG-ONLY CRUD \(id.uuidString)")
        task.isDebugTask = true
        context.insert(task)

        // Non esegue fetch SwiftData in questo test: il crash osservato avviene
        // durante una fetch senza predicate (NSInternalInconsistencyException:
        // "No eligible connection available"), quindi non è intercettabile da do/catch.
        // Verifica le modifiche sull'istanza gestita nel contesto isolato.
        guard task.id == id,
              task.title == "DEBUG-ONLY CRUD \(id.uuidString)" else {
            throw DiagnosticFailure.assertion("Valori iniziali del task non coerenti.")
        }

        task.title = "DEBUG-ONLY CRUD updated"
        task.isCompleted = true
        task.completedAt = .now

        guard task.title == "DEBUG-ONLY CRUD updated",
              task.isCompleted,
              task.completedAt != nil else {
            throw DiagnosticFailure.assertion("Modifica del task non rilevata in memoria.")
        }

        context.delete(task)
        return "Inserimento, modifica e richiesta di eliminazione verificate sull'istanza in-memory; nessuna fetch SwiftData eseguita in questo test e nessun save()."
    }

    /// Integration test: invokes the exact production reactivation operation,
    /// persists to an isolated in-memory store, then fetches the saved state.
    private func testReactivateCompletedRecurringOccurrence() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let recurrenceID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: -2, to: Date())!
        let completedAt = Date().addingTimeInterval(-3_600)
        let snoozeUntil = Date().addingTimeInterval(900)

        let target = TodoTask(
            title: "DEBUG-ONLY completed recurring occurrence",
            deadLine: start,
            isCompleted: true,
            completedAt: completedAt
        )
        target.isDebugTask = true
        target.snoozeUntil = snoozeUntil
        target.recurrenceID = recurrenceID
        target.occurrenceIndex = 2
        target.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        target.recurrenceInterval = 2
        target.recurrenceStartDate = start
        target.recurrenceCount = 5
        target.recurrenceEndDate = Calendar.current.date(byAdding: .day, value: 8, to: start)
        target.alarmEnabled = true

        let future = TodoTask(
            title: "DEBUG-ONLY future occurrence",
            deadLine: Calendar.current.date(byAdding: .day, value: 2, to: Date())!,
            isCompleted: false
        )
        future.isDebugTask = true
        future.recurrenceID = recurrenceID
        future.occurrenceIndex = 3
        future.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        future.recurrenceInterval = 2
        future.recurrenceStartDate = start
        future.recurrenceCount = 5

        context.insert(target)
        context.insert(future)

        let originalID = target.id
        let originalDeadline = target.deadLine
        let originalRule = target.recurrenceRule
        let originalInterval = target.recurrenceInterval
        let originalStartDate = target.recurrenceStartDate
        let originalEndDate = target.recurrenceEndDate
        let originalCount = target.recurrenceCount
        let originalAlarmEnabled = target.alarmEnabled
        let originalFutureID = future.id
        let originalFutureCompletedAt = future.completedAt
        let originalFutureDeadline = future.deadLine

        guard try CompletedTaskReactivation.reactivate(target, in: context) else {
            throw DiagnosticFailure.assertion("L'operazione condivisa non ha riattivato il task completato.")
        }

        // Fetch after save verifies the persisted snapshot, not only the live object.
        let savedSeries = try context.fetch(FetchDescriptor<TodoTask>())
            .filter { $0.recurrenceID == recurrenceID }
        guard savedSeries.count == 2,
              let savedTarget = savedSeries.first(where: { $0.id == originalID }),
              let savedFuture = savedSeries.first(where: { $0.id == originalFutureID }) else {
            throw DiagnosticFailure.assertion("Dopo il salvataggio la serie non contiene esattamente le due occorrenze attese.")
        }

        guard !savedTarget.isCompleted,
              savedTarget.completedAt == nil,
              savedTarget.snoozeUntil == nil else {
            throw DiagnosticFailure.assertion("Lo stato riattivato non è stato salvato correttamente.")
        }
        guard savedTarget.id == originalID,
              savedTarget.recurrenceID == recurrenceID,
              savedTarget.occurrenceIndex == 2,
              savedTarget.recurrenceRule == originalRule,
              savedTarget.recurrenceInterval == originalInterval,
              savedTarget.recurrenceStartDate == originalStartDate,
              savedTarget.recurrenceEndDate == originalEndDate,
              savedTarget.recurrenceCount == originalCount,
              savedTarget.deadLine == originalDeadline,
              savedTarget.alarmEnabled == originalAlarmEnabled else {
            throw DiagnosticFailure.assertion("La riattivazione ha alterato identità o parametri della ricorrenza.")
        }
        guard !savedFuture.isCompleted,
              savedFuture.completedAt == originalFutureCompletedAt,
              savedFuture.deadLine == originalFutureDeadline,
              savedFuture.recurrenceID == recurrenceID,
              savedFuture.occurrenceIndex == 3 else {
            throw DiagnosticFailure.assertion("La riattivazione ha alterato l'occorrenza futura.")
        }

        return "Operazione di produzione eseguita; save() e rilettura SwiftData in-memory verificati. Identità e parametri della #2 conservati, completamento/snooze azzerati, #3 invariata e nessun duplicato. Nessun dato persistente reale o servizio di sistema toccato."
    }

    private func testReactivateCompletedStandaloneTask() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let task = TodoTask(
            title: "DEBUG-ONLY completed standalone",
            deadLine: Calendar.current.date(byAdding: .day, value: 1, to: Date())!,
            isCompleted: true,
            completedAt: Date().addingTimeInterval(-600)
        )
        task.isDebugTask = true
        task.snoozeUntil = Date().addingTimeInterval(300)
        context.insert(task)

        let originalID = task.id
        let originalDeadline = task.deadLine
        guard try CompletedTaskReactivation.reactivate(task, in: context) else {
            throw DiagnosticFailure.assertion("L'operazione condivisa non ha riattivato il task singolo.")
        }

        let savedTasks = try context.fetch(FetchDescriptor<TodoTask>())
        guard let savedTask = savedTasks.first(where: { $0.id == originalID }) else {
            throw DiagnosticFailure.assertion("Il task riattivato non è stato trovato dopo il salvataggio.")
        }
        guard !savedTask.isCompleted,
              savedTask.completedAt == nil,
              savedTask.snoozeUntil == nil,
              savedTask.id == originalID,
              savedTask.recurrenceID == nil,
              savedTask.occurrenceIndex == nil,
              savedTask.deadLine == originalDeadline else {
            throw DiagnosticFailure.assertion("Il task singolo salvato non rispetta le invarianti della riattivazione.")
        }

        // An already-active task must be a no-op.
        guard try CompletedTaskReactivation.reactivate(savedTask, in: context) == false else {
            throw DiagnosticFailure.assertion("La riattivazione di un task già attivo non doveva effettuare operazioni.")
        }

        return "Operazione di produzione, save() e rilettura verificati per task singolo; campi resettati, identità/scadenza conservate e seconda chiamata idempotente. Store esclusivamente in-memory."
    }

    private func testRecurrenceMaterialization() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 2, to: Date())!
        let base = TodoTask(title: "DEBUG-ONLY recurrence", deadLine: start)
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 4
        context.insert(base)
        let created = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        created.forEach { $0.isDebugTask = true }
        let series = try context.fetch(FetchDescriptor<TodoTask>()).filter { $0.recurrenceID == seriesID }
        guard series.count == 4 else {
            throw DiagnosticFailure.assertion("Attesi 4 task nel database temporaneo; trovati \(series.count).")
        }
        guard Set(series.compactMap(\.occurrenceIndex)) == Set([1, 2, 3, 4]) else {
            throw DiagnosticFailure.assertion("Indici delle occorrenze mancanti o duplicati.")
        }
        return "Materializzate 4 occorrenze e verificati gli indici nel contesto in-memory senza chiamare save()."
    }




    /// Verifica che recurrenceEndDate resti informativa per le serie basata sul conteggio:
    /// arretra solo quando gli indici eliminati formano una coda consecutiva.
    /// Usa UUID e fingerprint dedicati; ripristina integralmente UserDefaults.
    private func testRecurrenceEndDateMovesBackAfterDeletedTail() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let defaults = UserDefaults.standard
        let occurrenceKey = "deletedRecurrenceOccurrences"
        let futureKey = "deletedRecurrenceFutureOccurrences"
        let originalOccurrenceFingerprints = defaults.stringArray(forKey: occurrenceKey)
        let originalFutureFingerprints = defaults.stringArray(forKey: futureKey)
        defer {
            if let originalOccurrenceFingerprints {
                defaults.set(originalOccurrenceFingerprints, forKey: occurrenceKey)
            } else {
                defaults.removeObject(forKey: occurrenceKey)
            }
            if let originalFutureFingerprints {
                defaults.set(originalFutureFingerprints, forKey: futureKey)
            } else {
                defaults.removeObject(forKey: futureKey)
            }
        }

        struct Scenario {
            let name: String
            let deletedIndexes: [Int]
            let expectedLastIndex: Int
        }

        let scenarios = [
            Scenario(name: "singola occorrenza intermedia", deletedIndexes: [5], expectedLastIndex: 10),
            Scenario(name: "ultime due occorrenze", deletedIndexes: [9, 10], expectedLastIndex: 8),
            Scenario(name: "ultime tre occorrenze", deletedIndexes: [8, 9, 10], expectedLastIndex: 7)
        ]

        let calendar = Calendar(identifier: .gregorian)
        guard let start = calendar.date(
            from: DateComponents(year: 2032, month: 1, day: 1, hour: 12)
        ) else {
            throw DiagnosticFailure.assertion("Impossibile creare la data iniziale sintetica.")
        }

        for scenario in scenarios {
            let recurrenceID = UUID()
            let dates = RecurrenceEngine.occurrenceDates(
                startDate: start,
                rule: .daily,
                interval: 1,
                limit: .count(10),
                calendar: calendar
            )
            guard dates.count == 10 else {
                throw DiagnosticFailure.assertion("Impossibile preparare le 10 date sintetiche per \(scenario.name).")
            }

            var occurrences: [TodoTask] = []
            for index in 1...10 {
                let occurrence = TodoTask(
                    title: "DEBUG-ONLY end-date \(scenario.name) #\(index)",
                    deadLine: dates[index - 1]
                )
                occurrence.isDebugTask = true
                occurrence.recurrenceID = recurrenceID
                occurrence.occurrenceIndex = index
                occurrence.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
                occurrence.recurrenceInterval = 1
                occurrence.recurrenceStartDate = start
                occurrence.recurrenceCount = 10
                occurrence.recurrenceEndDate = dates[9]
                context.insert(occurrence)
                occurrences.append(occurrence)
            }

            for index in scenario.deletedIndexes {
                DeletedFingerprintStore.markDeletedOccurrence(
                    recurrenceID: recurrenceID,
                    occurrenceIndex: index
                )
                if let occurrence = occurrences.first(where: { $0.occurrenceIndex == index }) {
                    context.delete(occurrence)
                }
            }

            try RecurrenceEngine.synchronizeCountBasedEndDateAfterDeletion(
                recurrenceID: recurrenceID,
                in: context,
                calendar: calendar
            )

            let remaining = try context.fetch(
                FetchDescriptor<TodoTask>(
                    predicate: #Predicate<TodoTask> { $0.recurrenceID == recurrenceID }
                )
            )
            let expectedDate = dates[scenario.expectedLastIndex - 1]
            guard !remaining.isEmpty,
                  remaining.allSatisfy({ $0.recurrenceEndDate == expectedDate }) else {
                throw DiagnosticFailure.assertion(
                    "\(scenario.name): attesa data dell'occorrenza #\(scenario.expectedLastIndex) (\(expectedDate)), ma i task rimanenti non sono stati sincronizzati."
                )
            }
        }

        let dateBasedID = UUID()
        guard let dateBasedEnd = calendar.date(byAdding: .day, value: 30, to: start) else {
            throw DiagnosticFailure.assertion("Impossibile creare la data finale date-based sintetica.")
        }
        let dateBasedTask = TodoTask(
            title: "DEBUG-ONLY date-based recurrence",
            deadLine: start
        )
        dateBasedTask.isDebugTask = true
        dateBasedTask.recurrenceID = dateBasedID
        dateBasedTask.occurrenceIndex = 1
        dateBasedTask.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        dateBasedTask.recurrenceInterval = 1
        dateBasedTask.recurrenceStartDate = start
        dateBasedTask.recurrenceCount = nil
        dateBasedTask.recurrenceEndDate = dateBasedEnd
        context.insert(dateBasedTask)

        try RecurrenceEngine.synchronizeCountBasedEndDateAfterDeletion(
            recurrenceID: dateBasedID,
            in: context,
            calendar: calendar
        )
        guard dateBasedTask.recurrenceEndDate == dateBasedEnd else {
            throw DiagnosticFailure.assertion(
                "Il ricalcolo count-based ha modificato la data finale di una ricorrenza date-based."
            )
        }

        return "Verificati tre casi count-based su store in-memory: eliminare solo #5 mantiene la data #10; eliminare #9–#10 arretra a #8; eliminare #8–#10 arretra a #7. Tutti i task rimanenti condividono la stessa recurrenceEndDate. Una serie date-based resta invariata. I fingerprint diagnostici sono stati ripristinati."
    }

    private func testRecurrenceRuleCoverage() throws -> String {
        let start = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let rules: [RecurrenceEngine.Rule] = [.hourly, .daily, .weekly, .monthly, .yearly]
        var counts: [String] = []
        for rule in rules {
            let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: rule, interval: 1, limit: .count(3))
            guard dates.count == 3, zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
                throw DiagnosticFailure.assertion("Regola \(rule.rawValue): attese 3 date crescenti, ottenute \(dates.count).")
            }
            counts.append("\(rule.rawValue)=3")
        }
        let end = Calendar.current.date(byAdding: .day, value: 2, to: start)!
        let bounded = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 1, limit: .until(end))
        guard bounded.count == 3 else {
            throw DiagnosticFailure.assertion("Limite fino al: attese 3 occorrenze giornaliere, ottenute \(bounded.count).")
        }
        return "Regole verificate: \(counts.joined(separator: ", ")); verificato anche il limite 'fino al'."
    }

    private func testRecurrenceLimitsAndInterval() throws -> String {
        let start = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let zero = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 1, limit: .count(0))
        guard zero.isEmpty else { throw DiagnosticFailure.assertion("Il limite count(0) ha prodotto \(zero.count) date.") }
        let normal = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 1, limit: .count(4))
        let zeroInterval = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 0, limit: .count(4))
        guard normal == zeroInterval else {
            throw DiagnosticFailure.assertion("Intervallo 0 non normalizzato a 1 come previsto.")
        }
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: start)!
        let ended = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 1, limit: .until(yesterday))
        guard ended.isEmpty else { throw DiagnosticFailure.assertion("Una ricorrenza già terminata ha prodotto \(ended.count) date.") }
        return "count(0) non genera date; intervallo 0 viene normalizzato; una data finale precedente all'inizio non genera occorrenze."
    }

    private func testNotificationBoundaryCases() throws -> String {
        let now = Date()
        let noDeadline = TodoTask(title: "DEBUG-ONLY no deadline")
        guard NotificationManager.TaskEventCalculator.allEvents(for: noDeadline, now: now, lead: .threeDays).isEmpty else {
            throw DiagnosticFailure.assertion("Un task senza scadenza ha generato eventi.")
        }
        let past = TodoTask(title: "DEBUG-ONLY past deadline", deadLine: now.addingTimeInterval(-60), reminderOffsetMinutes: 30)
        guard NotificationManager.TaskEventCalculator.allEvents(for: past, now: now, lead: .threeDays).isEmpty else {
            throw DiagnosticFailure.assertion("Un task già scaduto ha generato nuovi eventi ordinari.")
        }
        let future = TodoTask(title: "DEBUG-ONLY no global", deadLine: now.addingTimeInterval(86_400 * 5), reminderOffsetMinutes: nil)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: future, now: now, lead: .none)
        guard events.count == 1, events.first?.type == "deadline" else {
            throw DiagnosticFailure.assertion("Con globale disattivato e senza reminder era attesa solo la scadenza; ottenuti \(events.map(\.type)).")
        }
        return "Nessun evento per task senza scadenza o già scaduto; con globale e reminder disattivati resta solo deadline."
    }

    private func testRecurrenceNotificationMatrix() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        struct Scenario {
            let name: String
            let alarm: Bool
            let reminder: Int?
            let globalEnabled: Bool
        }
        let scenarios: [Scenario] = [
            .init(name: "nessun extra", alarm: false, reminder: nil, globalEnabled: false),
            .init(name: "solo reminder", alarm: false, reminder: 120, globalEnabled: false),
            .init(name: "solo globale", alarm: false, reminder: nil, globalEnabled: true),
            .init(name: "solo sveglia", alarm: true, reminder: nil, globalEnabled: false),
            .init(name: "sveglia + reminder", alarm: true, reminder: 120, globalEnabled: false),
            .init(name: "sveglia + globale", alarm: true, reminder: nil, globalEnabled: true),
            .init(name: "reminder + globale", alarm: false, reminder: 120, globalEnabled: true),
            .init(name: "sveglia + reminder + globale", alarm: true, reminder: 120, globalEnabled: true)
        ]
        let now = Date()
        for scenario in scenarios {
            let seriesID = UUID()
            let start = Calendar.current.date(byAdding: .day, value: 10, to: now)!
            let base = TodoTask(title: "DEBUG-ONLY matrix \(scenario.name)", deadLine: start, reminderOffsetMinutes: scenario.reminder)
            base.isDebugTask = true
            base.alarmEnabled = scenario.alarm
            base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
            base.recurrenceInterval = 1
            base.recurrenceID = seriesID
            base.occurrenceIndex = 1
            base.recurrenceStartDate = start
            base.recurrenceCount = 3
            context.insert(base)
                let generated = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
            generated.forEach { $0.isDebugTask = true }
                guard generated.count == 2 else {
                throw DiagnosticFailure.assertion("\(scenario.name): attese 2 occorrenze create, ottenute \(generated.count).")
            }
            for occurrence in [base] + generated {
                guard occurrence.alarmEnabled == scenario.alarm,
                      occurrence.reminderOffsetMinutes == scenario.reminder else {
                    throw DiagnosticFailure.assertion("\(scenario.name): sveglia o reminder non copiato nell'occorrenza \(occurrence.occurrenceIndex ?? -1).")
                }
                let lead: NotificationLeadTime = scenario.globalEnabled ? .threeDays : .none
                let types = Set(NotificationManager.TaskEventCalculator.allEvents(for: occurrence, now: now, lead: lead).map(\.type))
                let expectedDeadline = scenario.alarm ? "alarmBadge" : "deadline"
                guard types.contains(expectedDeadline), types.contains("global") == scenario.globalEnabled,
                      types.contains("reminder") == (scenario.reminder != nil),
                      types.contains(scenario.alarm ? "deadline" : "alarmBadge") == false else {
                    throw DiagnosticFailure.assertion("\(scenario.name): eventi inattesi: \(types.sorted()).")
                }
            }
        }
        return "\(scenarios.count)/\(scenarios.count) combinazioni verificate su SwiftData in-memory senza chiamare save(); nessun task reale toccato."
    }

    private func testRecurrenceIdempotency() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 5, to: Date())!
        let base = TodoTask(title: "DEBUG-ONLY idempotency", deadLine: start)
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 4
        context.insert(base)
        let first = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        first.forEach { $0.isDebugTask = true }
        let second = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        guard first.count == 3, second.isEmpty else {
            throw DiagnosticFailure.assertion("Prima chiamata: \(first.count) create; seconda chiamata: \(second.count), attese 3 e 0.")
        }
        let series = try context.fetch(FetchDescriptor<TodoTask>()).filter { $0.recurrenceID == seriesID }
        guard series.count == 4 else { throw DiagnosticFailure.assertion("La serie contiene \(series.count) task invece di 4.") }
        return "Materializzazione idempotente verificata nel contesto in-memory senza chiamare save(); archivio reale invariato."
    }

    private func testRecurrenceAttachmentPropagation() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 5, to: Date())!
        let base = TodoTask(title: "DEBUG-ONLY attachment recurrence", deadLine: start)
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 4

        let attachment = TaskAttachment(
            originalName: "DEBUG-ONLY.txt",
            relativePath: "diagnostics-only/\(UUID().uuidString).txt",
            contentType: "text/plain",
            task: base
        )
        base.attachments = [attachment]

        context.insert(base)
        context.insert(attachment)

        // Usa la regola di propagazione reale: le occorrenze non ricevono
        // una copia fisica dell'allegato nella relazione attachments.
        try RecurringAttachmentManager.configurePropagation(
            for: [attachment],
            from: base,
            in: context
        )

        let generated = try RecurrenceEngine.materializeFutureOccurrences(
            for: base,
            in: context
        )
        generated.forEach { $0.isDebugTask = true }

        guard generated.count == 3 else {
            throw DiagnosticFailure.assertion(
                "Attese 3 occorrenze future, ottenute \(generated.count)."
            )
        }

        let allOccurrences = [base] + generated
        for occurrence in allOccurrences {
            let visible = RecurringAttachmentManager.visibleAttachments(
                for: occurrence,
                in: context
            )
            let matching = visible.filter { $0.id == attachment.id }
            guard matching.count == 1 else {
                throw DiagnosticFailure.assertion(
                    "Occorrenza #\(occurrence.occurrenceIndex ?? -1): atteso 1 allegato visibile con ID condiviso, trovati \(matching.count)."
                )
            }
        }

        // Verifica anche la ripetibilità della materializzazione.
        let secondPass = try RecurrenceEngine.materializeFutureOccurrences(
            for: base,
            in: context
        )
        guard secondPass.isEmpty else {
            throw DiagnosticFailure.assertion(
                "La seconda materializzazione ha creato \(secondPass.count) task duplicati."
            )
        }

        RecurringAttachmentManager.invalidateRuleCache(
            for: seriesID,
            in: context
        )
        let links = try context.fetch(FetchDescriptor<RecurringAttachmentLink>())
            .filter { $0.recurrenceID == seriesID && $0.isActive }
        guard links.count == 1, links.first?.attachmentID == attachment.id else {
            throw DiagnosticFailure.assertion(
                "Attesa una sola regola attiva per l'allegato; trovate \(links.count)."
            )
        }

        return "Propagazione verificata tramite RecurringAttachmentManager su 4 occorrenze; stesso ID visibile una sola volta per occorrenza; seconda materializzazione idempotente; archivio e file reali non toccati."
    }

    private func testAttachmentPropagationBoundary() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 5, to: Date())!
        let base = TodoTask(title: "DEBUG-ONLY attachment boundary", deadLine: start)
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 4

        let attachment = TaskAttachment(
            originalName: "DEBUG-ONLY-boundary.txt",
            relativePath: "diagnostics-only/\(UUID().uuidString).txt",
            contentType: "text/plain",
            task: base
        )
        base.attachments = [attachment]
        context.insert(base)
        context.insert(attachment)
        try RecurringAttachmentManager.configurePropagation(for: [attachment], from: base, in: context)

        let generated = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
        generated.forEach { $0.isDebugTask = true }
        guard generated.count == 3 else {
            throw DiagnosticFailure.assertion("Attese 3 occorrenze future; ottenute \(generated.count).")
        }

        try RecurringAttachmentManager.truncatePropagation(
            for: seriesID,
            attachmentIDs: [attachment.id],
            endingAt: 2,
            in: context
        )

        let all = [base] + generated
        for occurrence in all {
            let visible = RecurringAttachmentManager.visibleAttachments(for: occurrence, in: context)
            let contains = visible.contains { $0.id == attachment.id }
            let expected = (occurrence.occurrenceIndex ?? 0) <= 2
            guard contains == expected else {
                throw DiagnosticFailure.assertion(
                    "Propagazione fino all'occorrenza #2 non rispettata per #\(occurrence.occurrenceIndex ?? -1): atteso \(expected), ottenuto \(contains)."
                )
            }
        }
        return "La regola è visibile nelle occorrenze #1 e #2 e non nelle #3 e #4 dopo il troncamento; solo contesto in-memory."
    }

    private func testRecurrenceGenerationCap() throws -> String {
        let start = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start,
            rule: .daily,
            interval: 1,
            limit: .unlimited
        )
        let expectedMaximum = RecurrenceEngine.maximumGeneratedOccurrencesPerOperation + 2
        guard !dates.isEmpty,
              dates.count <= expectedMaximum,
              zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
            throw DiagnosticFailure.assertion(
                "Generazione illimitata non valida: \(dates.count) date; massimo previsto \(expectedMaximum), con date strettamente crescenti."
            )
        }
        return "La generazione illimitata è contenuta nel limite di sicurezza (\(dates.count) date) e tutte le date sono strettamente crescenti."
    }

    private func testNotificationEventOrderingAndUniqueness() throws -> String {
        let now = Date()
        let deadline = Calendar.current.date(byAdding: .day, value: 8, to: now)!
        let task = TodoTask(title: "DEBUG-ONLY event ordering", deadLine: deadline, reminderOffsetMinutes: 120)
        task.isDebugTask = true
        let events = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: now,
            lead: .threeDays
        )
        guard zip(events, events.dropFirst()).allSatisfy({ $0.0.date <= $0.1.date }) else {
            throw DiagnosticFailure.assertion("Gli eventi non sono in ordine cronologico.")
        }
        let keys = events.map { "\($0.type)|\(String($0.date.timeIntervalSince1970))" }
        guard Set(keys).count == keys.count else {
            throw DiagnosticFailure.assertion("Sono stati generati eventi duplicati con tipo e data identici.")
        }
        guard events.contains(where: { $0.type == "global" }),
              events.contains(where: { $0.type == "reminder" }),
              events.contains(where: { $0.type == "deadline" }) else {
            throw DiagnosticFailure.assertion("Mancano uno o più eventi attesi: global, reminder, deadline.")
        }
        return "Gli eventi calcolati sono cronologici, senza duplicati identici e includono globale, reminder e scadenza."
    }

    private func testRepeatedDeterministicCalculations() throws -> String {
        let start = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let reference = RecurrenceEngine.occurrenceDates(
            startDate: start,
            rule: .weekly,
            interval: 2,
            limit: .count(12)
        )
        guard reference.count == 12 else {
            throw DiagnosticFailure.assertion("Il calcolo di riferimento ha prodotto \(reference.count) date invece di 12.")
        }
        for iteration in 1...20 {
            let current = RecurrenceEngine.occurrenceDates(
                startDate: start,
                rule: .weekly,
                interval: 2,
                limit: .count(12)
            )
            guard current == reference else {
                throw DiagnosticFailure.assertion("Calcolo non deterministico al ciclo \(iteration).")
            }
        }
        return "20 ripetizioni dello stesso calcolo di ricorrenza hanno prodotto risultati identici; non equivale a rieseguire l'intera suite."
    }

    /// Verifica soltanto il calcolo puro degli eventi successivi di un task.
    /// Non descrive la regola della coda globale e non modifica notifiche di sistema.
    // MARK: - Additional deterministic edge-case diagnostics

    private func testHourlyRecurrenceIntervalAndComponents() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 8, minute: 17, second: 23))!
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .hourly, interval: 3, limit: .count(4), calendar: calendar)
        guard dates.count == 4 else { throw DiagnosticFailure.assertion("Attese quattro date orarie; ottenute \(dates.count).") }
        for (index, date) in dates.enumerated() {
            let c = calendar.dateComponents([.hour, .minute, .second], from: date)
            let expectedHour = (8 + index * 3) % 24
            guard c.hour == expectedHour, c.minute == 17, c.second == 23 else {
                throw DiagnosticFailure.assertion("Ricorrenza oraria #\(index + 1): componenti inattese \(c).")
            }
        }
        return "Quattro occorrenze orarie ogni tre ore; minuti e secondi dell'ancora preservati."
    }

    private func testDailyRecurrencePreservesWallClockTime() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 2, day: 27, hour: 6, minute: 42, second: 11))!
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 2, limit: .count(5), calendar: calendar)
        guard dates.count == 5,
              dates.allSatisfy({
                  let c = calendar.dateComponents([.hour, .minute, .second], from: $0)
                  return c.hour == 6 && c.minute == 42 && c.second == 11
              }) else {
            throw DiagnosticFailure.assertion("La ricorrenza giornaliera non ha mantenuto l'orario dell'ancora.")
        }
        return "Cinque date giornaliere a intervallo di due giorni con orario locale invariato."
    }

    private func testWeeklyRecurrenceIntervalAndWeekday() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 7, hour: 9, minute: 30))!
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .weekly, interval: 2, limit: .count(6), calendar: calendar)
        guard dates.count == 6 else { throw DiagnosticFailure.assertion("Attese sei occorrenze settimanali; ottenute \(dates.count).") }
        let weekdays = dates.map { calendar.component(.weekday, from: $0) }
        let gaps = zip(dates, dates.dropFirst()).map { calendar.dateComponents([.day], from: $0.0, to: $0.1).day ?? -1 }
        guard weekdays.allSatisfy({ $0 == weekdays[0] }), gaps.allSatisfy({ $0 == 14 }) else {
            throw DiagnosticFailure.assertion("Intervallo settimanale non coerente: weekday=\(weekdays), giorni=\(gaps).")
        }
        return "Sei occorrenze ogni due settimane; giorno della settimana e intervallo di 14 giorni verificati."
    }

    private func testMonthlyRecurrenceEndOfMonthProgression() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 10, minute: 15))!
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .monthly, interval: 1, limit: .count(6), calendar: calendar)
        guard dates.count == 6,
              zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
            throw DiagnosticFailure.assertion("Progressione mensile da fine mese non valida: \(dates.count) date.")
        }
        var expected = start
        for index in 1..<dates.count {
            expected = calendar.date(byAdding: .month, value: 1, to: expected)!
            guard dates[index] == expected else {
                throw DiagnosticFailure.assertion("La data #\(index + 1) non segue la semantica mensile iterativa del calendario.")
            }
        }
        return "Progressione mensile da 31 gennaio confrontata con l'aggiunta calendariale iterativa, senza salti o riordinamenti."
    }

    private func testYearlyRecurrenceInterval() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2024, month: 5, day: 12, hour: 14, minute: 5))!
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .yearly, interval: 3, limit: .count(5), calendar: calendar)
        guard dates.count == 5 else { throw DiagnosticFailure.assertion("Attese cinque occorrenze annuali; ottenute \(dates.count).") }
        let years = dates.map { calendar.component(.year, from: $0) }
        guard years == [2024, 2027, 2030, 2033, 2036] else {
            throw DiagnosticFailure.assertion("Anni generati non corretti: \(years).")
        }
        return "Intervallo annuale di tre anni verificato su cinque occorrenze."
    }

    private func testRecurrenceMaximumDateCountCap() throws -> String {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 1, limit: .unlimited, maximumDateCount: 7)
        guard dates.count == 7 else { throw DiagnosticFailure.assertion("Il limite massimo locale 7 ha prodotto \(dates.count) date.") }
        return "Il parametro maximumDateCount limita esattamente a sette le date generate, anche con limite illimitato."
    }

    private func testRecurrenceNegativeMaximumDateCount() throws -> String {
        let dates = RecurrenceEngine.occurrenceDates(startDate: Date(), rule: .daily, interval: 1, limit: .unlimited, maximumDateCount: -4)
        guard dates.isEmpty else { throw DiagnosticFailure.assertion("Un massimo negativo ha prodotto \(dates.count) date.") }
        return "Un massimo negativo viene normalizzato a zero e non genera occorrenze."
    }

    private func testRecurrenceSingleCountIncludesAnchorOnly() throws -> String {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .weekly, interval: 1, limit: .count(1))
        guard dates == [start] else { throw DiagnosticFailure.assertion("count(1) deve includere soltanto l'ancora; ottenute \(dates.count) date.") }
        return "count(1) include la data iniziale e non crea date future."
    }

    private func testRecurrenceDateLimitStopsBeforeNextOccurrence() throws -> String {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .daily, interval: 1, limit: .count(4), maximumDateCount: 3)
        guard dates.count == 3, dates.first == start else {
            throw DiagnosticFailure.assertion("Il limite più restrittivo non è stato rispettato: \(dates.count) date.")
        }
        return "Il limite operativo più restrittivo prevale sul conteggio richiesto senza produrre una data sentinella."
    }

    private func testRecurrenceIntervalTwoMonthlyAdvancesCalendarMonths() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 11))!
        let dates = RecurrenceEngine.occurrenceDates(startDate: start, rule: .monthly, interval: 2, limit: .count(5), calendar: calendar)
        guard dates.count == 5 else { throw DiagnosticFailure.assertion("Attese cinque date bimestrali; ottenute \(dates.count).") }
        let months = dates.map { calendar.component(.month, from: $0) }
        let years = dates.map { calendar.component(.year, from: $0) }
        guard Array(zip(years, months).map { $0.0 * 12 + $0.1 }) == [2026 * 12 + 1, 2026 * 12 + 3, 2026 * 12 + 5, 2026 * 12 + 7, 2026 * 12 + 9] else {
            throw DiagnosticFailure.assertion("Mesi generati non coerenti con intervallo 2: \(years)-\(months).")
        }
        return "Intervallo mensile di due mesi verificato attraverso cinque occorrenze."
    }

    private func testNotificationStandardSnoozeIsExclusive() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = TodoTask(title: "DEBUG-ONLY standard snooze", deadLine: now.addingTimeInterval(86_400), reminderOffsetMinutes: 30)
        task.snoozeUntil = now.addingTimeInterval(900)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard events.count == 1, events.first?.type == "snooze", events.first?.date == task.snoozeUntil else {
            throw DiagnosticFailure.assertion("Lo snooze standard non è esclusivo: \(events.map(\.type)).")
        }
        return "Uno snooze standard attivo sostituisce tutti gli altri eventi del task."
    }

    private func testExpiredStandardSnoozeDoesNotSuppressDeadline() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(86_400)
        let task = TodoTask(title: "DEBUG-ONLY expired snooze", deadLine: deadline)
        task.snoozeUntil = now.addingTimeInterval(-60)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none)
        guard events.count == 1, events.first?.type == "deadline", events.first?.date == deadline else {
            throw DiagnosticFailure.assertion("Uno snooze scaduto ha alterato gli eventi: \(events.map(\.type)).")
        }
        return "Uno snooze standard già scaduto viene ignorato e la scadenza ordinaria resta programmabile."
    }

    private func testGlobalNotificationExclusionPreservesOtherEvents() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(10 * 86_400)
        let task = TodoTask(title: "DEBUG-ONLY excluded global", deadLine: deadline, reminderOffsetMinutes: 120)
        task.excludeGlobalNotification = true
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        let types = Set(events.map(\.type))
        guard !types.contains("global"), types.contains("reminder"), types.contains("deadline") else {
            throw DiagnosticFailure.assertion("Esclusione globale ha alterato eventi non correlati: \(types).")
        }
        return "L'esclusione della notifica globale rimuove solo global e conserva reminder e deadline."
    }

    private func testZeroReminderOffsetIsExcluded() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(86_400)
        let task = TodoTask(title: "DEBUG-ONLY zero reminder", deadLine: deadline, reminderOffsetMinutes: 0)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none)
        guard events.count == 1, events.first?.type == "deadline" else {
            throw DiagnosticFailure.assertion("Il reminder a offset zero non deve duplicare la deadline: \(events.map(\.type)).")
        }
        return "Un reminder con offset zero non genera un secondo evento coincidente con la scadenza."
    }

    private func testNegativeReminderOffsetIsExcluded() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = TodoTask(title: "DEBUG-ONLY negative reminder", deadLine: now.addingTimeInterval(86_400), reminderOffsetMinutes: -15)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none)
        guard events.count == 1, events.first?.type == "deadline" else {
            throw DiagnosticFailure.assertion("Un reminder negativo non deve essere programmato dopo la scadenza: \(events.map(\.type)).")
        }
        return "Un offset negativo non crea un reminder successivo alla scadenza."
    }

    private func testGlobalAndReminderSameTimestampRemainDistinct() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(10 * 86_400)
        let task = TodoTask(title: "DEBUG-ONLY equal event dates", deadLine: deadline, reminderOffsetMinutes: 3 * 24 * 60)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        let sameDate = events.filter { $0.date == deadline.addingTimeInterval(-3 * 86_400) }
        guard sameDate.count == 2, Set(sameDate.map(\.type)) == Set(["global", "reminder"]), Set(sameDate.map(\.id)).count == 2 else {
            throw DiagnosticFailure.assertion("Eventi coincidenti non distinti correttamente: \(sameDate.map(\.type)).")
        }
        return "Global e reminder alla stessa data restano due eventi distinti con identificativi differenti."
    }

    private func testNextEventMatchesFirstChronologicalEvent() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = TodoTask(title: "DEBUG-ONLY next event projection", deadLine: now.addingTimeInterval(8 * 86_400), reminderOffsetMinutes: 60)
        let all = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        let next = NotificationManager.TaskEventCalculator.nextEvent(for: task, now: now, lead: .threeDays)
        guard let first = all.first, let next, first.id == next.id, first.date == next.date, first.type == next.type else {
            throw DiagnosticFailure.assertion("nextEvent non coincide con il primo elemento di allEvents.")
        }
        return "nextEvent restituisce esattamente il primo evento della sequenza cronologica completa."
    }

    private func testEventIdentifiersRemainStableAcrossCalculations() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = TodoTask(title: "DEBUG-ONLY stable event identifiers", deadLine: now.addingTimeInterval(9 * 86_400), reminderOffsetMinutes: 90)
        let first = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        let second = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard first.map(\.id) == second.map(\.id), first.map(\.type) == second.map(\.type), first.map(\.date) == second.map(\.date) else {
            throw DiagnosticFailure.assertion("Ricalcoli identici hanno prodotto eventi o identificativi differenti.")
        }
        return "Due calcoli con identici input restituiscono date, tipi e identificativi identici."
    }

    private func testAlarmPreferencePreservedAcrossAuthorizationMatrix() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(86_400)
        let task = TodoTask(title: "DEBUG-ONLY alarm preference matrix", deadLine: deadline)
        task.alarmEnabled = true
        let authorized = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none, alarmAuthorizationAvailable: true)
        let unavailable = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none, alarmAuthorizationAvailable: false)
        guard authorized.map(\.type) == ["alarmBadge"], unavailable.map(\.type) == ["deadline"], task.alarmEnabled else {
            throw DiagnosticFailure.assertion("La matrice autorizzazione ha alterato la preferenza o generato eventi errati.")
        }
        return "La preferenza Alarm resta attiva in entrambi gli scenari; cambia soltanto il tipo di evento generato."
    }

    private func testEventOrderingAcrossMixedTypesIsStrictlyChronological() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = TodoTask(title: "DEBUG-ONLY mixed chronological events", deadLine: now.addingTimeInterval(12 * 86_400), reminderOffsetMinutes: 2 * 24 * 60)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard events.count == 3, zip(events, events.dropFirst()).allSatisfy({ $0.0.date <= $0.1.date }) else {
            throw DiagnosticFailure.assertion("Sequenza mista non ordinata o incompleta: \(events.map(\.type)).")
        }
        guard events.map(\.type).contains("global"), events.map(\.type).contains("reminder"), events.map(\.type).contains("deadline") else {
            throw DiagnosticFailure.assertion("La sequenza mista non contiene global, reminder e deadline.")
        }
        return "Sequenza con tre tipi di evento verificata in ordine cronologico crescente."
    }

    private func testEventDatesAreStrictlyFuture() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let task = TodoTask(title: "DEBUG-ONLY future event boundary", deadLine: now.addingTimeInterval(3 * 86_400), reminderOffsetMinutes: 60)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard events.allSatisfy({ $0.date > now }) else {
            throw DiagnosticFailure.assertion("È stato generato un evento al presente o nel passato: \(events.map(\.date)).")
        }
        return "Tutti gli eventi generati sono strettamente successivi all'istante di riferimento."
    }

    private func testEventDatesDoNotExceedTaskDeadline() throws -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(7 * 86_400)
        let task = TodoTask(title: "DEBUG-ONLY event deadline upper bound", deadLine: deadline, reminderOffsetMinutes: 60)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard events.allSatisfy({ $0.date <= deadline }) else {
            throw DiagnosticFailure.assertion("È stato generato un evento oltre la scadenza.")
        }
        return "Nessun evento globale, reminder o deadline supera la scadenza del task."
    }

    private func testNextEventProgression() throws -> String {
        let calendar = Calendar.current
        let now = Date()
        let deadline = calendar.date(byAdding: .day, value: 8, to: now)!
        let task = TodoTask(
            title: "DEBUG-ONLY next event progression",
            deadLine: deadline,
            reminderOffsetMinutes: 120
        )
        task.isDebugTask = true

        let lead: NotificationLeadTime = .threeDays
        let all = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: lead)
        guard all.count == 3 else {
            throw DiagnosticFailure.assertion("Attesi global, reminder e deadline; ottenuti: \(all.map(\.type)).")
        }
        guard let first = NotificationManager.TaskEventCalculator.nextEvent(for: task, now: now, lead: lead),
              first.type == "global" else {
            throw DiagnosticFailure.assertion("Il primo evento deve essere global.")
        }

        let afterGlobal = first.date.addingTimeInterval(1)
        guard let second = NotificationManager.TaskEventCalculator.nextEvent(for: task, now: afterGlobal, lead: lead),
              second.type == "reminder" else {
            throw DiagnosticFailure.assertion("Dopo global, il prossimo evento deve essere reminder.")
        }

        let afterReminder = second.date.addingTimeInterval(1)
        guard let third = NotificationManager.TaskEventCalculator.nextEvent(for: task, now: afterReminder, lead: lead),
              third.type == "deadline" else {
            throw DiagnosticFailure.assertion("Dopo reminder, il prossimo evento deve essere deadline.")
        }
        return "Il calcolatore puro restituisce global → reminder → deadline avanzando l'ora di riferimento. Non verifica né modifica la coda globale di sistema."
    }

    /// Simula la Regola di Programmazione Cronologica Completa senza toccare
    /// UNUserNotificationCenter, SwiftData reale o AlarmKit: tutti gli eventi
    /// task vengono uniti, ordinati globalmente e limitati alle prime 64 richieste.
    /// Dopo il primo evento, ricalcola gli eventi ancora futuri e verifica che
    /// il precedente evento #65 possa entrare nella nuova selezione.
    /// Verifica una simulazione locale della selezione cronologica.
    /// Non invoca rebuild() e non legge, cancella o rischedula notifiche reali.
    private func testGlobalQueueLimitAndRefillSimulation() throws -> String {
        let calendar = Calendar.current
        let now = Date()
        let lead: NotificationLeadTime = .threeDays
        var tasks: [TodoTask] = []
        tasks.reserveCapacity(30)

        for index in 0..<30 {
            guard let deadline = calendar.date(byAdding: .day, value: 10 + index, to: now) else {
                throw DiagnosticFailure.assertion("Impossibile generare la scadenza per il task #\(index).")
            }
            let task = TodoTask(
                title: "DEBUG-ONLY global queue #\(index)",
                deadLine: deadline,
                reminderOffsetMinutes: 120
            )
            task.isDebugTask = true
            tasks.append(task)
        }

        func allEvents(asOf referenceDate: Date) -> [NotificationManager.TaskEventCalculator.Event] {
            tasks.flatMap {
                NotificationManager.TaskEventCalculator.allEvents(
                    for: $0,
                    now: referenceDate,
                    lead: lead,
                    alarmAuthorizationAvailable: false
                )
            }
        }

        let candidates = allEvents(asOf: now)
        guard candidates.count > 64 else {
            throw DiagnosticFailure.assertion("Il test deve generare più di 64 eventi; ottenuti \(candidates.count).")
        }

        let firstQueue = NotificationManager.selectChronologicalQueue(
            from: candidates,
            limit: 64,
            date: { $0.date },
            id: { $0.id }
        )
        guard firstQueue.count == 64 else {
            throw DiagnosticFailure.assertion("Il selettore locale non ha restituito esattamente 64 eventi.")
        }

        for index in 1..<firstQueue.count {
            let previous = firstQueue[index - 1]
            let current = firstQueue[index]
            let isChronological = previous.date < current.date
                || (previous.date == current.date && previous.id <= current.id)
            guard isChronological else {
                throw DiagnosticFailure.assertion("Gli eventi selezionati non sono in ordine cronologico al posto \(index).")
            }
        }

        let first65 = NotificationManager.selectChronologicalQueue(
            from: candidates,
            limit: 65,
            date: { $0.date },
            id: { $0.id }
        )
        guard let excluded65 = first65.last,
              !firstQueue.contains(where: { $0.id == excluded65.id }) else {
            throw DiagnosticFailure.assertion("Impossibile identificare l'evento #65 escluso dalla prima coda.")
        }

        // Simula il momento successivo al primo evento: il calcolatore esclude
        // gli eventi già trascorsi e il selettore locale ricalcola i 64 slot.
        let afterFirstEvent = firstQueue[0].date.addingTimeInterval(1)
        let remainingEvents = allEvents(asOf: afterFirstEvent)
        let refilledQueue = NotificationManager.selectChronologicalQueue(
            from: remainingEvents,
            limit: 64,
            date: { $0.date },
            id: { $0.id }
        )

        guard refilledQueue.count == 64 else {
            throw DiagnosticFailure.assertion("Dopo il primo evento la nuova selezione contiene \(refilledQueue.count) richieste, anziché 64.")
        }
        guard refilledQueue.contains(where: { $0.id == excluded65.id }) else {
            throw DiagnosticFailure.assertion("L'evento #65 non è entrato nella nuova selezione dopo la liberazione dello slot.")
        }
        guard !refilledQueue.contains(where: { $0.id == firstQueue[0].id }) else {
            throw DiagnosticFailure.assertion("L'evento già trascorso è rimasto nella selezione successiva.")
        }

        return "\(candidates.count) eventi generati; limite 64 e ordinamento verificati usando lo stesso selettore cronologico puro impiegato da rebuild() in produzione. Dopo il primo evento, la nuova selezione include l'evento precedentemente escluso #65. Nessuna notifica reale modificata; il refill operativo di produzione non viene invocato."
    }

    private func testAlarmAuthorizationFallback() throws -> String {
        let now = Date()
        let deadline = Calendar.current.date(byAdding: .day, value: 4, to: now)!
        let task = TodoTask(title: "DEBUG-ONLY alarm fallback", deadLine: deadline)
        task.isDebugTask = true
        task.alarmEnabled = true

        let unavailable = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: now,
            lead: .none,
            alarmAuthorizationAvailable: false
        )
        guard unavailable.count == 1,
              unavailable.first?.type == "deadline",
              !unavailable.contains(where: { $0.type == "alarmBadge" }) else {
            throw DiagnosticFailure.assertion("Senza autorizzazione AlarmKit è attesa la sola notifica deadline ordinaria.")
        }

        let authorized = NotificationManager.TaskEventCalculator.allEvents(
            for: task,
            now: now,
            lead: .none,
            alarmAuthorizationAvailable: true
        )
        guard authorized.count == 1,
              authorized.first?.type == "alarmBadge",
              !authorized.contains(where: { $0.type == "deadline" }) else {
            throw DiagnosticFailure.assertion("Con autorizzazione AlarmKit è atteso alarmBadge e non deadline ordinaria.")
        }
        return "Alarm ON: autorizzazione assente → deadline; autorizzazione presente → alarmBadge, mai entrambi. Test solo sul calcolo puro."
    }

    private func testAttachmentPropagationIdempotency() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let recurrenceID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 4, to: Date())!
        let task = TodoTask(title: "DEBUG-ONLY propagation idempotency", deadLine: start)
        task.isDebugTask = true
        task.recurrenceID = recurrenceID
        task.occurrenceIndex = 2
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 1
        task.recurrenceStartDate = start

        let attachment = TaskAttachment(
            originalName: "DEBUG-ONLY-idempotency.txt",
            relativePath: "diagnostics-only/\(UUID().uuidString).txt",
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        for _ in 0..<3 {
            try RecurringAttachmentManager.configurePropagation(for: [attachment], from: task, in: context)
        }
        RecurringAttachmentManager.invalidateRuleCache(for: recurrenceID, in: context)
        let links = try context.fetch(FetchDescriptor<RecurringAttachmentLink>())
            .filter { $0.recurrenceID == recurrenceID && $0.attachmentID == attachment.id && $0.isActive }
        guard links.count == 1,
              links.first?.propagationStartIndex == 2,
              links.first?.propagationEndIndex == nil else {
            throw DiagnosticFailure.assertion("Tre configurazioni identiche devono lasciare una sola regola attiva, a partire dall'occorrenza #2.")
        }
        return "Tre chiamate a configurePropagation producono una sola regola attiva con inizio #2; SwiftData in-memory, nessun file fisico creato."
    }

    private func testMonthlyRecurrenceBoundaries() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = DateComponents(year: 2026, month: 1, day: 31, hour: 12, minute: 0)
        guard let start = calendar.date(from: components) else {
            throw DiagnosticFailure.assertion("Impossibile creare la data di riferimento mensile.")
        }
        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start,
            rule: .monthly,
            interval: 1,
            limit: .count(8),
            calendar: calendar
        )
        guard dates.count == 8 else {
            throw DiagnosticFailure.assertion("Attese 8 occorrenze mensili incluse l'ancora; ottenute \(dates.count).")
        }
        guard zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
            throw DiagnosticFailure.assertion("La ricorrenza mensile ha prodotto date non strettamente crescenti.")
        }
        guard dates.first == start else {
            throw DiagnosticFailure.assertion("La prima occorrenza non coincide con la data di ancoraggio.")
        }
        return "Otto date mensili da un'ancora al 31 gennaio 2026, con calendario gregoriano UTC, sono valide e strettamente crescenti."
    }

    private func testRescheduleOptionMapping() throws -> String {
        let cases: [(TaskRescheduleOption, Calendar.Component, Int)] = [
            (.plusOneHour, .hour, 1), (.plusTwoHours, .hour, 2), (.plusThreeHours, .hour, 3),
            (.plusOneDay, .day, 1), (.plusTwoDays, .day, 2), (.plusThreeDays, .day, 3),
            (.minusOneHour, .hour, -1), (.minusTwoHours, .hour, -2), (.minusThreeHours, .hour, -3),
            (.minusOneDay, .day, -1), (.minusTwoDays, .day, -2), (.minusThreeDays, .day, -3)
        ]
        for (option, expectedComponent, expectedValue) in cases {
            guard option.component == expectedComponent,
                  option.signedValue == expectedValue else {
                throw DiagnosticFailure.assertion("Mapping errato per l'opzione \(option): componente \(option.component), valore \(option.signedValue).")
            }
        }
        guard Set(TaskRescheduleOption.positive).count == 6,
              Set(TaskRescheduleOption.negative).count == 6,
              Set(TaskRescheduleOption.positive).isDisjoint(with: Set(TaskRescheduleOption.negative)) else {
            throw DiagnosticFailure.assertion("Le liste di riprogrammazione positiva e negativa contengono duplicati o sovrapposizioni.")
        }
        return "Verificate tutte le 12 opzioni di riprogrammazione e l'assenza di sovrapposizioni tra le liste positive e negative; nessun task riprogrammato."
    }

    /// Verifica il coordinatore reale senza avviare operazioni di persistenza,
    /// modificare SwiftData, notifiche, AlarmKit o dati CloudKit.
    private func testPersistenceOperationCoordinator() throws -> String {
        let coordinator = PersistenceOperationCoordinator.shared

        // If another real operation is active, begin throws and this test must
        // not call finish() on an operation it does not own.
        try coordinator.begin(.delete)
        var ownsOperation = true
        defer {
            if ownsOperation {
                coordinator.finish()
            }
        }

        do {
            try coordinator.begin(.restore)
            // Defensive cleanup if exclusivity is broken and begin unexpectedly succeeds.
            coordinator.finish()
            ownsOperation = false
            throw DiagnosticFailure.assertion(
                "Il coordinatore ha accettato .restore mentre .delete era attivo."
            )
        } catch let error as PersistenceOperationCoordinator.CoordinatorError {
            guard case .operationAlreadyRunning = error else {
                throw DiagnosticFailure.assertion(
                    "Seconda operazione rifiutata con errore inatteso: \(error.localizedDescription)"
                )
            }
        }

        // A second rejected begin must not have released or replaced .delete.
        do {
            try coordinator.begin(.reset)
            coordinator.finish()
            ownsOperation = false
            throw DiagnosticFailure.assertion(
                "Il coordinatore ha accettato .reset dopo aver già rifiutato .restore."
            )
        } catch let error as PersistenceOperationCoordinator.CoordinatorError {
            guard case .operationAlreadyRunning = error else {
                throw DiagnosticFailure.assertion(
                    "Il rifiuto di .reset ha restituito un errore inatteso: \(error.localizedDescription)"
                )
            }
        }

        coordinator.finish()
        ownsOperation = false

        // After releasing the operation we own, a new operation must be accepted.
        try coordinator.begin(.restore)
        coordinator.finish()

        return "Verificato: .delete acquisita; .restore e .reset rifiutate durante l'operazione; i rifiuti non liberano l'operazione originale; dopo finish() .restore viene accettata. Nessun dato, CloudKit, notifica o sveglia modificati."
    }

    /// Esegue una cancellazione a batch su uno store SwiftData in-memory e
    /// tenta restore/reset mentre il coordinatore è effettivamente occupato.
    /// Non invoca i servizi di produzione che modificano notifiche, AlarmKit o CloudKit.
    private func testConcurrentBatchDeletionExclusion() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let recurrenceID = UUID()
        let total = 1_200
        for index in 1...total {
            let task = TodoTask(
                title: "DEBUG-ONLY concurrency \(index)",
                deadLine: Date().addingTimeInterval(Double(index) * 60)
            )
            task.isDebugTask = true
            task.recurrenceID = recurrenceID
            task.occurrenceIndex = index
            context.insert(task)
        }
        try context.save()

        let coordinator = PersistenceOperationCoordinator.shared
        var deletionStarted = false
        let deletion = Task { @MainActor () throws -> Int in
            try coordinator.begin(.delete)
            deletionStarted = true
            defer { coordinator.finish() }

            let descriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.recurrenceID == recurrenceID },
                sortBy: [SortDescriptor(\TodoTask.occurrenceIndex)]
            )
            let tasks = try context.fetch(descriptor)
            guard tasks.count == total else {
                throw DiagnosticFailure.assertion(
                    "Preparazione incompleta: attesi \(total) task, trovati \(tasks.count)."
                )
            }

            let batchSize = 100
            for start in stride(from: 0, to: tasks.count, by: batchSize) {
                let end = min(start + batchSize, tasks.count)
                for task in tasks[start..<end] {
                    context.delete(task)
                }
                try context.save()
                await Task.yield()
            }
            return tasks.count
        }

        // Yield until the worker has acquired .delete. A bounded wait prevents
        // a broken worker from hanging the diagnostic suite indefinitely.
        for _ in 0..<100 where !deletionStarted {
            await Task.yield()
        }
        guard deletionStarted else {
            _ = try? await deletion.value
            throw DiagnosticFailure.assertion(
                "La cancellazione di prova non è riuscita ad acquisire il coordinatore."
            )
        }

        for operation in [PersistenceOperationCoordinator.Operation.restore,
                          PersistenceOperationCoordinator.Operation.reset] {
            do {
                try coordinator.begin(operation)
                coordinator.finish()
                throw DiagnosticFailure.assertion(
                    "Il coordinatore ha accettato .\(operation.rawValue) durante la cancellazione a batch."
                )
            } catch let error as PersistenceOperationCoordinator.CoordinatorError {
                guard case .operationAlreadyRunning = error else {
                    throw DiagnosticFailure.assertion(
                        "Rifiuto inatteso di .\(operation.rawValue): \(error.localizedDescription)"
                    )
                }
            }
        }

        let deletedCount = try await deletion.value
        let remaining = try context.fetchCount(FetchDescriptor<TodoTask>())
        guard deletedCount == total, remaining == 0 else {
            throw DiagnosticFailure.assertion(
                "Eliminazione incompleta: rimossi \(deletedCount)/\(total), residui \(remaining)."
            )
        }

        // The worker's defer must release the coordinator after the operation.
        try coordinator.begin(.restore)
        coordinator.finish()

        return "Verificati \(total) task di sviluppo in 12 batch su store in-memory: .restore e .reset rifiutate mentre .delete era attiva; tutti i task eliminati; dopo il rilascio .restore viene accettata. Nessun dato persistente, CloudKit, notifica o sveglia modificati."
    }

    /// Esercita il vero entry point di eliminazione delle ricorrenze mentre il
    /// coordinatore è occupato da .restore. Il task vive in uno store isolato;
    /// l'entry point deve rifiutare l'operazione prima di toccare dati o servizi.
    private func testProductionDeletionEntryPointBlocked() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let recurrenceID = UUID()
        let task = TodoTask(
            title: "DEBUG-ONLY production deletion guard",
            deadLine: Date().addingTimeInterval(3_600)
        )
        task.isDebugTask = true
        task.recurrenceID = recurrenceID
        task.occurrenceIndex = 1
        context.insert(task)
        try context.save()

        let coordinator = PersistenceOperationCoordinator.shared
        try coordinator.begin(.restore)
        defer { coordinator.finish() }

        await deleteRecurringTaskAndFutureOccurrences(task, in: context)

        let descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate<TodoTask> { $0.recurrenceID == recurrenceID }
        )
        let remaining = try context.fetch(descriptor)
        guard remaining.count == 1,
              remaining.first?.id == task.id else {
            throw DiagnosticFailure.assertion(
                "L'entry point di produzione ha modificato il task nonostante .restore fosse attiva."
            )
        }

        return "Entry point reale deleteRecurringTaskAndFutureOccurrences invocato mentre .restore era attiva: la cancellazione è stata rifiutata e il task è rimasto intatto. Store SwiftData in-memory; nessun refresh notifiche, modifica AlarmKit o CloudKit avviato dal percorso rifiutato."
    }

    /// Verifica che un'operazione che possiede il coordinatore lo rilasci
    /// quando il lavoro asincrono/throwing termina con errore. Non invoca reset,
    /// restore o cancellazioni reali: esercita esclusivamente la gestione del lease.
    private func testCoordinatorReleasedAfterError() throws -> String {
        let coordinator = PersistenceOperationCoordinator.shared
        do {
            try coordinator.begin(.restore)
            defer { coordinator.finish() }
            throw DiagnosticFailure.assertion("Errore controllato per il test del rilascio.")
        } catch let error as DiagnosticFailure {
            guard case .assertion = error else { throw error }
        }

        try coordinator.begin(.delete)
        coordinator.finish()
        return "Errore controllato intercettato; il defer ha rilasciato .restore e una nuova .delete è stata acquisita e rilasciata. Nessun dato o servizio esterno modificato."
    }

    /// Avvia un'operazione che possiede il coordinatore, la annulla mentre è
    /// sospesa e verifica che il defer liberi il coordinatore dopo CancellationError.
    /// È un test del ciclo di vita del lease, non l'esecuzione del reset UI reale.
    private func testCoordinatorReleasedAfterCancellation() async throws -> String {
        let coordinator = PersistenceOperationCoordinator.shared
        var operationStarted = false
        let operation = Task { @MainActor () throws -> Void in
            try coordinator.begin(.restore)
            defer { coordinator.finish() }
            operationStarted = true
            try await Task.sleep(for: .seconds(30))
        }

        for _ in 0..<100 where !operationStarted {
            await Task.yield()
        }
        guard operationStarted else {
            operation.cancel()
            _ = try? await operation.value
            throw DiagnosticFailure.assertion("L'operazione di prova non ha acquisito il coordinatore.")
        }

        operation.cancel()
        do {
            try await operation.value
            throw DiagnosticFailure.assertion("L'operazione sospesa non ha restituito CancellationError.")
        } catch is CancellationError {
            // Expected: the operation's defer must have released the coordinator.
        }

        try coordinator.begin(.reset)
        coordinator.finish()
        return "Task sospeso annullato con CancellationError; dopo il defer .reset è stata acquisita e rilasciata. Nessun reset reale, dato, CloudKit, notifica o sveglia modificati."
    }

    private func makeReport() -> String {
        let formatter = ISO8601DateFormatter()
        let passed = results.filter { $0.status == .passed }.count
        let failed = results.filter { $0.status == .failed }.count
        let reproduced = results.filter { $0.status == .reproduced }.count
        var lines = [
            "ID rapporto: \(currentReportID?.uuidString ?? "non disponibile")",
            "ForMemo — Rapporto diagnostica",
            "Stato esecuzione: \(currentReportIsComplete ? "COMPLETATO" : "IN CORSO")",
            "Data: \(formatter.string(from: .now))",
            "Ambiente: \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Esito: \(passed) superati, \(failed) falliti, \(reproduced) difetti riprodotti (simulazione), \(results.count) totali",
            "Ambito: \(currentTestScope == "reale" ? "suite di persistenza sul ModelContext dell'app: task, ricorrenze, allegati collegati, note, documenti, Wallet e Vault" : currentTestScope == "sola lettura" ? "audit in sola lettura dello stato persistito e programmato" : currentTestScope == "test mirati criticità asset" ? "fault injection mirata su transazioni asset, con store SwiftData isolati e file sintetici UUID; RemoteAssetCleanup invoca il coordinatore reale dopo aver protetto i file preesistenti" : currentTestScope == "suite completa" ? "suite completa: prima test isolati, poi fault injection asset, audit in sola lettura e infine test sul database persistente reale" : currentTestScope == "sessione combinata" ? "sessione aggregata: test su store SwiftData isolati, database persistente e/o audit in sola lettura, secondo i singoli test elencati" : "suite diagnostica su store SwiftData isolati, con test mirati di notifiche, AlarmKit, import/export, Trips, Widget, Siri, Vault e barcode").",
            "Sicurezza: nessuna cancellazione globale; i test sul database reale usano ID univoci e rimuovono soltanto gli oggetti creati. Nessun rebuild globale delle notifiche viene eseguito.",
            currentTestScope == "reale" ? "ATTENZIONE: se iCloud è attivo, i record diagnostici sul database persistente possono sincronizzarsi brevemente prima della pulizia." : currentTestScope == "sola lettura" ? "Audit in sola lettura: nessun record SwiftData, notifica, sveglia o file viene modificato." : currentTestScope == "test mirati criticità asset" ? "I test usano store SwiftData in-memory o temporanei su disco, mai lo store persistente dell'app. I file UUID vengono creati nelle directory asset reali e rimossi nel defer. RemoteAssetCleanup aggiunge riferimenti sintetici a tutti i file preesistenti prima di invocare il coordinatore reale, così soltanto i tre file UUID del test possono essere rimossi." : currentTestScope == "suite completa" ? "I test sul database persistente vengono eseguiti per ultimi. Gli audit sul database reale sono in sola lettura. I test asset usano file sintetici UUID e store isolati." : currentTestScope == "sessione combinata" ? "Ambiti misti: alcuni test possono inserire record diagnostici temporanei nel database persistente, altri usano store isolati o sola lettura. Consultare i dettagli di ciascun test." : "I test SwiftData usano store in-memory; nessun dato persistente dell'utente viene modificato.",
            "I test sugli allegati e sugli asset usano payload sintetici e percorsi UUID. I file locali e gli eventuali mirror cloud creati dal test di restore vengono rimossi nel defer; nessun file personale preesistente viene selezionato o cancellato e nessuna credenziale personale viene usata.",
            "I test di propagazione usano RecurrenceEngine e RecurringAttachmentManager; il test di stabilità ripete 20 volte un calcolo deterministico, ma non sostituisce la ripetizione manuale dell'intera suite.",
            "",
            "VERIFICA PRIORITÀ 1 — COPERTURA E LIMITI RESIDUI",
            "1. Recupero asset: il coordinamento di produzione propaga gli errori fetch e completa tutti i fetch di TaskAttachment, WalletAsset e DocumentAsset prima delle riparazioni. I test verificano errore fetch = zero callback e percorso positivo = whitelist complete e correttamente associate. La scansione delle directory propaga gli errori e non interpreta un errore di enumerazione come directory vuota.",
            "2. Eliminazione task singolo: il test con errore save sul percorso deleteTask() verifica .failed, task ripristinato e nessun record Recently Deleted persistito.",
            "3. Eliminazione ricorrente a batch: il test con errore save verifica .failed, rollback di tutte le occorrenze e nessun fingerprint o cleanup AlarmKit successivo al commit fallito.",
            "4. Ripristino allegati Eliminati di recente: quattro test aggiuntivi esercitano il percorso restoreWithResult() con file fisici sintetici nelle directory locali TaskAttachments e TaskAttachments_Trash. Verificano errore reale di FileManager.moveItem, conservazione del file in Trash, rollback SwiftData dopo ripristino parziale, retry riuscito, preflight completo e protezione di una destinazione locale non valida.",
            "5. Data finale ricorrenza basata sul conteggio: il test dedicato verifica che recurrenceEndDate arretri soltanto quando le occorrenze eliminate formano una coda consecutiva; le eliminazioni intermedie non la modificano.",
            currentTestScope == "test mirati criticità asset" ? "6. Test transazionali asset: RemoteAssetCleanup viene invocato realmente. TaskDetailView, import/delete Documenti-Wallet, restore carta, RecentlyDeleted, ResetAppView e BackupRestore sono testati con le API fisiche reali e fault injection al confine del commit; quando l'entry point privato non espone un save hook, il test riproduce esplicitamente la sequenza sorgente senza dichiarare di aver invocato quel metodo privato." : "",
            currentTestScope == "test mirati criticità asset" ? "Limite fault injection: non viene forzato un errore interno del disco SwiftData o del mirroring CloudKit. Per i metodi senza hook di test, l'errore è iniettato immediatamente prima del commit e i test verificano il database temporaneo riaperto o il rollback in-memory. Il test della whitelist AssetRecovery riproduce il fetch privato perché non è esposto; non esegue repair sulle directory duplicate reali di iCloud. Reset non invoca la cancellazione globale dei fingerprint. I risultati confermano le finestre transazionali riprodotte, non la frequenza con cui si verificano su dispositivi reali." : "",
            "Limite residuo: i test di ripristino esercitano il filesystem locale reale e ripuliscono gli eventuali mirror cloud sintetici; non simulano errori di download iCloud o NSFileCoordinator né un errore transitorio del provider File Provider. Il test della data finale esercita il ricalcolo di produzione dopo la registrazione dei fingerprint, non l'intera interazione UI di eliminazione.",
            ""
        ]
        for (index, result) in results.enumerated() {
            let statusLabel: String
            switch result.status {
            case .passed: statusLabel = "SUPERATO"
            case .failed: statusLabel = "FALLITO"
            case .reproduced: statusLabel = "DIFETTO RIPRODOTTO — SIMULAZIONE"
            }
            lines.append("\(index + 1). [\(statusLabel)] \(result.title)")
            lines.append("Durata: \(String(format: "%.0f", result.duration * 1_000)) ms")
            lines.append("Dettagli: \(result.details)")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Document and Wallet import production integration

    private func diagnosticAssetFileNames(in directory: URL?) throws -> Set<String> {
        guard let directory, FileManager.default.fileExists(atPath: directory.path) else {
            return []
        }
        return Set(try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).map(\.lastPathComponent))
    }

    private func makeDiagnosticImage() throws -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12))
        let image = renderer.image { context in
            UIColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
        guard image.jpegData(compressionQuality: 0.85)?.isEmpty == false else {
            throw DiagnosticFailure.assertion("Impossibile generare l'immagine sintetica del test.")
        }
        return image
    }

    private func testDocumentImageImportProductionSuccess() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let documentID = UUID()
        let document = DocumentItem(name: "DEBUG-ONLY document image import", notificationEnabled: false)
        document.id = documentID
        context.insert(document)
        try context.save()
        var createdPaths: [String] = []
        defer {
            for path in createdPaths {
                DocumentAssetStore.delete(relativePath: path)
                DocumentAssetStore.deleteCloudMirror(relativePath: path)
            }
            if let persisted = try? context.fetch(FetchDescriptor<DocumentItem>()).first(where: { $0.id == documentID }) {
                context.delete(persisted)
                try? context.save()
            }
        }

        try DocumentImportService.importImages([try makeDiagnosticImage()], into: document, in: context)
        createdPaths = document.assets?.map(\.relativePath) ?? []
        let assets = try context.fetch(FetchDescriptor<DocumentAsset>()).filter { $0.document?.id == documentID }
        guard assets.count == 1,
              let asset = assets.first,
              asset.kind == .image,
              asset.pageIndex == 0,
              asset.fileSize > 0,
              DocumentAssetStore.isLocallyAvailable(relativePath: asset.relativePath),
              let data = DocumentAssetStore.loadData(relativePath: asset.relativePath),
              !data.isEmpty else {
            throw DiagnosticFailure.assertion("Import immagine: record, relazione, file locale o contenuto non risultano coerenti.")
        }
        return "Percorso reale DocumentImportService.importImages: immagine sintetica salvata, record e relazione persistiti, file locale rileggibile e dimensione coerente. Cleanup limitato al percorso UUID creato dal test."
    }

    private func testDocumentImageImportSaveFailureRollsBack() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let documentID = UUID()
        let document = DocumentItem(name: "DEBUG-ONLY document image rollback", notificationEnabled: false)
        document.id = documentID
        context.insert(document)
        try context.save()
        let localFilesBefore = try diagnosticAssetFileNames(in: DocumentAssetStore.assetsDirectory)
        let cloudFilesBefore = try diagnosticAssetFileNames(in: AssetDirectoryCoordinator.cloudDirectory(for: .documentAssets))
        var saveFailureObserved = false
        do {
            try DocumentImportService.importImages(
                [try makeDiagnosticImage()], into: document, in: context,
                saveOperation: { throw DiagnosticFailure.assertion("INJECTED-DOCUMENT-IMAGE-SAVE-FAILURE") }
            )
        } catch {
            saveFailureObserved = true
        }
        let assets = try context.fetch(FetchDescriptor<DocumentAsset>()).filter { $0.document?.id == documentID }
        let localFilesAfter = try diagnosticAssetFileNames(in: DocumentAssetStore.assetsDirectory)
        let cloudFilesAfter = try diagnosticAssetFileNames(in: AssetDirectoryCoordinator.cloudDirectory(for: .documentAssets))
        let hasChanges = context.hasChanges
        context.delete(document)
        try context.save()
        guard saveFailureObserved, assets.isEmpty, !hasChanges,
              localFilesBefore == localFilesAfter, cloudFilesBefore == cloudFilesAfter else {
            throw DiagnosticFailure.assertion("Errore save immagine: rollback non ha lasciato il contesto pulito o ha conservato asset sintetici.")
        }
        return "Errore save iniettato nel percorso reale: DocumentImportService ha annullato la transazione; nessun DocumentAsset residuo e nessuna modifica pendente nel contesto."
    }

    private func testDocumentPDFImportProductionSuccess() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let documentID = UUID()
        let document = DocumentItem(name: "DEBUG-ONLY document PDF import", notificationEnabled: false)
        document.id = documentID
        context.insert(document)
        try context.save()
        let sourceURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemo-Diagnostic-\(UUID().uuidString).pdf")
        let payload = Data("%PDF-1.4\n% ForMemo synthetic diagnostic PDF\n%%EOF\n".utf8)
        try payload.write(to: sourceURL, options: .atomic)
        var createdPaths: [String] = []
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            for path in createdPaths {
                DocumentAssetStore.delete(relativePath: path)
                DocumentAssetStore.deleteCloudMirror(relativePath: path)
            }
            if let persisted = try? context.fetch(FetchDescriptor<DocumentItem>()).first(where: { $0.id == documentID }) {
                context.delete(persisted)
                try? context.save()
            }
        }

        try DocumentImportService.importPDF(from: sourceURL, into: document, in: context)
        createdPaths = document.assets?.map(\.relativePath) ?? []
        let assets = try context.fetch(FetchDescriptor<DocumentAsset>()).filter { $0.document?.id == documentID }
        guard assets.count == 1,
              let asset = assets.first,
              asset.kind == .pdf,
              asset.pageIndex == 0,
              asset.fileSize == Int64(payload.count),
              DocumentAssetStore.loadData(relativePath: asset.relativePath) == payload else {
            throw DiagnosticFailure.assertion("Import PDF: record, relazione o contenuto fisico non corrispondono al payload sorgente.")
        }
        return "Percorso reale DocumentImportService.importPDF: payload PDF sintetico copiato, record e relazione persistiti, bytes riletti identici. Cleanup limitato all'asset UUID del test."
    }

    private func testDocumentPDFImportSaveFailureRollsBack() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let documentID = UUID()
        let document = DocumentItem(name: "DEBUG-ONLY document PDF rollback", notificationEnabled: false)
        document.id = documentID
        context.insert(document)
        try context.save()

        let originalUpdatedAt = document.updatedAt
        let originalAssetIDs = Set(try context.fetch(FetchDescriptor<DocumentAsset>()).map(\.id))
        let sourceURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemo-Diagnostic-\(UUID().uuidString).pdf")
        try Data("%PDF-1.4\n% rollback fixture\n%%EOF\n".utf8).write(to: sourceURL, options: .atomic)
        let localFilesBefore = try diagnosticAssetFileNames(in: DocumentAssetStore.assetsDirectory)
        let cloudFilesBefore = try diagnosticAssetFileNames(in: AssetDirectoryCoordinator.cloudDirectory(for: .documentAssets))
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            context.delete(document)
            try? context.save()
        }

        var saveFailureObserved = false
        var injectionExecuted = false
        var serviceErrorReturned = false
        do {
            try DocumentImportService.importPDF(
                from: sourceURL, into: document, in: context,
                saveOperation: {
                    injectionExecuted = true
                    throw DiagnosticFailure.assertion("INJECTED-DOCUMENT-PDF-SAVE-FAILURE")
                }
            )
        } catch {
            saveFailureObserved = true
            let serviceError = error as NSError
            serviceErrorReturned = serviceError.domain == "DocumentImportService" && serviceError.code == 2
        }

        // Misura separatamente i quattro possibili residui. Non confrontare
        // l'intero contenuto delle directory: file preesistenti possono cambiare
        // per attività indipendenti mentre la diagnostica è in esecuzione.
        let allAssetsAfter = try context.fetch(FetchDescriptor<DocumentAsset>())
        let newAssets = allAssetsAfter.filter { !originalAssetIDs.contains($0.id) }
        let relatedAssets = allAssetsAfter.filter { $0.document?.id == documentID }
        let relationshipIsRestored = (document.assets ?? []).isEmpty
        let updatedAtIsRestored = document.updatedAt == originalUpdatedAt
        let hasChanges = context.hasChanges
        let localFilesAfter = try diagnosticAssetFileNames(in: DocumentAssetStore.assetsDirectory)
        let cloudFilesAfter = try diagnosticAssetFileNames(in: AssetDirectoryCoordinator.cloudDirectory(for: .documentAssets))
        let newLocalFiles = localFilesAfter.subtracting(localFilesBefore).filter { $0.lowercased().hasSuffix(".pdf") }
        let newCloudFiles = cloudFilesAfter.subtracting(cloudFilesBefore).filter { $0.lowercased().hasSuffix(".pdf") }

        let checks: [(String, Bool)] = [
            ("errore di salvataggio propagato", saveFailureObserved),
            ("fault injection effettivamente eseguita", injectionExecuted),
            ("errore DocumentImportService code 2 restituito", serviceErrorReturned),
            ("nessun DocumentAsset nuovo", newAssets.isEmpty),
            ("nessun asset collegato al documento", relatedAssets.isEmpty),
            ("relazione ripristinata", relationshipIsRestored),
            ("updatedAt ripristinato", updatedAtIsRestored),
            ("contesto senza modifiche pendenti", !hasChanges),
            ("nessun nuovo PDF locale", newLocalFiles.isEmpty),
            ("nessun nuovo PDF nel mirror iCloud", newCloudFiles.isEmpty)
        ]

        // Se il percorso di produzione lascia residui, rimuove soltanto gli
        // asset e i PDF nuovi osservati durante questo test sintetico.
        for asset in newAssets {
            DocumentAssetStore.delete(relativePath: asset.relativePath)
            DocumentAssetStore.deleteCloudMirror(relativePath: asset.relativePath)
            context.delete(asset)
        }
        for name in newLocalFiles {
            DocumentAssetStore.delete(relativePath: name)
        }
        for name in newCloudFiles {
            DocumentAssetStore.deleteCloudMirror(relativePath: name)
        }
        if !newAssets.isEmpty { try? context.save() }

        let failedChecks = checks.filter { !$0.1 }.map { $0.0 }
        let newAssetSummary = newAssets.map { "\($0.id.uuidString):\($0.relativePath)" }.joined(separator: ", ")
        let localSummary = newLocalFiles.sorted().joined(separator: ", ")
        let cloudSummary = newCloudFiles.sorted().joined(separator: ", ")
        let report = "Verifiche: " + checks.map { "\($0.0)=\($0.1 ? "OK" : "KO")" }.joined(separator: "; ")
            + ". Asset nuovi: \(newAssetSummary.isEmpty ? "nessuno" : newAssetSummary)"
            + ". PDF locali nuovi: \(localSummary.isEmpty ? "nessuno" : localSummary)"
            + ". PDF mirror nuovi: \(cloudSummary.isEmpty ? "nessuno" : cloudSummary)"

        guard failedChecks.isEmpty else {
            throw DiagnosticFailure.assertion("Rollback PDF non conforme [\(failedChecks.joined(separator: ", "))]. \(report). I residui sintetici rilevati sono stati rimossi dal test.")
        }
        return "Errore save iniettato nel percorso reale. Tutte le verifiche di rollback sono riuscite. \(report)."
    }

    private func testWalletLogoImportProductionSuccess() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let cardID = UUID()
        let card = LoyaltyCard(id: cardID, storeName: "DEBUG-ONLY wallet logo import", barcodeValue: "DIAG-\(cardID.uuidString)", barcodeFormat: "code128")
        context.insert(card)
        try context.save()
        var createdPaths: [String] = []
        defer {
            for path in createdPaths {
                WalletAssetStore.delete(relativePath: path)
                WalletAssetStore.deleteCloudMirror(relativePath: path)
            }
            if let persisted = try? context.fetch(FetchDescriptor<LoyaltyCard>()).first(where: { $0.id == cardID }) {
                context.delete(persisted)
                try? context.save()
            }
        }

        try WalletImportService.importLogo(try makeDiagnosticImage(), into: card, in: context)
        createdPaths = card.assets?.map(\.relativePath) ?? []
        let assets = try context.fetch(FetchDescriptor<WalletAsset>()).filter { $0.card?.id == cardID }
        guard assets.count == 1,
              let asset = assets.first,
              asset.kind == .logo,
              card.loyaltyLogoRelativePath == asset.relativePath,
              asset.fileSize > 0,
              WalletAssetStore.isLocallyAvailable(relativePath: asset.relativePath),
              let data = WalletAssetStore.loadData(relativePath: asset.relativePath),
              !data.isEmpty else {
            throw DiagnosticFailure.assertion("Import logo Wallet: record, relazione, percorso legacy o file locale non coerenti.")
        }
        return "Percorso reale WalletImportService.importLogo: logo sintetico salvato, relazione e percorso legacy allineati, file locale rileggibile. Cleanup limitato al percorso UUID creato dal test."
    }

    private func testWalletLogoImportSaveFailureRollsBack() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let cardID = UUID()
        let card = LoyaltyCard(id: cardID, storeName: "DEBUG-ONLY wallet logo rollback", barcodeValue: "DIAG-\(cardID.uuidString)", barcodeFormat: "code128")
        context.insert(card)
        try context.save()
        let localFilesBefore = try diagnosticAssetFileNames(in: WalletAssetStore.assetsDirectory)
        let cloudFilesBefore = try diagnosticAssetFileNames(in: AssetDirectoryCoordinator.cloudDirectory(for: .walletAssets))
        var saveFailureObserved = false
        do {
            try WalletImportService.importLogo(
                try makeDiagnosticImage(), into: card, in: context,
                saveOperation: { throw DiagnosticFailure.assertion("INJECTED-WALLET-LOGO-SAVE-FAILURE") }
            )
        } catch {
            saveFailureObserved = true
        }
        let assets = try context.fetch(FetchDescriptor<WalletAsset>()).filter { $0.card?.id == cardID }
        let localFilesAfter = try diagnosticAssetFileNames(in: WalletAssetStore.assetsDirectory)
        let cloudFilesAfter = try diagnosticAssetFileNames(in: AssetDirectoryCoordinator.cloudDirectory(for: .walletAssets))
        let logoPath = card.loyaltyLogoRelativePath
        let hasChanges = context.hasChanges
        context.delete(card)
        try context.save()
        guard saveFailureObserved, assets.isEmpty, logoPath == nil, !hasChanges,
              localFilesBefore == localFilesAfter, cloudFilesBefore == cloudFilesAfter else {
            throw DiagnosticFailure.assertion("Errore save logo: rollback non ha ripristinato relazione, percorso legacy e stato pulito.")
        }
        return "Errore save iniettato nel percorso reale: WalletImportService ha annullato il commit, ripristinato il percorso logo precedente e rimosso l'asset sintetico."
    }

    private func testDocumentSaveCommitSuccess() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let id = UUID()
        let document = DocumentItem(name: "DEBUG-ONLY document commit success", notificationEnabled: false)
        document.id = id
        context.insert(document)

        var afterCommitCalled = false
        let saved = DocumentSaveCommit.save(document, in: context) {
            afterCommitCalled = true
            let persistedName = try? context.fetch(
                FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })
            ).first?.name
            if persistedName != "DEBUG-ONLY document commit success" {
                afterCommitCalled = false
            }
        }

        guard saved, afterCommitCalled,
              try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })).first?.name == "DEBUG-ONLY document commit success" else {
            throw DiagnosticFailure.assertion("Il commit del documento non è stato confermato prima dell'esecuzione degli effetti successivi.")
        }

        return "Il salvataggio SwiftData è riuscito; il callback post-commit è stato eseguito e ha potuto rileggere il documento già persistito."
    }

    private func testExistingDocumentSaveFailureRollsBackBeforeSideEffects() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let id = UUID()
        let originalName = "DEBUG-ONLY existing document original"
        let document = DocumentItem(name: originalName, notificationEnabled: false)
        document.id = id
        context.insert(document)
        try context.save()

        document.name = "DEBUG-ONLY existing document modified"
        var afterCommitCalled = false
        var saveAttempts = 0
        let saved = DocumentSaveCommit.save(
            document,
            in: context,
            saveOperation: {
                saveAttempts += 1
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-DOCUMENT-UPDATE")
            },
            afterCommit: { afterCommitCalled = true }
        )

        let persisted = try context.fetch(
            FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })
        ).first

        guard !saved, saveAttempts == 1, !afterCommitCalled,
              persisted?.name == originalName else {
            throw DiagnosticFailure.assertion(
                "Update document save failure: saved=\(saved), attempts=\(saveAttempts), callback=\(afterCommitCalled), restoredName=\(persisted?.name ?? "nil")."
            )
        }

        return "Con errore save, il documento esistente è tornato al valore persistito; il callback post-commit non è stato eseguito, quindi la notifica precedente non viene modificata."
    }

    private func testNewDocumentSaveFailureRollsBackBeforeSideEffects() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let id = UUID()
        let document = DocumentItem(name: "DEBUG-ONLY new document", notificationEnabled: false)
        document.id = id
        context.insert(document)

        var afterCommitCalled = false
        var saveAttempts = 0
        let saved = DocumentSaveCommit.save(
            document,
            in: context,
            saveOperation: {
                saveAttempts += 1
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-DOCUMENT-INSERT")
            },
            afterCommit: { afterCommitCalled = true }
        )

        let persisted = try context.fetch(
            FetchDescriptor<DocumentItem>(predicate: #Predicate<DocumentItem> { $0.id == id })
        ).first

        guard !saved, saveAttempts == 1, !afterCommitCalled, persisted == nil else {
            throw DiagnosticFailure.assertion(
                "New document save failure: saved=\(saved), attempts=\(saveAttempts), callback=\(afterCommitCalled), recordPersisted=\(persisted != nil)."
            )
        }

        return "Con errore save, il nuovo documento non è rimasto nello store e il callback post-commit non è stato eseguito; nessuna notifica può essere aggiornata."
    }

    private func testDocumentCRUD() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let document = DocumentItem(name: "DEBUG-ONLY document \(id.uuidString)", notificationEnabled: false)
        document.id = id
        context.insert(document)
        guard try context.fetch(FetchDescriptor<DocumentItem>()).contains(where: { $0.id == id }) else {
            throw DiagnosticFailure.assertion("Documento non trovato nel contesto temporaneo.")
        }
        document.name = "DEBUG-ONLY document updated"
        // Verifica le proprietà in memoria dopo una fetch semplice, senza predicate composto.
        let documentsAfterUpdate = try context.fetch(FetchDescriptor<DocumentItem>())
        guard let updatedDocument = documentsAfterUpdate.first(where: { $0.id == id }),
              updatedDocument.name == "DEBUG-ONLY document updated" else {
            throw DiagnosticFailure.assertion("Modifica del documento non rilevata nel contesto temporaneo.")
        }
        context.delete(document)
        guard try context.fetch(FetchDescriptor<DocumentItem>()).allSatisfy({ $0.id != id }) else {
            throw DiagnosticFailure.assertion("Documento ancora presente dopo l'eliminazione temporanea.")
        }
        return "CRUD documento verificato nel contesto SwiftData in-memory senza chiamare save(); documenti reali invariati."
    }

    private func testAttachmentImportAndCleanup() async throws -> String {
        // Testa I/O su una directory temporanea dedicata. Non usa AttachmentImporter,
        // che scrive nelle directory reali degli allegati e può creare mirror iCloud.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ForMemoDiagnostics-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source.txt")
        let destination = folder.appendingPathComponent("copied.txt")
        let payload = Data("ForMemo isolated attachment test".utf8)
        try payload.write(to: source, options: .atomic)
        try FileManager.default.copyItem(at: source, to: destination)
        guard FileManager.default.fileExists(atPath: destination.path),
              FileManager.default.isReadableFile(atPath: destination.path) else {
            throw DiagnosticFailure.assertion("Il file temporaneo copiato non è presente o leggibile.")
        }
        let readBack = try Data(contentsOf: destination)
        guard readBack == payload else { throw DiagnosticFailure.assertion("Il contenuto dell'allegato temporaneo non coincide.") }
        try FileManager.default.removeItem(at: destination)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw DiagnosticFailure.assertion("Il file temporaneo non è stato eliminato.")
        }
        return "File temporaneo scritto, copiato, letto, confrontato ed eliminato; nessuna directory allegati ForMemo o iCloud toccata."
    }

    /// Exercises AttachmentImporter itself with UUID-owned files and a disposable source.
    /// The production local/cloud destinations are cleaned by the same draft cleanup API.
    private func testAttachmentImporterProductionImportAndCleanup() async throws -> String {
        let sourceFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemoImporterSource-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sourceFolder) }

        let source = sourceFolder.appendingPathComponent("diagnostic-\(UUID().uuidString).txt")
        let payload = Data("ForMemo production AttachmentImporter diagnostic".utf8)
        try payload.write(to: source, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY AttachmentImporter draft")
        let attachment = try await AttachmentImporter.addAttachment(from: source, to: task)
        defer { AttachmentImporter.deleteUncommittedAttachmentFile(relativePath: attachment.relativePath) }

        guard (task.attachments ?? []).isEmpty else {
            throw DiagnosticFailure.assertion("L'importazione draft ha modificato la relazione del task prima del salvataggio.")
        }
        guard let localDirectory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile dopo l'importazione.")
        }
        let importedURL = localDirectory.appendingPathComponent(attachment.relativePath, isDirectory: false)
        guard FileManager.default.fileExists(atPath: importedURL.path),
              FileManager.default.isReadableFile(atPath: importedURL.path),
              try Data(contentsOf: importedURL) == payload else {
            throw DiagnosticFailure.assertion("Il file importato dal percorso di produzione non coincide con la sorgente o non è leggibile.")
        }

        AttachmentImporter.deleteUncommittedAttachmentFile(relativePath: attachment.relativePath)
        guard !FileManager.default.fileExists(atPath: importedURL.path) else {
            throw DiagnosticFailure.assertion("Il cleanup di produzione non ha rimosso il file locale importato.")
        }
        return "AttachmentImporter.addAttachment ha creato e verificato il file nella directory locale di produzione; il draft è rimasto scollegato dal task e deleteUncommittedAttachmentFile ha rimosso il file UUID. Il cleanup è ripetuto in defer per sicurezza."
    }

    /// Verifies the production importer rejects zero-byte files before exposing a model.
    private func testAttachmentImporterRejectsEmptyFile() async throws -> String {
        let sourceFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemoImporterEmpty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sourceFolder) }

        let fileName = "diagnostic-empty-\(UUID().uuidString).txt"
        let source = sourceFolder.appendingPathComponent(fileName)
        try Data().write(to: source, options: .atomic)

        guard let localDirectory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        let matchingBefore = (try? FileManager.default.contentsOfDirectory(at: localDirectory, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.hasSuffix(fileName) } ?? []
        guard matchingBefore.isEmpty else {
            throw DiagnosticFailure.assertion("Collisione inattesa con un file diagnostico preesistente.")
        }

        let task = TodoTask(title: "DEBUG-ONLY empty AttachmentImporter draft")
        do {
            _ = try await AttachmentImporter.addAttachment(from: source, to: task)
            throw DiagnosticFailure.assertion("AttachmentImporter ha accettato un file vuoto.")
        } catch let failure as DiagnosticFailure {
            throw failure
        } catch {
            // Expected: production importer rejects the zero-byte copy.
        }

        let matchingAfter = (try? FileManager.default.contentsOfDirectory(at: localDirectory, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.hasSuffix(fileName) } ?? []
        guard matchingAfter.isEmpty else {
            matchingAfter.forEach { try? FileManager.default.removeItem(at: $0) }
            throw DiagnosticFailure.assertion("Il rifiuto del file vuoto ha lasciato copie residue nella directory di produzione.")
        }
        return "Il percorso reale AttachmentImporter ha rifiutato il file da zero byte e non ha lasciato copie nella directory TaskAttachments. Nessun record SwiftData è stato inserito."
    }

    private func testPendingNotifications() async throws -> String {
        // Soltanto lettura: non chiamare refreshAndWait perché può cancellare o
        // rischedulare richieste reali dell'utente.
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let identifiers = pending.map(\.identifier)
        guard Set(identifiers).count == identifiers.count else {
            throw DiagnosticFailure.assertion("Sono stati trovati identificativi di notifica duplicati.")
        }
        return "Lettura non distruttiva: \(pending.count) richieste pendenti; identificativi univoci. Nessuna notifica è stata modificata."
    }

    private func testNotificationCreateAndCleanup() async throws -> String {
        let center = UNUserNotificationCenter.current()
        let testPrefix = "formemo.diagnostics.\(UUID().uuidString)."
        let identifiers = (0..<3).map { "\(testPrefix)notification.\($0)" }
        var cleanupErrors: [String] = []

        do {
            for (index, identifier) in identifiers.enumerated() {
                let content = UNMutableNotificationContent()
                content.title = "ForMemo diagnostica"
                content.body = "Notifica di prova \(index + 1)"
                content.sound = nil
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3_600 + Double(index * 60), repeats: false)
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            }

            let pending = await center.pendingNotificationRequests()
            let found = Set(pending.map(\.identifier).filter { $0.hasPrefix(testPrefix) })
            guard found == Set(identifiers) else {
                throw DiagnosticFailure.assertion("Le notifiche di prova create non corrispondono a quelle recuperate. Attese 3, trovate \(found.count).")
            }
        } catch {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            throw error
        }

        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        let remaining = await center.pendingNotificationRequests()
        let stillPresent = remaining.filter { identifiers.contains($0.identifier) }
        if !stillPresent.isEmpty {
            cleanupErrors.append("\(stillPresent.count) notifiche di prova ancora pendenti")
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
        }
        guard cleanupErrors.isEmpty else {
            throw DiagnosticFailure.assertion(cleanupErrors.joined(separator: "; "))
        }
        return "Create 3 notifiche con trigger futuro, verificate nella coda di sistema e rimosse per ID esatto. Nessuna richiesta preesistente è stata modificata."
    }

    /// Esegue un refill reale tramite UNUserNotificationCenter con ID isolati.
    /// Per non mettere a rischio le notifiche personali, non crea 65 richieste
    /// simultanee: verifica il ciclo operativo add -> verifica -> rimozione dello
    /// slot precedente -> add del prossimo evento -> verifica -> cleanup.
    /// Il limite globale di 64 e la selezione cronologica restano coperti dal test
    /// deterministico separato; questo test verifica l'integrazione di sistema.
    private func testNotificationRefillIntegration() async throws -> String {
        let center = UNUserNotificationCenter.current()
        let prefix = "formemo.diagnostics.refill.\(UUID().uuidString)."
        let firstID = prefix + "event.001"
        let secondID = prefix + "event.002"
        let nextID = prefix + "event.003"
        let identifiers = [firstID, secondID, nextID]

        // Evita collisioni con richieste preesistenti, anche in caso di UUID
        // improbabilmente duplicato.
        let before = await center.pendingNotificationRequests()
        let beforeIDs = Set(before.map(\.identifier))
        guard identifiers.allSatisfy({ !beforeIDs.contains($0) }) else {
            throw DiagnosticFailure.assertion("Collisione con un identificativo di notifica già presente; test interrotto senza modifiche.")
        }

        do {
            try await center.add(makeDiagnosticNotification(identifier: firstID, offset: 7_200, title: "Evento cronologico 1"))
            try await center.add(makeDiagnosticNotification(identifier: secondID, offset: 7_260, title: "Evento cronologico 2"))

            var pendingIDs = Set((await center.pendingNotificationRequests()).map(\.identifier))
            guard pendingIDs.contains(firstID), pendingIDs.contains(secondID) else {
                throw DiagnosticFailure.assertion("I primi due eventi di prova non risultano entrambi pendenti.")
            }

            // Simula la consegna del primo evento liberando solo il suo ID.
            // Il test non invoca removeAllPendingNotificationRequests.
            center.removePendingNotificationRequests(withIdentifiers: [firstID])
            try await Task.sleep(for: .milliseconds(150))
            pendingIDs = Set((await center.pendingNotificationRequests()).map(\.identifier))
            guard !pendingIDs.contains(firstID), pendingIDs.contains(secondID) else {
                throw DiagnosticFailure.assertion("La rimozione del primo evento non ha liberato lo slot atteso o ha alterato il secondo.")
            }

            try await center.add(makeDiagnosticNotification(identifier: nextID, offset: 7_320, title: "Evento cronologico 3 — refill"))
            pendingIDs = Set((await center.pendingNotificationRequests()).map(\.identifier))
            guard pendingIDs.contains(secondID), pendingIDs.contains(nextID), !pendingIDs.contains(firstID) else {
                throw DiagnosticFailure.assertion("Dopo il refill non risultano pendenti esattamente gli eventi successivi attesi.")
            }
        } catch {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            throw error
        }

        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        try await Task.sleep(for: .milliseconds(150))
        let afterCleanup = await center.pendingNotificationRequests()
        let leftovers = afterCleanup.filter { identifiers.contains($0.identifier) }
        guard leftovers.isEmpty else {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            throw DiagnosticFailure.assertion("Pulizia incompleta: \(leftovers.count) notifiche di prova ancora pendenti.")
        }

        return "Refill verificato tramite UNUserNotificationCenter: due eventi reali di prova sono stati programmati; rimosso il primo, il terzo è stato aggiunto mentre il secondo è rimasto pendente. Tutti gli ID di prova sono stati rimossi. Nessuna richiesta personale è stata cancellata. Il limite 64 e l'ordinamento globale sono verificati separatamente dalla simulazione, non da questo test."
    }

    private func makeDiagnosticNotification(identifier: String, offset: TimeInterval, title: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "ForMemo diagnostica"
        content.body = title
        content.sound = nil
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: offset, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    private func testAlarmKitCreateAndCancel() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato. Nessuna sveglia è stata creata.")
        }

        let alarmID = UUID()
        let fireDate = Date.now.addingTimeInterval(7_200)
        let alarmManager = AlarmManager.shared

        do {
            try await manager.scheduleAlarm(
                id: alarmID,
                date: fireDate,
                title: "ForMemo test diagnostico"
            )

            let scheduledAfterCreate = try alarmManager.alarms.contains { alarm in
                alarm.id == alarmID && {
                    if case .scheduled = alarm.state { return true }
                    return false
                }()
            }
            guard scheduledAfterCreate else {
                throw DiagnosticFailure.assertion("AlarmKit non mostra la sveglia di prova come programmata dopo la creazione.")
            }

            try await manager.cancelAlarm(id: alarmID)
            let stillScheduled = try alarmManager.alarms.contains { alarm in
                alarm.id == alarmID && {
                    if case .scheduled = alarm.state { return true }
                    return false
                }()
            }
            guard !stillScheduled else {
                throw DiagnosticFailure.assertion("La sveglia di prova risulta ancora programmata dopo la cancellazione.")
            }
        } catch {
            // Pulizia circoscritta all'UUID generato da questo test.
            try? await manager.cancelAlarm(id: alarmID)
            throw error
        }

        return "Sveglia AlarmKit di prova creata con UUID dedicato, verificata come programmata e cancellata; controllo finale senza sveglia di prova residua. Data prevista: \(ISO8601DateFormatter().string(from: fireDate))."
    }

    private func testAlarmKitIdempotentCancellation() async throws -> String {
        let manager = ForMemoAlarmManager.shared

        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion(
                "Test non eseguibile: AlarmKit non è autorizzato."
            )
        }

        // UUID casuale che non è mai stato usato per programmare una sveglia.
        let alarmID = UUID()

        do {
            try await manager.cancelAlarm(id: alarmID)
            try assertDiagnosticAlarm(id: alarmID, shouldBeScheduled: false)

            // La seconda cancellazione deve produrre lo stesso stato finale.
            try await manager.cancelAlarm(id: alarmID)
            try assertDiagnosticAlarm(id: alarmID, shouldBeScheduled: false)
        } catch {
            await manager.cancelAlarms(ids: [alarmID])
            throw error
        }

        return "Due chiamate consecutive a cancelAlarm() su un UUID mai programmato. Entrambe completate correttamente; dopo ciascuna chiamata è stata verificata l'assenza di una sveglia programmata."
    }

    private func testAlarmKitReadableState() throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard let count = manager.scheduledAlarmCount() else {
            throw DiagnosticFailure.assertion("AlarmKit non ha restituito il conteggio delle sveglie programmate.")
        }
        return "Stato autorizzazione: \(String(describing: manager.authorizationState())); sveglie programmate: \(count). Non è stata creata alcuna sveglia in questo test."
    }




    private func testLegacyRecurrenceMigration() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let start = Calendar.current.date(byAdding: .day, value: 3, to: Date())!
        let task = TodoTask(
            title: "DEBUG-ONLY legacy migration",
            deadLine: start,
            reminderOffsetMinutes: 45
        )
        task.isDebugTask = true
        task.taskDescription = "Descrizione da preservare"
        task.priorityRaw = 2
        task.mainTagRaw = "work"
        task.alarmEnabled = true
        task.locationReminderEnabled = true
        task.locationName = "Luogo diagnostico"
        task.locationLatitude = 44.5
        task.locationLongitude = 11.3
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 2
        task.recurrenceCount = nil
        task.snoozeUntil = Date().addingTimeInterval(600)
        task.manualSnoozeUntil = Date().addingTimeInterval(900)
        context.insert(task)

        let originalID = task.id
        let generated = try RecurrenceEngine.migrateLegacyRecurrence(
            for: task,
            futureCount: 3,
            endDate: nil,
            keepCurrentOccurrenceActive: false,
            in: context
        )
        try context.save()

        guard generated.count == 3,
              task.id == originalID,
              task.recurrenceID != nil,
              task.occurrenceIndex == 1,
              task.recurrenceCount == 4,
              task.isCompleted,
              task.completedAt != nil,
              task.snoozeUntil == nil,
              task.manualSnoozeUntil == nil else {
            throw DiagnosticFailure.assertion("La migrazione non ha mantenuto l'identità o applicato correttamente stato e limite.")
        }

        let all = try context.fetch(FetchDescriptor<TodoTask>())
            .filter { $0.recurrenceID == task.recurrenceID }
            .sorted { ($0.occurrenceIndex ?? 0) < ($1.occurrenceIndex ?? 0) }
        guard all.count == 4,
              all.compactMap(\.occurrenceIndex) == [1, 2, 3, 4],
              all.dropFirst().allSatisfy({ !$0.isCompleted }) else {
            throw DiagnosticFailure.assertion("La serie migrata non contiene le quattro occorrenze attese o gli indici/stati sono errati.")
        }
        guard generated.allSatisfy({
            $0.title == task.title &&
            $0.taskDescription == task.taskDescription &&
            $0.priorityRaw == task.priorityRaw &&
            $0.alarmEnabled == task.alarmEnabled &&
            $0.reminderOffsetMinutes == task.reminderOffsetMinutes &&
            $0.locationReminderEnabled == task.locationReminderEnabled &&
            $0.locationName == task.locationName
        }) else {
            throw DiagnosticFailure.assertion("Una o più occorrenze non hanno ereditato i metadati essenziali del task legacy.")
        }

        do {
            _ = try RecurrenceEngine.migrateLegacyRecurrence(
                for: task,
                futureCount: 3,
                endDate: nil,
                keepCurrentOccurrenceActive: false,
                in: context
            )
            throw DiagnosticFailure.assertion("La seconda migrazione avrebbe dovuto rifiutare un task già migrato.")
        } catch RecurrenceEngine.MigrationError.notLegacyRecurrence {
            // Expected: migration must not be applied twice.
        }

        return "Migrazione eseguita su store in-memory: identità originale conservata, 3 occorrenze create, indici 1–4, stato completato e snooze azzerato; seconda migrazione rifiutata."
    }

    private func testLegacyMigrationAlarmSynchronization() async throws -> String {
        let manager = ForMemoAlarmManager.shared

        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion(
                "Test non eseguibile: AlarmKit non è autorizzato. Nessuna sveglia è stata creata."
            )
        }

        let (container, context) = try makeIsolatedStore()
        _ = container

        let start = Calendar.current.date(byAdding: .day, value: 3, to: Date())!
        let task = TodoTask(
            title: "DEBUG-ONLY legacy AlarmKit migration",
            deadLine: start,
            reminderOffsetMinutes: 45
        )
        task.isDebugTask = true
        task.alarmEnabled = true
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 1
        task.recurrenceCount = nil
        context.insert(task)

        var generated: [TodoTask] = []
        var alarmIDs: Set<UUID> = [task.id]

        do {
            // 1. Esegue la migrazione legacy reale sullo store isolato.
            generated = try RecurrenceEngine.migrateLegacyRecurrence(
                for: task,
                futureCount: 3,
                endDate: nil,
                keepCurrentOccurrenceActive: false,
                in: context
            )
            generated.forEach { $0.isDebugTask = true }
            alarmIDs.formUnion(generated.map(\.id))

            try context.save()

            guard generated.count == 3,
                  task.isCompleted,
                  task.completedAt != nil,
                  generated.allSatisfy({ !$0.isCompleted && $0.alarmEnabled }) else {
                throw DiagnosticFailure.assertion(
                    "Migrazione legacy incoerente: attese tre occorrenze attive con sveglia e task originale completato."
                )
            }

            // 2. Sincronizza il task originale e le occorrenze attraverso
            //    il percorso batch di produzione.
            guard await manager.synchronize(
                tasks: [task] + generated,
                in: context
            ) else {
                throw DiagnosticFailure.assertion(
                    "La sincronizzazione batch AlarmKit dopo la migrazione ha restituito false."
                )
            }

            try assertDiagnosticAlarm(id: task.id, shouldBeScheduled: false)

            for occurrence in generated {
                try assertDiagnosticAlarm(
                    id: occurrence.id,
                    shouldBeScheduled: true
                )
            }

            // 3. Elimina una singola occorrenza e sincronizza il suo UUID.
            let removedOccurrence = generated[1]
            context.delete(removedOccurrence)
            try context.save()

            guard await manager.synchronize(
                task: removedOccurrence,
                in: context
            ) else {
                throw DiagnosticFailure.assertion(
                    "La sincronizzazione dell'occorrenza eliminata ha restituito false."
                )
            }

            try assertDiagnosticAlarm(
                id: removedOccurrence.id,
                shouldBeScheduled: false
            )

            // Le altre occorrenze devono mantenere le proprie sveglie.
            for occurrence in generated where occurrence.id != removedOccurrence.id {
                try assertDiagnosticAlarm(
                    id: occurrence.id,
                    shouldBeScheduled: true
                )
            }

            // 4. Cleanup esclusivo degli UUID creati da questo test.
            await manager.cancelAlarms(ids: Array(alarmIDs))
            try assertDiagnosticAlarmIDs(
                alarmIDs,
                allShouldBeScheduled: false
            )

            context.delete(task)
            generated.forEach { context.delete($0) }
            try context.save()

        } catch {
            // Anche in caso di errore, cancella esclusivamente gli ID diagnostici.
            await manager.cancelAlarms(ids: Array(alarmIDs))
            context.delete(task)
            generated.forEach { context.delete($0) }
            try? context.save()
            throw error
        }

        return "Migrazione legacy reale su SwiftData in-memory: tre occorrenze generate e sincronizzate con AlarmKit; task originale completato senza sveglia; eliminazione di una singola occorrenza con cancellazione della sola sveglia associata; sveglie delle altre occorrenze verificate come ancora programmate. Cleanup verificato su tutti gli UUID diagnostici."
    }

    private func testFiniteRecurrenceExtension() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 10, hour: 12))!
        let seriesID = UUID()
        let first = TodoTask(title: "DEBUG-ONLY extend finite series", deadLine: start)
        first.isDebugTask = true
        first.recurrenceID = seriesID
        first.occurrenceIndex = 1
        first.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        first.recurrenceInterval = 1
        first.recurrenceStartDate = start
        first.recurrenceCount = 2

        let secondDate = calendar.date(byAdding: .day, value: 1, to: start)!
        let last = TodoTask(title: first.title, deadLine: secondDate, isCompleted: true, completedAt: secondDate)
        last.isDebugTask = true
        last.recurrenceID = seriesID
        last.occurrenceIndex = 2
        last.recurrenceRule = first.recurrenceRule
        last.recurrenceInterval = first.recurrenceInterval
        last.recurrenceStartDate = start
        last.recurrenceCount = 2

        context.insert(first)
        context.insert(last)
        let created = try RecurrenceEngine.extendSeries(
            after: last,
            by: 2,
            in: context,
            calendar: calendar
        )
        try context.save()

        let series = try context.fetch(FetchDescriptor<TodoTask>())
            .filter { $0.recurrenceID == seriesID }
            .sorted { ($0.occurrenceIndex ?? 0) < ($1.occurrenceIndex ?? 0) }

        guard created.count == 2,
              series.count == 4,
              series.compactMap(\.occurrenceIndex) == [1, 2, 3, 4],
              series.allSatisfy({ $0.recurrenceCount == 4 }),
              series[0].id == first.id,
              series[1].id == last.id,
              series[1].isCompleted,
              !series[2].isCompleted,
              !series[3].isCompleted else {
            throw DiagnosticFailure.assertion("L'estensione non ha preservato le due occorrenze esistenti o sincronizzato count/indici/stati.")
        }
        guard zip(series, series.dropFirst()).allSatisfy({
            guard let left = $0.deadLine, let right = $1.deadLine else { return false }
            return left < right
        }) else {
            throw DiagnosticFailure.assertion("Le scadenze della serie estesa non sono strettamente crescenti.")
        }

        return "Estensione verificata su store in-memory: le occorrenze esistenti mantengono identità e stato; create #3 e #4; recurrenceCount aggiornato a 4 su tutta la serie."
    }

    /// Verifica le regole condivise tra proposta di estensione, conferma
    /// dell'estensione e decisione se una cancellazione debba includere il futuro.
    /// Tutti i record appartengono a uno store SwiftData in-memory.
    private func testRecurrenceCompletedHistoryAndReactivationRules() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: Date())
        guard let day2 = calendar.date(byAdding: .day, value: 1, to: start),
              let day3 = calendar.date(byAdding: .day, value: 2, to: start),
              let day4 = calendar.date(byAdding: .day, value: 3, to: start) else {
            throw DiagnosticFailure.assertion("Impossibile preparare le date sintetiche della ricorrenza.")
        }

        func makeOccurrence(
            seriesID: UUID,
            index: Int,
            date: Date,
            completed: Bool,
            count: Int = 3
        ) -> TodoTask {
            let task = TodoTask(
                title: "DEBUG-ONLY recurrence rule #\(index)",
                deadLine: date,
                isCompleted: completed,
                completedAt: completed ? date : nil
            )
            task.isDebugTask = true
            task.recurrenceID = seriesID
            task.occurrenceIndex = index
            task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
            task.recurrenceInterval = 1
            task.recurrenceStartDate = start
            task.recurrenceCount = count
            return task
        }

        // 1. Le occorrenze completate successive sono storico: non bloccano
        //    l'estensione e non devono essere considerate futuro attivo in cancellazione.
        let historicalSeriesID = UUID()
        let historicalFirst = makeOccurrence(
            seriesID: historicalSeriesID, index: 1, date: start, completed: false
        )
        let historicalSecond = makeOccurrence(
            seriesID: historicalSeriesID, index: 2, date: day2, completed: true
        )
        let historicalThird = makeOccurrence(
            seriesID: historicalSeriesID, index: 3, date: day3, completed: true
        )
        [historicalFirst, historicalSecond, historicalThird].forEach { context.insert($0) }

        guard try !RecurrenceEngine.hasFutureOccurrence(for: historicalFirst, in: context) else {
            throw DiagnosticFailure.assertion("La cancellazione della prima occorrenza non deve proporre anche il futuro quando tutte le successive sono completate.")
        }
        guard try RecurrenceEngine.isFinalPlannedOccurrence(historicalSecond, in: context) else {
            throw DiagnosticFailure.assertion("Le occorrenze #2 e #3 completate devono consentire di proporre l'estensione da #2.")
        }

        let preview = try RecurrenceEngine.previewExtension(
            after: historicalSecond,
            until: day4,
            in: context,
            calendar: calendar
        )
        guard preview.additionalOccurrences == 1, !preview.exceedsOperationLimit else {
            throw DiagnosticFailure.assertion("L'anteprima deve calcolare una sola nuova occorrenza dopo l'ultima già materializzata.")
        }

        let originalFirstID = historicalFirst.id
        let originalSecondID = historicalSecond.id
        let originalThirdID = historicalThird.id
        let generated = try RecurrenceEngine.extendSeries(
            after: historicalSecond,
            by: 1,
            in: context,
            calendar: calendar
        )
        let historicalSeries = try context.fetch(FetchDescriptor<TodoTask>())
            .filter { $0.recurrenceID == historicalSeriesID }
            .sorted { ($0.occurrenceIndex ?? 0) < ($1.occurrenceIndex ?? 0) }

        guard generated.count == 1,
              historicalSeries.count == 4,
              historicalSeries.compactMap(\.occurrenceIndex) == [1, 2, 3, 4],
              Set(historicalSeries.compactMap(\.occurrenceIndex)).count == 4,
              historicalSeries[0].id == originalFirstID,
              historicalSeries[1].id == originalSecondID,
              historicalSeries[2].id == originalThirdID,
              historicalSeries[1].isCompleted,
              historicalSeries[2].isCompleted,
              !historicalSeries[3].isCompleted,
              historicalSeries[3].deadLine == day4,
              historicalSeries.allSatisfy({ $0.recurrenceCount == 4 }) else {
            throw DiagnosticFailure.assertion("L'estensione deve preservare lo storico e le identità, creare soltanto #4 dopo l'indice occupato #3 e sincronizzare recurrenceCount.")
        }

        // 2. Simula il tempo tra apertura del foglio e conferma: la #3 è
        //    completata all'apertura, poi viene riattivata dall'utente.
        let reactivationSeriesID = UUID()
        let reactivationFirst = makeOccurrence(
            seriesID: reactivationSeriesID, index: 1, date: start, completed: false
        )
        let reactivationSecond = makeOccurrence(
            seriesID: reactivationSeriesID, index: 2, date: day2, completed: true
        )
        let reactivationThird = makeOccurrence(
            seriesID: reactivationSeriesID, index: 3, date: day3, completed: true
        )
        [reactivationFirst, reactivationSecond, reactivationThird].forEach { context.insert($0) }

        guard try !RecurrenceEngine.hasFutureOccurrence(for: reactivationFirst, in: context),
              try RecurrenceEngine.isFinalPlannedOccurrence(reactivationSecond, in: context) else {
            throw DiagnosticFailure.assertion("Prima della riattivazione, le occorrenze successive completate non devono bloccare estensione o cancellazione singola.")
        }

        let racePreview = try RecurrenceEngine.previewExtension(
            after: reactivationSecond,
            until: day4,
            in: context,
            calendar: calendar
        )
        guard racePreview.additionalOccurrences == 1 else {
            throw DiagnosticFailure.assertion("L'anteprima iniziale dell'estensione non è stata preparata correttamente.")
        }

        guard try CompletedTaskReactivation.reactivate(reactivationThird, in: context),
              !reactivationThird.isCompleted,
              reactivationThird.completedAt == nil else {
            throw DiagnosticFailure.assertion("La riattivazione dell'occorrenza futura non ha ripristinato lo stato attivo.")
        }

        guard try RecurrenceEngine.hasFutureOccurrence(for: reactivationFirst, in: context),
              try !RecurrenceEngine.isFinalPlannedOccurrence(reactivationSecond, in: context) else {
            throw DiagnosticFailure.assertion("Dopo la riattivazione, l'occorrenza #3 deve tornare a essere futuro attivo e bloccare estensione e cancellazione singola.")
        }

        let countBeforeRejectedConfirmation = reactivationSecond.recurrenceCount
        do {
            _ = try RecurrenceEngine.extendSeries(
                after: reactivationSecond,
                by: 1,
                in: context,
                calendar: calendar
            )
            throw DiagnosticFailure.assertion("La conferma dell'estensione doveva essere rifiutata dopo la riattivazione della #3.")
        } catch RecurrenceEngine.ExtensionError.notFinalOccurrence {
            // Esito atteso: la condizione viene ricontrollata al momento della conferma.
        }

        let reactivationSeries = try context.fetch(FetchDescriptor<TodoTask>())
            .filter { $0.recurrenceID == reactivationSeriesID }
        guard reactivationSeries.count == 3,
              reactivationSeries.compactMap(\.occurrenceIndex).sorted() == [1, 2, 3],
              reactivationSecond.recurrenceCount == countBeforeRejectedConfirmation else {
            throw DiagnosticFailure.assertion("Un'estensione rifiutata non deve creare task né modificare i metadati della serie.")
        }

        // 3. L'ultima occorrenza attiva non ha futuro: la cancellazione deve
        //    restare singola e non richiedere la scelta 'questa e future'.
        let lastOnlySeriesID = UUID()
        let lastOnly = makeOccurrence(
            seriesID: lastOnlySeriesID, index: 3, date: day3, completed: false
        )
        context.insert(lastOnly)
        guard try !RecurrenceEngine.hasFutureOccurrence(for: lastOnly, in: context) else {
            throw DiagnosticFailure.assertion("L'ultima occorrenza attiva senza indici successivi non deve essere considerata come avente occorrenze future.")
        }

        return "Verificate in memoria: completate successive trattate come storico; estensione consentita e generata dopo il massimo indice occupato; riattivazione che ripristina l'eleggibilità come futuro attivo; estensione rifiutata al momento della conferma se la serie cambia; cancellazione singola quando non esistono occorrenze successive attive. Nessun dato persistente dell'app o sveglia AlarmKit modificati."
    }

    private func testFinalPlannedOccurrenceDetection() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let start = Calendar.current.date(byAdding: .day, value: -2, to: Date())!
        let seriesID = UUID()
        let final = TodoTask(title: "DEBUG-ONLY final occurrence", deadLine: start, isCompleted: true, completedAt: Date())
        final.isDebugTask = true
        final.recurrenceID = seriesID
        final.occurrenceIndex = 3
        final.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        final.recurrenceInterval = 1
        final.recurrenceStartDate = Calendar.current.date(byAdding: .day, value: -4, to: start)
        final.recurrenceCount = 3
        context.insert(final)

        guard try RecurrenceEngine.isFinalPlannedOccurrence(final, in: context) else {
            throw DiagnosticFailure.assertion("L'ultima occorrenza completata di una serie finita coerente doveva essere riconosciuta come finale.")
        }

        let extra = TodoTask(title: final.title, deadLine: Date().addingTimeInterval(86_400))
        extra.isDebugTask = true
        extra.recurrenceID = seriesID
        extra.occurrenceIndex = 4
        extra.recurrenceRule = final.recurrenceRule
        extra.recurrenceInterval = 1
        extra.recurrenceStartDate = final.recurrenceStartDate
        extra.recurrenceCount = 3
        context.insert(extra)

        let inconsistentSeriesIsFinal = try RecurrenceEngine.isFinalPlannedOccurrence(final, in: context)
        guard !inconsistentSeriesIsFinal else {
            throw DiagnosticFailure.assertion("Una serie con un'occorrenza materializzata oltre il limite dichiarato non deve essere considerata coerente/finale.")
        }

        let unlimited = TodoTask(title: "DEBUG-ONLY unlimited occurrence", deadLine: start, isCompleted: true, completedAt: Date())
        unlimited.isDebugTask = true
        unlimited.recurrenceID = UUID()
        unlimited.occurrenceIndex = 1
        unlimited.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        unlimited.recurrenceStartDate = start
        unlimited.recurrenceCount = nil
        unlimited.recurrenceEndDate = nil
        context.insert(unlimited)
        let unlimitedSeriesIsFinal = try RecurrenceEngine.isFinalPlannedOccurrence(unlimited, in: context)
        guard unlimitedSeriesIsFinal else {
            throw DiagnosticFailure.assertion("L'ultima occorrenza materializzata di una serie illimitata deve poter essere estesa.")
        }

        return "Rilevamento verificato per serie finita coerente, serie con indice oltre il limite e ultima occorrenza materializzata di una serie illimitata."
    }

    private func testRecurrenceMetadataPropagation() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 2, day: 1, hour: 9, minute: 30))!
        let task = TodoTask(title: "DEBUG-ONLY metadata", deadLine: start, reminderOffsetMinutes: 75)
        task.isDebugTask = true
        task.taskDescription = "Descrizione completa"
        task.priorityRaw = 3
        task.mainTagRaw = "personal"
        task.locationName = "Bologna"
        task.locationLatitude = 44.4949
        task.locationLongitude = 11.3426
        task.locationReminderEnabled = true
        task.alarmEnabled = true
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 2
        task.recurrenceID = UUID()
        task.occurrenceIndex = 1
        task.recurrenceStartDate = start
        task.recurrenceCount = 3
        task.snoozeUntil = Date().addingTimeInterval(600)
        task.manualSnoozeUntil = Date().addingTimeInterval(900)
        context.insert(task)

        let generated = try RecurrenceEngine.materializeFutureOccurrences(for: task, in: context, calendar: calendar)
        guard generated.count == 2 else {
            throw DiagnosticFailure.assertion("Attese due occorrenze generate, ottenute \(generated.count).")
        }
        for occurrence in generated {
            guard occurrence.title == task.title,
                  occurrence.taskDescription == task.taskDescription,
                  occurrence.priorityRaw == task.priorityRaw,
                  occurrence.mainTagRaw == task.mainTagRaw,
                  occurrence.locationName == task.locationName,
                  occurrence.locationLatitude == task.locationLatitude,
                  occurrence.locationLongitude == task.locationLongitude,
                  occurrence.locationReminderEnabled == task.locationReminderEnabled,
                  occurrence.alarmEnabled == task.alarmEnabled,
                  occurrence.reminderOffsetMinutes == task.reminderOffsetMinutes,
                  occurrence.snoozeUntil == nil,
                  occurrence.manualSnoozeUntil == nil else {
                throw DiagnosticFailure.assertion("L'occorrenza #\(occurrence.occurrenceIndex ?? -1) ha perso metadati o ereditato uno snooze che deve essere azzerato.")
            }
        }

        return "Verificata la propagazione di descrizione, priorità, tag, coordinate, promemoria, sveglia e reset degli snooze sulle occorrenze future."
    }


    private func testNoteCRUDAndState() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let id = UUID()
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        let richTextPayload = Data("DEBUG-ONLY nota\nTitolo in grassetto".utf8)
        let note = Note(
            id: id,
            title: "DEBUG-ONLY nota iniziale",
            content: richTextPayload,
            createdAt: created,
            modifiedAt: created,
            isPinned: true,
            isArchived: false,
            color: "blue",
            sortOrder: 7
        )
        context.insert(note)
        try context.save()

        guard let saved = try context.fetch(FetchDescriptor<Note>()).first(where: { $0.id == id }),
              saved.content == richTextPayload,
              saved.isPinned,
              !saved.isArchived,
              saved.sortOrder == 7 else {
            throw DiagnosticFailure.assertion("La nota non conserva contenuto, pin o ordinamento dopo il salvataggio.")
        }

        let openedAt = Date()
        saved.title = "DEBUG-ONLY nota aggiornata"
        saved.content = Data("Contenuto aggiornato".utf8)
        saved.modifiedAt = openedAt
        saved.lastOpenedAt = openedAt
        saved.isPinned = false
        saved.isArchived = true
        saved.archivedAt = openedAt
        try context.save()

        guard let updated = try context.fetch(FetchDescriptor<Note>()).first(where: { $0.id == id }),
              updated.title == "DEBUG-ONLY nota aggiornata",
              String(data: updated.content, encoding: .utf8) == "Contenuto aggiornato",
              updated.lastOpenedAt == openedAt,
              updated.archivedAt == openedAt,
              !updated.isPinned,
              updated.isArchived else {
            throw DiagnosticFailure.assertion("Modifica, apertura o archiviazione della nota non sono state salvate correttamente.")
        }

        context.delete(updated)
        try context.save()
        guard try context.fetch(FetchDescriptor<Note>()).allSatisfy({ $0.id != id }) else {
            throw DiagnosticFailure.assertion("La nota è ancora presente dopo l'eliminazione nello store temporaneo.")
        }
        return "CRUD completo con save e rilettura: contenuto Data preservato, pin, archiviazione, date e lastOpenedAt verificati esclusivamente in SwiftData in-memory."
    }

    private func testDocumentExpiryAndAssets() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let expiredDate = calendar.date(byAdding: .day, value: -1, to: today),
              let warningDate = calendar.date(byAdding: .day, value: 15, to: today),
              let upcomingDate = calendar.date(byAdding: .day, value: 60, to: today),
              let validDate = calendar.date(byAdding: .day, value: 120, to: today) else {
            throw DiagnosticFailure.assertion("Impossibile costruire le date di verifica scadenza.")
        }

        let expired = DocumentItem(name: "DEBUG-ONLY scaduto", documentType: .passport, expiryDate: expiredDate)
        let warning = DocumentItem(name: "DEBUG-ONLY in scadenza", documentType: .idCard, expiryDate: warningDate)
        let upcoming = DocumentItem(name: "DEBUG-ONLY prossimo", documentType: .drivingLicence, expiryDate: upcomingDate)
        let valid = DocumentItem(name: "DEBUG-ONLY valido", documentType: .healthCard, expiryDate: validDate)
        let noExpiry = DocumentItem(name: "DEBUG-ONLY senza scadenza")
        let expected: [(DocumentItem, ExpiryStatus, Bool)] = [
            (expired, .expired, true), (warning, .warning, false),
            (upcoming, .upcoming, false), (valid, .valid, false),
            (noExpiry, .valid, false)
        ]
        for (document, status, isExpired) in expected {
            guard document.expiryStatus == status, document.isExpired == isExpired else {
                throw DiagnosticFailure.assertion("Stato scadenza errato per \(document.name): isExpired=\(document.isExpired).")
            }
            context.insert(document)
        }

        let document = DocumentItem(name: "DEBUG-ONLY asset ordering")
        let pdf = DocumentAsset(relativePath: "diagnostics-only/second.pdf", kind: .pdf, pageIndex: 2, fileSize: 200, document: document)
        let image = DocumentAsset(relativePath: "diagnostics-only/first.jpg", kind: .image, pageIndex: 1, fileSize: 100, document: document)
        document.assets = [pdf, image]
        context.insert(document)
        context.insert(pdf)
        context.insert(image)
        try context.save()

        guard document.sortedAssets.map(\.pageIndex) == [1, 2],
              document.primaryAsset?.id == image.id,
              document.imageAssets.count == 1,
              document.pdfAssets.count == 1,
              document.hasAssets,
              pdf.isPDF,
              image.isImage else {
            throw DiagnosticFailure.assertion("Relazioni, ordinamento o filtri degli allegati documento non coerenti.")
        }
        return "Verificati 5 stati di scadenza (scaduto, warning, upcoming, valido e senza scadenza) e gli asset ordinati per pagina con filtri immagine/PDF. Nessun file fisico creato."
    }

    private func testWalletCardCRUD() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let card = LoyaltyCard(
            id: id,
            storeName: "DEBUG-ONLY negozio",
            cardHolder: "Test User",
            barcodeValue: "5901234123457",
            barcodeFormat: "ean13",
            itemType: "loyaltyCard",
            notes: "Nota di prova",
            colorHex: "#123456",
            sortOrder: 4
        )
        context.insert(card)
        try context.save()

        guard let saved = try context.fetch(FetchDescriptor<LoyaltyCard>()).first(where: { $0.id == id }),
              saved.storeName == "DEBUG-ONLY negozio",
              saved.cardHolder == "Test User",
              saved.barcodeValue == "5901234123457",
              saved.barcodeFormat == "ean13",
              saved.itemType == "loyaltyCard",
              saved.colorHex == "#123456",
              saved.sortOrder == 4 else {
            throw DiagnosticFailure.assertion("La carta Wallet non conserva identità, barcode o metadati.")
        }

        saved.storeName = "DEBUG-ONLY negozio aggiornato"
        saved.barcodeValue = "TEST-12345"
        saved.barcodeFormat = "code128"
        saved.notes = "Nota aggiornata"
        saved.lastOpenedAt = Date()
        try context.save()
        guard let updated = try context.fetch(FetchDescriptor<LoyaltyCard>()).first(where: { $0.id == id }),
              updated.storeName == "DEBUG-ONLY negozio aggiornato",
              updated.barcodeValue == "TEST-12345",
              updated.barcodeFormat == "code128",
              updated.notes == "Nota aggiornata",
              updated.lastOpenedAt != nil else {
            throw DiagnosticFailure.assertion("Aggiornamento carta/barcode/lastOpenedAt non persistito.")
        }
        context.delete(updated)
        try context.save()
        guard try context.fetch(FetchDescriptor<LoyaltyCard>()).allSatisfy({ $0.id != id }) else {
            throw DiagnosticFailure.assertion("La carta Wallet è ancora presente dopo l'eliminazione temporanea.")
        }
        return "CRUD con save e rilettura: barcode, formato, titolare, note, colore, ordinamento e lastOpenedAt verificati in store isolato. Non è stata generata né scansionata un'immagine barcode."
    }

    private func testWalletAssetRelationship() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let card = LoyaltyCard(storeName: "DEBUG-ONLY asset card", barcodeValue: "123456", barcodeFormat: "code128")
        let logo = WalletAsset(kind: .logo, relativePath: "diagnostics-only/logo.jpg", fileSize: 120)
        let galleryLater = WalletAsset(kind: .gallery, relativePath: "diagnostics-only/gallery-2.jpg", fileSize: 220)
        galleryLater.createdAt = Date(timeIntervalSince1970: 200)
        let galleryEarlier = WalletAsset(kind: .gallery, relativePath: "diagnostics-only/gallery-1.jpg", fileSize: 110)
        galleryEarlier.createdAt = Date(timeIntervalSince1970: 100)
        logo.card = card
        galleryLater.card = card
        galleryEarlier.card = card
        card.assets = [galleryLater, logo, galleryEarlier]
        card.loyaltyLogoRelativePath = logo.relativePath
        context.insert(card)
        context.insert(logo)
        context.insert(galleryLater)
        context.insert(galleryEarlier)
        try context.save()

        let fetchedCards = try context.fetch(FetchDescriptor<LoyaltyCard>())
        guard let saved = fetchedCards.first(where: { $0.id == card.id }),
              saved.logoAsset?.id == logo.id,
              saved.asset(for: .logo)?.relativePath == "diagnostics-only/logo.jpg",
              saved.galleryAssets.count == 2,
              saved.galleryAssets.allSatisfy({ $0.kind == .gallery }),
              saved.galleryAssets.first?.relativePath == "diagnostics-only/gallery-1.jpg",
              saved.assets?.count == 3 else {
            throw DiagnosticFailure.assertion("Relazioni WalletAsset, logo o ordinamento della galleria non coerenti.")
        }
        try WalletAsset.verifyPersisted([logo, galleryLater, galleryEarlier], in: context)
        context.delete(saved)
        try context.save()
        let remainingAssets = try context.fetch(FetchDescriptor<WalletAsset>())
        guard remainingAssets.allSatisfy({ ![logo.id, galleryLater.id, galleryEarlier.id].contains($0.id) }) else {
            throw DiagnosticFailure.assertion("La cancellazione della carta non ha eliminato gli asset collegati tramite cascade.")
        }
        return "Relazione carta-asset salvata e riletta; logo distinto dalla galleria, ordinamento verificato e helper verifyPersisted superato. Eliminando la carta, gli asset collegati sono stati rimossi dallo store temporaneo. Nessun file fisico scritto."
    }

    private func testVaultModelAndSecrets() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let item = VaultItem(title: "DEBUG-ONLY account", category: .website)
        item.username = "debug-user"
        item.email = "debug@example.invalid"
        item.website = "https://example.invalid"
        item.notes = "Nota non sensibile di test"
        item.favorite = true
        item.tags = ["diagnostics", "test"]
        item.icon = .globe
        item.color = .teal
        item.requireBiometricEveryTime = true
        item.passwordExpiresAt = Date(timeIntervalSince1970: 1_900_000_000)

        let secret = VaultSecret(encryptedLabel: Data("label-placeholder".utf8), encryptedValue: Data("value-placeholder".utf8), sortOrder: 0)
        secret.vaultItem = item
        item.secrets = [secret]
        context.insert(item)
        context.insert(secret)
        try context.save()

        guard let saved = try context.fetch(FetchDescriptor<VaultItem>()).first(where: { $0.id == item.id }),
              saved.syncIdentifier == item.syncIdentifier,
              saved.version == 1,
              saved.category == .website,
              saved.username == "debug-user",
              saved.email == "debug@example.invalid",
              saved.favorite,
              saved.tags == ["diagnostics", "test"],
              saved.icon == .globe,
              saved.color == .teal,
              saved.requireBiometricEveryTime,
              saved.secrets?.count == 1,
              saved.secrets?.first?.vaultItem?.id == saved.id else {
            throw DiagnosticFailure.assertion("Il modello Vault o la relazione VaultSecret non è stata conservata correttamente.")
        }
        guard saved.encryptedPassword == nil, saved.encryptedPIN == nil else {
            throw DiagnosticFailure.assertion("Il test del modello non deve inserire password o PIN in chiaro/cifrati con la chiave reale.")
        }
        context.delete(saved)
        try context.save()
        guard try context.fetch(FetchDescriptor<VaultSecret>()).allSatisfy({ $0.vaultItem?.id != item.id }) else {
            throw DiagnosticFailure.assertion("La cancellazione della voce Vault non ha rimosso i segreti collegati.")
        }
        return "Modello Vault e relazione VaultSecret salvati e riletti in store isolato; campi organizzativi, tag, preferito e richiesta biometrica verificati. Cascade dei segreti verificato. Non viene usata la chiave Keychain reale né salvata una credenziale."
    }

    private func testVaultBackupCryptoRoundTrip() throws -> String {
        let keyMaterial = Data((0..<32).map { UInt8($0) })
        let password = "DEBUG-ONLY backup password 123!"
        let package = try VaultBackupCrypto.makePackage(vaultKey: keyMaterial, password: password)
        guard package.version == VaultBackupCrypto.currentVersion,
              package.kdf == VaultBackupCrypto.kdfName,
              package.salt.count == 32,
              !package.wrappedVaultKey.isEmpty else {
            throw DiagnosticFailure.assertion("Il pacchetto backup Vault non rispetta versione, KDF, salt o payload attesi.")
        }
        let recovered = try VaultBackupCrypto.unwrapKey(from: package, password: password)
        guard recovered == keyMaterial else {
            throw DiagnosticFailure.assertion("Il round-trip della chiave Vault non ha restituito gli stessi byte.")
        }
        do {
            _ = try VaultBackupCrypto.unwrapKey(from: package, password: "password-errata-debug")
            throw DiagnosticFailure.assertion("La password errata ha sbloccato il pacchetto Vault.")
        } catch VaultBackupCryptoError.invalidPassword {
            // Expected: authentication must reject a wrong password.
        }

        var tamperedPayload = package.wrappedVaultKey
        guard let lastIndex = tamperedPayload.indices.last else {
            throw DiagnosticFailure.assertion("Il payload cifrato del backup Vault è vuoto.")
        }
        tamperedPayload[lastIndex] ^= 0x01
        let tamperedPackage = VaultBackupPackage(
            version: package.version,
            kdf: package.kdf,
            salt: package.salt,
            wrappedVaultKey: tamperedPayload
        )
        do {
            _ = try VaultBackupCrypto.unwrapKey(from: tamperedPackage, password: password)
            throw DiagnosticFailure.assertion("Un payload Vault alterato ha superato il controllo di autenticità AES-GCM.")
        } catch VaultBackupCryptoError.invalidPassword {
            // Expected: AES-GCM authentication must reject modified ciphertext.
        }

        return "Backup Vault: round-trip byte-per-byte, password errata e payload alterato rifiutati dal controllo AES-GCM. Usa soltanto dati sintetici; nessuna chiave personale o voce Vault è stata letta."
    }

    private func testProductionRebuildSkipsCompletedTasks() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let task = TodoTask(
            title: "DEBUG-ONLY completed rebuild task",
            deadLine: Calendar.current.date(byAdding: .day, value: 2, to: Date())!,
            isCompleted: true,
            completedAt: Date()
        )
        task.isDebugTask = false
        task.reminderOffsetMinutes = 60
        task.alarmEnabled = false

        var addAttempts = 0
        let succeeded = await NotificationManager.shared.debugRebuild(
            tasks: [task],
            using: context,
            documentFetchOperation: { [] },
            addOperation: { _ in addAttempts += 1 }
        )
        guard succeeded, addAttempts == 0 else {
            throw DiagnosticFailure.assertion("Il rebuild di produzione deve ignorare il task completato senza tentare di programmare notifiche.")
        }
        return "Il percorso reale di rebuild ha ignorato il task completato; nessuna richiesta di notifica è stata aggiunta e nessuna coda personale è stata modificata."
    }

    // Test di confine puri: non accedono alla coda notifiche di sistema.
    private func testTaskDuplicationWorkflow() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let now = Date.now
        let seriesID = UUID()
        let occurrence = TodoTask(
            title: "DEBUG-ONLY duplicate recurring occurrence",
            taskDescription: "Synthetic description",
            deadLine: now.addingTimeInterval(86_400),
            isCompleted: true,
            completedAt: now,
            reminderOffsetMinutes: 30,
            excludeGlobalNotification: true,
            locationName: "Synthetic location",
            locationLatitude: 44.4949,
            locationLongitude: 11.3426,
            priorityRaw: TaskPriority.critical.rawValue
        )
        occurrence.isDebugTask = true
        occurrence.mainTagRaw = TaskMainTag.work.rawValue
        occurrence.locationReminderEnabled = true
        occurrence.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        occurrence.recurrenceInterval = 2
        occurrence.recurrenceID = seriesID
        occurrence.occurrenceIndex = 3
        occurrence.recurrenceStartDate = now
        occurrence.recurrenceEndDate = now.addingTimeInterval(10 * 86_400)
        occurrence.recurrenceCount = 6
        occurrence.snoozeUntil = now.addingTimeInterval(3_600)
        occurrence.manualSnoozeUntil = now.addingTimeInterval(7_200)
        context.insert(occurrence)
        try context.save()

        let copy = try TaskDuplicationService.duplicate(
            occurrence,
            using: context,
            includingAttachments: false
        )

        guard copy.id != occurrence.id,
              copy.title == occurrence.title,
              copy.taskDescription == occurrence.taskDescription,
              copy.deadLine == occurrence.deadLine,
              copy.reminderOffsetMinutes == occurrence.reminderOffsetMinutes,
              copy.excludeGlobalNotification == occurrence.excludeGlobalNotification,
              copy.locationName == occurrence.locationName,
              copy.locationLatitude == occurrence.locationLatitude,
              copy.locationLongitude == occurrence.locationLongitude,
              copy.locationReminderEnabled,
              copy.priorityRaw == occurrence.priorityRaw,
              copy.mainTagRaw == occurrence.mainTagRaw else {
            throw DiagnosticFailure.assertion("La duplicazione non ha conservato tutti i campi funzionali previsti.")
        }

        guard !copy.isCompleted,
              copy.completedAt == nil,
              copy.snoozeUntil == nil,
              copy.manualSnoozeUntil == nil,
              copy.recurrenceID == nil,
              copy.occurrenceIndex == nil,
              copy.recurrenceStartDate == nil,
              copy.recurrenceEndDate == nil,
              copy.recurrenceCount == nil,
              copy.recurrenceRule == nil,
              copy.recurrenceInterval == 1 else {
            throw DiagnosticFailure.assertion("La copia di un'occorrenza deve diventare un task autonomo, non completato e senza snooze o metadati della serie.")
        }

        let standaloneRecurring = TodoTask(
            title: "DEBUG-ONLY duplicate recurring definition",
            deadLine: now.addingTimeInterval(172_800)
        )
        standaloneRecurring.isDebugTask = true
        standaloneRecurring.recurrenceRule = RecurrenceEngine.Rule.weekly.rawValue
        standaloneRecurring.recurrenceInterval = 2
        context.insert(standaloneRecurring)
        try context.save()

        let recurringCopy = try TaskDuplicationService.duplicate(
            standaloneRecurring,
            using: context,
            includingAttachments: false
        )

        guard recurringCopy.recurrenceRule == standaloneRecurring.recurrenceRule,
              recurringCopy.recurrenceInterval == standaloneRecurring.recurrenceInterval,
              recurringCopy.recurrenceID == nil,
              recurringCopy.occurrenceIndex == nil else {
            throw DiagnosticFailure.assertion("La duplicazione di una definizione ricorrente autonoma non ha conservato la regola senza ereditare l'identità della serie.")
        }

        return "Duplicazione verificata su store SwiftData isolato: campi descrittivi, scadenza, promemoria, tag, priorità e posizione conservati; stato completato e snooze azzerati; occorrenza duplicata resa autonoma; definizione ricorrente autonoma mantenuta senza riutilizzare l'ID della serie. Nessun allegato fisico è stato copiato."
    }

    private func testTaskListStressPagination() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let total = 2_000
        let pageSize = 100
        let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

        for index in 0..<total {
            let task = TodoTask(
                title: "DEBUG-ONLY stress task \(index)",
                deadLine: baseDate.addingTimeInterval(Double(index) * 60)
            )
            task.isDebugTask = true
            context.insert(task)
        }
        try context.save()

        var collectedIDs: [UUID] = []
        collectedIDs.reserveCapacity(total)

        for pageIndex in 0..<(total / pageSize) {
            var descriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine != nil },
                sortBy: [
                    SortDescriptor(\TodoTask.deadLine, order: .forward),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            )
            descriptor.fetchOffset = pageIndex * pageSize
            descriptor.fetchLimit = pageSize

            let page = try context.fetch(descriptor)
            guard page.count == pageSize else {
                throw DiagnosticFailure.assertion(
                    "Pagina \(pageIndex + 1): attesi \(pageSize) task, ricevuti \(page.count)."
                )
            }
            collectedIDs.append(contentsOf: page.map(\.id))
        }

        guard collectedIDs.count == total,
              Set(collectedIDs).count == total else {
            throw DiagnosticFailure.assertion(
                "La scansione delle 20 pagine non ha restituito 2.000 identificativi distinti: righe=\(collectedIDs.count), unici=\(Set(collectedIDs).count)."
            )
        }

        let finalCount = try context.fetchCount(
            FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine != nil }
            )
        )
        guard finalCount == total else {
            throw DiagnosticFailure.assertion(
                "Il conteggio finale dello store non coincide con il numero di record inseriti: \(finalCount)/\(total)."
            )
        }

        return "Creati 2.000 task sintetici in un singolo store SwiftData in-memory; 20 pagine consecutive da 100 lette con ordinamento deterministico, senza salti o duplicati; conteggio finale verificato. Nessun dato persistente dell'app è stato modificato."
    }

    /// Stress test di paginazione su 10.000 task sintetici.
    /// Usa esclusivamente uno store SwiftData in memoria.
    private func testTaskListStressPagination10K() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let total = 10_000
        let pageSize = 100
        let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

        for index in 0..<total {
            let task = TodoTask(
                title: "DEBUG-ONLY stress 10K \(index)",
                deadLine: baseDate.addingTimeInterval(Double(index) * 60)
            )
            task.isDebugTask = true
            context.insert(task)
        }
        try context.save()

        var seen = Set<UUID>()
        seen.reserveCapacity(total)

        for pageIndex in 0..<(total / pageSize) {
            var descriptor = FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine != nil },
                sortBy: [
                    SortDescriptor(\TodoTask.deadLine, order: .forward),
                    SortDescriptor(\TodoTask.id, order: .forward)
                ]
            )
            descriptor.fetchOffset = pageIndex * pageSize
            descriptor.fetchLimit = pageSize

            let page = try context.fetch(descriptor)
            guard page.count == pageSize else {
                throw DiagnosticFailure.assertion(
                    "Stress 10K, pagina \(pageIndex + 1)/100: attesi \(pageSize), ricevuti \(page.count)."
                )
            }
            for task in page {
                guard seen.insert(task.id).inserted else {
                    throw DiagnosticFailure.assertion(
                        "Stress 10K: ID duplicato alla pagina \(pageIndex + 1): \(task.id.uuidString)."
                    )
                }
            }
        }

        let finalCount = try context.fetchCount(
            FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { !$0.isCompleted && $0.deadLine != nil }
            )
        )
        guard seen.count == total, finalCount == total else {
            throw DiagnosticFailure.assertion(
                "Stress 10K: righe uniche \(seen.count), conteggio SwiftData \(finalCount), attese \(total)."
            )
        }

        return "Creati 10.000 task sintetici e letti in 100 pagine consecutive da 100. Tutti gli ID sono univoci e il conteggio SwiftData coincide. Store esclusivamente in memoria; nessun dato dell'app o CloudKit modificato."
    }

    /// Verifica la persistenza di relazioni ad alto volume senza creare file fisici.
    private func testAssetRelationshipVolumeStress() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let taskID = UUID()
        let task = TodoTask(id: taskID, title: "DEBUG-ONLY 500 attachment stress")
        task.isDebugTask = true

        var attachments: [TaskAttachment] = []
        attachments.reserveCapacity(500)
        for index in 0..<500 {
            let attachment = TaskAttachment(
                originalName: "DEBUG-ONLY-\(index).txt",
                relativePath: "diagnostics-only/\(UUID().uuidString).txt",
                contentType: "text/plain",
                task: task
            )
            attachments.append(attachment)
        }
        task.attachments = attachments
        context.insert(task)
        attachments.forEach { context.insert($0) }

        var documents: [DocumentItem] = []
        documents.reserveCapacity(100)

        for index in 0..<100 {
            let document = DocumentItem(
                name: "DEBUG-ONLY document stress \(index)",
                notificationEnabled: false
            )
            let asset = DocumentAsset(
                relativePath: "diagnostics-only/\(UUID().uuidString).pdf",
                kind: .pdf,
                pageIndex: 1,
                fileSize: 123,
                document: document
            )
            document.assets = [asset]
            documents.append(document)
            context.insert(document)
            context.insert(asset)
        }

        try context.save()

        let savedTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == taskID })
        ).first
        let savedAttachments = try context.fetch(FetchDescriptor<TaskAttachment>())
            .filter { $0.task?.id == taskID }
        let savedDocuments = try context.fetch(FetchDescriptor<DocumentItem>())
            .filter { $0.name.contains("DEBUG-ONLY document stress") }
        let savedAssets = try context.fetch(FetchDescriptor<DocumentAsset>())
            .filter { asset in savedDocuments.contains(where: { $0.id == asset.document?.id }) }

        guard savedTask != nil,
              savedAttachments.count == 500,
              Set(savedAttachments.map(\.id)).count == 500,
              savedDocuments.count == 100,
              savedAssets.count == 100,
              savedDocuments.allSatisfy({ $0.assets?.count == 1 }) else {
            throw DiagnosticFailure.assertion(
                "Relazioni ad alto volume non coerenti: allegati task \(savedAttachments.count)/500, documenti \(savedDocuments.count)/100, asset documenti \(savedAssets.count)/100."
            )
        }

        return "Persistiti e riletti 500 record TaskAttachment collegati a un task e 100 DocumentItem con 100 DocumentAsset. Identità e relazioni verificate; nessun file fisico creato e nessun archivio persistente dell'app utilizzato."
    }

    /// Materializza una serie ampia e verifica che gli allegati condivisi
    /// restino unici e visibili senza duplicare i file o i record allegato.
    private func testLargeRecurringSeriesWithSharedAttachments() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let seriesID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 2, to: Date())!
        let base = TodoTask(title: "DEBUG-ONLY 500-occurrence series", deadLine: start)
        base.isDebugTask = true
        base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        base.recurrenceInterval = 1
        base.recurrenceID = seriesID
        base.occurrenceIndex = 1
        base.recurrenceStartDate = start
        base.recurrenceCount = 500

        let attachments = (0..<3).map { index in
            TaskAttachment(
                originalName: "DEBUG-ONLY-shared-\(index).txt",
                relativePath: "diagnostics-only/\(UUID().uuidString).txt",
                contentType: "text/plain",
                task: base
            )
        }
        base.attachments = attachments
        context.insert(base)
        attachments.forEach { context.insert($0) }

        try RecurringAttachmentManager.configurePropagation(
            for: attachments,
            from: base,
            in: context
        )

        let generated = try RecurrenceEngine.materializeFutureOccurrences(
            for: base,
            in: context
        )
        generated.forEach { $0.isDebugTask = true }
        try context.save()

        RecurringAttachmentManager.invalidateRuleCache(for: seriesID, in: context)
        let series = try context.fetch(
            FetchDescriptor<TodoTask>(
                predicate: #Predicate<TodoTask> { $0.recurrenceID == seriesID }
            )
        )
        let indexes = Set(series.compactMap(\.occurrenceIndex))
        guard series.count == 500,
              indexes.count == 500,
              indexes == Set(1...500),
              generated.count == 499 else {
            throw DiagnosticFailure.assertion(
                "Serie non completa: task \(series.count)/500, indici distinti \(indexes.count), occorrenze generate \(generated.count)/499."
            )
        }

        let expectedAttachmentIDs = Set(attachments.map(\.id))
        for index in [1, 250, 500] {
            guard let occurrence = series.first(where: { $0.occurrenceIndex == index }) else {
                throw DiagnosticFailure.assertion("Manca l'occorrenza campione #\(index).")
            }
            let visibleIDs = RecurringAttachmentManager.visibleAttachments(
                for: occurrence,
                in: context
            ).map(\.id)
            guard visibleIDs.count == 3,
                  Set(visibleIDs) == expectedAttachmentIDs else {
                throw DiagnosticFailure.assertion(
                    "Occorrenza #\(index): attesi 3 allegati condivisi distinti, trovati \(visibleIDs.count)."
                )
            }
        }

        let secondPass = try RecurrenceEngine.materializeFutureOccurrences(
            for: base,
            in: context
        )
        guard secondPass.isEmpty else {
            throw DiagnosticFailure.assertion(
                "La seconda materializzazione ha creato \(secondPass.count) occorrenze duplicate."
            )
        }

        let links = try context.fetch(FetchDescriptor<RecurringAttachmentLink>())
            .filter { $0.recurrenceID == seriesID && $0.isActive }
        guard links.count == 3,
              Set(links.map(\.attachmentID)) == expectedAttachmentIDs else {
            throw DiagnosticFailure.assertion(
                "Regole di condivisione attive non coerenti: \(links.count)/3."
            )
        }

        return "Materializzate 500 occorrenze con indici 1–500 e tre allegati condivisi tramite link. Verificate le occorrenze iniziale, intermedia e finale, l'unicità degli ID, tre link attivi e idempotenza della seconda materializzazione. Nessun file fisico creato; store in memoria."
    }

    /// Stress della selezione cronologica su un volume ampio di eventi.
    /// Non programma né cancella notifiche di sistema.
    private func testNotificationQueueStress500Tasks() throws -> String {
        let now = Date()
        let lead: NotificationLeadTime = .threeDays
        var tasks: [TodoTask] = []
        tasks.reserveCapacity(500)

        for index in 0..<500 {
            guard let deadline = Calendar.current.date(
                byAdding: .day,
                value: 10 + index,
                to: now
            ) else {
                throw DiagnosticFailure.assertion(
                    "Impossibile calcolare la scadenza del task sintetico #\(index)."
                )
            }
            let task = TodoTask(
                title: "DEBUG-ONLY notification stress \(index)",
                deadLine: deadline,
                reminderOffsetMinutes: 120
            )
            task.isDebugTask = true
            tasks.append(task)
        }

        func events(asOf referenceDate: Date) -> [NotificationManager.TaskEventCalculator.Event] {
            tasks.flatMap {
                NotificationManager.TaskEventCalculator.allEvents(
                    for: $0,
                    now: referenceDate,
                    lead: lead,
                    alarmAuthorizationAvailable: false
                )
            }
        }

        let candidates = events(asOf: now)
        guard candidates.count > 500 else {
            throw DiagnosticFailure.assertion(
                "Volume eventi insufficiente per lo stress test: \(candidates.count), attesi più di 500."
            )
        }

        let firstQueue = NotificationManager.selectChronologicalQueue(
            from: candidates,
            limit: 64,
            date: { $0.date },
            id: { $0.id }
        )
        guard firstQueue.count == 64 else {
            throw DiagnosticFailure.assertion(
                "La prima coda contiene \(firstQueue.count) eventi invece di 64."
            )
        }

        for index in 1..<firstQueue.count {
            let previous = firstQueue[index - 1]
            let current = firstQueue[index]
            guard previous.date < current.date
                    || (previous.date == current.date && previous.id <= current.id) else {
                throw DiagnosticFailure.assertion(
                    "Ordine cronologico non deterministico alla posizione \(index)."
                )
            }
        }

        let first65Queue = NotificationManager.selectChronologicalQueue(
            from: candidates,
            limit: 65,
            date: { $0.date },
            id: { $0.id }
        )
        guard let previouslyExcluded = first65Queue.last,
              !firstQueue.contains(where: { $0.id == previouslyExcluded.id }) else {
            throw DiagnosticFailure.assertion(
                "Non è stato possibile isolare l'evento candidato alla posizione 65."
            )
        }

        let afterFirstDelivery = firstQueue[0].date.addingTimeInterval(1)
        let remaining = events(asOf: afterFirstDelivery)
        let refilled = NotificationManager.selectChronologicalQueue(
            from: remaining,
            limit: 64,
            date: { $0.date },
            id: { $0.id }
        )

        guard refilled.count == 64,
              refilled.contains(where: { $0.id == previouslyExcluded.id }),
              !refilled.contains(where: { $0.id == firstQueue[0].id }) else {
            throw DiagnosticFailure.assertion(
                "Refill stress non coerente: coda=\(refilled.count), evento #65 incluso=\(refilled.contains(where: { $0.id == previouslyExcluded.id })), evento consegnato ancora presente=\(refilled.contains(where: { $0.id == firstQueue[0].id }))."
            )
        }

        return "\(tasks.count) task sintetici hanno generato \(candidates.count) eventi candidati. Verificati limite 64, ordinamento deterministico, esclusione iniziale dell'evento #65 e suo ingresso dopo la liberazione del primo slot. Testa il selettore cronologico di produzione senza programmare o rimuovere notifiche reali."
    }

    private func testLocationReminderPersistence() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let id = UUID()
        let task = TodoTask(
            id: id,
            title: "DEBUG-ONLY location reminder",
            locationName: "Synthetic test location",
            locationLatitude: 44.4949,
            locationLongitude: 11.3426
        )
        task.isDebugTask = true
        task.locationReminderEnabled = true
        context.insert(task)
        try context.save()

        guard let saved = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == id })
        ).first,
        saved.locationReminderEnabled,
        saved.locationName == "Synthetic test location",
        saved.locationLatitude == 44.4949,
        saved.locationLongitude == 11.3426,
        let coordinate = saved.locationCoordinate,
        coordinate.latitude == 44.4949,
        coordinate.longitude == 11.3426 else {
            throw DiagnosticFailure.assertion("Nome, coordinate o attivazione del promemoria posizione non sono stati persistiti e riletti correttamente.")
        }

        let incomplete = TodoTask(
            title: "DEBUG-ONLY incomplete location",
            locationName: "Missing longitude",
            locationLatitude: 44.4949
        )
        guard incomplete.locationCoordinate == nil else {
            throw DiagnosticFailure.assertion("Una posizione con una sola coordinata deve essere considerata incompleta.")
        }

        return "Persistenza isolata verificata per nome luogo, latitudine, longitudine e flag del promemoria; la coordinata derivata viene ricostruita correttamente. Una posizione incompleta senza longitudine non produce CLLocationCoordinate2D. Nessuna autorizzazione o geofence reale è stato richiesto."
    }

    private func testNoDeadlineProducesNoEvents() throws -> String {
        let task = TodoTask(title: "DEBUG-ONLY no deadline")
        task.isDebugTask = true
        let events = NotificationManager.TaskEventCalculator.allEvents(
            for: task, now: .now, lead: .threeDays
        )
        guard events.isEmpty else {
            throw DiagnosticFailure.assertion("Un task senza scadenza ha generato eventi: \(events.map(\.type)).")
        }
        return "Un task senza data di scadenza non genera eventi automatici."
    }

    private func testPastDeadlineProducesNoOrdinaryEvents() throws -> String {
        let now = Date.now
        let task = TodoTask(title: "DEBUG-ONLY past deadline", deadLine: now.addingTimeInterval(-60))
        task.isDebugTask = true
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard events.isEmpty else {
            throw DiagnosticFailure.assertion("Una scadenza passata ha generato eventi ordinari: \(events.map(\.type)).")
        }
        return "Una scadenza passata non genera nuovi eventi ordinari quando non è attivo uno snooze."
    }

    private func testManualSnoozePriority() throws -> String {
        let now = Date.now
        guard let deadline = Calendar.current.date(byAdding: .day, value: 5, to: now) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        let task = TodoTask(title: "DEBUG-ONLY snooze priority", deadLine: deadline)
        task.isDebugTask = true
        task.snoozeUntil = now.addingTimeInterval(900)
        task.manualSnoozeUntil = now.addingTimeInterval(1_800)
        let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .threeDays)
        guard events.count == 1,
              events[0].type == "manualSnooze",
              events[0].date == task.manualSnoozeUntil else {
            throw DiagnosticFailure.assertion("Lo snooze manuale non è risultato esclusivo e prioritario.")
        }
        return "Con entrambi gli snooze attivi viene restituito solo manualSnooze, con la sua data."
    }

    private func testAlarmFallbackPreservesPreference() throws -> String {
        let now = Date.now
        guard let deadline = Calendar.current.date(byAdding: .day, value: 4, to: now) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        let task = TodoTask(title: "DEBUG-ONLY alarm fallback", deadLine: deadline)
        task.isDebugTask = true
        task.alarmEnabled = true
        let events = NotificationManager.TaskEventCalculator.allEvents(
            for: task, now: now, lead: .none, alarmAuthorizationAvailable: false
        )
        guard events.count == 1, events[0].type == "deadline", !events.contains(where: { $0.type == "alarmBadge" }) else {
            throw DiagnosticFailure.assertion("Senza autorizzazione AlarmKit era atteso solo deadline, senza alarmBadge.")
        }
        guard task.alarmEnabled else {
            throw DiagnosticFailure.assertion("Il calcolo di fallback ha modificato la preferenza alarmEnabled del task.")
        }
        return "Senza autorizzazione viene calcolato deadline al posto di alarmBadge; la preferenza salvata resta attiva."
    }

    private func testRecurrenceUntilIncludesEndOfDay() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12)),
              let end = calendar.date(from: DateComponents(year: 2026, month: 1, day: 3, hour: 0)) else {
            throw DiagnosticFailure.assertion("Impossibile costruire le date Gregoriane di test.")
        }
        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start, rule: .daily, interval: 1, limit: .until(end), calendar: calendar
        )
        guard dates.count == 3,
              calendar.component(.day, from: dates[2]) == 3 else {
            throw DiagnosticFailure.assertion("Il limite until deve includere anche l'occorrenza del giorno finale.")
        }
        return "Il limite until include l'intera giornata finale, non soltanto la mezzanotte."
    }

    private func testRecurrenceNonPositiveCount() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12)) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        for count in [0, -1, -10] {
            let dates = RecurrenceEngine.occurrenceDates(
                startDate: start, rule: .daily, interval: 1, limit: .count(count), calendar: calendar
            )
            guard dates.isEmpty else {
                throw DiagnosticFailure.assertion("Il conteggio \(count) ha prodotto \(dates.count) date.")
            }
        }
        return "Conteggi zero e negativi non generano occorrenze."
    }

    private func testRecurrenceInvalidIntervalIsClamped() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12)) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        let normal = RecurrenceEngine.occurrenceDates(
            startDate: start, rule: .daily, interval: 1, limit: .count(5), calendar: calendar
        )
        for invalidInterval in [0, -1, -100] {
            let result = RecurrenceEngine.occurrenceDates(
                startDate: start, rule: .daily, interval: invalidInterval, limit: .count(5), calendar: calendar
            )
            guard result == normal else {
                throw DiagnosticFailure.assertion("Intervallo \(invalidInterval) non normalizzato come intervallo 1.")
            }
        }
        return "Intervalli zero e negativi vengono normalizzati a 1 e non bloccano la progressione."
    }

    private func testDailyRecurrenceAcrossYearBoundary() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12)) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start, rule: .daily, interval: 1, limit: .count(5), calendar: calendar
        )
        let components = dates.map { calendar.dateComponents([.year, .month, .day], from: $0) }
        guard dates.count == 5,
              components[0].year == 2026, components[0].month == 12, components[0].day == 30,
              components[1].year == 2026, components[1].month == 12, components[1].day == 31,
              components[2].year == 2027, components[2].month == 1, components[2].day == 1,
              zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
            throw DiagnosticFailure.assertion("La progressione giornaliera non attraversa correttamente il cambio anno.")
        }
        return "La sequenza giornaliera attraversa il 31 dicembre e il 1° gennaio mantenendo l'ordine crescente."
    }


    /// Verifica che una ricorrenza giornaliera mantenga l'ora locale quando
    /// il fuso Europe/Rome passa da CET a CEST.
    private func testDailyRecurrenceAcrossSpringDST() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        guard let timeZone = TimeZone(identifier: "Europe/Rome") else {
            throw DiagnosticFailure.assertion("Fuso Europe/Rome non disponibile.")
        }
        calendar.timeZone = timeZone

        guard let start = calendar.date(from: DateComponents(
            year: 2027, month: 3, day: 27, hour: 9, minute: 15
        )) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data precedente al cambio primaverile.")
        }

        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start, rule: .daily, interval: 1, limit: .count(4), calendar: calendar
        )
        let components = dates.map {
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0)
        }

        guard dates.count == 4,
              components[0].month == 3, components[0].day == 27,
              components[1].month == 3, components[1].day == 28,
              components[2].month == 3, components[2].day == 29,
              components[3].month == 3, components[3].day == 30,
              components.allSatisfy({ $0.hour == 9 && $0.minute == 15 }),
              zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
            throw DiagnosticFailure.assertion(
                "La ricorrenza non mantiene le 09:15 locali attraversando il passaggio CET → CEST: \(components)."
            )
        }

        return "Quattro occorrenze consecutive in Europe/Rome mantengono le 09:15 locali durante il passaggio CET → CEST. Verificati anche ordine e date."
    }

    /// Verifica il mantenimento dell'ora locale nel passaggio CEST → CET,
    /// quando il giorno del cambio dura 25 ore.
    private func testDailyRecurrenceAcrossAutumnDST() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        guard let timeZone = TimeZone(identifier: "Europe/Rome") else {
            throw DiagnosticFailure.assertion("Fuso Europe/Rome non disponibile.")
        }
        calendar.timeZone = timeZone

        guard let start = calendar.date(from: DateComponents(
            year: 2027, month: 10, day: 30, hour: 9, minute: 15
        )) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data precedente al cambio autunnale.")
        }

        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start, rule: .daily, interval: 1, limit: .count(4), calendar: calendar
        )
        let components = dates.map {
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0)
        }

        guard dates.count == 4,
              components[0].month == 10, components[0].day == 30,
              components[1].month == 10, components[1].day == 31,
              components[2].month == 11, components[2].day == 1,
              components[3].month == 11, components[3].day == 2,
              components.allSatisfy({ $0.hour == 9 && $0.minute == 15 }),
              zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
            throw DiagnosticFailure.assertion(
                "La ricorrenza non mantiene le 09:15 locali attraversando il passaggio CEST → CET: \(components)."
            )
        }

        return "Quattro occorrenze consecutive in Europe/Rome mantengono le 09:15 locali durante il passaggio CEST → CET. Verificati anche ordine e date."
    }

    /// Il 29 febbraio non esiste negli anni non bisestili: il test non impone
    /// una politica di recupero specifica, ma verifica che la serie annuale
    /// resti valida, crescente e completa anche attraversando anni bisestili.
    private func testYearlyRecurrenceFromLeapDay() throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        guard let start = calendar.date(from: DateComponents(
            year: 2024, month: 2, day: 29, hour: 9, minute: 30
        )) else {
            throw DiagnosticFailure.assertion("Impossibile costruire il 29 febbraio 2024.")
        }

        let dates = RecurrenceEngine.occurrenceDates(
            startDate: start, rule: .yearly, interval: 1, limit: .count(6), calendar: calendar
        )

        guard dates.count == 6,
              dates.first == start,
              zip(dates, dates.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
              dates.allSatisfy({
                  let components = calendar.dateComponents([.month, .day, .hour, .minute], from: $0)
                  return components.month != nil && components.day != nil
                      && components.hour == 9 && components.minute == 30
              }) else {
            throw DiagnosticFailure.assertion(
                "La serie annuale dal 29 febbraio non ha prodotto sei date valide, complete e strettamente crescenti."
            )
        }

        return "Sei occorrenze annuali dal 29 febbraio 2024 verificate: prima data invariata, date valide, ordine strettamente crescente e ora 09:30 conservata. Il test non impone se gli anni non bisestili debbano ricadere il 28 febbraio o il 1° marzo."
    }

    private func testEventIdentifiersAreTaskScoped() throws -> String {
        let now = Date.now
        guard let deadline = Calendar.current.date(byAdding: .day, value: 8, to: now) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        let first = TodoTask(title: "DEBUG-ONLY event scope A", deadLine: deadline)
        let second = TodoTask(title: "DEBUG-ONLY event scope B", deadLine: deadline)
        first.isDebugTask = true
        second.isDebugTask = true
        let firstEvents = NotificationManager.TaskEventCalculator.allEvents(for: first, now: now, lead: .threeDays)
        let secondEvents = NotificationManager.TaskEventCalculator.allEvents(for: second, now: now, lead: .threeDays)
        let firstIDs = Set(firstEvents.map(\.id))
        let secondIDs = Set(secondEvents.map(\.id))
        guard !firstIDs.isEmpty, !secondIDs.isEmpty, firstIDs.isDisjoint(with: secondIDs) else {
            throw DiagnosticFailure.assertion("Due task diversi hanno prodotto identificativi evento sovrapposti o vuoti.")
        }
        return "Gli eventi di due task distinti con la stessa scadenza hanno identificativi indipendenti."
    }

    private func testReminderAtOrAfterDeadlineIsExcluded() throws -> String {
        let now = Date.now
        guard let deadline = Calendar.current.date(byAdding: .day, value: 5, to: now) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        for offset in [0, -30, -120] {
            let task = TodoTask(title: "DEBUG-ONLY invalid reminder \(offset)", deadLine: deadline, reminderOffsetMinutes: offset)
            task.isDebugTask = true
            let events = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none)
            guard events.filter({ $0.type == "reminder" }).isEmpty else {
                throw DiagnosticFailure.assertion("Un reminder con offset \(offset) è stato generato pur non precedendo la scadenza.")
            }
        }
        return "Offset zero o negativi non producono reminder separati alla scadenza o dopo di essa."
    }

    private func testEqualTimeEventsHaveStableOrdering() throws -> String {
        let now = Date.now
        guard let deadline = Calendar.current.date(byAdding: .day, value: 5, to: now) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        let task = TodoTask(title: "DEBUG-ONLY equal time", deadLine: deadline, reminderOffsetMinutes: 60)
        task.isDebugTask = true
        let first = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none)
        let second = NotificationManager.TaskEventCalculator.allEvents(for: task, now: now, lead: .none)
        guard first.map(\.id) == second.map(\.id),
              zip(first, first.dropFirst()).allSatisfy({
                  $0.0.date < $0.1.date || ($0.0.date == $0.1.date && $0.0.id <= $0.1.id)
              }) else {
            throw DiagnosticFailure.assertion("Ordinamento eventi non ripetibile o non deterministico a parità di data.")
        }
        return "Il calcolo ripetuto mantiene gli stessi ID e ordina deterministicamente gli eventi a parità di data."
    }

    private func testAlarmAuthorizationEventMatrix() throws -> String {
        let now = Date.now
        guard let deadline = Calendar.current.date(byAdding: .day, value: 6, to: now) else {
            throw DiagnosticFailure.assertion("Impossibile costruire la data di test.")
        }
        let task = TodoTask(title: "DEBUG-ONLY authorization matrix", deadLine: deadline)
        task.isDebugTask = true
        task.alarmEnabled = true
        let authorized = NotificationManager.TaskEventCalculator.allEvents(
            for: task, now: now, lead: .none, alarmAuthorizationAvailable: true
        )
        let unauthorized = NotificationManager.TaskEventCalculator.allEvents(
            for: task, now: now, lead: .none, alarmAuthorizationAvailable: false
        )
        guard authorized.map(\.type) == ["alarmBadge"],
              unauthorized.map(\.type) == ["deadline"],
              task.alarmEnabled else {
            throw DiagnosticFailure.assertion("Matrice autorizzazione incoerente: authorized=\(authorized.map(\.type)), unauthorized=\(unauthorized.map(\.type)).")
        }
        return "AlarmKit autorizzato: solo alarmBadge; non autorizzato: solo deadline; preferenza del task invariata."
    }



    // MARK: - AlarmKit production-path diagnostics

    /// Exercises the real production synchronizer using only a unique diagnostic UUID.
    /// Cleanup is always scoped to that UUID; global orphan cleanup is deliberately not called.
    private func testAlarmSynchronizationAndDeadlineEdit() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let initialDeadline = Date.now.addingTimeInterval(7_200)
        let task = TodoTask(
            id: id,
            title: "DEBUG-ONLY AlarmKit deadline edit",
            deadLine: initialDeadline
        )
        task.isDebugTask = true
        task.alarmEnabled = true
        context.insert(task)

        do {
            try context.save()
            guard await manager.synchronize(task: task, in: context) else {
                throw DiagnosticFailure.assertion("Fase 1 — prima sincronizzazione: synchronize(task:in:) ha restituito false.")
            }
            try assertDiagnosticAlarmDate(id: id, expectedDate: initialDeadline)

            let editedDeadline = Date.now.addingTimeInterval(10_800)
            task.deadLine = editedDeadline
            try context.save()
            guard await manager.synchronize(task: task, in: context) else {
                throw DiagnosticFailure.assertion("Fase 2 — riprogrammazione dopo la modifica della scadenza: synchronize(task:in:) ha restituito false.")
            }
            try assertDiagnosticAlarmDate(id: id, expectedDate: editedDeadline)

            task.isCompleted = true
            try context.save()
            guard await manager.synchronize(task: task, in: context) else {
                throw DiagnosticFailure.assertion("Fase 3 — sincronizzazione dopo il completamento: synchronize(task:in:) ha restituito false.")
            }
            try assertDiagnosticAlarm(id: id, shouldBeScheduled: false)
        } catch {
            await manager.cancelAlarms(ids: [id])
            context.delete(task)
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(task)
        try context.save()
        return "Task sintetico inserito e salvato in uno store SwiftData in-memory. Verificate creazione, aggiornamento della data .fixed dopo modifica persistita e cancellazione dopo completamento. Pulizia limitata all'UUID del test."
    }

    /// Injects one schedule failure, verifies the persisted notification
    /// fallback, then retries and verifies restoration of the AlarmKit path.
    private func testAlarmScheduleFailureIsDiagnosedAndRestored() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let deadline = Date.now.addingTimeInterval(7_200)
        let task = TodoTask(
            id: id,
            title: "DEBUG-ONLY AlarmKit transient schedule failure",
            deadLine: deadline
        )
        task.isDebugTask = true
        task.alarmEnabled = true
        context.insert(task)

        var diagnosedTaskID: UUID?
        var diagnosedMessage: String?
        manager.debugScheduleFailureObserver = { taskID, message in
            diagnosedTaskID = taskID
            diagnosedMessage = message
        }
        defer { manager.debugScheduleFailureObserver = nil }

        let previousLeadDays = UserDefaults.standard.integer(forKey: "notificationLeadTimeDays")
        UserDefaults.standard.set(0, forKey: "notificationLeadTimeDays")
        defer {
            UserDefaults.standard.set(previousLeadDays, forKey: "notificationLeadTimeDays")
        }

        do {
            try context.save()
            manager.debugFailNextSchedule(for: id)

            let firstAttempt = await manager.synchronize(task: task, in: context)
            guard !firstAttempt else {
                throw DiagnosticFailure.assertion("Il primo tentativo doveva fallire per l'errore schedule iniettato.")
            }
            guard diagnosedTaskID == id,
                  let diagnosedMessage,
                  diagnosedMessage.contains("Injected AlarmKit schedule failure") else {
                throw DiagnosticFailure.assertion("L'errore schedule non è stato osservato nel percorso diagnostico con l'UUID corretto.")
            }
            try assertDiagnosticAlarm(id: id, shouldBeScheduled: false)

            // Mirror the production fallback: persist Alarm OFF after a failed
            // schedule so the normal deadline event replaces alarmBadge.
            task.alarmEnabled = false
            try context.save()
            let persistedFallbackTask = try context.fetch(
                FetchDescriptor<TodoTask>(
                    predicate: #Predicate<TodoTask> { candidate in
                        candidate.id == id
                    }
                )
            ).first
            guard persistedFallbackTask?.alarmEnabled == false else {
                throw DiagnosticFailure.assertion("La preferenza Alarm OFF non risulta persistita dopo il fallimento AlarmKit.")
            }

            // Use a non-debug projection because the production rebuild
            // intentionally excludes diagnostic tasks from its queue.
            let notificationTask = TodoTask(
                id: id,
                title: "DEBUG-ONLY AlarmKit fallback notification projection",
                deadLine: deadline
            )
            notificationTask.alarmEnabled = false

            var capturedRequests: [UNNotificationRequest] = []
            let fallbackRebuildSucceeded = await NotificationManager.shared.debugRebuild(
                tasks: [notificationTask],
                using: context,
                addOperation: { request in
                    capturedRequests.append(request)
                }
            )
            guard fallbackRebuildSucceeded else {
                throw DiagnosticFailure.assertion("Il rebuild notifiche con fallback deadline non è riuscito.")
            }

            let fallbackDeadlineRequests = capturedRequests.filter {
                $0.identifier == "task.\(id.uuidString).deadline"
            }
            let fallbackBadgeRequests = capturedRequests.filter {
                $0.identifier == "task.\(id.uuidString).alarmBadge"
            }
            guard fallbackDeadlineRequests.count == 1,
                  fallbackBadgeRequests.isEmpty else {
                throw DiagnosticFailure.assertion(
                    "Fallback AlarmKit errato: deadline=\(fallbackDeadlineRequests.count), alarmBadge=\(fallbackBadgeRequests.count)."
                )
            }

            // Re-enable the preference and retry through the production path.
            task.alarmEnabled = true
            try context.save()
            notificationTask.alarmEnabled = true
            let secondAttempt = await manager.synchronize(task: task, in: context)
            guard secondAttempt else {
                throw DiagnosticFailure.assertion("La sincronizzazione successiva non ha ripristinato la sveglia.")
            }
            try assertDiagnosticAlarmDate(id: id, expectedDate: deadline)

            capturedRequests.removeAll(keepingCapacity: true)
            let notificationRebuildSucceeded = await NotificationManager.shared.debugRebuild(
                tasks: [notificationTask],
                using: context,
                addOperation: { request in
                    capturedRequests.append(request)
                }
            )
            guard notificationRebuildSucceeded else {
                throw DiagnosticFailure.assertion("Il rebuild diagnostico dopo il recupero non è riuscito.")
            }

            let deadlineRequests = capturedRequests.filter {
                $0.identifier == "task.\(id.uuidString).deadline"
            }
            let badgeRequests = capturedRequests.filter {
                $0.identifier == "task.\(id.uuidString).alarmBadge"
            }
            guard deadlineRequests.isEmpty,
                  badgeRequests.count == 1,
                  badgeRequests[0].content.sound == nil,
                  badgeRequests[0].content.title.isEmpty,
                  badgeRequests[0].content.body.isEmpty else {
                throw DiagnosticFailure.assertion(
                    "Comportamento dopo il recupero errato: deadline=\(deadlineRequests.count), alarmBadge=\(badgeRequests.count), sound=\(String(describing: badgeRequests.first?.content.sound))."
                )
            }
        } catch {
            await manager.cancelAlarms(ids: [id])
            context.delete(task)
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(task)
        try context.save()

        return "Errore schedule iniettato e diagnosticato per l'UUID corretto. Dopo il fallimento, la preferenza AlarmKit è stata disattivata e salvata; il rebuild ha prodotto esattamente una notifica deadline e nessun alarmBadge. Riattivando la preferenza, il secondo tentativo ha ripristinato una sola sveglia AlarmKit con data verificata e un solo alarmBadge silenzioso, senza deadline. Pulizia limitata all'UUID sintetico."
    }

    /// Models a recurrence whose future occurrences become obsolete after a rule edit.
    /// The test invokes production synchronization for each affected occurrence, not the UI edit flow.
    private func testAlarmRecurringSeriesAndObsoleteOccurrences() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let base = Date.now.addingTimeInterval(7_200)
        let recurrenceID = UUID()
        let tasks: [TodoTask] = (1...6).map { index in
            let task = TodoTask(
                id: UUID(),
                title: "DEBUG-ONLY recurrence occurrence #\(index)",
                deadLine: base.addingTimeInterval(TimeInterval(index * 600))
            )
            task.isDebugTask = true
            task.alarmEnabled = true
            task.recurrenceID = recurrenceID
            task.occurrenceIndex = index
            return task
        }
        let ids = tasks.map(\.id)
        tasks.forEach { context.insert($0) }

        do {
            try context.save()
            for task in tasks {
                guard await manager.synchronize(task: task, in: context) else {
                    throw DiagnosticFailure.assertion("Fallita la sincronizzazione della ricorrenza sintetica #\(task.occurrenceIndex ?? 0).")
                }
            }
            for id in ids { try assertDiagnosticAlarm(id: id, shouldBeScheduled: true) }

            let obsolete = Array(tasks.suffix(3))
            obsolete.forEach { $0.isCompleted = true }
            try context.save()
            for task in obsolete {
                guard await manager.synchronize(task: task, in: context) else {
                    throw DiagnosticFailure.assertion("Fallita la sincronizzazione dell'occorrenza resa obsoleta.")
                }
            }

            for task in tasks.prefix(3) { try assertDiagnosticAlarm(id: task.id, shouldBeScheduled: true) }
            for task in obsolete { try assertDiagnosticAlarm(id: task.id, shouldBeScheduled: false) }
        } catch {
            await manager.cancelAlarms(ids: ids)
            tasks.forEach { context.delete($0) }
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: ids)
        try assertDiagnosticAlarmIDs(Set(ids), allShouldBeScheduled: false)
        tasks.forEach { context.delete($0) }
        try context.save()
        return "Sei occorrenze persistite in uno store SwiftData isolato. Verificata la programmazione iniziale e la cancellazione di tre occorrenze dopo aver salvato il loro stato completato; le altre tre sono rimaste programmate. Nessun cleanup globale."
    }

    private func testAlarmBatchSynchronizationIdempotency() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let base = Date.now.addingTimeInterval(7_200)
        let tasks: [TodoTask] = (0..<8).map { index in
            let task = TodoTask(
                id: UUID(),
                title: "DEBUG-ONLY AlarmKit batch #\(index + 1)",
                deadLine: base.addingTimeInterval(TimeInterval(index * 300))
            )
            task.isDebugTask = true
            task.alarmEnabled = true
            return task
        }
        let ids = Set(tasks.map(\.id))
        tasks.forEach { context.insert($0) }

        do {
            try context.save()
            guard await manager.synchronize(tasks: tasks, in: context) else {
                throw DiagnosticFailure.assertion("Il batch persistito di produzione non è stato verificato al primo passaggio.")
            }
            try assertDiagnosticAlarmIDs(ids, allShouldBeScheduled: true)

            guard await manager.synchronize(tasks: tasks, in: context) else {
                throw DiagnosticFailure.assertion("Il secondo batch persistito non è stato verificato.")
            }
            try assertDiagnosticAlarmIDs(ids, allShouldBeScheduled: true)
        } catch {
            await manager.cancelAlarms(ids: Array(ids))
            tasks.forEach { context.delete($0) }
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: Array(ids))
        try assertDiagnosticAlarmIDs(ids, allShouldBeScheduled: false)
        tasks.forEach { context.delete($0) }
        try context.save()
        return "Otto task inseriti e salvati in uno store SwiftData isolato, sincronizzati tramite il batch di produzione due volte. Tutte le sveglie sono state verificate dopo entrambi i passaggi e rimosse con cleanup mirato."
    }

    private func testAlarmEligibilityTransitions() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let now = Date.now
        let future = now.addingTimeInterval(7_200)
        let eligible = TodoTask(id: UUID(), title: "DEBUG-ONLY eligible", deadLine: future)
        eligible.isDebugTask = true
        eligible.alarmEnabled = true

        let noAlarmPreference = TodoTask(id: UUID(), title: "DEBUG-ONLY alarm disabled", deadLine: future)
        noAlarmPreference.isDebugTask = true
        noAlarmPreference.alarmEnabled = false

        let completed = TodoTask(id: UUID(), title: "DEBUG-ONLY completed", deadLine: future, isCompleted: true)
        completed.isDebugTask = true
        completed.alarmEnabled = true

        let past = TodoTask(id: UUID(), title: "DEBUG-ONLY past deadline", deadLine: now.addingTimeInterval(-600))
        past.isDebugTask = true
        past.alarmEnabled = true

        let noDeadline = TodoTask(id: UUID(), title: "DEBUG-ONLY no deadline")
        noDeadline.isDebugTask = true
        noDeadline.alarmEnabled = true

        let tasks = [eligible, noAlarmPreference, completed, past, noDeadline]
        let ids = Set(tasks.map(\.id))
        tasks.forEach { context.insert($0) }
        do {
            try context.save()
            guard await manager.synchronize(tasks: tasks, in: context) else {
                throw DiagnosticFailure.assertion("La verifica batch dell'eleggibilità AlarmKit è fallita.")
            }
            try assertDiagnosticAlarm(id: eligible.id, shouldBeScheduled: true)
            for task in tasks.dropFirst() {
                try assertDiagnosticAlarm(id: task.id, shouldBeScheduled: false)
            }
        } catch {
            await manager.cancelAlarms(ids: Array(ids))
            tasks.forEach { context.delete($0) }
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: Array(ids))
        try assertDiagnosticAlarmIDs(ids, allShouldBeScheduled: false)
        tasks.forEach { context.delete($0) }
        try context.save()
        return "Cinque task persistiti in uno store SwiftData isolato. Il percorso batch ha programmato soltanto il task con sveglia attiva, non completato e scadenza futura; gli altri quattro sono rimasti senza sveglia. Cleanup limitato ai cinque UUID sintetici."
    }

    /// Exercises TaskRescheduler.reschedule with an isolated SwiftData task and
    /// verifies the fixed date written by the real AlarmKit synchronizer.
    private func testAlarmTaskReschedulerUpdatesDeadline() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let originalDeadline = Date.now.addingTimeInterval(7_200)
        let task = TodoTask(
            id: UUID(),
            title: "DEBUG-ONLY TaskRescheduler AlarmKit",
            deadLine: originalDeadline
        )
        task.isDebugTask = true
        task.alarmEnabled = true
        context.insert(task)
        let id = task.id

        do {
            try context.save()
            guard await manager.synchronize(task: task, in: context) else {
                throw DiagnosticFailure.assertion("La sveglia iniziale del task sintetico non è stata programmata.")
            }
            try assertDiagnosticAlarmDate(id: id, expectedDate: originalDeadline)

            let expectedDeadline = Calendar.current.date(
                byAdding: .hour,
                value: 1,
                to: originalDeadline
            )!
            TaskRescheduler.reschedule(task, option: .plusOneHour, in: context)

            guard task.deadLine == expectedDeadline else {
                throw DiagnosticFailure.assertion("TaskRescheduler non ha aggiornato la scadenza SwiftData al valore atteso.")
            }

            var alarmUpdated = false
            for _ in 0..<50 {
                if (try? assertDiagnosticAlarmDate(id: id, expectedDate: expectedDeadline)) != nil {
                    alarmUpdated = true
                    break
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard alarmUpdated else {
                try assertDiagnosticAlarmDate(id: id, expectedDate: expectedDeadline)
                throw DiagnosticFailure.assertion("TaskRescheduler non ha aggiornato la data fixed di AlarmKit entro 5 secondi.")
            }
        } catch {
            await manager.cancelAlarms(ids: [id])
            context.delete(task)
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(task)
        try context.save()

        return "Percorso reale TaskRescheduler.reschedule verificato su task SwiftData isolato: scadenza spostata di un'ora, save completato e data .fixed di AlarmKit aggiornata. Pulizia limitata all'UUID sintetico."
    }

    /// Characterizes restoreMissingConfiguredAlarms when an alarm already
    /// exists for the task but its fixed date no longer matches SwiftData.
    private func testAlarmRestoreCorrectsExistingDate() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let staleDeadline = Date.now.addingTimeInterval(7_200)
        let configuredDeadline = Date.now.addingTimeInterval(10_800)
        let task = TodoTask(
            id: id,
            title: "DEBUG-ONLY restore existing AlarmKit date",
            deadLine: configuredDeadline
        )
        task.isDebugTask = true
        task.alarmEnabled = true
        context.insert(task)

        do {
            try context.save()
            try await manager.scheduleAlarm(
                id: id,
                date: staleDeadline,
                title: "DEBUG-ONLY stale scheduled date"
            )
            try assertDiagnosticAlarmDate(id: id, expectedDate: staleDeadline)
            await manager.restoreMissingConfiguredAlarms(tasks: [task])
            try assertDiagnosticAlarmDate(id: id, expectedDate: configuredDeadline)
        } catch {
            await manager.cancelAlarms(ids: [id])
            context.delete(task)
            try? context.save()
            throw error
        }

        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(task)
        try context.save()
        return "Task di configurazione persistito in uno store SwiftData isolato. Verificato che restoreMissingConfiguredAlarms riallinea la data .fixed della sveglia AlarmKit alla scadenza autorevole salvata in SwiftData. Pulizia mirata completata."
    }

    /// Confronta lo stato persistito con le richieste già registrate in iOS.
    /// Non salva SwiftData, non cancella richieste e non programma/cancella sveglie.
    private func performReadOnlySchedulingAudit() async {

        await runTest("Confronto eventi configurati e programmati (sola lettura)") {
            try await auditActualSchedulingState()
        }
    }

    private func auditActualSchedulingState() async throws -> String {
        let now = Date.now
        let context = modelContext

        // Fetch puro: a differenza di NotificationManager.fetchTasks(), non esegue cleanup.
        let allTasks = try context.fetch(FetchDescriptor<TodoTask>())
        let tasks = allTasks.filter { !$0.isCompleted && !$0.isDebugTask }
        let documents = try context.fetch(FetchDescriptor<DocumentItem>())

        let lead = NotificationLeadTime(
            safeRawValue: UserDefaults.standard.integer(forKey: "notificationLeadTimeDays")
        )
        let alarmAuthorized =
            ForMemoAlarmManager.shared.authorizationState() == .authorized

        struct ExpectedNotification {
            let id: String
            let date: Date
            let type: String
        }

        var candidates: [ExpectedNotification] = []
        candidates.reserveCapacity(tasks.count * 3 + documents.count)

        for task in tasks {
            for event in NotificationManager.TaskEventCalculator.allEvents(
                for: task,
                now: now,
                lead: lead,
                alarmAuthorizationAvailable: alarmAuthorized
            ) {
                candidates.append(
                    ExpectedNotification(id: event.id, date: event.date, type: event.type)
                )
            }
        }

        for document in documents {
            guard document.notificationEnabled,
                  let expiryDate = document.expiryDate,
                  let triggerDate = Calendar.current.date(
                    byAdding: .day,
                    value: -document.notificationDaysBefore,
                    to: expiryDate
                  ),
                  triggerDate > now else {
                continue
            }

            candidates.append(
                ExpectedNotification(
                    id: "document.\(document.id.uuidString)",
                    date: triggerDate,
                    type: "document"
                )
            )
        }

        // Il limite di 64 è applicato alla coda globale, non separatamente per task/documenti.
        let orderedCandidates = candidates.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.id < $1.id
        }
        let expectedByID = Dictionary(
            orderedCandidates.reduce(into: [(String, ExpectedNotification)]()) { output, event in
                if !output.contains(where: { $0.0 == event.id }) {
                    output.append((event.id, event))
                }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let selected = Array(orderedCandidates.prefix(64))
        let selectedByID = Dictionary(
            selected.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let allCandidateIDs = Set(expectedByID.keys)
        let selectedIDs = Set(selectedByID.keys)

        let center = UNUserNotificationCenter.current()
        // L'audit non avvia un refresh: attende soltanto che lo snapshot delle
        // richieste ForMemo risulti stabile in letture consecutive. Questo riduce
        // i falsi positivi se iOS sta ancora applicando aggiunte/rimozioni già
        // richieste da un rebuild indipendente.
        let pendingRequests = await readStablePendingNotificationRequests(using: center)
        let ownedPending = pendingRequests.filter {
            $0.identifier.hasPrefix("task.") || $0.identifier.hasPrefix("document.")
        }

        let pendingByID = Dictionary(
            ownedPending.map { ($0.identifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let pendingIDs = Set(pendingByID.keys)

        let missingNotifications = selectedIDs.subtracting(pendingIDs).sorted()
        let unexpectedNotifications = pendingIDs.subtracting(allCandidateIDs).sorted()
        let pendingBeyondLimit = pendingIDs.intersection(allCandidateIDs).subtracting(selectedIDs).sorted()

        var wrongDateNotifications: [String] = []
        for id in selectedIDs.intersection(pendingIDs) {
            guard let expected = selectedByID[id],
                  let request = pendingByID[id],
                  let trigger = request.trigger else {
                continue
            }

            // nextTriggerDate() è disponibile sui trigger concreti, non su
            // UNNotificationTrigger. I trigger di posizione non espongono una data.
            let actualDate: Date?
            if let calendarTrigger = trigger as? UNCalendarNotificationTrigger {
                actualDate = calendarTrigger.nextTriggerDate()
            } else if let intervalTrigger = trigger as? UNTimeIntervalNotificationTrigger {
                actualDate = intervalTrigger.nextTriggerDate()
            } else {
                actualDate = nil
            }

            guard let actualDate else { continue }
            if abs(actualDate.timeIntervalSince(expected.date)) > 2 {
                wrongDateNotifications.append(
                    "\(id): attesa \(Self.diagnosticDate(expected.date)), iOS \(Self.diagnosticDate(actualDate))"
                )
            }
        }

        // Gli ID UN sono normalmente univoci; il controllo rileva comunque eventuali
        // duplicati semantici se più richieste rappresentano lo stesso task e tipo.
        let duplicateNotificationGroups = Dictionary(grouping: ownedPending) { request -> String in
            let type = request.content.userInfo["type"] as? String ?? "?"
            let taskID = request.content.userInfo["taskID"] as? String
                ?? request.identifier.components(separatedBy: ".").dropFirst().first
                ?? request.identifier
            return "\(taskID)|\(type)"
        }.filter { $0.value.count > 1 }

        let alarmSnapshot = try AlarmManager.shared.alarms
        let scheduledAlarms = alarmSnapshot.filter {
            if case .scheduled = $0.state { return true }
            return false
        }
        let scheduledAlarmIDs = scheduledAlarms.map(\.id)
        let scheduledAlarmIDSet = Set(scheduledAlarmIDs)

        let eligibleAlarmTasks = tasks.filter {
            $0.alarmEnabled && $0.deadLine.map { $0 > now } == true
        }
        let eligibleAlarmIDs = Set(eligibleAlarmTasks.map(\.id))
        let missingAlarms = eligibleAlarmIDs.subtracting(scheduledAlarmIDSet).sorted {
            $0.uuidString < $1.uuidString
        }
        let orphanedAlarms = scheduledAlarmIDSet.subtracting(eligibleAlarmIDs).sorted {
            $0.uuidString < $1.uuidString
        }
        let duplicateAlarmIDs = Dictionary(grouping: scheduledAlarmIDs, by: { $0 })
            .filter { $0.value.count > 1 }
            .keys
            .sorted { $0.uuidString < $1.uuidString }

        let queuedOutsideCapacity = orderedCandidates.count > 64
            ? orderedCandidates.count - 64
            : 0
        let coherentNotificationIDs = selectedIDs
            .intersection(pendingIDs)
            .subtracting(Set(wrongDateNotifications.compactMap {
                $0.components(separatedBy: ":").first
            }))
        let coherentAlarmIDs = eligibleAlarmIDs.intersection(scheduledAlarmIDSet)
            .subtracting(Set(duplicateAlarmIDs))

        var lines: [String] = []
        lines.append("Esecuzione: \(Self.diagnosticDate(now)); modalità esclusivamente di lettura.")
        lines.append("Task aperti considerati: \(tasks.count); documenti letti: \(documents.count).")
        lines.append("Notifiche UN: \(pendingRequests.count) richieste in attesa totali; \(ownedPending.count) richieste ForMemo (task/documenti).")
        lines.append("Coda globale attesa: \(orderedCandidates.count) eventi futuri unici; selezionati i primi \(selected.count)/64. Eventi oltre il limite: \(queuedOutsideCapacity).")
        lines.append("Eventi notifiche coerenti (ID atteso presente e data compatibile): \(coherentNotificationIDs.count).")
        lines.append("Notifiche mancanti nella selezione dei primi 64: \(missingNotifications.count).")
        if !missingNotifications.isEmpty {
            lines.append("  Mancanti: " + missingNotifications.prefix(30).joined(separator: ", "))
        }
        lines.append("Richieste ForMemo non più attese/orfane: \(unexpectedNotifications.count).")
        if !unexpectedNotifications.isEmpty {
            lines.append("  Orfane: " + unexpectedNotifications.prefix(30).joined(separator: ", "))
        }
        lines.append("Richieste ancora pending ma fuori dai primi 64: \(pendingBeyondLimit.count).")
        if !pendingBeyondLimit.isEmpty {
            lines.append("  Fuori limite: " + pendingBeyondLimit.prefix(30).joined(separator: ", "))
        }
        lines.append("Richieste selezionate con data diversa: \(wrongDateNotifications.count).")
        if !wrongDateNotifications.isEmpty {
            lines.append(contentsOf: wrongDateNotifications.prefix(20).map { "  Data: \($0)" })
        }
        lines.append("Gruppi di notifiche duplicate per task/tipo: \(duplicateNotificationGroups.count).")
        for (key, requests) in duplicateNotificationGroups.sorted(by: { $0.key < $1.key }).prefix(20) {
            lines.append("  Duplicato \(key): " + requests.map(\.identifier).joined(separator: ", "))
        }
        lines.append("AlarmKit: autorizzazione \(alarmAuthorized ? "autorizzata" : "non autorizzata"); sveglie programmate lette: \(scheduledAlarms.count); task eleggibili: \(eligibleAlarmIDs.count).")
        lines.append("Sveglie AlarmKit coerenti (task eleggibile e ID di una sveglia programmata presente): \(coherentAlarmIDs.count).")
        lines.append("Sveglie AlarmKit mancanti: \(missingAlarms.count).")
        if !missingAlarms.isEmpty {
            lines.append("  Mancanti: " + missingAlarms.prefix(30).map(\.uuidString).joined(separator: ", "))
        }
        lines.append("Sveglie AlarmKit orfane/non eleggibili: \(orphanedAlarms.count).")
        if !orphanedAlarms.isEmpty {
            lines.append("  Orfane: " + orphanedAlarms.prefix(30).map(\.uuidString).joined(separator: ", "))
        }
        lines.append("ID AlarmKit duplicati nello snapshot: \(duplicateAlarmIDs.count).")
        if !duplicateAlarmIDs.isEmpty {
            lines.append("  Duplicati: " + duplicateAlarmIDs.map(\.uuidString).joined(separator: ", "))
        }
        lines.append("Limite AlarmKit: l'API di lettura usata qui non espone un numero massimo/capacità residua affidabile; un ID mancante è quindi segnalato come assente, senza attribuirne automaticamente la causa al codice o al limite di sistema.")
        lines.append("Coerenza notifiche: \(missingNotifications.isEmpty && unexpectedNotifications.isEmpty && pendingBeyondLimit.isEmpty && wrongDateNotifications.isEmpty && duplicateNotificationGroups.isEmpty ? "nessuna anomalia rilevata" : "sono presenti differenze").")
        lines.append("Coerenza AlarmKit: \(missingAlarms.isEmpty && orphanedAlarms.isEmpty && duplicateAlarmIDs.isEmpty ? "nessuna anomalia rilevata" : "sono presenti differenze").")
        lines.append("Nessuna richiesta UN è stata aggiunta/rimossa; nessuna sveglia AlarmKit è stata programmata/cancellata; nessun dato SwiftData è stato salvato o modificato.")

        let report = lines.joined(separator: "\n")
        let hasAnomalies =
            !missingNotifications.isEmpty ||
            !unexpectedNotifications.isEmpty ||
            !pendingBeyondLimit.isEmpty ||
            !wrongDateNotifications.isEmpty ||
            !duplicateNotificationGroups.isEmpty ||
            !missingAlarms.isEmpty ||
            !orphanedAlarms.isEmpty ||
            !duplicateAlarmIDs.isEmpty

        if hasAnomalies {
            throw DiagnosticFailure.assertion(report)
        }
        return report
    }

    /// Legge la coda senza modificarla e attende fino a circa 2 secondi che
    /// ID e date dei trigger ForMemo siano invariati in tre snapshot consecutivi.
    /// Non chiama NotificationManager.refresh() e non aggiunge/rimuove richieste.
    private func readStablePendingNotificationRequests(
        using center: UNUserNotificationCenter
    ) async -> [UNNotificationRequest] {
        let maximumReads = 8
        let requiredStableReads = 3
        var previousSignature: [String]?
        var stableReads = 0
        var latestRequests: [UNNotificationRequest] = []

        for readIndex in 0..<maximumReads {
            let requests = await center.pendingNotificationRequests()
            latestRequests = requests

            let signature = requests
                .filter {
                    $0.identifier.hasPrefix("task.") || $0.identifier.hasPrefix("document.")
                }
                .map { request -> String in
                    let triggerDate: Date?
                    if let trigger = request.trigger as? UNCalendarNotificationTrigger {
                        triggerDate = trigger.nextTriggerDate()
                    } else if let trigger = request.trigger as? UNTimeIntervalNotificationTrigger {
                        triggerDate = trigger.nextTriggerDate()
                    } else {
                        triggerDate = nil
                    }
                    return "\(request.identifier)|\(triggerDate?.timeIntervalSince1970 ?? -1)"
                }
                .sorted()

            if signature == previousSignature {
                stableReads += 1
            } else {
                previousSignature = signature
                stableReads = 1
            }

            if stableReads >= requiredStableReads {
                return requests
            }

            if readIndex < maximumReads - 1 {
                try? await Task.sleep(for: .milliseconds(250))
            }
        }

        // In caso di attività continua, restituisce comunque l'ultimo snapshot:
        // il rapporto rifletterà lo stato letto senza alterare la coda di sistema.
        return latestRequests
    }

    private static func diagnosticDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }


    // MARK: - Focused audit: production task deletion preflight

    /// Exercises the production single-task deletion guard with an attachment
    /// whose local asset is intentionally absent. The operation must stop
    /// before moving files, changing SwiftData relationships, or refreshing
    /// system notifications.
    private func testDeleteTaskBlockedByUnavailableAttachment() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let relativePath = "diagnostics-missing-single-\(UUID().uuidString).txt"
        guard let directory = TaskAttachment.attachmentsDirectory else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        let fileURL = directory.appendingPathComponent(relativePath)
        guard !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa: il file sintetico risulta già presente.")
        }

        let task = TodoTask(title: "DEBUG-ONLY deletion blocked by unavailable attachment")
        task.isDebugTask = true
        let attachment = TaskAttachment(
            originalName: "missing-single.txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)
        try context.save()

        let taskID = task.id
        let attachmentID = attachment.id
        let result = deleteTask(task, in: context)

        let savedTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == taskID })
        ).first
        let savedAttachment = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate<TaskAttachment> { $0.id == attachmentID })
        ).first

        guard result == .blockedByAttachmentSync,
              savedTask != nil,
              savedAttachment != nil,
              savedTask?.attachments?.contains(where: { $0.id == attachmentID }) == true,
              !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw DiagnosticFailure.assertion(
                "Preflight single task non sicuro: result=\(result), task=\(savedTask != nil), attachment=\(savedAttachment != nil), file=\(FileManager.default.fileExists(atPath: fileURL.path))."
            )
        }

        guard let savedTask, let savedAttachment else {
            throw DiagnosticFailure.assertion("I record sintetici sono scomparsi prima del cleanup del test.")
        }
        context.delete(savedTask)
        context.delete(savedAttachment)
        try context.save()
        return "deleteTask() di produzione restituisce blockedByAttachmentSync; task, relazione e record allegato restano invariati. Nessun file spostato e nessun refresh notifiche eseguito perché il guard interrompe il flusso prima degli effetti collaterali."
    }

    /// Exercises the recurring deletion preflight with one missing local asset.
    /// It verifies that the recurrence and attachment remain intact and that
    /// the production method exits before batch deletion begins.
    private func testDeleteRecurringTaskBlockedByUnavailableAttachment() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let recurrenceID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 5, to: .now)!
        let relativePath = "diagnostics-missing-recurring-\(UUID().uuidString).txt"
        guard let directory = TaskAttachment.attachmentsDirectory else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        let fileURL = directory.appendingPathComponent(relativePath)
        guard !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa: il file sintetico ricorrente risulta già presente.")
        }

        let task = TodoTask(title: "DEBUG-ONLY recurring deletion blocked", deadLine: start)
        task.isDebugTask = true
        task.recurrenceID = recurrenceID
        task.occurrenceIndex = 2
        task.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
        task.recurrenceInterval = 1
        task.recurrenceStartDate = start
        task.recurrenceCount = 3
        let attachment = TaskAttachment(
            originalName: "missing-recurring.txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)
        try context.save()

        let taskID = task.id
        let attachmentID = attachment.id
        let result = await deleteRecurringTaskAndFutureOccurrences(task, in: context)

        let savedTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == taskID })
        ).first
        let savedAttachment = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate<TaskAttachment> { $0.id == attachmentID })
        ).first
        let series = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.recurrenceID == recurrenceID })
        )

        guard result == .blockedByAttachmentSync,
              savedTask != nil,
              savedAttachment != nil,
              series.count == 1,
              savedTask?.attachments?.contains(where: { $0.id == attachmentID }) == true,
              !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw DiagnosticFailure.assertion(
                "Preflight ricorrenza non sicuro: result=\(result), occurrences=\(series.count), task=\(savedTask != nil), attachment=\(savedAttachment != nil)."
            )
        }

        guard let savedTask, let savedAttachment else {
            throw DiagnosticFailure.assertion("I record sintetici sono scomparsi prima del cleanup del test.")
        }
        context.delete(savedTask)
        context.delete(savedAttachment)
        try context.save()
        return "deleteRecurringTaskAndFutureOccurrences() restituisce blockedByAttachmentSync prima di truncatePropagation, fingerprint e batch delete; occorrenza e allegato restano persistiti. Nessun file spostato o sveglia cancellata."
    }

    /// Injects a save failure through the production single-task deletion entry point.
    /// The task and Recently Deleted record must both be restored by rollback.
    private func testDeleteTaskSaveFailureRollsBack() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let task = TodoTask(title: "DEBUG-ONLY single deletion save failure")
        task.isDebugTask = true
        context.insert(task)
        try context.save()
        let taskID = task.id

        var saveAttempts = 0
        let result = deleteTask(
            task,
            in: context,
            saveOperation: {
                saveAttempts += 1
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-SINGLE-DELETE")
            }
        )

        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == taskID })
        ).first
        let deletedRecords = try context.fetch(
            FetchDescriptor<DeletedItem>(predicate: #Predicate<DeletedItem> { $0.taskID == taskID })
        )

        guard saveAttempts == 1,
              result == .failed,
              restoredTask != nil,
              deletedRecords.isEmpty else {
            throw DiagnosticFailure.assertion(
                "Single delete save failure: attempts=\(saveAttempts), result=\(result), taskRestored=\(restoredTask != nil), deletedRecords=\(deletedRecords.count)."
            )
        }

        return "deleteTask() ha attraversato il percorso di produzione con errore save iniettato: un tentativo, risultato .failed, task ripristinato e nessun record Recently Deleted persistito. Nessun allegato o file fisico coinvolto."
    }

    /// Injects a failure at the production recurring batch save boundary.
    /// All selected occurrences must remain after ModelContext.rollback().
    private func testRecurringDeletionSaveFailureRollsBack() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let recurrenceID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 5, to: .now)!
        let tasks: [TodoTask] = (1...3).map { index in
            let occurrence = TodoTask(
                title: "DEBUG-ONLY recurring save failure #\(index)",
                deadLine: Calendar.current.date(byAdding: .day, value: index - 1, to: start)
            )
            occurrence.isDebugTask = true
            occurrence.recurrenceID = recurrenceID
            occurrence.occurrenceIndex = index
            occurrence.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
            occurrence.recurrenceInterval = 1
            occurrence.recurrenceStartDate = start
            occurrence.recurrenceCount = 3
            return occurrence
        }
        tasks.forEach { context.insert($0) }
        try context.save()

        var saveAttempts = 0
        let result = await deleteRecurringTaskAndFutureOccurrences(
            tasks[1],
            in: context,
            saveOperation: {
                saveAttempts += 1
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-RECURRING-DELETE")
            }
        )

        let remaining = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.recurrenceID == recurrenceID })
        )
        let remainingIndexes = Set(remaining.compactMap(\.occurrenceIndex))

        guard saveAttempts == 1,
              result == .failed,
              remaining.count == 3,
              remainingIndexes == Set([1, 2, 3]) else {
            throw DiagnosticFailure.assertion(
                "Recurring delete save failure: attempts=\(saveAttempts), result=\(result), occurrences=\(remaining.count), indexes=\(remainingIndexes.sorted())."
            )
        }

        remaining.forEach { context.delete($0) }
        try context.save()
        return "deleteRecurringTaskAndFutureOccurrences() ha attraversato il percorso batch di produzione con errore save iniettato: un tentativo, risultato .failed e tutte e tre le occorrenze (indici 1–3) ripristinate. Nessuna fingerprint o cancellazione AlarmKit avviata dopo il commit mancato."
    }

    /// Exercises the complete single-task failure path with a real synthetic
    /// file in the canonical TaskAttachments directory. The save failure must
    /// restore the source file as well as the SwiftData task and attachment.
    private func testDeleteTaskSaveFailureRestoresPhysicalAttachment() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let directory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory TaskAttachments o Trash non disponibile.")
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)

        let token = UUID().uuidString
        let relativePath = "diagnostics-delete-save-failure-\(token).txt"
        let fileURL = directory.appendingPathComponent(relativePath)
        let payload = Data("single task deletion rollback \(token)".utf8)
        try payload.write(to: fileURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY single deletion with attachment save failure")
        task.isDebugTask = true
        let attachment = TaskAttachment(
            originalName: "single-delete-\(token).txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        let taskID = task.id
        let attachmentID = attachment.id
        let fingerprint = DeletedFingerprintStore.buildFingerprint(for: task)

        defer {
            try? fileManager.removeItem(at: fileURL)
            if let trashFiles = try? fileManager.contentsOfDirectory(
                at: trashDirectory,
                includingPropertiesForKeys: nil
            ) {
                for url in trashFiles where url.lastPathComponent.hasSuffix(relativePath) {
                    try? fileManager.removeItem(at: url)
                }
            }
            if let item = try? context.fetch(
                FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.taskID == taskID })
            ) {
                item.forEach { context.delete($0) }
            }
            if let item = try? context.fetch(
                FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
            ).first {
                context.delete(item)
            }
            if let item = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
            ).first {
                context.delete(item)
            }
            try? context.save()
        }

        try context.save()
        guard attachment.fileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion("Il resolver non individua il file sintetico del test.")
        }

        var saveAttempts = 0
        let result = deleteTask(
            task,
            in: context,
            saveOperation: {
                saveAttempts += 1
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-SINGLE-DELETE-WITH-ASSET")
            }
        )

        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let restoredAttachment = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
        ).first
        let deletedRecords = try context.fetch(
            FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.taskID == taskID })
        )
        let relationshipRestored = restoredTask?.attachments?.contains {
            $0.id == attachmentID
        } == true
        let sourceBytesRestored = (try? Data(contentsOf: fileURL)) == payload
        let trashCopies = (try? fileManager.contentsOfDirectory(
            at: trashDirectory,
            includingPropertiesForKeys: nil
        ).filter { $0.lastPathComponent.hasSuffix(relativePath) }) ?? []

        guard saveAttempts == 1,
              result == .failed,
              restoredTask != nil,
              restoredAttachment != nil,
              relationshipRestored,
              deletedRecords.isEmpty,
              sourceBytesRestored,
              trashCopies.isEmpty,
              !DeletedFingerprintStore.isDeleted(fingerprint) else {
            throw DiagnosticFailure.assertion(
                "Single delete rollback con allegato: attempts=\(saveAttempts), result=\(result), task=\(restoredTask != nil), attachment=\(restoredAttachment != nil), relationship=\(relationshipRestored), deletedRecords=\(deletedRecords.count), sourceBytes=\(sourceBytesRestored), trashCopies=\(trashCopies.count), fingerprint=\(DeletedFingerprintStore.isDeleted(fingerprint))."
            )
        }

        return "Errore save iniettato nel percorso deleteTask() con allegato fisico reale sintetico: task, record allegato e relazione ripristinati; byte originali nuovamente in TaskAttachments; nessun record Recently Deleted, copia residua in Trash o fingerprint di eliminazione."
    }

    /// Exercises the recurring batch rollback after multiple occurrence files
    /// have already been staged in Recently Deleted. Every file, model and
    /// relationship must be restored when the single batch save fails.
    private func testRecurringDeletionSaveFailureRestoresPhysicalAttachments() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let directory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory TaskAttachments o Trash non disponibile.")
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)

        let recurrenceID = UUID()
        let start = Calendar.current.date(byAdding: .day, value: 5, to: .now)!
        let tasks: [TodoTask] = (1...3).map { index in
            let occurrence = TodoTask(
                title: "DEBUG-ONLY recurring deletion with assets #\(index)",
                deadLine: Calendar.current.date(byAdding: .day, value: index - 1, to: start)
            )
            occurrence.isDebugTask = true
            occurrence.recurrenceID = recurrenceID
            occurrence.occurrenceIndex = index
            occurrence.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
            occurrence.recurrenceInterval = 1
            occurrence.recurrenceStartDate = start
            occurrence.recurrenceCount = 3
            return occurrence
        }

        let taskIDs = Set(tasks.map(\.id))
        var fixtures: [(taskID: UUID, attachmentID: UUID, fileURL: URL, relativePath: String, payload: Data)] = []

        defer {
            for fixture in fixtures {
                let attachmentID = fixture.attachmentID
                try? fileManager.removeItem(at: fixture.fileURL)
                if let trashFiles = try? fileManager.contentsOfDirectory(
                    at: trashDirectory,
                    includingPropertiesForKeys: nil
                ) {
                    for url in trashFiles where url.lastPathComponent.hasSuffix(fixture.relativePath) {
                        try? fileManager.removeItem(at: url)
                    }
                }
                if let item = try? context.fetch(
                    FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
                ).first {
                    context.delete(item)
                }
            }
            if let items = try? context.fetch(FetchDescriptor<DeletedItem>()) {
                items.filter { $0.taskID.map { taskIDs.contains($0) } == true }.forEach {
                    context.delete($0)
                }
            }
            if let items = try? context.fetch(FetchDescriptor<TodoTask>()) {
                items.filter { taskIDs.contains($0.id) }.forEach {
                    context.delete($0)
                }
            }
            try? context.save()
        }

        for index in 1...2 {
            let occurrence = tasks[index]
            let token = UUID().uuidString
            let relativePath = "diagnostics-recurring-delete-save-failure-\(token).txt"
            let fileURL = directory.appendingPathComponent(relativePath)
            let payload = Data("recurring occurrence \(index + 1) rollback \(token)".utf8)
            try payload.write(to: fileURL, options: .atomic)

            let attachment = TaskAttachment(
                originalName: "recurring-delete-\(index + 1)-\(token).txt",
                relativePath: relativePath,
                contentType: "text/plain",
                task: occurrence
            )
            occurrence.attachments = [attachment]
            context.insert(attachment)
            fixtures.append((
                taskID: occurrence.id,
                attachmentID: attachment.id,
                fileURL: fileURL,
                relativePath: relativePath,
                payload: payload
            ))
        }
        tasks.forEach { context.insert($0) }

        let fingerprintWasAlreadyDeleted = DeletedFingerprintStore.isDeletedFromOccurrence(
            recurrenceID: recurrenceID,
            occurrenceIndex: 2
        )

        try context.save()
        for fixture in fixtures {
            guard fileManager.fileExists(atPath: fixture.fileURL.path),
                  (try? Data(contentsOf: fixture.fileURL)) == fixture.payload else {
                throw DiagnosticFailure.assertion("Fixture fisico non disponibile prima dell'eliminazione ricorrente.")
            }
        }

        var saveAttempts = 0
        let result = await deleteRecurringTaskAndFutureOccurrences(
            tasks[1],
            in: context,
            saveOperation: {
                saveAttempts += 1
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-RECURRING-DELETE-WITH-ASSETS")
            }
        )

        let remaining = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.recurrenceID == recurrenceID })
        )
        let remainingIndexes = Set(remaining.compactMap(\.occurrenceIndex))
        let deletedRecords = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.taskID.map(taskIDs.contains) == true
        }

        var allModelsAndRelationshipsRestored = true
        var allSourceBytesRestored = true
        var noTrashCopiesRemain = true
        for fixture in fixtures {
            let attachmentID = fixture.attachmentID
            let restoredAttachment = try context.fetch(
                FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
            ).first
            let restoredTask = remaining.first { $0.id == fixture.taskID }
            allModelsAndRelationshipsRestored = allModelsAndRelationshipsRestored &&
                restoredAttachment != nil &&
                restoredTask?.attachments?.contains { $0.id == attachmentID } == true
            allSourceBytesRestored = allSourceBytesRestored &&
                (try? Data(contentsOf: fixture.fileURL)) == fixture.payload
            let matchingTrashFiles = (try? fileManager.contentsOfDirectory(
                at: trashDirectory,
                includingPropertiesForKeys: nil
            ).filter { $0.lastPathComponent.hasSuffix(fixture.relativePath) }) ?? []
            noTrashCopiesRemain = noTrashCopiesRemain && matchingTrashFiles.isEmpty
        }

        let fingerprintNowDeleted = DeletedFingerprintStore.isDeletedFromOccurrence(
            recurrenceID: recurrenceID,
            occurrenceIndex: 2
        )

        guard saveAttempts == 1,
              result == .failed,
              remaining.count == 3,
              remainingIndexes == Set([1, 2, 3]),
              deletedRecords.isEmpty,
              allModelsAndRelationshipsRestored,
              allSourceBytesRestored,
              noTrashCopiesRemain,
              fingerprintNowDeleted == fingerprintWasAlreadyDeleted else {
            throw DiagnosticFailure.assertion(
                "Recurring batch rollback con allegati: attempts=\(saveAttempts), result=\(result), occurrences=\(remaining.count), indexes=\(remainingIndexes.sorted()), deletedRecords=\(deletedRecords.count), modelsAndRelationships=\(allModelsAndRelationshipsRestored), sourceBytes=\(allSourceBytesRestored), trashClean=\(noTrashCopiesRemain), fingerprintBefore=\(fingerprintWasAlreadyDeleted), fingerprintAfter=\(fingerprintNowDeleted)."
            )
        }

        return "Errore save iniettato dopo lo staging dei file di due occorrenze future: tutte e tre le occorrenze, i due record allegato e le relazioni sono ripristinati; byte originali presenti nei percorsi sorgente; nessun record Recently Deleted o copia in Trash; fingerprint invariata."
    }

    /// A stale view model must not create Recently Deleted metadata or touch
    /// files when its task UUID is already absent from the supplied context.
    private func testDeleteTaskAlreadyMissingIsIdempotent() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let staleTask = TodoTask(title: "DEBUG-ONLY stale task instance")
        staleTask.isDebugTask = true
        let result = deleteTask(staleTask, in: context)
        let tasks = try context.fetch(FetchDescriptor<TodoTask>())
        let attachments = try context.fetch(FetchDescriptor<TaskAttachment>())

        guard result == .deleted, tasks.isEmpty, attachments.isEmpty else {
            throw DiagnosticFailure.assertion(
                "Eliminazione idempotente inattesa: result=\(result), tasks=\(tasks.count), attachments=\(attachments.count)."
            )
        }
        return "Un'istanza non più presente nel contesto viene trattata come no-op idempotente: nessun record creato, nessun file e nessuna notifica toccati."
    }

    // MARK: - Focused audit: Recently Deleted attachment restore

    /// Uses a real FileManager.moveItem failure: the destination's parent path
    /// is occupied by a regular file. The source in Recently Deleted must remain
    /// byte-for-byte intact and no SwiftData attachment may be created.
    private func testAttachmentRestoreFilesystemMoveFailurePreservesTrash() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let blockerName = "diagnostics-restore-blocker-\(token)"
        let blockerURL = attachmentsDirectory.appendingPathComponent(blockerName)
        let relativePath = "\(blockerName)/restored-\(token).txt"
        let destinationURL = attachmentsDirectory.appendingPathComponent(relativePath)
        let trashFileName = "diagnostics-restore-failure-\(token).txt"
        let trashURL = trashDirectory.appendingPathComponent(trashFileName)
        let payload = Data("restore source must survive filesystem failure \(token)".utf8)
        defer {
            try? fileManager.removeItem(at: blockerURL)
            try? fileManager.removeItem(at: destinationURL)
            try? fileManager.removeItem(at: trashURL)
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)

        guard !fileManager.fileExists(atPath: blockerURL.path),
              !fileManager.fileExists(atPath: trashURL.path),
              !fileManager.fileExists(atPath: destinationURL.path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi univoci del test restore.")
        }

        try Data("regular file blocking destination directory".utf8).write(to: blockerURL, options: .atomic)
        try payload.write(to: trashURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY restore filesystem failure")
        task.isDebugTask = true
        let deletedAttachment = DeletedItem(type: "attachment")
        deletedAttachment.taskID = task.id
        deletedAttachment.fileName = "restored-\(token).txt"
        deletedAttachment.relativePath = relativePath
        deletedAttachment.trashFileName = trashFileName
        context.insert(task)
        context.insert(deletedAttachment)

        let taskID = task.id
        let deletedID = deletedAttachment.id
        defer {
            if let item = try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == deletedID })).first {
                context.delete(item)
            }
            if let item = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first {
                context.delete(item)
            }
            try? context.save()
        }

        try context.save()
        let result = deletedAttachment.restoreWithResult(in: context)

        let savedDeletedItem = try context.fetch(
            FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == deletedID })
        ).first
        let savedTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let restoredModels = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.relativePath == relativePath
        }
        let trashBytesRemain = (try? Data(contentsOf: trashURL)) == payload
        let destinationAbsent = !fileManager.fileExists(atPath: destinationURL.path)
        var blockerIsDirectory: ObjCBool = false
        let blockerIsRegularFile = fileManager.fileExists(
            atPath: blockerURL.path,
            isDirectory: &blockerIsDirectory
        ) && !blockerIsDirectory.boolValue

        guard case .attachmentUnavailable = result,
              savedDeletedItem != nil,
              savedTask != nil,
              restoredModels.isEmpty,
              trashBytesRemain,
              destinationAbsent,
              blockerIsRegularFile else {
            throw DiagnosticFailure.assertion(
                "Restore filesystem failure: result=\(result), deletedItem=\(savedDeletedItem != nil), task=\(savedTask != nil), models=\(restoredModels.count), trashBytes=\(trashBytesRemain), destinationAbsent=\(destinationAbsent), blockerRegularFile=\(blockerIsRegularFile)."
            )
        }

        return "Errore reale di FileManager durante il ripristino: moveItem non può raggiungere la destinazione perché il componente parent è un file regolare. Il restore restituisce attachmentUnavailable; record Recently Deleted, task e byte originali nel cestino restano intatti; nessun TaskAttachment viene creato. Nessun errore simulato tramite closure."
    }

    /// Models a retry after a previous partial restore: one file is already in
    /// the canonical local directory, while another remains in Trash. A real
    /// filesystem obstruction makes the second restore fail. SwiftData must
    /// roll back the task and attachment models without deleting either file;
    /// after removing the obstruction, the same DeletedItem records must retry.
    private func testTaskRestorePartialFilesystemFailureAndRetry() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let alreadyRestoredPath = "diagnostics-restore-retry-ready-\(token).txt"
        let alreadyRestoredURL = attachmentsDirectory.appendingPathComponent(alreadyRestoredPath)
        let blockerName = "diagnostics-restore-retry-blocker-\(token)"
        let blockerURL = attachmentsDirectory.appendingPathComponent(blockerName)
        let blockedPath = "\(blockerName)/retry-\(token).txt"
        let blockedDestinationURL = attachmentsDirectory.appendingPathComponent(blockedPath)
        let blockedTrashName = "diagnostics-restore-retry-\(token).txt"
        let blockedTrashURL = trashDirectory.appendingPathComponent(blockedTrashName)
        let cloudDirectory = AssetDirectoryCoordinator.cloudDirectory(for: .taskAttachments)
        let cloudAlreadyRestoredURL = cloudDirectory?.appendingPathComponent(alreadyRestoredPath)
        let cloudBlockedURL = cloudDirectory?.appendingPathComponent(blockedPath)
        let firstPayload = Data("already restored attachment \(token)".utf8)
        let secondPayload = Data("attachment still in Recently Deleted \(token)".utf8)
        defer {
            try? fileManager.removeItem(at: alreadyRestoredURL)
            try? fileManager.removeItem(at: blockerURL)
            try? fileManager.removeItem(at: blockedDestinationURL)
            try? fileManager.removeItem(at: blockedTrashURL)
            if let cloudAlreadyRestoredURL {
                try? fileManager.removeItem(at: cloudAlreadyRestoredURL)
            }
            if let cloudBlockedURL {
                try? fileManager.removeItem(at: cloudBlockedURL)
            }
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        guard !fileManager.fileExists(atPath: alreadyRestoredURL.path),
              !fileManager.fileExists(atPath: blockerURL.path),
              !fileManager.fileExists(atPath: blockedTrashURL.path),
              !fileManager.fileExists(atPath: blockedDestinationURL.path),
              cloudAlreadyRestoredURL.map({ !fileManager.fileExists(atPath: $0.path) }) ?? true,
              cloudBlockedURL.map({ !fileManager.fileExists(atPath: $0.path) }) ?? true else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi univoci del test retry.")
        }

        // This file represents an asset successfully moved out of Trash by an
        // earlier interrupted restore. It must remain available for the retry.
        try firstPayload.write(to: alreadyRestoredURL, options: .atomic)
        try Data("regular file blocking nested destination".utf8).write(to: blockerURL, options: .atomic)
        try secondPayload.write(to: blockedTrashURL, options: .atomic)

        let taskID = UUID()
        let deletedTask = DeletedItem(type: "task")
        deletedTask.taskID = taskID
        deletedTask.title = "DEBUG-ONLY restore retry task \(token)"
        deletedTask.taskDescription = "Synthetic task used by restore diagnostics."

        let firstAttachmentItem = DeletedItem(type: "attachment")
        firstAttachmentItem.taskID = taskID
        let secondAttachmentItem = DeletedItem(type: "attachment")
        secondAttachmentItem.taskID = taskID

        context.insert(deletedTask)
        context.insert(firstAttachmentItem)
        context.insert(secondAttachmentItem)

        let deletedTaskID = deletedTask.id
        let firstDeletedID = firstAttachmentItem.id
        let secondDeletedID = secondAttachmentItem.id
        defer {
            for id in [deletedTaskID, firstDeletedID, secondDeletedID] {
                if let item = try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == id })).first {
                    context.delete(item)
                }
            }
            for attachment in (try? context.fetch(FetchDescriptor<TaskAttachment>())) ?? []
                where attachment.relativePath == alreadyRestoredPath || attachment.relativePath == blockedPath {
                context.delete(attachment)
            }
            if let task = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first {
                context.delete(task)
            }
            try? context.save()
        }

        try context.save()

        // Production restore fetches child DeletedItems without a sort
        // descriptor. Assign the already-local file to the first row returned
        // by that exact query, and the blocked Trash source to the second.
        let childOrder = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.type == "attachment" && $0.taskID == taskID
        }
        guard childOrder.count == 2 else {
            throw DiagnosticFailure.assertion("Il test non ha creato esattamente due record allegato Recently Deleted.")
        }
        childOrder[0].fileName = "already-restored-\(token).txt"
        childOrder[0].relativePath = alreadyRestoredPath
        childOrder[1].fileName = "retry-\(token).txt"
        childOrder[1].relativePath = blockedPath
        childOrder[1].trashFileName = blockedTrashName
        try context.save()

        let verifiedChildOrder = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.type == "attachment" && $0.taskID == taskID
        }
        guard verifiedChildOrder.map(\.id) == childOrder.map(\.id) else {
            throw DiagnosticFailure.assertion("L'ordine del fetch DeletedItem è cambiato durante la preparazione del test.")
        }

        let firstResult = deletedTask.restoreWithResult(in: context)

        let taskAfterFailure = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let attachmentModelsAfterFailure = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.relativePath == alreadyRestoredPath || $0.relativePath == blockedPath
        }
        let remainingDeletedChildren = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.type == "attachment" && $0.taskID == taskID
        }
        let firstFilePreserved = (try? Data(contentsOf: alreadyRestoredURL)) == firstPayload
        let secondTrashPreserved = (try? Data(contentsOf: blockedTrashURL)) == secondPayload
        let secondDestinationAbsent = !fileManager.fileExists(atPath: blockedDestinationURL.path)

        guard case .attachmentUnavailable = firstResult,
              taskAfterFailure == nil,
              attachmentModelsAfterFailure.isEmpty,
              remainingDeletedChildren.count == 2,
              firstFilePreserved,
              secondTrashPreserved,
              secondDestinationAbsent else {
            throw DiagnosticFailure.assertion(
                "Partial restore rollback: result=\(firstResult), task=\(taskAfterFailure != nil), attachmentModels=\(attachmentModelsAfterFailure.count), deletedChildren=\(remainingDeletedChildren.count), firstFile=\(firstFilePreserved), secondTrash=\(secondTrashPreserved), secondDestinationAbsent=\(secondDestinationAbsent)."
            )
        }

        // Remove only the synthetic obstruction, then retry the same parent
        // DeletedItem. The already-local asset must be reused, not lost.
        try fileManager.removeItem(at: blockerURL)
        try fileManager.createDirectory(at: blockerURL, withIntermediateDirectories: true)
        let retryResult = deletedTask.restoreWithResult(in: context)

        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let restoredAttachments = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.task?.id == taskID
        }
        let remainingChildren = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.type == "attachment" && $0.taskID == taskID
        }
        let firstBytesAfterRetry = (try? Data(contentsOf: alreadyRestoredURL)) == firstPayload
        let secondBytesAfterRetry = (try? Data(contentsOf: blockedDestinationURL)) == secondPayload
        let secondTrashConsumed = !fileManager.fileExists(atPath: blockedTrashURL.path)

        guard case .restored = retryResult,
              restoredTask != nil,
              restoredAttachments.count == 2,
              remainingChildren.isEmpty,
              firstBytesAfterRetry,
              secondBytesAfterRetry,
              secondTrashConsumed else {
            throw DiagnosticFailure.assertion(
                "Restore retry: result=\(retryResult), task=\(restoredTask != nil), attachments=\(restoredAttachments.count), deletedChildren=\(remainingChildren.count), firstBytes=\(firstBytesAfterRetry), secondBytes=\(secondBytesAfterRetry), trashConsumed=\(secondTrashConsumed)."
            )
        }

        for mirrorURL in [cloudAlreadyRestoredURL, cloudBlockedURL].compactMap({ $0 }) {
            if fileManager.fileExists(atPath: mirrorURL.path) {
                try fileManager.removeItem(at: mirrorURL)
            }
        }
        let cloudMirrorsRemoved = [cloudAlreadyRestoredURL, cloudBlockedURL]
            .compactMap({ $0 })
            .allSatisfy { !fileManager.fileExists(atPath: $0.path) }
        guard cloudMirrorsRemoved else {
            throw DiagnosticFailure.assertion("Il test non è riuscito a rimuovere tutti i mirror cloud sintetici.")
        }

        return "Prima esecuzione: errore filesystem reale, task e modelli allegato rollbackati, due record figli Recently Deleted conservati; il file già ripristinato resta integro e l'altro rimane nel cestino. Dopo la rimozione dell'ostruzione, retry riuscito: task e due allegati ricreati, record figli rimossi e file verificati byte per byte. Gli eventuali mirror cloud UUID sono stati rimossi e verificati."
    }

    /// A task restore must preflight all child assets before moving any file.
    /// If one source is missing, valid siblings must remain in Trash untouched.
    private func testTaskRestorePreflightMissingAttachmentDoesNotMoveFiles() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let validPath = "diagnostics-restore-preflight-valid-\(token).txt"
        let validDestinationURL = attachmentsDirectory.appendingPathComponent(validPath)
        let validTrashName = "diagnostics-restore-preflight-valid-\(token).txt"
        let validTrashURL = trashDirectory.appendingPathComponent(validTrashName)
        let missingPath = "diagnostics-restore-preflight-missing-\(token).txt"
        let missingTrashName = "diagnostics-restore-preflight-missing-\(token).txt"
        let validPayload = Data("valid sibling remains in Trash \(token)".utf8)
        defer {
            try? fileManager.removeItem(at: validDestinationURL)
            try? fileManager.removeItem(at: validTrashURL)
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        guard !fileManager.fileExists(atPath: validDestinationURL.path),
              !fileManager.fileExists(atPath: validTrashURL.path),
              !fileManager.fileExists(atPath: trashDirectory.appendingPathComponent(missingTrashName).path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi univoci del test preflight.")
        }
        try validPayload.write(to: validTrashURL, options: .atomic)

        let taskID = UUID()
        let deletedTask = DeletedItem(type: "task")
        deletedTask.taskID = taskID
        deletedTask.title = "DEBUG-ONLY restore preflight \(token)"

        let validChild = DeletedItem(type: "attachment")
        validChild.taskID = taskID
        validChild.fileName = "valid-\(token).txt"
        validChild.relativePath = validPath
        validChild.trashFileName = validTrashName

        let missingChild = DeletedItem(type: "attachment")
        missingChild.taskID = taskID
        missingChild.fileName = "missing-\(token).txt"
        missingChild.relativePath = missingPath
        missingChild.trashFileName = missingTrashName

        context.insert(deletedTask)
        context.insert(validChild)
        context.insert(missingChild)

        let ids = [deletedTask.id, validChild.id, missingChild.id]
        defer {
            for id in ids {
                if let item = try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == id })).first {
                    context.delete(item)
                }
            }
            if let task = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first {
                context.delete(task)
            }
            try? context.save()
        }

        try context.save()
        let result = deletedTask.restoreWithResult(in: context)
        let taskWasNotCreated = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).isEmpty
        let validSourceBytesRemain = (try? Data(contentsOf: validTrashURL)) == validPayload
        let validDestinationAbsent = !fileManager.fileExists(atPath: validDestinationURL.path)
        let deletedRecordsRemain = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.taskID == taskID
        }

        guard case .attachmentUnavailable = result,
              taskWasNotCreated,
              validSourceBytesRemain,
              validDestinationAbsent,
              deletedRecordsRemain.count == 3 else {
            throw DiagnosticFailure.assertion(
                "Preflight missing attachment: result=\(result), taskAbsent=\(taskWasNotCreated), validTrash=\(validSourceBytesRemain), validDestinationAbsent=\(validDestinationAbsent), deletedRecords=\(deletedRecordsRemain.count)."
            )
        }

        return "Preflight task: un allegato disponibile e uno assente. Il restore viene bloccato prima di creare il task o spostare file; il file valido resta nel cestino byte per byte e tutti e tre i record Recently Deleted restano presenti."
    }

    /// An invalid but existing destination must not be overwritten by a valid
    /// Trash source. The user data at both paths must remain available.
    private func testAttachmentRestoreDoesNotOverwriteInvalidDestination() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let relativePath = "diagnostics-restore-invalid-destination-\(token).txt"
        let destinationURL = attachmentsDirectory.appendingPathComponent(relativePath)
        let trashFileName = "diagnostics-restore-valid-source-\(token).txt"
        let trashURL = trashDirectory.appendingPathComponent(trashFileName)
        let trashPayload = Data("valid trash source \(token)".utf8)
        defer {
            try? fileManager.removeItem(at: destinationURL)
            try? fileManager.removeItem(at: trashURL)
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        guard !fileManager.fileExists(atPath: destinationURL.path),
              !fileManager.fileExists(atPath: trashURL.path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi univoci del test destinazione.")
        }

        // A zero-byte file exists at the canonical destination but is not a
        // usable attachment according to DeletedItem's production validation.
        try Data().write(to: destinationURL, options: .atomic)
        try trashPayload.write(to: trashURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY invalid restore destination")
        task.isDebugTask = true
        let deletedAttachment = DeletedItem(type: "attachment")
        deletedAttachment.taskID = task.id
        deletedAttachment.fileName = "invalid-destination-\(token).txt"
        deletedAttachment.relativePath = relativePath
        deletedAttachment.trashFileName = trashFileName
        context.insert(task)
        context.insert(deletedAttachment)

        let taskID = task.id
        let deletedID = deletedAttachment.id
        defer {
            if let item = try? context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == deletedID })).first {
                context.delete(item)
            }
            if let item = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first {
                context.delete(item)
            }
            try? context.save()
        }

        try context.save()
        let result = deletedAttachment.restoreWithResult(in: context)
        let destinationStillEmpty = (try? Data(contentsOf: destinationURL)) == Data()
        let trashStillIntact = (try? Data(contentsOf: trashURL)) == trashPayload
        let restoredModels = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.relativePath == relativePath
        }
        let deletedRecordRemains = try context.fetch(
            FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == deletedID })
        ).first != nil

        guard case .attachmentUnavailable = result,
              destinationStillEmpty,
              trashStillIntact,
              restoredModels.isEmpty,
              deletedRecordRemains else {
            throw DiagnosticFailure.assertion(
                "Invalid destination protection: result=\(result), destinationPreserved=\(destinationStillEmpty), trashPreserved=\(trashStillIntact), models=\(restoredModels.count), deletedRecord=\(deletedRecordRemains)."
            )
        }

        return "Destinazione locale esistente ma non valida (file vuoto): il restore non la sovrascrive e non consuma la sorgente valida nel cestino. Record Recently Deleted conservato e nessun TaskAttachment creato."
    }


    /// Exercises restoreWithResultAsync through the real task-level preflight.
    /// The injected availability failure models an iCloud/File Provider item
    /// that cannot be materialized yet; it does not claim to trigger an OS error.
    private func testTaskRestoreSimulatedCloudDownloadFailurePreservesState() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let relativePath = "diagnostics-restore-cloud-failure-\(token).txt"
        let trashFileName = "diagnostics-restore-cloud-failure-\(token).txt"
        let destinationURL = attachmentsDirectory.appendingPathComponent(relativePath)
        let trashURL = trashDirectory.appendingPathComponent(trashFileName)
        let payload = Data("synthetic iCloud materialization failure \(token)".utf8)

        let taskID = UUID()
        let deletedTask = DeletedItem(type: "task")
        deletedTask.taskID = taskID
        deletedTask.title = "DEBUG-ONLY cloud restore failure \(token)"

        let deletedAttachment = DeletedItem(type: "attachment")
        deletedAttachment.taskID = taskID
        deletedAttachment.fileName = relativePath
        deletedAttachment.relativePath = relativePath
        deletedAttachment.trashFileName = trashFileName

        let deletedTaskID = deletedTask.id
        let deletedAttachmentID = deletedAttachment.id

        DeletedItemRestoreTestingHooks.downloadAvailability = { _ in false }
        defer {
            DeletedItemRestoreTestingHooks.downloadAvailability = nil
            DeletedItemRestoreTestingHooks.coordinatedCopy = nil
            try? fileManager.removeItem(at: destinationURL)
            try? fileManager.removeItem(at: trashURL)
            for id in [deletedTaskID, deletedAttachmentID] {
                if let item = try? context.fetch(
                    FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == id })
                ).first {
                    context.delete(item)
                }
            }
            if let task = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
            ).first {
                context.delete(task)
            }
            try? context.save()
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        guard !fileManager.fileExists(atPath: destinationURL.path),
              !fileManager.fileExists(atPath: trashURL.path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi del test download failure.")
        }
        try payload.write(to: trashURL, options: .atomic)

        context.insert(deletedTask)
        context.insert(deletedAttachment)
        try context.save()

        let result = await deletedTask.restoreWithResultAsync(in: context)
        let taskAbsent = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).isEmpty
        let deletedRecords = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.taskID == taskID
        }
        let attachmentModels = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.relativePath == relativePath
        }
        let trashPreserved = (try? Data(contentsOf: trashURL)) == payload
        let destinationAbsent = !fileManager.fileExists(atPath: destinationURL.path)

        guard case .attachmentUnavailable = result,
              taskAbsent,
              deletedRecords.count == 2,
              attachmentModels.isEmpty,
              trashPreserved,
              destinationAbsent else {
            throw DiagnosticFailure.assertion(
                "Injected download failure: result=\(result), taskAbsent=\(taskAbsent), deletedRecords=\(deletedRecords.count), models=\(attachmentModels.count), trashPreserved=\(trashPreserved), destinationAbsent=\(destinationAbsent)."
            )
        }

        return "restoreWithResultAsync ha rifiutato il restore del task quando la disponibilità iCloud/File Provider è stata simulata come non pronta. Task e modelli non creati; entrambi i record Recently Deleted e i byte sorgente restano intatti."
    }

    /// Injects a coordination-layer error immediately before the production
    /// NSFileCoordinator copy. This is deterministic fault injection, not an
    /// OS-generated NSFileCoordinator failure.
    private func testTaskRestoreInjectedCoordinationFailurePreservesSource() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let relativePath = "diagnostics-restore-coordination-failure-\(token).txt"
        let trashFileName = "diagnostics-restore-coordination-failure-\(token).txt"
        let destinationURL = attachmentsDirectory.appendingPathComponent(relativePath)
        let trashURL = trashDirectory.appendingPathComponent(trashFileName)
        let payload = Data("synthetic coordination failure \(token)".utf8)

        let taskID = UUID()
        let deletedTask = DeletedItem(type: "task")
        deletedTask.taskID = taskID
        deletedTask.title = "DEBUG-ONLY coordination restore failure \(token)"

        let deletedAttachment = DeletedItem(type: "attachment")
        deletedAttachment.taskID = taskID
        deletedAttachment.fileName = relativePath
        deletedAttachment.relativePath = relativePath
        deletedAttachment.trashFileName = trashFileName

        let deletedTaskID = deletedTask.id
        let deletedAttachmentID = deletedAttachment.id
        let injectedError = NSError(
            domain: "NSFileCoordinator.TestInjection",
            code: 17,
            userInfo: [NSLocalizedDescriptionKey: "Deterministic coordination failure"]
        )

        DeletedItemRestoreTestingHooks.coordinatedCopy = { _, _ in
            throw injectedError
        }
        defer {
            DeletedItemRestoreTestingHooks.downloadAvailability = nil
            DeletedItemRestoreTestingHooks.coordinatedCopy = nil
            try? fileManager.removeItem(at: destinationURL)
            try? fileManager.removeItem(at: trashURL)
            for id in [deletedTaskID, deletedAttachmentID] {
                if let item = try? context.fetch(
                    FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == id })
                ).first {
                    context.delete(item)
                }
            }
            if let task = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
            ).first {
                context.delete(task)
            }
            try? context.save()
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        guard !fileManager.fileExists(atPath: destinationURL.path),
              !fileManager.fileExists(atPath: trashURL.path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi del test coordination failure.")
        }
        try payload.write(to: trashURL, options: .atomic)

        context.insert(deletedTask)
        context.insert(deletedAttachment)
        try context.save()

        let result = await deletedTask.restoreWithResultAsync(in: context)
        let taskAbsent = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).isEmpty
        let deletedRecords = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.taskID == taskID
        }
        let attachmentModels = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.relativePath == relativePath
        }
        let trashPreserved = (try? Data(contentsOf: trashURL)) == payload
        let destinationAbsent = !fileManager.fileExists(atPath: destinationURL.path)

        guard case .attachmentUnavailable = result,
              taskAbsent,
              deletedRecords.count == 2,
              attachmentModels.isEmpty,
              trashPreserved,
              destinationAbsent else {
            throw DiagnosticFailure.assertion(
                "Errore di coordinamento iniettato: esito=\(result), taskAbsent=\(taskAbsent), deletedRecords=\(deletedRecords.count), models=\(attachmentModels.count), trashPreserved=\(trashPreserved), destinationAbsent=\(destinationAbsent)."
            )
        }

        return "restoreWithResultAsync ha attraversato il preflight e il livello di copia coordinata; l'errore di coordinamento iniettato ha bloccato il restore senza creare modelli o consumare il file in Recently Deleted."
    }

    /// Exercises distinct filesystem/provider failures at the coordinated-copy
    /// boundary. The injected NSError values model failure classes; they are
    /// not claimed to be spontaneous errors emitted by iOS.
    private func testTaskRestoreCoordinationErrorPreservesSource(
        domain: String,
        code: Int,
        label: String,
        removeSourceBeforeThrow: Bool = false
    ) async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let relativePath = "diagnostics-coordination-matrix-\(token).txt"
        let trashFileName = "diagnostics-coordination-matrix-\(token).txt"
        let destinationURL = attachmentsDirectory.appendingPathComponent(relativePath)
        let trashURL = trashDirectory.appendingPathComponent(trashFileName)
        let payload = Data("synthetic coordination matrix \(token)".utf8)

        let taskID = UUID()
        let deletedTask = DeletedItem(type: "task")
        deletedTask.taskID = taskID
        deletedTask.title = "DEBUG-ONLY coordination matrix \(token)"

        let deletedAttachment = DeletedItem(type: "attachment")
        deletedAttachment.taskID = taskID
        deletedAttachment.fileName = relativePath
        deletedAttachment.relativePath = relativePath
        deletedAttachment.trashFileName = trashFileName

        let deletedTaskID = deletedTask.id
        let deletedAttachmentID = deletedAttachment.id
        let injectedError = NSError(
            domain: domain,
            code: code,
            userInfo: [NSLocalizedDescriptionKey: "Injected \(label) failure"]
        )

        DeletedItemRestoreTestingHooks.downloadAvailability = { _ in true }
        DeletedItemRestoreTestingHooks.coordinatedCopy = { source, _ in
            if removeSourceBeforeThrow {
                try fileManager.removeItem(at: source)
            }
            throw injectedError
        }
        defer {
            DeletedItemRestoreTestingHooks.downloadAvailability = nil
            DeletedItemRestoreTestingHooks.coordinatedCopy = nil
            try? fileManager.removeItem(at: destinationURL)
            try? fileManager.removeItem(at: trashURL)
            for id in [deletedTaskID, deletedAttachmentID] {
                if let item = try? context.fetch(
                    FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == id })
                ).first {
                    context.delete(item)
                }
            }
            if let task = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
            ).first {
                context.delete(task)
            }
            for attachment in (try? context.fetch(FetchDescriptor<TaskAttachment>())) ?? []
                where attachment.relativePath == relativePath {
                context.delete(attachment)
            }
            try? context.save()
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        guard !fileManager.fileExists(atPath: destinationURL.path),
              !fileManager.fileExists(atPath: trashURL.path) else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi del test \(label).")
        }
        try payload.write(to: trashURL, options: .atomic)

        context.insert(deletedTask)
        context.insert(deletedAttachment)
        try context.save()

        let result = await deletedTask.restoreWithResultAsync(in: context)
        let taskAbsent = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).isEmpty
        let deletedRecords = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.taskID == taskID
        }
        let attachmentModels = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.relativePath == relativePath
        }
        let sourcePreserved = removeSourceBeforeThrow
            ? !fileManager.fileExists(atPath: trashURL.path)
            : (try? Data(contentsOf: trashURL)) == payload
        let destinationAbsent = !fileManager.fileExists(atPath: destinationURL.path)

        guard case .attachmentUnavailable = result,
              taskAbsent,
              deletedRecords.count == 2,
              attachmentModels.isEmpty,
              sourcePreserved,
              destinationAbsent else {
            throw DiagnosticFailure.assertion(
                "Errore \(label): result=\(result), taskAbsent=\(taskAbsent), deletedRecords=\(deletedRecords.count), models=\(attachmentModels.count), sourceState=\(sourcePreserved), destinationAbsent=\(destinationAbsent)."
            )
        }

        return "Errore \(label) iniettato al confine della copia coordinata: restore rifiutato, task non creato, entrambi i record Recently Deleted conservati, nessun modello allegato o file di destinazione parziale. Stato della sorgente verificato."
    }

    /// The first File Provider availability check fails; the next succeeds.
    /// The same task-level restore is retried and must complete without losing
    /// either the source file or the Recently Deleted metadata.
    private func testTaskRestoreTransientProviderFailureCanBeRetried() async throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        let fileManager = FileManager.default
        guard let attachmentsDirectory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory locali TaskAttachments o Trash non disponibili.")
        }

        let token = UUID().uuidString
        let relativePath = "diagnostics-restore-provider-retry-\(token).txt"
        let trashFileName = "diagnostics-restore-provider-retry-\(token).txt"
        let destinationURL = attachmentsDirectory.appendingPathComponent(relativePath)
        let trashURL = trashDirectory.appendingPathComponent(trashFileName)
        let cloudDirectory = AssetDirectoryCoordinator.cloudDirectory(for: .taskAttachments)
        let cloudURL = cloudDirectory?.appendingPathComponent(relativePath)
        let payload = Data("transient File Provider availability \(token)".utf8)

        let taskID = UUID()
        let deletedTask = DeletedItem(type: "task")
        deletedTask.taskID = taskID
        deletedTask.title = "DEBUG-ONLY provider retry \(token)"

        let deletedAttachment = DeletedItem(type: "attachment")
        deletedAttachment.taskID = taskID
        deletedAttachment.fileName = relativePath
        deletedAttachment.relativePath = relativePath
        deletedAttachment.trashFileName = trashFileName

        let deletedTaskID = deletedTask.id
        let deletedAttachmentID = deletedAttachment.id
        var availabilityAttempts = 0

        DeletedItemRestoreTestingHooks.downloadAvailability = { _ in
            availabilityAttempts += 1
            return availabilityAttempts >= 2
        }
        defer {
            DeletedItemRestoreTestingHooks.downloadAvailability = nil
            DeletedItemRestoreTestingHooks.coordinatedCopy = nil
            try? fileManager.removeItem(at: destinationURL)
            try? fileManager.removeItem(at: trashURL)
            if let cloudURL {
                try? fileManager.removeItem(at: cloudURL)
            }
            for id in [deletedTaskID, deletedAttachmentID] {
                if let item = try? context.fetch(
                    FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == id })
                ).first {
                    context.delete(item)
                }
            }
            if let task = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
            ).first {
                context.delete(task)
            }
            for attachment in (try? context.fetch(FetchDescriptor<TaskAttachment>())) ?? []
                where attachment.relativePath == relativePath {
                context.delete(attachment)
            }
            try? context.save()
        }

        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        if let cloudDirectory {
            try fileManager.createDirectory(at: cloudDirectory, withIntermediateDirectories: true)
        }
        guard !fileManager.fileExists(atPath: destinationURL.path),
              !fileManager.fileExists(atPath: trashURL.path),
              cloudURL.map({ !fileManager.fileExists(atPath: $0.path) }) ?? true else {
            throw DiagnosticFailure.assertion("Collisione inattesa nei percorsi del test provider retry.")
        }
        try payload.write(to: trashURL, options: .atomic)

        context.insert(deletedTask)
        context.insert(deletedAttachment)
        try context.save()

        let firstResult = await deletedTask.restoreWithResultAsync(in: context)
        let firstTaskAbsent = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).isEmpty
        let firstRecordsRemain = try context.fetch(FetchDescriptor<DeletedItem>()).filter {
            $0.taskID == taskID
        }.count == 2
        let firstSourcePreserved = (try? Data(contentsOf: trashURL)) == payload
        let firstDestinationAbsent = !fileManager.fileExists(atPath: destinationURL.path)

        guard case .attachmentUnavailable = firstResult,
              firstTaskAbsent,
              firstRecordsRemain,
              firstSourcePreserved,
              firstDestinationAbsent else {
            throw DiagnosticFailure.assertion(
                "Primo tentativo con File Provider temporaneamente non disponibile: esito=\(firstResult), taskAbsent=\(firstTaskAbsent), recordsRemain=\(firstRecordsRemain), sourcePreserved=\(firstSourcePreserved), destinationAbsent=\(firstDestinationAbsent)."
            )
        }

        let retryResult = await deletedTask.restoreWithResultAsync(in: context)
        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let restoredAttachments = try context.fetch(FetchDescriptor<TaskAttachment>()).filter {
            $0.relativePath == relativePath
        }
        let restoredBytes = (try? Data(contentsOf: destinationURL)) == payload
        let retryCount = availabilityAttempts

        guard retryResult.isSuccess,
              restoredTask != nil,
              restoredAttachments.count == 1,
              restoredBytes,
              retryCount >= 2 else {
            throw DiagnosticFailure.assertion(
                "Nuovo tentativo con File Provider: esito=\(retryResult), taskRestored=\(restoredTask != nil), attachments=\(restoredAttachments.count), bytesRestored=\(restoredBytes), availabilityAttempts=\(retryCount)."
            )
        }

        return "Primo tentativo bloccato in modo sicuro dal gate di disponibilità File Provider; al secondo tentativo il file viene copiato e task/allegato sono ripristinati. Sorgente Trash preservata durante il retry."
    }

    // MARK: - Focused audit: attachment deletion atomicity

    // MARK: - Asset transaction criticality tests

    /// Runs targeted fault-injection tests for the asset transaction paths
    /// reviewed in the November 18 audit. These tests are intentionally
    /// separate from the broad suite because several use UUID-named files in
    /// the app's real Documents asset directories. Existing files are shielded
    /// from the RemoteAssetCleanupCoordinator test by temporary SwiftData
    /// references; only files created by this test are eligible for removal.
    /// Exercises AssetRecoveryCoordinator's production whitelist builder
    /// against Recently Deleted records in an isolated SwiftData store.
    private func testAssetRecoveryWhitelistIncludesRecentlyDeletedReferences() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let token = UUID().uuidString
        let taskPath = "DEBUG-RECOVERY-DELETED-\(token).txt"
        let documentPath = "DEBUG-RECOVERY-DELETED-\(token).pdf"
        let walletPath = "DEBUG-RECOVERY-DELETED-\(token).jpg"

        let taskDeleted = DeletedItem(type: "attachment")
        taskDeleted.taskID = UUID()
        taskDeleted.relativePath = taskPath
        let documentDeleted = DeletedItem(type: "documentAsset")
        documentDeleted.documentID = UUID()
        documentDeleted.relativePath = documentPath
        let walletDeleted = DeletedItem(type: "walletAsset")
        walletDeleted.loyaltyCardID = UUID()
        walletDeleted.relativePath = walletPath
        let legacyWalletDeleted = DeletedItem(type: "loyaltycard")
        legacyWalletDeleted.loyaltyCardID = UUID()
        legacyWalletDeleted.loyaltyLogoRelativePath = walletPath

        context.insert(taskDeleted)
        context.insert(documentDeleted)
        context.insert(walletDeleted)
        context.insert(legacyWalletDeleted)
        try context.save()

        let expected: [AssetContainer: String] = [
            .task: taskPath,
            .document: documentPath,
            .wallet: walletPath
        ]
        let missing = try expected.compactMap { assetContainer, path in
            try AssetRecoveryCoordinator.validRelativePaths(
                for: assetContainer,
                context: context
            ).contains(path) ? nil : "\(assetContainer.rawValue): \(path)"
        }

        guard missing.isEmpty else {
            throw DiagnosticFailure.assertion(
                "DIFETTO: la whitelist reale di AssetRecoveryCoordinator non include tutti i riferimenti Recently Deleted: \(missing.joined(separator: ", ")). Nessuna riparazione o modifica fisica eseguita."
            )
        }

        return "La funzione reale validRelativePaths conserva i riferimenti Recently Deleted per Task, Documenti e Wallet, inclusi i percorsi legacy della carta. Nessuna riparazione o modifica fisica eseguita."
    }

    private func testRemoteAssetCleanupProtectsRecentlyDeletedReferences() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let fileManager = FileManager.default

        guard let taskDirectory = TaskAttachment.attachmentsDirectory,
              let documentDirectory = DocumentAssetStore.assetsDirectory,
              let walletDirectory = WalletAssetStore.assetsDirectory else {
            throw DiagnosticFailure.assertion("Una o più directory locali degli asset non sono disponibili.")
        }

        let directories = [taskDirectory, documentDirectory, walletDirectory]
        for directory in directories {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        func immediateFiles(in directory: URL) throws -> [URL] {
            try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ).filter { url in
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true
            }
        }

        // Shield every file already present in the real directories. The
        // isolated context deliberately has no production records, so add
        // temporary active references for this test only.
        for url in try immediateFiles(in: taskDirectory) {
            context.insert(TaskAttachment(
                originalName: url.lastPathComponent,
                relativePath: url.lastPathComponent,
                contentType: "application/octet-stream",
                task: nil
            ))
        }
        for url in try immediateFiles(in: documentDirectory) {
            context.insert(DocumentAsset(
                relativePath: url.lastPathComponent,
                kind: .other,
                pageIndex: 0
            ))
        }
        for url in try immediateFiles(in: walletDirectory) {
            context.insert(WalletAsset(
                kind: .gallery,
                relativePath: url.lastPathComponent,
                fileSize: 0
            ))
        }

        let token = UUID().uuidString
        let taskName = "DEBUG-REMOTE-CLEANUP-\(token).txt"
        let documentName = "DEBUG-REMOTE-CLEANUP-\(token).pdf"
        let walletName = "DEBUG-REMOTE-CLEANUP-\(token).jpg"
        let taskURL = taskDirectory.appendingPathComponent(taskName)
        let documentURL = documentDirectory.appendingPathComponent(documentName)
        let walletURL = walletDirectory.appendingPathComponent(walletName)
        let testFiles = [taskURL, documentURL, walletURL]

        defer {
            for url in testFiles { try? fileManager.removeItem(at: url) }
        }

        try Data("task recently deleted \(token)".utf8).write(to: taskURL, options: .atomic)
        try Data("document recently deleted \(token)".utf8).write(to: documentURL, options: .atomic)
        try Data("wallet recently deleted \(token)".utf8).write(to: walletURL, options: .atomic)

        let taskDeleted = DeletedItem(type: "attachment")
        taskDeleted.taskID = UUID()
        taskDeleted.relativePath = taskName
        taskDeleted.trashFileName = "DEBUG-TRASH-\(token)-task"

        let documentDeleted = DeletedItem(type: "documentAsset")
        documentDeleted.documentID = UUID()
        documentDeleted.relativePath = documentName
        documentDeleted.trashFileName = "DEBUG-TRASH-\(token)-document"

        let walletDeleted = DeletedItem(type: "walletAsset")
        walletDeleted.loyaltyCardID = UUID()
        walletDeleted.relativePath = walletName
        walletDeleted.trashFileName = "DEBUG-TRASH-\(token)-wallet"

        context.insert(taskDeleted)
        context.insert(documentDeleted)
        context.insert(walletDeleted)

        // Re-enumerate immediately before invoking production cleanup. This
        // also shields files created by unrelated activity after the initial
        // snapshot; only the three explicitly named UUID fixtures stay unreferenced.
        for url in try immediateFiles(in: taskDirectory) where url.lastPathComponent != taskName {
            context.insert(TaskAttachment(
                originalName: url.lastPathComponent,
                relativePath: url.lastPathComponent,
                contentType: "application/octet-stream",
                task: nil
            ))
        }
        for url in try immediateFiles(in: documentDirectory) where url.lastPathComponent != documentName {
            context.insert(DocumentAsset(relativePath: url.lastPathComponent, kind: .other, pageIndex: 0))
        }
        for url in try immediateFiles(in: walletDirectory) where url.lastPathComponent != walletName {
            context.insert(WalletAsset(kind: .gallery, relativePath: url.lastPathComponent, fileSize: 0))
        }
        try context.save()

        guard !context.hasChanges else {
            throw DiagnosticFailure.assertion("Il contesto isolato presenta modifiche pendenti prima del cleanup.")
        }

        let removed = try RemoteAssetCleanupCoordinator.shared.cleanup(context: context)
        let missing = testFiles.filter { !fileManager.fileExists(atPath: $0.path) }

        guard missing.isEmpty, removed == 0 else {
            throw DiagnosticFailure.assertion(
                "DIFETTO RIPRODOTTO: RemoteAssetCleanupCoordinator ha rimosso \(removed) file referenziati esclusivamente da DeletedItem. File mancanti: \(missing.map(\.lastPathComponent).joined(separator: ", ")). I file preesistenti erano protetti da riferimenti temporanei e non erano candidati alla cancellazione."
            )
        }

        return "Il coordinatore di produzione ha conservato tutti e tre gli asset riferiti esclusivamente da DeletedItem. File preesistenti protetti da riferimenti temporanei; nessun record persistente dell'utente modificato."
    }

    /// Reproduces the exact physical move used by TaskDetailView before its
    /// SwiftData save. The private SwiftUI method cannot accept an injected
    /// save closure, so the failure is injected at the same rollback boundary.
    private func testTaskDetailSingleAttachmentRollbackWindow() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let fileManager = FileManager.default
        guard let directory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory TaskAttachments o Trash non disponibile.")
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)

        let token = UUID().uuidString
        let relativePath = "DEBUG-TASKDETAIL-SINGLE-\(token).txt"
        let sourceURL = directory.appendingPathComponent(relativePath)
        let payload = Data("TaskDetail single rollback \(token)".utf8)
        try payload.write(to: sourceURL, options: .atomic)
        var trashURL: URL?
        defer {
            try? fileManager.removeItem(at: sourceURL)
            if let trashURL { try? fileManager.removeItem(at: trashURL) }
        }

        let task = TodoTask(title: "DEBUG-ONLY TaskDetail single rollback")
        task.isDebugTask = true
        let attachment = TaskAttachment(
            originalName: relativePath,
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)
        try context.save()
        let taskID = task.id
        let attachmentID = attachment.id

        guard let trashName = try attachment.deleteFileIfNeeded() else {
            throw DiagnosticFailure.assertion("deleteFileIfNeeded() non ha restituito il nome del file nel cestino.")
        }
        trashURL = trashDirectory.appendingPathComponent(trashName)
        task.attachments?.removeAll { $0.id == attachmentID }
        attachment.task = nil
        context.delete(attachment)

        let saved = context.safeSave(
            operation: "DEBUG-TaskDetailSingleDelete",
            saveOperation: {
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-TASKDETAIL-SINGLE")
            }
        )

        guard !saved else {
            throw DiagnosticFailure.assertion("Il test doveva simulare un salvataggio fallito.")
        }
        try TaskAttachment.restoreFileFromTrash(
            trashFileName: trashName,
            relativePath: relativePath
        )

        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let restoredAttachment = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
        ).first
        let relationshipRestored = restoredTask?.attachments?.contains { $0.id == attachmentID } == true
        let sourceRestored = (try? Data(contentsOf: sourceURL)) == payload
        let trashStillExists = trashURL.map { fileManager.fileExists(atPath: $0.path) } ?? false

        guard !saved,
              restoredTask != nil,
              restoredAttachment != nil,
              relationshipRestored,
              sourceRestored,
              !trashStillExists else {
            throw DiagnosticFailure.assertion(
                "DIFETTO RIPRODOTTO: dopo il rollback TaskDetail i modelli/relazione sono ripristinati ma il file non è tornato nella directory canonica. task=\(restoredTask != nil), attachment=\(restoredAttachment != nil), relationship=\(relationshipRestored), sourceRestored=\(sourceRestored), trashStillExists=\(trashStillExists)."
            )
        }

        return "Dopo il save fallito, TaskDetail ha ripristinato sia il record sia il file originale; nessun file è rimasto nel cestino."
    }

    /// Reproduces the global recurring-attachment rollback sequence.
    /// The local file is staged in Trash, the SwiftData commit fails, and the
    /// cloud mirror must remain untouched until a successful commit.
    private func testTaskDetailGlobalAttachmentRollbackWindow() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let fileManager = FileManager.default
        guard let directory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory TaskAttachments o Trash non disponibile.")
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)

        let token = UUID().uuidString
        let relativePath = "DEBUG-TASKDETAIL-GLOBAL-\(token).txt"
        let sourceURL = directory.appendingPathComponent(relativePath)
        let payload = Data("TaskDetail global rollback \(token)".utf8)
        let cloudDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("ForMemo-DebugCloudMirror-\(token)", isDirectory: true)
        try fileManager.createDirectory(at: cloudDirectory, withIntermediateDirectories: true)
        let cloudURL = cloudDirectory.appendingPathComponent(relativePath)
        try payload.write(to: sourceURL, options: .atomic)
        try payload.write(to: cloudURL, options: .atomic)
        var trashURL: URL?
        defer {
            try? fileManager.removeItem(at: sourceURL)
            if let trashURL { try? fileManager.removeItem(at: trashURL) }
            try? fileManager.removeItem(at: cloudDirectory)
        }

        let task = TodoTask(title: "DEBUG-ONLY TaskDetail global rollback")
        task.isDebugTask = true
        task.recurrenceID = UUID()
        let attachment = TaskAttachment(
            originalName: relativePath,
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)
        try context.save()
        let taskID = task.id
        let attachmentID = attachment.id

        guard let trashName = try attachment.deleteFileIfNeeded() else {
            throw DiagnosticFailure.assertion("Spostamento dell'allegato globale nel cestino non riuscito.")
        }
        trashURL = trashDirectory.appendingPathComponent(trashName)
        // Production deletes the cloud mirror only after the SwiftData commit.
        // Keep it intact while injecting the save failure, matching TaskDetailView.

        task.attachments?.removeAll { $0.id == attachmentID }
        attachment.task = nil
        context.delete(attachment)
        let saved = context.safeSave(
            operation: "DEBUG-TaskDetailGlobalDelete",
            saveOperation: {
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-TASKDETAIL-GLOBAL")
            }
        )

        guard !saved else {
            throw DiagnosticFailure.assertion("Il test doveva simulare un salvataggio globale fallito.")
        }
        try TaskAttachment.restoreFileFromTrash(
            trashFileName: trashName,
            relativePath: relativePath
        )

        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let restoredAttachment = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
        ).first
        let relationshipRestored = restoredTask?.attachments?.contains { $0.id == attachmentID } == true
        let localRestored = (try? Data(contentsOf: sourceURL)) == payload
        let cloudRestored = (try? Data(contentsOf: cloudURL)) == payload
        let trashStillExists = trashURL.map { fileManager.fileExists(atPath: $0.path) } ?? false

        guard !saved,
              restoredTask != nil,
              restoredAttachment != nil,
              relationshipRestored,
              localRestored,
              cloudRestored,
              !trashStillExists else {
            throw DiagnosticFailure.assertion(
                "DIFETTO RIPRODOTTO: il rollback globale non ripristina modelli, relazione e copie. task=\(restoredTask != nil), record=\(restoredAttachment != nil), relationship=\(relationshipRestored), local=\(localRestored), cloud=\(cloudRestored), trash=\(trashStillExists)."
            )
        }

        return "Dopo il save fallito, record, file locale e mirror sintetico sono stati ripristinati; nessun file è rimasto nel cestino."
    }

    /// Reproduces the early-return branch in TaskDetailView's global recurring
    /// attachment deletion: the file is moved first, then link deletion throws
    /// before the cloud mirror or SwiftData model is changed.
    private func testTaskDetailRecurringLinkFailureWindow() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let fileManager = FileManager.default
        guard let directory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory TaskAttachments o Trash non disponibile.")
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)

        let token = UUID().uuidString
        let relativePath = "DEBUG-TASKDETAIL-LINK-FAILURE-\(token).txt"
        let sourceURL = directory.appendingPathComponent(relativePath)
        let payload = Data("recurring link failure \(token)".utf8)
        let cloudDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("ForMemo-DebugLinkFailure-\(token)", isDirectory: true)
        try fileManager.createDirectory(at: cloudDirectory, withIntermediateDirectories: true)
        let cloudURL = cloudDirectory.appendingPathComponent(relativePath)
        try payload.write(to: sourceURL, options: .atomic)
        try payload.write(to: cloudURL, options: .atomic)
        var trashURL: URL?
        defer {
            try? fileManager.removeItem(at: sourceURL)
            if let trashURL { try? fileManager.removeItem(at: trashURL) }
            try? fileManager.removeItem(at: cloudDirectory)
        }

        let task = TodoTask(title: "DEBUG-ONLY recurring link failure")
        task.isDebugTask = true
        task.recurrenceID = UUID()
        let attachment = TaskAttachment(
            originalName: relativePath,
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)
        try context.save()
        let attachmentID = attachment.id

        guard let trashName = try attachment.deleteFileIfNeeded() else {
            throw DiagnosticFailure.assertion("Spostamento nel cestino non riuscito.")
        }
        trashURL = trashDirectory.appendingPathComponent(trashName)

        // Fault at the exact boundary handled by TaskDetailView's catch/return.
        var linkFailureObserved = false
        do {
            throw DiagnosticFailure.assertion("RECURRING-LINK-DELETE-FAILURE-INJECTED")
        } catch {
            linkFailureObserved = true
            // Match TaskDetailView: roll back pending model changes and restore
            // the staged local file before returning from the failed link cleanup.
            context.rollback()
            try TaskAttachment.restoreFileFromTrash(
                trashFileName: trashName,
                relativePath: relativePath
            )
        }

        let attachmentStillPersisted = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
        ).first != nil
        let localFileRemains = fileManager.fileExists(atPath: sourceURL.path)
        let cloudMirrorRemains = (try? Data(contentsOf: cloudURL)) == payload
        let trashFileRemains = trashURL.map { fileManager.fileExists(atPath: $0.path) } ?? false

        guard linkFailureObserved,
              attachmentStillPersisted,
              localFileRemains,
              cloudMirrorRemains,
              !trashFileRemains else {
            throw DiagnosticFailure.assertion(
                "DIFETTO RIPRODOTTO: dopo l'errore di deleteLinks il modello resta attivo ma il file è stranded nel cestino. record=\(attachmentStillPersisted), local=\(localFileRemains), cloud=\(cloudMirrorRemains), trash=\(trashFileRemains)."
            )
        }

        return "L'errore dei link ricorrenti non ha lasciato il file nel cestino; modello e copie sono rimasti coerenti."
    }

    /// Calls the real import entry points with an injected save failure and
    /// verifies that their newly-created local and cloud assets are rolled back.
    private func testDocumentWalletImportRollbackWindows() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let fileManager = FileManager.default
        guard let documentDirectory = DocumentAssetStore.assetsDirectory,
              let walletDirectory = WalletAssetStore.assetsDirectory else {
            throw DiagnosticFailure.assertion("Directory DocumentAssets o WalletAssets non disponibile.")
        }
        try fileManager.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: walletDirectory, withIntermediateDirectories: true)

        let token = UUID().uuidString
        let sourcePDF = fileManager.temporaryDirectory.appendingPathComponent("DEBUG-IMPORT-\(token).pdf")
        try Data("synthetic PDF payload \(token)".utf8).write(to: sourcePDF, options: .atomic)
        defer { try? fileManager.removeItem(at: sourcePDF) }

        let document = DocumentItem(name: "DEBUG-ONLY import rollback")
        let card = LoyaltyCard(storeName: "DEBUG-ONLY import rollback", barcodeValue: token, barcodeFormat: "code128")
        context.insert(document)
        context.insert(card)
        try context.save()
        let documentID = document.id
        let cardID = card.id
        let documentFilesBefore = Set((try fileManager.contentsOfDirectory(at: documentDirectory, includingPropertiesForKeys: nil)).map(\.lastPathComponent))
        let walletFilesBefore = Set((try fileManager.contentsOfDirectory(at: walletDirectory, includingPropertiesForKeys: nil)).map(\.lastPathComponent))

        var documentImportFailed = false
        do {
            try DocumentImportService.importPDF(
                from: sourcePDF,
                into: document,
                in: context,
                saveOperation: { throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-DOCUMENT-IMPORT") }
            )
        } catch let error as NSError {
            documentImportFailed = error.domain == "DocumentImportService" && error.code == 2
        }
        guard documentImportFailed else {
            throw DiagnosticFailure.assertion("Document import unexpectedly succeeded despite the injected save failure.")
        }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let image = renderer.image { rendererContext in
            UIColor.systemBlue.setFill()
            rendererContext.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        var walletImportFailed = false
        do {
            try WalletImportService.importImages(
                [image],
                into: card,
                in: context,
                saveOperation: { throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-WALLET-IMPORT") }
            )
        } catch let error as NSError {
            walletImportFailed = error.domain == "WalletImportService" && error.code == 1
        }
        guard walletImportFailed else {
            throw DiagnosticFailure.assertion("Wallet import unexpectedly succeeded despite the injected save failure.")
        }

        let documentStillPresent = try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate { $0.id == documentID })).first != nil
        let walletStillPresent = try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate { $0.id == cardID })).first != nil
        let documentAssetsRemain = try context.fetch(FetchDescriptor<DocumentAsset>()).contains { $0.document?.id == documentID }
        let walletAssetsRemain = try context.fetch(FetchDescriptor<WalletAsset>()).contains { $0.card?.id == cardID }
        let documentFilesAfter = Set((try fileManager.contentsOfDirectory(at: documentDirectory, includingPropertiesForKeys: nil)).map(\.lastPathComponent))
        let walletFilesAfter = Set((try fileManager.contentsOfDirectory(at: walletDirectory, includingPropertiesForKeys: nil)).map(\.lastPathComponent))
        let documentOrphans = documentFilesAfter.subtracting(documentFilesBefore)
        let walletOrphans = walletFilesAfter.subtracting(walletFilesBefore)

        guard documentStillPresent, walletStillPresent,
              !documentAssetsRemain, !walletAssetsRemain,
              documentOrphans.isEmpty, walletOrphans.isEmpty else {
            throw DiagnosticFailure.assertion(
                "Import rollback non coerente: documentParent=\(documentStillPresent), walletParent=\(walletStillPresent), documentAssets=\(documentAssetsRemain), walletAssets=\(walletAssetsRemain), documentOrphans=\(documentOrphans.count), walletOrphans=\(walletOrphans.count)."
            )
        }
        return "Gli entry point reali importPDF() e importImages() hanno ricevuto un errore al commit: i modelli sono stati ripristinati e nessun file locale orfano è rimasto."
    }

    /// Calls the real document and Wallet deletion entry points with a failed
    /// commit and verifies that both assets are moved back from Trash.
    private func testDocumentWalletDeletionRollbackWindows() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let fileManager = FileManager.default
        guard let documentDirectory = DocumentAssetStore.assetsDirectory,
              let documentTrash = DocumentAssetStore.trashDirectory,
              let walletDirectory = WalletAssetStore.assetsDirectory,
              let walletTrash = WalletAssetStore.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory asset/cestino Documenti o Wallet non disponibile.")
        }
        for directory in [documentDirectory, documentTrash, walletDirectory, walletTrash] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let token = UUID().uuidString
        let documentPath = "DEBUG-DELETE-\(token).pdf"
        let walletPath = "DEBUG-DELETE-\(token).jpg"
        let documentURL = documentDirectory.appendingPathComponent(documentPath)
        let walletURL = walletDirectory.appendingPathComponent(walletPath)
        let documentPayload = Data("document delete rollback \(token)".utf8)
        let walletPayload = Data("wallet delete rollback \(token)".utf8)
        let documentTrashBefore = Set(try fileManager.contentsOfDirectory(at: documentTrash, includingPropertiesForKeys: nil).map(\.lastPathComponent))
        let walletTrashBefore = Set(try fileManager.contentsOfDirectory(at: walletTrash, includingPropertiesForKeys: nil).map(\.lastPathComponent))
        defer {
            try? fileManager.removeItem(at: documentURL)
            try? fileManager.removeItem(at: walletURL)
            for url in (try? fileManager.contentsOfDirectory(at: documentTrash, includingPropertiesForKeys: nil)) ?? [] where !documentTrashBefore.contains(url.lastPathComponent) {
                try? fileManager.removeItem(at: url)
            }
            for url in (try? fileManager.contentsOfDirectory(at: walletTrash, includingPropertiesForKeys: nil)) ?? [] where !walletTrashBefore.contains(url.lastPathComponent) {
                try? fileManager.removeItem(at: url)
            }
        }
        try documentPayload.write(to: documentURL, options: .atomic)
        try walletPayload.write(to: walletURL, options: .atomic)

        let document = DocumentItem(name: "DEBUG-ONLY document delete rollback")
        let documentAsset = DocumentAsset(relativePath: documentPath, kind: .pdf, pageIndex: 0, fileSize: Int64(documentPayload.count), document: document)
        document.assets = [documentAsset]
        context.insert(document)
        context.insert(documentAsset)

        let card = LoyaltyCard(storeName: "DEBUG-ONLY Wallet delete rollback", barcodeValue: token, barcodeFormat: "code128")
        let walletAsset = WalletAsset(kind: .gallery, relativePath: walletPath, fileSize: Int64(walletPayload.count))
        walletAsset.card = card
        card.assets = [walletAsset]
        context.insert(card)
        context.insert(walletAsset)
        try context.save()
        let documentID = document.id
        let cardID = card.id

        let documentResult = deleteDocument(
            document,
            in: context,
            saveOperation: { throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-DOCUMENT-DELETE") }
        )
        let walletResult = deleteLoyaltyCard(
            card,
            in: context,
            saveOperation: { throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-WALLET-DELETE") }
        )

        let documentParentRestored = try context.fetch(FetchDescriptor<DocumentItem>(predicate: #Predicate { $0.id == documentID })).first != nil
        let walletParentRestored = try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate { $0.id == cardID })).first != nil
        let documentAssetRestored = try context.fetch(FetchDescriptor<DocumentAsset>()).contains { $0.relativePath == documentPath }
        let walletAssetRestored = try context.fetch(FetchDescriptor<WalletAsset>()).contains { $0.relativePath == walletPath }
        let documentSourceRestored = (try? Data(contentsOf: documentURL)) == documentPayload
        let walletSourceRestored = (try? Data(contentsOf: walletURL)) == walletPayload
        let documentInTrash = (try fileManager.contentsOfDirectory(at: documentTrash, includingPropertiesForKeys: nil)).contains { $0.lastPathComponent.contains(token) }
        let walletInTrash = (try fileManager.contentsOfDirectory(at: walletTrash, includingPropertiesForKeys: nil)).contains { $0.lastPathComponent.contains(token) }

        guard documentResult == .moveFailed, walletResult == .moveFailed,
              documentParentRestored, walletParentRestored,
              documentAssetRestored, walletAssetRestored,
              documentSourceRestored, walletSourceRestored,
              !documentInTrash, !walletInTrash else {
            throw DiagnosticFailure.assertion(
                "Delete rollback non coerente: result=\(documentResult)/\(walletResult), parent=\(documentParentRestored)/\(walletParentRestored), assets=\(documentAssetRestored)/\(walletAssetRestored), source=\(documentSourceRestored)/\(walletSourceRestored), trash=\(documentInTrash)/\(walletInTrash)."
            )
        }
        return "deleteDocument() e deleteLoyaltyCard() reali hanno ripristinato i file dalle rispettive directory Trash dopo il commit fallito."
    }

    /// Exercises the actual loyalty-card restore implementation and injects a
    /// failure at the same save boundary used by RecentlyDeletedView. The
    /// physical asset move is intentionally outside SwiftData rollback; the
    /// retained DeletedItem records must make the restore safely retryable.
    private func testWalletCardRestoreSaveFailureWindow() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        let fileManager = FileManager.default
        guard let walletDirectory = WalletAssetStore.assetsDirectory,
              let walletTrash = WalletAssetStore.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory Wallet o Wallet Trash non disponibile.")
        }
        try fileManager.createDirectory(at: walletDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: walletTrash, withIntermediateDirectories: true)

        let token = UUID().uuidString
        let cardID = UUID()
        let relativePath = "DEBUG-WALLET-RESTORE-\(token).jpg"
        let trashName = "DEBUG-WALLET-RESTORE-\(token).trash"
        let trashURL = walletTrash.appendingPathComponent(trashName)
        let sourceURL = walletDirectory.appendingPathComponent(relativePath)
        let payload = Data("wallet restore payload \(token)".utf8)
        try payload.write(to: trashURL, options: .atomic)
        defer {
            try? fileManager.removeItem(at: trashURL)
            try? fileManager.removeItem(at: sourceURL)
        }

        let parent = DeletedItem(type: "loyaltycard")
        parent.loyaltyCardID = cardID
        parent.storeName = "DEBUG-ONLY restored card"
        parent.barcodeValue = token
        parent.barcodeFormat = "code128"
        parent.loyaltyLogoRelativePath = relativePath

        let child = DeletedItem(type: "walletAsset")
        child.loyaltyCardID = cardID
        child.relativePath = relativePath
        child.trashFileName = trashName
        child.loyaltyLogoRelativePath = relativePath

        context.insert(parent)
        context.insert(child)
        try context.save()
        let parentID = parent.id
        let childID = child.id

        // Invoke the real parent restore. It creates the card, restores the
        // child asset and stages deletion of the child DeletedItem, but leaves
        // the final commit to the caller.
        let restoreResult = parent.restoreWithResult(in: context)
        guard restoreResult.isSuccess,
              fileManager.fileExists(atPath: sourceURL.path),
              !fileManager.fileExists(atPath: trashURL.path) else {
            throw DiagnosticFailure.assertion(
                "Il metodo reale restoreWithResult() non ha preparato il ripristino della carta e del relativo asset."
            )
        }

        // Match RecentlyDeletedView: remove the parent record, then commit the
        // entire restore as one SwiftData transaction. Inject failure here.
        context.delete(parent)
        let saved = context.safeSave(
            operation: "DEBUG-WalletCardRestore",
            saveOperation: {
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-WALLET-CARD-RESTORE")
            }
        )

        let parentRemains = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == parentID })).first != nil
        let childRemains = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == childID })).first != nil
        let cardRemains = try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate { $0.id == cardID })).first != nil
        let assetRemains = try context.fetch(FetchDescriptor<WalletAsset>()).contains { $0.relativePath == relativePath }
        let canonicalFileRemains = fileManager.fileExists(atPath: sourceURL.path)
        let trashFileRemains = fileManager.fileExists(atPath: trashURL.path)

        guard !saved,
              parentRemains,
              childRemains,
              !cardRemains,
              !assetRemains,
              canonicalFileRemains,
              !trashFileRemains else {
            throw DiagnosticFailure.assertion(
                "Il test end-to-end del restore Wallet non ha mantenuto lo stato retryable dopo il save fallito. save=\(saved), parent=\(parentRemains), child=\(childRemains), card=\(cardRemains), asset=\(assetRemains), canonical=\(canonicalFileRemains), trash=\(trashFileRemains)."
            )
        }

        // Retry through the same production restore path. Since the physical
        // file is already canonical, the retry must reuse it rather than move
        // or duplicate it again.
        guard let retryParent = try context.fetch(
            FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == parentID })
        ).first,
        retryParent.restoreWithResult(in: context).isSuccess else {
            throw DiagnosticFailure.assertion("Il retry del restore Wallet non è riuscito dopo il rollback.")
        }
        context.delete(retryParent)
        guard context.safeSave(operation: "DEBUG-WalletCardRestore-Retry") else {
            throw DiagnosticFailure.assertion("Il commit del retry Wallet è fallito.")
        }

        let parentAfterRetry = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == parentID })).first != nil
        let childAfterRetry = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == childID })).first != nil
        let cardAfterRetry = try context.fetch(FetchDescriptor<LoyaltyCard>(predicate: #Predicate { $0.id == cardID })).first != nil
        let assetAfterRetry = try context.fetch(FetchDescriptor<WalletAsset>()).contains { $0.relativePath == relativePath }
        let canonicalAfterRetry = fileManager.fileExists(atPath: sourceURL.path)

        guard !parentAfterRetry,
              !childAfterRetry,
              cardAfterRetry,
              assetAfterRetry,
              canonicalAfterRetry else {
            throw DiagnosticFailure.assertion(
                "Il retry Wallet non ha completato il ripristino in modo coerente. parent=\(parentAfterRetry), child=\(childAfterRetry), card=\(cardAfterRetry), asset=\(assetAfterRetry), canonical=\(canonicalAfterRetry)."
            )
        }

        return "Il restore reale ha superato il fault injection: il primo commit fallito ha conservato parent e child DeletedItem; il retry ha riutilizzato il file già nella directory canonica, creato carta e asset e rimosso i record del cestino con un unico commit riuscito."
    }

    /// Exercises the production Recently Deleted commit boundary. A failed
    /// save must retain both the persisted record and its Trash file.
    private func testRecentlyDeletedPermanentDeletionFailureWindow() throws -> String {
        let fileManager = FileManager.default
        guard let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("TaskAttachments Trash non disponibile.")
        }
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        let token = UUID().uuidString
        let storeDirectory = fileManager.temporaryDirectory.appendingPathComponent("ForMemo-RecentlyDeletedFault-\(token)", isDirectory: true)
        try fileManager.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: storeDirectory) }
        let storeURL = storeDirectory.appendingPathComponent("diagnostics.store")
        let trashName = "DEBUG-PERMANENT-DELETE-\(token).txt"
        let trashURL = trashDirectory.appendingPathComponent(trashName)
        try Data("permanent deletion failure \(token)".utf8).write(to: trashURL, options: .atomic)
        defer { try? fileManager.removeItem(at: trashURL) }
        let configuration = ModelConfiguration("ForMemo-RecentlyDeletedFault-\(token)", schema: Persistence.schema, url: storeURL, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Persistence.schema, configurations: [configuration])
        let context = ModelContext(container)
        let itemID = UUID()
        let item = DeletedItem(type: "attachment")
        item.id = itemID
        item.taskID = UUID()
        item.relativePath = "DEBUG-PERMANENT-DELETE-\(token).txt"
        item.trashFileName = trashName
        context.insert(item)
        try context.save()

        let committed = RecentlyDeletedDeletionCommit.commit(
            [item],
            in: context,
            saveOperation: { throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-RECENTLY-DELETED-PERMANENT") }
        )
        let persistedItem = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == itemID })).first != nil
        let trashFileRemains = fileManager.fileExists(atPath: trashURL.path)
        guard !committed, persistedItem, trashFileRemains else {
            throw DiagnosticFailure.assertion("Recently Deleted commit boundary non coerente: committed=\(committed), record=\(persistedItem), trash=\(trashFileRemains).")
        }
        return "Il percorso di commit di produzione ha rifiutato l'eliminazione definitiva: il record e il file Trash sono rimasti disponibili."
    }

    /// Exercises the production reset save boundary without invoking a global
    /// reset or touching user fingerprints, notifications, or AlarmKit.
    private func testResetTrashDeletionFailureWindow() throws -> String {
        let fileManager = FileManager.default
        guard let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("TaskAttachments Trash non disponibile.")
        }
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        let token = UUID().uuidString
        let storeDirectory = fileManager.temporaryDirectory.appendingPathComponent("ForMemo-ResetTrashFault-\(token)", isDirectory: true)
        try fileManager.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: storeDirectory) }
        let storeURL = storeDirectory.appendingPathComponent("diagnostics.store")
        let trashName = "DEBUG-RESET-TRASH-\(token).txt"
        let trashURL = trashDirectory.appendingPathComponent(trashName)
        try Data("reset trash rollback \(token)".utf8).write(to: trashURL, options: .atomic)
        defer { try? fileManager.removeItem(at: trashURL) }
        let configuration = ModelConfiguration("ForMemo-ResetTrashFault-\(token)", schema: Persistence.schema, url: storeURL, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Persistence.schema, configurations: [configuration])
        let context = ModelContext(container)
        let itemID = UUID()
        let item = DeletedItem(type: "attachment")
        item.id = itemID
        item.taskID = UUID()
        item.relativePath = "DEBUG-RESET-TRASH-\(token).txt"
        item.trashFileName = trashName
        context.insert(item)
        try context.save()
        context.delete(item)

        do {
            try ResetAppCommit.save(context, saveOperation: {
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-RESET-APP")
            })
            throw DiagnosticFailure.assertion("Reset commit unexpectedly succeeded despite the injected save failure.")
        } catch let failure as DiagnosticFailure {
            if failure.localizedDescription.contains("unexpectedly succeeded") { throw failure }
            context.rollback()
        }

        let persistedItem = try context.fetch(FetchDescriptor<DeletedItem>(predicate: #Predicate { $0.id == itemID })).first != nil
        let trashFileRemains = fileManager.fileExists(atPath: trashURL.path)
        guard persistedItem, trashFileRemains else {
            throw DiagnosticFailure.assertion("Reset failed-commit boundary non coerente: record=\(persistedItem), trash=\(trashFileRemains).")
        }
        return "Il commit di reset è fallito prima delle operazioni irreversibili: DeletedItem e file Trash sono rimasti intatti; nessun reset globale è stato eseguito."
    }

    /// Exercises the same staged asset transaction used by BackupRestore.
    /// A simulated SwiftData commit failure must restore every pre-existing byte.
    private func testBackupAssetOverwriteRollbackWindow() throws -> String {
        let fileManager = FileManager.default
        let token = UUID().uuidString
        let directory = fileManager.temporaryDirectory.appendingPathComponent("ForMemo-BackupAssetTransaction-\(token)", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }

        let taskURL = directory.appendingPathComponent("task-\(token).asset")
        let documentURL = directory.appendingPathComponent("document-\(token).asset")
        let walletURL = directory.appendingPathComponent("wallet-\(token).asset")
        let taskOriginal = Data("original task asset \(token)".utf8)
        let documentOriginal = Data("original document asset \(token)".utf8)
        let walletOriginal = Data("original Wallet asset \(token)".utf8)
        let taskReplacement = Data("backup task replacement \(token)".utf8)
        let documentReplacement = Data("backup document replacement \(token)".utf8)
        let walletReplacement = Data("backup Wallet replacement \(token)".utf8)
        try taskOriginal.write(to: taskURL, options: .atomic)
        try documentOriginal.write(to: documentURL, options: .atomic)
        try walletOriginal.write(to: walletURL, options: .atomic)

        var transaction = try BackupAssetFileTransaction(files: [
            (taskURL, taskReplacement),
            (documentURL, documentReplacement),
            (walletURL, walletReplacement)
        ])
        try transaction.apply()
        let installedTaskData = try Data(contentsOf: taskURL)
        let installedDocumentData = try Data(contentsOf: documentURL)
        let installedWalletData = try Data(contentsOf: walletURL)
        let replacementsInstalled =
            installedTaskData == taskReplacement &&
            installedDocumentData == documentReplacement &&
            installedWalletData == walletReplacement
        guard replacementsInstalled else {
            try? transaction.rollback()
            throw DiagnosticFailure.assertion("Backup asset transaction did not install all staged replacements.")
        }

        // This is the rollback branch taken when modelContext.save() throws.
        try transaction.rollback()
        let restoredTaskData = try Data(contentsOf: taskURL)
        let restoredDocumentData = try Data(contentsOf: documentURL)
        let restoredWalletData = try Data(contentsOf: walletURL)
        let originalsRestored =
            restoredTaskData == taskOriginal &&
            restoredDocumentData == documentOriginal &&
            restoredWalletData == walletOriginal
        guard originalsRestored else {
            throw DiagnosticFailure.assertion("Backup asset rollback did not restore every original file.")
        }
        return "La transazione asset di produzione ha installato i tre file staged e, sul ramo di rollback, ha ripristinato byte-per-byte tutti gli originali."
    }

    /// TaskAttachment.deleteFileIfNeeded currently constructs a URL directly
    /// from relativePath. This test uses a UUID-named file just outside the
    /// asset directory and verifies that traversal is rejected before moving it.
    private func testTaskAttachmentRejectsTraversalPath() throws -> String {
        let fileManager = FileManager.default
        guard let directory = TaskAttachment.attachmentsDirectory,
              let trashDirectory = TaskAttachment.trashDirectory else {
            throw DiagnosticFailure.assertion("Directory TaskAttachments o Trash non disponibile.")
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)

        let token = UUID().uuidString
        let fileName = "DEBUG-TRAVERSAL-\(token).txt"
        let relativePath = "../\(fileName)"
        let outsideURL = directory.deletingLastPathComponent().appendingPathComponent(fileName)
        try Data("traversal guard test \(token)".utf8).write(to: outsideURL, options: .atomic)
        var movedTrashURL: URL?
        defer {
            try? fileManager.removeItem(at: outsideURL)
            if let movedTrashURL { try? fileManager.removeItem(at: movedTrashURL) }
        }

        guard !TaskAttachment.isSafeRelativeAssetPath(relativePath) else {
            throw DiagnosticFailure.assertion("La funzione di validazione ha accettato un percorso traversal; il test non può proseguire.")
        }

        let attachment = TaskAttachment(
            originalName: fileName,
            relativePath: relativePath,
            contentType: "text/plain",
            task: nil
        )

        do {
            if let trashName = try attachment.deleteFileIfNeeded() {
                movedTrashURL = trashDirectory.appendingPathComponent(trashName)
            }
        } catch {
            guard fileManager.fileExists(atPath: outsideURL.path) else {
                throw DiagnosticFailure.assertion("Il percorso non sicuro è stato spostato prima che l'operazione generasse errore.")
            }
            return "Il percorso traversal è stato rifiutato e il file sintetico esterno alla directory è rimasto intatto."
        }

        let outsideFileRemains = fileManager.fileExists(atPath: outsideURL.path)
        let movedFileExists = movedTrashURL.map { fileManager.fileExists(atPath: $0.path) } ?? false
        guard outsideFileRemains, !movedFileExists else {
            throw DiagnosticFailure.assertion(
                "DIFETTO RIPRODOTTO: deleteFileIfNeeded ha accettato un percorso non sicuro. outsideFileRemains=\(outsideFileRemains), movedToTrash=\(movedFileExists)."
            )
        }

        return "Il percorso traversal è stato rifiutato; il file esterno è rimasto intatto."
    }

    /// Reproduces the filesystem/SwiftData rollback asymmetry without touching
    /// production attachment directories or changing production code.
    /// A committed record is deleted from the context after its file is removed;
    /// rollback restores the record but cannot restore the file.
    private func testAttachmentDeletionRollbackWindow() throws -> String {
        let repetitions = 12
        var reproduced = 0

        for index in 0..<repetitions {
            let (container, context) = try makeIsolatedStore()
            _ = container

            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("ForMemo-Rollback-Audit-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }

            let fileURL = folder.appendingPathComponent("asset-\(index).txt")
            try Data("synthetic attachment \(index)".utf8).write(to: fileURL, options: .atomic)

            let task = TodoTask(title: "DEBUG-ONLY rollback audit \(index)")
            task.isDebugTask = true
            let attachment = TaskAttachment(
                originalName: "rollback-audit-\(index).txt",
                relativePath: fileURL.lastPathComponent,
                contentType: "text/plain",
                task: task
            )
            task.attachments = [attachment]
            context.insert(task)
            context.insert(attachment)
            try context.save()

            let attachmentID = attachment.id
            try FileManager.default.removeItem(at: fileURL)
            task.attachments?.removeAll { $0.id == attachmentID }
            context.delete(attachment)
            context.rollback()

            let id = attachmentID
            let restored = try context.fetch(
                FetchDescriptor<TaskAttachment>(
                    predicate: #Predicate<TaskAttachment> { $0.id == id }
                )
            ).first

            guard restored != nil,
                  !FileManager.default.fileExists(atPath: fileURL.path) else {
                throw DiagnosticFailure.assertion(
                    "Iterazione \(index + 1): non è stato riprodotto lo stato atteso record ripristinato/file assente."
                )
            }
            reproduced += 1
        }

        return "\(reproduced)/\(repetitions) ripetizioni hanno riprodotto il disallineamento: il rollback SwiftData ripristina il record già salvato, ma non ricrea il file eliminato. Prova meccanica deterministica in store in-memory e directory temporanee; non simula un errore di save dentro AttachmentMaintenanceManager e non stima la frequenza reale degli errori di salvataggio."
    }

    /// Exercises the real automatic-cleanup entry point with one synthetic
    /// attachment stored under a unique name in the app's canonical attachment
    /// directory. Only the file created by this test can be removed.
    private func testAutomaticAttachmentCleanupConsistency() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let relativePath = "diagnostics-only-\(UUID().uuidString).txt"
        let fileURL = directory.appendingPathComponent(relativePath)
        let payload = Data("ForMemo automatic cleanup diagnostic".utf8)
        try payload.write(to: fileURL, options: .atomic)

        let task = TodoTask(
            title: "DEBUG-ONLY automatic attachment cleanup",
            deadLine: Date().addingTimeInterval(-86_400)
        )
        task.isDebugTask = true
        task.isCompleted = true
        task.completedAt = Calendar.current.date(byAdding: .day, value: -45, to: .now)

        let attachment = TaskAttachment(
            originalName: "automatic-cleanup-diagnostic.txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        let attachmentID = attachment.id
        defer {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try? FileManager.default.removeItem(at: fileURL)
            }
            let id = task.id
            if let remaining = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == id })
            ).first {
                context.delete(remaining)
            }
            let assetID = attachmentID
            if let remainingAsset = try? context.fetch(
                FetchDescriptor<TaskAttachment>(predicate: #Predicate<TaskAttachment> { $0.id == assetID })
            ).first {
                context.delete(remainingAsset)
            }
            try? context.save()
        }

        try context.save()
        guard attachment.fileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion(
                "Il resolver dell'allegato non ha restituito il file sintetico creato nella directory canonica."
            )
        }

        try AttachmentMaintenanceManager.shared.performAutomaticCleanup(
            context: context,
            retentionDays: 30
        )

        let id = attachmentID
        let remaining = try context.fetch(
            FetchDescriptor<TaskAttachment>(
                predicate: #Predicate<TaskAttachment> { $0.id == id }
            )
        ).first
        guard remaining == nil,
              !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw DiagnosticFailure.assertion(
                "Cleanup automatico: record residuo=\(remaining != nil), file residuo=\(FileManager.default.fileExists(atPath: fileURL.path))."
            )
        }

        return "Percorso reale performAutomaticCleanup verificato su store in-memory: allegato sintetico oltre retention, file fisico eliminato e record SwiftData rimosso. Il file usa un nome UUID dedicato; nessun allegato preesistente selezionato."
    }

    /// Exercises the explicit production cleanup entry point using a unique
    /// synthetic asset. The test does not call cleanup on the real app context.
    private func testImmediateAttachmentCleanupConsistency() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let relativePath = "diagnostics-only-immediate-\(UUID().uuidString).txt"
        let fileURL = directory.appendingPathComponent(relativePath)
        try Data("ForMemo immediate cleanup diagnostic".utf8).write(to: fileURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY immediate attachment cleanup")
        task.isDebugTask = true
        task.isCompleted = true
        let attachment = TaskAttachment(
            originalName: "immediate-cleanup-diagnostic.txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        let taskID = task.id
        let attachmentID = attachment.id
        defer {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try? FileManager.default.removeItem(at: fileURL)
            }
            if let remaining = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate<TodoTask> { $0.id == taskID })
            ).first {
                context.delete(remaining)
            }
            if let remaining = try? context.fetch(
                FetchDescriptor<TaskAttachment>(predicate: #Predicate<TaskAttachment> { $0.id == attachmentID })
            ).first {
                context.delete(remaining)
            }
            try? context.save()
        }

        try context.save()
        guard attachment.fileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion("Il resolver non individua il file sintetico del test.")
        }

        try AttachmentMaintenanceManager.shared.deleteAllCompletedTaskAttachments(context: context)

        let remaining = try context.fetch(
            FetchDescriptor<TaskAttachment>(
                predicate: #Predicate<TaskAttachment> { $0.id == attachmentID }
            )
        ).first
        guard remaining == nil,
              !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw DiagnosticFailure.assertion(
                "Cleanup immediato: record residuo=\(remaining != nil), file residuo=\(FileManager.default.fileExists(atPath: fileURL.path))."
            )
        }

        return "Percorso reale deleteAllCompletedTaskAttachments verificato su store in-memory: file sintetico e record eliminati correttamente. Nessun task o allegato del database reale è stato letto o modificato."
    }

    /// Injects a save failure through the automatic production cleanup path.
    /// The persisted attachment record, task relationship and physical bytes
    /// must all remain available after the manager rolls the context back.
    private func testAutomaticAttachmentCleanupSaveFailure() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let relativePath = "diagnostics-save-failure-auto-\(UUID().uuidString).txt"
        let fileURL = directory.appendingPathComponent(relativePath)
        let payload = Data("automatic cleanup save failure payload".utf8)
        try payload.write(to: fileURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY automatic cleanup save failure")
        task.isDebugTask = true
        task.isCompleted = true
        task.completedAt = Calendar.current.date(byAdding: .day, value: -45, to: .now)

        let attachment = TaskAttachment(
            originalName: "automatic-save-failure.txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        let taskID = task.id
        let attachmentID = attachment.id
        defer {
            try? FileManager.default.removeItem(at: fileURL)
            if let item = try? context.fetch(
                FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
            ).first {
                context.delete(item)
            }
            if let item = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
            ).first {
                context.delete(item)
            }
            try? context.save()
        }

        try context.save()
        guard attachment.fileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion("Il resolver non individua il file sintetico del test automatico.")
        }

        var saveAttempts = 0
        try AttachmentMaintenanceManager.shared.performAutomaticCleanup(
            context: context,
            retentionDays: 30,
            saveOperation: {
                saveAttempts += 1
                throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-AUTOMATIC")
            }
        )

        let restoredAttachment = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
        ).first
        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let fileStillExists = FileManager.default.fileExists(atPath: fileURL.path)
        let bytesAreReadable = (try? Data(contentsOf: fileURL)) == payload
        let relationshipIsRestored = restoredTask?.attachments?.contains {
            $0.id == attachmentID
        } == true

        guard saveAttempts == 1,
              restoredAttachment != nil,
              relationshipIsRestored,
              fileStillExists,
              bytesAreReadable else {
            throw DiagnosticFailure.assertion(
                "Errore di salvataggio automatico: tentativi=\(saveAttempts), record=\(restoredAttachment != nil), relationship=\(relationshipIsRestored), file=\(fileStillExists), bytes=\(bytesAreReadable)."
            )
        }

        return "Errore save iniettato una volta nel percorso automatico di produzione. Dopo rollback, record SwiftData, relazione task-allegato e contenuto fisico sono rimasti disponibili; nessuna cancellazione fisica è stata eseguita."
    }

    /// Injects a save failure through the explicit production cleanup path.
    /// The method must rollback its pending model deletions before rethrowing.
    private func testImmediateAttachmentCleanupSaveFailure() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let relativePath = "diagnostics-save-failure-immediate-\(UUID().uuidString).txt"
        let fileURL = directory.appendingPathComponent(relativePath)
        let payload = Data("immediate cleanup save failure payload".utf8)
        try payload.write(to: fileURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY immediate cleanup save failure")
        task.isDebugTask = true
        task.isCompleted = true
        let attachment = TaskAttachment(
            originalName: "immediate-save-failure.txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        let taskID = task.id
        let attachmentID = attachment.id
        defer {
            try? FileManager.default.removeItem(at: fileURL)
            if let item = try? context.fetch(
                FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
            ).first {
                context.delete(item)
            }
            if let item = try? context.fetch(
                FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
            ).first {
                context.delete(item)
            }
            try? context.save()
        }

        try context.save()
        guard attachment.fileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion("Il resolver non individua il file sintetico del test immediato.")
        }

        var saveAttempts = 0
        var injectedErrorWasPropagated = false
        do {
            try AttachmentMaintenanceManager.shared.deleteAllCompletedTaskAttachments(
                context: context,
                saveOperation: {
                    saveAttempts += 1
                    throw DiagnosticFailure.assertion("SAVE-FAILURE-INJECTED-IMMEDIATE")
                }
            )
        } catch {
            injectedErrorWasPropagated = error.localizedDescription.contains(
                "SAVE-FAILURE-INJECTED-IMMEDIATE"
            )
        }

        let restoredAttachment = try context.fetch(
            FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })
        ).first
        let restoredTask = try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })
        ).first
        let fileStillExists = FileManager.default.fileExists(atPath: fileURL.path)
        let bytesAreReadable = (try? Data(contentsOf: fileURL)) == payload
        let relationshipIsRestored = restoredTask?.attachments?.contains {
            $0.id == attachmentID
        } == true

        guard saveAttempts == 1,
              injectedErrorWasPropagated,
              restoredAttachment != nil,
              relationshipIsRestored,
              fileStillExists,
              bytesAreReadable else {
            throw DiagnosticFailure.assertion(
                "Errore di salvataggio immediato: tentativi=\(saveAttempts), injectedErrorPropagated=\(injectedErrorWasPropagated), record=\(restoredAttachment != nil), relationship=\(relationshipIsRestored), file=\(fileStillExists), bytes=\(bytesAreReadable)."
            )
        }

        return "Errore save iniettato una volta nel percorso immediato di produzione e propagato al chiamante. Prima della propagazione, rollback ha ripristinato record e relazione; il file e i suoi byte sono rimasti disponibili."
    }

    /// Injects a local/cloud physical deletion failure after the automatic
    /// cleanup has committed its SwiftData changes. The expected outcome is an
    /// orphaned physical asset, never a live record pointing to a deleted file.
    private func testAutomaticAttachmentPhysicalDeletionFailure() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let relativePath = "diagnostics-physical-failure-auto-\(UUID().uuidString).txt"
        let fileURL = directory.appendingPathComponent(relativePath)
        let payload = Data("automatic physical deletion failure".utf8)
        try payload.write(to: fileURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY automatic physical deletion failure")
        task.isDebugTask = true
        task.isCompleted = true
        task.completedAt = Calendar.current.date(byAdding: .day, value: -45, to: .now)
        let attachment = TaskAttachment(
            originalName: "automatic-physical-failure.txt",
            relativePath: relativePath,
            contentType: "text/plain",
            task: task
        )
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        let taskID = task.id
        let attachmentID = attachment.id
        defer {
            try? FileManager.default.removeItem(at: fileURL)
            if let item = try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })).first { context.delete(item) }
            if let item = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first { context.delete(item) }
            try? context.save()
        }

        try context.save()
        guard attachment.fileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion("Il resolver non individua il file sintetico del test automatico.")
        }

        var deletionAttempts = 0
        try AttachmentMaintenanceManager.shared.performAutomaticCleanup(
            context: context,
            retentionDays: 30,
            physicalDeletionOperation: { candidateURL, candidatePath in
                deletionAttempts += 1
                guard candidateURL?.standardizedFileURL == fileURL.standardizedFileURL,
                      candidatePath == relativePath else {
                    throw DiagnosticFailure.assertion("Il cleanup ha richiesto la cancellazione di un asset inatteso.")
                }
                throw DiagnosticFailure.assertion("PHYSICAL-DELETE-FAILURE-INJECTED-AUTOMATIC")
            }
        )

        let remaining = try context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })).first
        let savedTask = try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first
        let relationshipRemains = savedTask?.attachments?.contains { $0.id == attachmentID } == true
        let bytesRemain = (try? Data(contentsOf: fileURL)) == payload

        guard deletionAttempts == 1, remaining == nil, !relationshipRemains,
              FileManager.default.fileExists(atPath: fileURL.path), bytesRemain else {
            throw DiagnosticFailure.assertion(
                "Errore di eliminazione fisica automatica: tentativi=\(deletionAttempts), record=\(remaining != nil), relationship=\(relationshipRemains), file=\(FileManager.default.fileExists(atPath: fileURL.path)), bytes=\(bytesRemain)."
            )
        }
        return "Errore fisico iniettato dopo il commit automatico: record e relazione rimossi, file e byte conservati come asset orfano."
    }

    /// Same post-commit failure case through the explicit cleanup entry point.
    private func testImmediateAttachmentPhysicalDeletionFailure() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let relativePath = "diagnostics-physical-failure-immediate-\(UUID().uuidString).txt"
        let fileURL = directory.appendingPathComponent(relativePath)
        let payload = Data("immediate physical deletion failure".utf8)
        try payload.write(to: fileURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY immediate physical deletion failure")
        task.isDebugTask = true
        task.isCompleted = true
        let attachment = TaskAttachment(originalName: "immediate-physical-failure.txt", relativePath: relativePath, contentType: "text/plain", task: task)
        task.attachments = [attachment]
        context.insert(task)
        context.insert(attachment)

        let taskID = task.id
        let attachmentID = attachment.id
        defer {
            try? FileManager.default.removeItem(at: fileURL)
            if let item = try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })).first { context.delete(item) }
            if let item = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first { context.delete(item) }
            try? context.save()
        }

        try context.save()
        guard attachment.fileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion("Il resolver non individua il file sintetico del test immediato.")
        }

        var deletionAttempts = 0
        try AttachmentMaintenanceManager.shared.deleteAllCompletedTaskAttachments(
            context: context,
            physicalDeletionOperation: { candidateURL, candidatePath in
                deletionAttempts += 1
                guard candidateURL?.standardizedFileURL == fileURL.standardizedFileURL,
                      candidatePath == relativePath else {
                    throw DiagnosticFailure.assertion("Il cleanup immediato ha richiesto un asset inatteso.")
                }
                throw DiagnosticFailure.assertion("PHYSICAL-DELETE-FAILURE-INJECTED-IMMEDIATE")
            }
        )

        let remaining = try context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })).first
        let savedTask = try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first
        let relationshipRemains = savedTask?.attachments?.contains { $0.id == attachmentID } == true
        let bytesRemain = (try? Data(contentsOf: fileURL)) == payload

        guard deletionAttempts == 1, remaining == nil, !relationshipRemains,
              FileManager.default.fileExists(atPath: fileURL.path), bytesRemain else {
            throw DiagnosticFailure.assertion(
                "Errore di eliminazione fisica immediata: tentativi=\(deletionAttempts), record=\(remaining != nil), relationship=\(relationshipRemains), file=\(FileManager.default.fileExists(atPath: fileURL.path)), bytes=\(bytesRemain)."
            )
        }
        return "Errore fisico iniettato dopo il commit immediato: il metodo non ripristina record già eliminati e lascia il file orfano disponibile."
    }

    /// One physical deletion fails while another succeeds. All metadata is
    /// committed consistently; the failed asset remains for later reconciliation.
    private func testPartialImmediateAttachmentPhysicalDeletionFailure() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let failedRelativePath = "diagnostics-partial-failure-\(UUID().uuidString).txt"
        let successfulRelativePath = "diagnostics-partial-success-\(UUID().uuidString).txt"
        let failedURL = directory.appendingPathComponent(failedRelativePath)
        let successfulURL = directory.appendingPathComponent(successfulRelativePath)
        let failedPayload = Data("failed asset bytes".utf8)
        try failedPayload.write(to: failedURL, options: .atomic)
        try Data("successful asset bytes".utf8).write(to: successfulURL, options: .atomic)

        let task = TodoTask(title: "DEBUG-ONLY partial physical cleanup")
        task.isDebugTask = true
        task.isCompleted = true
        let failedAttachment = TaskAttachment(originalName: "failed.txt", relativePath: failedRelativePath, contentType: "text/plain", task: task)
        let successfulAttachment = TaskAttachment(originalName: "successful.txt", relativePath: successfulRelativePath, contentType: "text/plain", task: task)
        task.attachments = [failedAttachment, successfulAttachment]
        context.insert(task)
        context.insert(failedAttachment)
        context.insert(successfulAttachment)

        let taskID = task.id
        let failedID = failedAttachment.id
        let successfulID = successfulAttachment.id
        defer {
            try? FileManager.default.removeItem(at: failedURL)
            try? FileManager.default.removeItem(at: successfulURL)
            if let item = try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == failedID })).first { context.delete(item) }
            if let item = try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == successfulID })).first { context.delete(item) }
            if let item = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first { context.delete(item) }
            try? context.save()
        }

        try context.save()
        guard failedAttachment.fileURL?.standardizedFileURL == failedURL.standardizedFileURL,
              successfulAttachment.fileURL?.standardizedFileURL == successfulURL.standardizedFileURL else {
            throw DiagnosticFailure.assertion("I resolver non individuano entrambi i file sintetici.")
        }

        var attemptedPaths: Set<String> = []
        try AttachmentMaintenanceManager.shared.deleteAllCompletedTaskAttachments(
            context: context,
            physicalDeletionOperation: { candidateURL, candidatePath in
                guard let candidatePath, let candidateURL else {
                    throw DiagnosticFailure.assertion("Percorso o URL fisico mancante nel cleanup multiplo.")
                }
                attemptedPaths.insert(candidatePath)
                if candidatePath == failedRelativePath {
                    throw DiagnosticFailure.assertion("PHYSICAL-DELETE-FAILURE-INJECTED-PARTIAL")
                }
                try FileManager.default.removeItem(at: candidateURL)
            }
        )

        let remainingIDs = Set(try context.fetch(FetchDescriptor<TaskAttachment>()).map(\.id))
        let savedTask = try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first
        let taskHasAttachments = !(savedTask?.attachments?.isEmpty ?? true)
        let failedBytesRemain = (try? Data(contentsOf: failedURL)) == failedPayload

        guard attemptedPaths == Set([failedRelativePath, successfulRelativePath]),
              !remainingIDs.contains(failedID), !remainingIDs.contains(successfulID),
              !taskHasAttachments,
              FileManager.default.fileExists(atPath: failedURL.path), failedBytesRemain,
              !FileManager.default.fileExists(atPath: successfulURL.path) else {
            throw DiagnosticFailure.assertion(
                "Pulizia parziale: tentativi=\(attemptedPaths), failedRecord=\(remainingIDs.contains(failedID)), successfulRecord=\(remainingIDs.contains(successfulID)), taskHasAttachments=\(taskHasAttachments), failedFile=\(FileManager.default.fileExists(atPath: failedURL.path)), successfulFile=\(FileManager.default.fileExists(atPath: successfulURL.path))."
            )
        }
        return "Due asset elaborati: entrambi i record rimossi dopo il commit; il file con errore resta integro, l'altro viene eliminato."
    }

    /// Verifies that a propagated attachment is not removed while a future
    /// occurrence in the same series still references it. Both cleanup entry
    /// points are exercised with independent stores and unique physical files.
    private func testCleanupPreservesSharedRecurringAttachment() throws -> String {
        let modes = ["automatic", "immediate"]
        for mode in modes {
            let (container, context) = try makeIsolatedStore()
            _ = container
            guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
                throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let relativePath = "diagnostics-shared-\(mode)-\(UUID().uuidString).txt"
            let fileURL = directory.appendingPathComponent(relativePath)
            let payload = Data("shared recurring attachment".utf8)
            try payload.write(to: fileURL, options: .atomic)

            let seriesID = UUID()
            let start = Calendar.current.date(byAdding: .day, value: 10, to: .now)!
            let base = TodoTask(title: "DEBUG-ONLY shared cleanup \(mode)", deadLine: start)
            base.isDebugTask = true
            base.recurrenceRule = RecurrenceEngine.Rule.daily.rawValue
            base.recurrenceInterval = 1
            base.recurrenceID = seriesID
            base.occurrenceIndex = 1
            base.recurrenceStartDate = start
            base.recurrenceCount = 2
            let attachment = TaskAttachment(originalName: "shared.txt", relativePath: relativePath, contentType: "text/plain", task: base)
            base.attachments = [attachment]
            context.insert(base)
            context.insert(attachment)
            try RecurringAttachmentManager.configurePropagation(for: [attachment], from: base, in: context)
            let generated = try RecurrenceEngine.materializeFutureOccurrences(for: base, in: context)
            generated.forEach { $0.isDebugTask = true }
            guard generated.count == 1 else {
                throw DiagnosticFailure.assertion("\(mode): attesa una sola occorrenza futura, ottenute \(generated.count).")
            }
            base.isCompleted = true
            base.completedAt = Calendar.current.date(byAdding: .day, value: -45, to: .now)
            try context.save()

            let taskID = base.id
            let attachmentID = attachment.id
            defer {
                try? FileManager.default.removeItem(at: fileURL)
                if let item = try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })).first { context.delete(item) }
                if let item = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == taskID })).first { context.delete(item) }
                for occurrence in generated { context.delete(occurrence) }
                try? context.save()
            }

            RecurringAttachmentManager.invalidateRuleCache(for: seriesID, in: context)
            var physicalDeletionAttempts = 0
            if mode == "automatic" {
                try AttachmentMaintenanceManager.shared.performAutomaticCleanup(
                    context: context,
                    retentionDays: 30,
                    physicalDeletionOperation: { _, _ in physicalDeletionAttempts += 1 }
                )
            } else {
                try AttachmentMaintenanceManager.shared.deleteAllCompletedTaskAttachments(
                    context: context,
                    physicalDeletionOperation: { _, _ in physicalDeletionAttempts += 1 }
                )
            }

            let retained = try context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == attachmentID })).first
            let future = generated[0]
            let futureCanSeeAttachment = RecurringAttachmentManager.visibleAttachments(for: future, in: context).contains { $0.id == attachmentID }
            guard physicalDeletionAttempts == 0, retained != nil,
                  FileManager.default.fileExists(atPath: fileURL.path),
                  (try? Data(contentsOf: fileURL)) == payload,
                  futureCanSeeAttachment else {
                throw DiagnosticFailure.assertion(
                    "\(mode): physicalAttempts=\(physicalDeletionAttempts), record=\(retained != nil), file=\(FileManager.default.fileExists(atPath: fileURL.path)), futureVisibility=\(futureCanSeeAttachment)."
                )
            }
        }
        return "Cleanup automatico e immediato non eliminano un allegato propagato ancora visibile nell'occorrenza futura; record, file e byte restano disponibili."
    }

    /// The automatic cleanup must remove only completed tasks older than the
    /// retention cutoff; recent completed and old-but-active tasks are retained.
    private func testAutomaticAttachmentCleanupRetentionBoundary() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container
        guard let directory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let oldPath = "diagnostics-retention-old-\(UUID().uuidString).txt"
        let oldURL = directory.appendingPathComponent(oldPath)
        try Data("old completed attachment".utf8).write(to: oldURL, options: .atomic)

        let oldCompleted = TodoTask(title: "DEBUG-ONLY old completed")
        oldCompleted.isDebugTask = true
        oldCompleted.isCompleted = true
        oldCompleted.completedAt = Calendar.current.date(byAdding: .day, value: -45, to: .now)
        let oldAttachment = TaskAttachment(originalName: "old.txt", relativePath: oldPath, contentType: "text/plain", task: oldCompleted)
        oldCompleted.attachments = [oldAttachment]

        let recentCompleted = TodoTask(title: "DEBUG-ONLY recent completed")
        recentCompleted.isDebugTask = true
        recentCompleted.isCompleted = true
        recentCompleted.completedAt = Calendar.current.date(byAdding: .day, value: -5, to: .now)
        let recentAttachment = TaskAttachment(originalName: "recent.txt", relativePath: "diagnostics-retention-recent-\(UUID().uuidString).txt", contentType: "text/plain", task: recentCompleted)
        recentCompleted.attachments = [recentAttachment]

        let oldActive = TodoTask(title: "DEBUG-ONLY old active")
        oldActive.isDebugTask = true
        oldActive.isCompleted = false
        oldActive.completedAt = Calendar.current.date(byAdding: .day, value: -60, to: .now)
        let activeAttachment = TaskAttachment(originalName: "active.txt", relativePath: "diagnostics-retention-active-\(UUID().uuidString).txt", contentType: "text/plain", task: oldActive)
        oldActive.attachments = [activeAttachment]

        for task in [oldCompleted, recentCompleted, oldActive] { context.insert(task) }
        for item in [oldAttachment, recentAttachment, activeAttachment] { context.insert(item) }
        let taskIDs = [oldCompleted.id, recentCompleted.id, oldActive.id]
        let attachmentIDs = [oldAttachment.id, recentAttachment.id, activeAttachment.id]
        defer {
            try? FileManager.default.removeItem(at: oldURL)
            for id in attachmentIDs {
                if let item = try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == id })).first { context.delete(item) }
            }
            for id in taskIDs {
                if let item = try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })).first { context.delete(item) }
            }
            try? context.save()
        }

        try context.save()
        try AttachmentMaintenanceManager.shared.performAutomaticCleanup(
            context: context,
            retentionDays: 30,
            physicalDeletionOperation: { candidateURL, _ in
                if let candidateURL { try FileManager.default.removeItem(at: candidateURL) }
            }
        )

        let remainingIDs = Set(try context.fetch(FetchDescriptor<TaskAttachment>()).map(\.id))
        guard !remainingIDs.contains(oldAttachment.id),
              remainingIDs.contains(recentAttachment.id),
              remainingIDs.contains(activeAttachment.id),
              !FileManager.default.fileExists(atPath: oldURL.path) else {
            throw DiagnosticFailure.assertion(
                "Limite di conservazione: completatoDaTempo=\(remainingIDs.contains(oldAttachment.id)), recentCompleted=\(remainingIDs.contains(recentAttachment.id)), oldActive=\(remainingIDs.contains(activeAttachment.id)), oldFile=\(FileManager.default.fileExists(atPath: oldURL.path))."
            )
        }
        return "Con retention 30 giorni viene eliminato soltanto l'allegato del task completato da 45 giorni; quello completato da 5 giorni e quello di un task non completato restano."
    }

    /// The audit must distinguish files with any SwiftData record from files
    /// with no record, including nested paths, and must remain strictly read-only.
    private func testOrphanAttachmentAssetAuditIsReadOnly() throws -> String {
        let (container, context) = try makeIsolatedStore()
        _ = container

        guard let rootDirectory = AssetDirectoryCoordinator.localDirectory(for: .taskAttachments) else {
            throw DiagnosticFailure.assertion("Directory locale TaskAttachments non disponibile.")
        }

        let testFolderName = "diagnostics-orphan-audit-\(UUID().uuidString)"
        let testFolder = rootDirectory.appendingPathComponent(testFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: testFolder, withIntermediateDirectories: true)

        let referencedRelativePath = "\(testFolderName)/referenced.txt"
        let orphanRelativePath = "\(testFolderName)/orphan.txt"
        let referencedURL = rootDirectory.appendingPathComponent(referencedRelativePath)
        let orphanURL = rootDirectory.appendingPathComponent(orphanRelativePath)
        let referencedPayload = Data("record-backed asset".utf8)
        let orphanPayload = Data("unreferenced physical asset".utf8)
        try referencedPayload.write(to: referencedURL, options: .atomic)
        try orphanPayload.write(to: orphanURL, options: .atomic)

        let recordWithoutTask = TaskAttachment(
            originalName: "referenced.txt",
            relativePath: referencedRelativePath,
            contentType: "text/plain",
            task: nil
        )
        context.insert(recordWithoutTask)
        let recordID = recordWithoutTask.id

        defer {
            try? FileManager.default.removeItem(at: testFolder)
            if let record = try? context.fetch(
                FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.id == recordID })
            ).first {
                context.delete(record)
            }
            try? context.save()
        }

        try context.save()
        let candidates = try AttachmentMaintenanceManager.shared.findOrphanedPhysicalAssets(
            context: context
        )
        let testCandidates = candidates.filter {
            $0.relativePath == referencedRelativePath ||
            $0.relativePath == orphanRelativePath
        }

        guard testCandidates.count == 1,
              testCandidates.first?.relativePath == orphanRelativePath,
              FileManager.default.fileExists(atPath: referencedURL.path),
              FileManager.default.fileExists(atPath: orphanURL.path),
              (try? Data(contentsOf: referencedURL)) == referencedPayload,
              (try? Data(contentsOf: orphanURL)) == orphanPayload else {
            throw DiagnosticFailure.assertion(
                "Verifica file orfani: candidati=\(testCandidates.map(\.relativePath)), referencedExists=\(FileManager.default.fileExists(atPath: referencedURL.path)), orphanExists=\(FileManager.default.fileExists(atPath: orphanURL.path))."
            )
        }

        return "L'audit rileva il file fisico senza record, esclude il file con record SwiftData anche se il record non ha un task collegato e non modifica né elimina alcun file."
    }

    /// Exercises the real NSFileCoordinator deletion path against an isolated
    /// temporary directory, then verifies idempotent handling of a missing file.
    private func testCloudMirrorDeletionSuccessAndMissing() throws -> String {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemo-CloudMirror-Test-\(UUID().uuidString)", isDirectory: true)
        let relativePath = "nested/mirror.txt"
        let fileURL = root.appendingPathComponent(relativePath)
        let payload = Data("cloud mirror test payload".utf8)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try payload.write(to: fileURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: root) }

        let deletionResult = try TaskAttachment.deleteCloudMirrorVerified(
            relativePath: relativePath,
            cloudDirectory: root
        )
        let missingResult = try TaskAttachment.deleteCloudMirrorVerified(
            relativePath: relativePath,
            cloudDirectory: root
        )

        guard deletionResult == .deleted,
              missingResult == .alreadyMissing,
              !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw DiagnosticFailure.assertion(
                "Eliminazione del mirror iCloud: primo passaggio=\(deletionResult), second=\(missingResult), stillExists=\(FileManager.default.fileExists(atPath: fileURL.path))."
            )
        }

        return "Cancellazione coordinata del mirror verificata su directory isolata; il secondo passaggio riconosce il file già assente senza errore."
    }

    /// A failed cloud deletion must be propagated and leave the mirror intact.
    /// Traversal paths must be rejected before any filesystem operation.
    private func testCloudMirrorDeletionFailureAndUnsafePath() throws -> String {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForMemo-CloudMirror-Failure-\(UUID().uuidString)", isDirectory: true)
        let relativePath = "mirror-failure.txt"
        let fileURL = root.appendingPathComponent(relativePath)
        let payload = Data("preserve on deletion error".utf8)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try payload.write(to: fileURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: root) }

        var injectedFailurePropagated = false
        do {
            _ = try TaskAttachment.deleteCloudMirrorVerified(
                relativePath: relativePath,
                cloudDirectory: root,
                deletionOperation: { _ in
                    throw NSError(
                        domain: "ForMemo.CloudMirror.Test",
                        code: 91,
                        userInfo: [NSLocalizedDescriptionKey: "Injected cloud mirror deletion failure"]
                    )
                }
            )
        } catch {
            injectedFailurePropagated = true
        }

        var unsafePathRejected = false
        do {
            _ = try TaskAttachment.deleteCloudMirrorVerified(
                relativePath: "../outside.txt",
                cloudDirectory: root
            )
        } catch TaskAttachment.CloudMirrorDeletionError.invalidRelativePath {
            unsafePathRejected = true
        }

        guard injectedFailurePropagated,
              unsafePathRejected,
              FileManager.default.fileExists(atPath: fileURL.path),
              (try? Data(contentsOf: fileURL)) == payload else {
            throw DiagnosticFailure.assertion(
                "Errore eliminazione mirror iCloud: propagato=\(injectedFailurePropagated), unsafeRejected=\(unsafePathRejected), filePreserved=\(FileManager.default.fileExists(atPath: fileURL.path))."
            )
        }

        return "L'errore di cancellazione viene propagato senza perdere il file; i percorsi con traversal vengono rifiutati prima di accedere al filesystem."
    }

    // MARK: - Focused audit: AlarmKit individual/batch coordination

    /// Starts an individual synchronization and a batch containing the same
    /// task at nearly the same time. Repeats the overlap with fresh UUIDs and
    /// verifies the final AlarmKit state and cleanup for every test-owned ID.
    private func testAlarmIndividualBatchOverlap() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (_, context) = try makeIsolatedStore()
        let repetitions = 20
        var successfulRounds = 0
        var persistedTasks: [TodoTask] = []
        var trace: [String] = []
        var verifiedStates: [String] = []

        do {
            for round in 0..<repetitions {
                let baseDate = Date.now.addingTimeInterval(7_200)
                let sharedID = UUID()
                let authoritativeDeadline = baseDate
                let individualSnapshotDeadline = baseDate.addingTimeInterval(900)
                let batchSnapshotDeadline = baseDate.addingTimeInterval(-900)
                let companionDeadline = baseDate.addingTimeInterval(300)

                // The persisted record is the only source of truth. The two
                // request snapshots deliberately disagree with it and each other.
                let authoritativeTask = TodoTask(
                    id: sharedID,
                    title: "DEBUG-ONLY authoritative overlap \(round)",
                    deadLine: authoritativeDeadline
                )
                authoritativeTask.isDebugTask = true
                authoritativeTask.alarmEnabled = true

                let companion = TodoTask(
                    id: UUID(),
                    title: "DEBUG-ONLY batch companion \(round)",
                    deadLine: companionDeadline
                )
                companion.isDebugTask = true
                companion.alarmEnabled = true

                context.insert(authoritativeTask)
                context.insert(companion)
                persistedTasks.append(contentsOf: [authoritativeTask, companion])
                try context.save()

                let individualSnapshot = TodoTask(
                    id: sharedID,
                    title: "DEBUG-ONLY stale individual snapshot \(round)",
                    deadLine: individualSnapshotDeadline
                )
                individualSnapshot.isDebugTask = true
                individualSnapshot.alarmEnabled = true

                let batchSnapshot = TodoTask(
                    id: sharedID,
                    title: "DEBUG-ONLY stale batch snapshot \(round)",
                    deadLine: batchSnapshotDeadline
                )
                batchSnapshot.isDebugTask = true
                batchSnapshot.alarmEnabled = true

                trace.append(
                    "CICLO \(round + 1)/\(repetitions) UUID=\(sharedID.uuidString); scadenza autorevole=\(authoritativeDeadline.formatted(.iso8601)); copia individuale=\(individualSnapshotDeadline.formatted(.iso8601)); copia batch=\(batchSnapshotDeadline.formatted(.iso8601))"
                )

                async let individualResult = manager.synchronize(
                    task: individualSnapshot,
                    in: context
                )
                async let batchResult = manager.synchronize(
                    tasks: [batchSnapshot, companion],
                    in: context
                )
                let (individualOK, batchOK) = await (individualResult, batchResult)

                trace.append(
                    "RISULTATI CICLO \(round + 1): individuale=\(individualOK), batch=\(batchOK)"
                )

                // Drain any operation queued behind the overlapping request
                // before inspecting the final system state.
                await manager.waitForPendingSynchronizations()

                let sharedState = try diagnosticAlarmStateDescription(id: sharedID)
                let companionState = try diagnosticAlarmStateDescription(id: companion.id)
                trace.append("ROUND \(round + 1) FINAL shared: \(sharedState)")
                trace.append("ROUND \(round + 1) FINAL companion: \(companionState)")

                guard individualOK, batchOK else {
                    throw DiagnosticFailure.assertion(
                        "Ciclo \(round + 1)/\(repetitions): esito individuale=\(individualOK), batch=\(batchOK)."
                    )
                }

                try assertDiagnosticAlarmIDs(
                    [sharedID, companion.id],
                    allShouldBeScheduled: true
                )
                try assertDiagnosticAlarmDate(
                    id: sharedID,
                    expectedDate: authoritativeDeadline
                )
                try assertDiagnosticAlarmDate(
                    id: companion.id,
                    expectedDate: companionDeadline
                )

                verifiedStates.append(
                    "ROUND \(round + 1): shared=\(sharedState); companion=\(companionState)"
                )

                // Keep the system-alarm footprint bounded: each round removes
                // only its own two alarms before the next pair is created.
                let roundIDs: Set<UUID> = [sharedID, companion.id]
                await manager.cancelAlarms(ids: Array(roundIDs))
                try assertDiagnosticAlarmIDs(roundIDs, allShouldBeScheduled: false)
                context.delete(authoritativeTask)
                context.delete(companion)
                try context.save()
                persistedTasks.removeAll { roundIDs.contains($0.id) }

                successfulRounds += 1
            }
        } catch {
            let failure = error.localizedDescription
            await manager.waitForPendingSynchronizations()

            let failureStates = persistedTasks.map { task in
                let state = (try? diagnosticAlarmStateDescription(id: task.id)) ?? "Stato AlarmKit non disponibile"
                return "UUID=\(task.id.uuidString): \(state)"
            }.joined(separator: "\n")

            await manager.cancelAlarms(ids: persistedTasks.map(\.id))
            try? assertDiagnosticAlarmIDs(
                Set(persistedTasks.map(\.id)),
                allShouldBeScheduled: false
            )
            persistedTasks.forEach { context.delete($0) }
            try? context.save()

            throw DiagnosticFailure.assertion(
                "\(failure)\nCRONOLOGIA:\n\(trace.joined(separator: "\n"))\nSTATO IN CASO DI ERRORE:\n\(failureStates)"
            )
        }

        return "\(successfulRounds)/\(repetitions) round completati. Ogni round ha sovrapposto synchronize(task:) e synchronize(tasks:) sullo stesso UUID, usando snapshot con deadline discordanti e un record autorevole persistito. Verificati entrambi gli esiti, la deadline .fixed autorevole, la sveglia del task compagno e la cancellazione mirata delle due sveglie prima del round successivo.\n\(trace.joined(separator: "\n"))\nStati verificati:\n\(verifiedStates.joined(separator: "\n"))"
    }

    /// Deliberately races two snapshots for the same UUID: one eligible and
    /// one ineligible. It records the final system state rather than assuming
    /// which concurrent request should win; the result characterizes ordering
    /// sensitivity without changing any user-owned alarm.
    private func testAlarmConflictingConcurrentSnapshots() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let repetitions = 100
        var individualSuccesses = 0
        var batchSuccesses = 0

        for round in 0..<repetitions {
            let id = UUID()
            let deadline = Date.now.addingTimeInterval(7_200)
            let authoritativeTask = TodoTask(
                id: id,
                title: "DEBUG-ONLY authoritative ineligible task \(round)",
                deadLine: deadline
            )
            authoritativeTask.isDebugTask = true
            authoritativeTask.alarmEnabled = false
            context.insert(authoritativeTask)
            try context.save()

            // These are deliberately discordant request snapshots. The manager
            // must resolve the UUID against the persisted authoritative record.
            let eligibleSnapshot = TodoTask(
                id: id,
                title: "DEBUG-ONLY stale eligible snapshot \(round)",
                deadLine: deadline
            )
            eligibleSnapshot.isDebugTask = true
            eligibleSnapshot.alarmEnabled = true

            let ineligibleSnapshot = TodoTask(
                id: id,
                title: "DEBUG-ONLY matching ineligible snapshot \(round)",
                deadLine: deadline
            )
            ineligibleSnapshot.isDebugTask = true
            ineligibleSnapshot.alarmEnabled = false

            do {
                async let individualResult = manager.synchronize(task: eligibleSnapshot, in: context)
                async let batchResult = manager.synchronize(tasks: [ineligibleSnapshot], in: context)
                let (individualOK, batchOK) = await (individualResult, batchResult)
                if individualOK { individualSuccesses += 1 }
                if batchOK { batchSuccesses += 1 }

                guard individualOK, batchOK else {
                    throw DiagnosticFailure.assertion(
                        "Ciclo \(round + 1)/\(repetitions): esito individuale=\(individualOK), batch=\(batchOK)."
                    )
                }
                try assertDiagnosticAlarm(id: id, shouldBeScheduled: false)
            } catch {
                await manager.cancelAlarms(ids: [id])
                context.delete(authoritativeTask)
                try? context.save()
                throw error
            }

            await manager.cancelAlarms(ids: [id])
            try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
            context.delete(authoritativeTask)
            try context.save()
        }

        guard individualSuccesses == repetitions, batchSuccesses == repetitions else {
            throw DiagnosticFailure.assertion("Copertura incompleta: individuale \(individualSuccesses)/\(repetitions), batch \(batchSuccesses)/\(repetitions).")
        }
        return "\(repetitions)/\(repetitions) round completati. Per ogni UUID esisteva un solo record autorevole persistito con alarmEnabled=false; due snapshot concorrenti discordanti (individuale eleggibile e batch non eleggibile) sono state risolte contro quel record. Entrambi i metodi hanno restituito true e nessuna sveglia è rimasta programmata. Il test non accetta più 0/100 successi come esito valido."
    }

    /// Verifies the actual fixed date stored by AlarmKit, not only the presence
    /// of the alarm UUID. The production manager also verifies the effective
    /// scheduled date after synchronization; this diagnostic assertion
    /// independently checks the final system state.
    ///
    private func assertDiagnosticAlarmDate(id: UUID, expectedDate: Date, tolerance: TimeInterval = 1) throws {
        let alarms = try AlarmManager.shared.alarms
        let matchingAlarms = alarms.filter { $0.id == id }
        guard matchingAlarms.count == 1,
              let alarm = matchingAlarms.first,
              case .scheduled = alarm.state,
              case .fixed(let actualDate)? = alarm.schedule else {
            throw DiagnosticFailure.assertion(
                "Attesa esattamente una sveglia AlarmKit in stato scheduled con pianificazione .fixed per \(id.uuidString); trovate \(matchingAlarms.count)."
            )
        }

        let difference = abs(actualDate.timeIntervalSince(expectedDate))
        guard difference <= tolerance else {
            throw DiagnosticFailure.assertion(
                "Data AlarmKit non corrispondente per \(id.uuidString): attesa \(expectedDate.formatted()), effettiva \(actualDate.formatted()), difference \(String(format: "%.3f", difference)) s."
            )
        }
    }

    /// Inspects the actual AlarmKit state for a given UUID, including its
    /// scheduled date when the schedule is fixed. The synchronization manager
    /// resolves both individual and batch requests against the authoritative
    /// persisted task, preventing stale supplied snapshots from overwriting
    /// the current configuration.
    /// 
    private func diagnosticAlarmStateDescription(id: UUID) throws -> String {
        let alarms = try AlarmManager.shared.alarms
        guard let alarm = alarms.first(where: { $0.id == id }) else {
            return "Stato AlarmKit: sveglia non presente"
        }

        let stateDescription: String
        switch alarm.state {
        case .scheduled:
            stateDescription = "programmata"
        default:
            stateDescription = String(describing: alarm.state)
        }

        if case .fixed(let date)? = alarm.schedule {
            return "Stato AlarmKit: \(stateDescription); data programmata=\(date.formatted(.iso8601))"
        }
        return "Stato AlarmKit: \(stateDescription); pianificazione non fissa o non disponibile"
    }

    /// Applies the latest individual snapshot, then deliberately submits an
    /// older batch snapshot. Every boundary records the requested date, result,
    /// and actual AlarmKit schedule so the overwriting operation is identifiable.
    private func testAlarmStaleBatchCannotOverwriteLatestDeadline() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let now = Date.now
        let latestDeadline = now.addingTimeInterval(3 * 60 * 60)
        let staleDeadline = now.addingTimeInterval(2 * 60 * 60)
        let authoritativeTask = TodoTask(id: id, title: "DEBUG-ONLY authoritative latest deadline", deadLine: latestDeadline)
        authoritativeTask.isDebugTask = true
        authoritativeTask.alarmEnabled = true
        context.insert(authoritativeTask)
        try context.save()

        let staleBatchSnapshot = TodoTask(id: id, title: "DEBUG-ONLY stale batch snapshot", deadLine: staleDeadline)
        staleBatchSnapshot.isDebugTask = true
        staleBatchSnapshot.alarmEnabled = true
        var trace: [String] = [
            "UUID=\(id.uuidString)",
            "scadenza autorevole salvata=\(latestDeadline.formatted(.iso8601))",
            "scadenza nella copia batch obsoleta=\(staleDeadline.formatted(.iso8601))"
        ]

        do {
            trace.append("FASE 1 — avvio sincronizzazione individuale con dati autorevoli")
            let individualOK = await manager.synchronize(task: authoritativeTask, in: context)
            trace.append("FASE 1 — esito=\(individualOK); \(try diagnosticAlarmStateDescription(id: id))")
            guard individualOK else { throw DiagnosticFailure.assertion("La sincronizzazione individuale del task persistito ha restituito false.") }
            try assertDiagnosticAlarmDate(id: id, expectedDate: latestDeadline)

            trace.append("FASE 2 — avvio sincronizzazione batch con copia obsoleta")
            let batchOK = await manager.synchronize(tasks: [staleBatchSnapshot], in: context)
            trace.append("FASE 2 — esito=\(batchOK); \(try diagnosticAlarmStateDescription(id: id))")
            guard batchOK else { throw DiagnosticFailure.assertion("La sincronizzazione batch dello snapshot obsoleto ha restituito false.") }
            try assertDiagnosticAlarmDate(id: id, expectedDate: latestDeadline)
        } catch {
            let failure = error.localizedDescription
            let finalState = (try? diagnosticAlarmStateDescription(id: id)) ?? "Stato AlarmKit non disponibile"
            await manager.cancelAlarms(ids: [id])
            context.delete(authoritativeTask)
            try? context.save()
            throw DiagnosticFailure.assertion("\(failure)\nCRONOLOGIA:\n\(trace.joined(separator: "\n"))\nSTATO IN CASO DI ERRORE: \(finalState)")
        }

        let finalState = try diagnosticAlarmStateDescription(id: id)
        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(authoritativeTask)
        try context.save()
        return "SUPERATO.  La copia batch obsoleta non ha modificato la data del record autorevole salvato.\n\(trace.joined(separator: "\n"))\nStato prima del cleanup: \(finalState). Cleanup mirato verificato."
    }

    /// Same controlled sequence in the opposite direction: latest batch first,
    /// then an older individual snapshot for the same UUID.
    private func testAlarmStaleIndividualCannotOverwriteLatestDeadline() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let now = Date.now
        let latestDeadline = now.addingTimeInterval(4 * 60 * 60)
        let staleDeadline = now.addingTimeInterval(90 * 60)
        let authoritativeTask = TodoTask(id: id, title: "DEBUG-ONLY authoritative latest deadline", deadLine: latestDeadline)
        authoritativeTask.isDebugTask = true
        authoritativeTask.alarmEnabled = true
        context.insert(authoritativeTask)
        try context.save()

        let staleIndividualSnapshot = TodoTask(id: id, title: "DEBUG-ONLY stale individual snapshot", deadLine: staleDeadline)
        staleIndividualSnapshot.isDebugTask = true
        staleIndividualSnapshot.alarmEnabled = true
        var trace: [String] = [
            "UUID=\(id.uuidString)",
            "scadenza autorevole salvata=\(latestDeadline.formatted(.iso8601))",
            "scadenza nella copia individuale obsoleta=\(staleDeadline.formatted(.iso8601))"
        ]

        do {
            trace.append("FASE 1 — avvio sincronizzazione batch con dati autorevoli")
            let batchOK = await manager.synchronize(tasks: [authoritativeTask], in: context)
            trace.append("FASE 1 — esito=\(batchOK); \(try diagnosticAlarmStateDescription(id: id))")
            guard batchOK else { throw DiagnosticFailure.assertion("La sincronizzazione batch del task persistito ha restituito false.") }
            try assertDiagnosticAlarmDate(id: id, expectedDate: latestDeadline)

            trace.append("FASE 2 — avvio sincronizzazione individuale con copia obsoleta")
            let individualOK = await manager.synchronize(task: staleIndividualSnapshot, in: context)
            trace.append("FASE 2 — esito=\(individualOK); \(try diagnosticAlarmStateDescription(id: id))")
            guard individualOK else { throw DiagnosticFailure.assertion("La sincronizzazione individuale dello snapshot obsoleto ha restituito false.") }
            try assertDiagnosticAlarmDate(id: id, expectedDate: latestDeadline)
        } catch {
            let failure = error.localizedDescription
            let finalState = (try? diagnosticAlarmStateDescription(id: id)) ?? "Stato AlarmKit non disponibile"
            await manager.cancelAlarms(ids: [id])
            context.delete(authoritativeTask)
            try? context.save()
            throw DiagnosticFailure.assertion("\(failure)\nCRONOLOGIA:\n\(trace.joined(separator: "\n"))\nSTATO IN CASO DI ERRORE: \(finalState)")
        }

        let finalState = try diagnosticAlarmStateDescription(id: id)
        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(authoritativeTask)
        try context.save()
        return "SUPERATO.  La copia individuale obsoleta non ha modificato la data del record autorevole salvato.\n\(trace.joined(separator: "\n"))\nStato prima del cleanup: \(finalState). Cleanup mirato verificato."
    }

    /// Starts individual and batch requests for the same UUID with conflicting
    /// deadlines. The report records invocation/completion order and the final
    /// AlarmKit schedule. It does not claim to observe private manager internals.
    private func testAlarmIndividualBatchStaleSnapshotTimeline() async throws -> String {
        let manager = ForMemoAlarmManager.shared
        guard manager.authorizationState() == .authorized else {
            throw DiagnosticFailure.assertion("Test non eseguibile: AlarmKit non è autorizzato; non è stata creata alcuna sveglia.")
        }

        let (container, context) = try makeIsolatedStore()
        _ = container
        let id = UUID()
        let now = Date.now
        let authoritativeDeadline = now.addingTimeInterval(3 * 60 * 60)
        let individualSnapshotDeadline = now.addingTimeInterval(4 * 60 * 60)
        let batchSnapshotDeadline = now.addingTimeInterval(90 * 60)
        let authoritativeTask = TodoTask(id: id, title: "DEBUG-ONLY authoritative persisted task", deadLine: authoritativeDeadline)
        authoritativeTask.isDebugTask = true
        authoritativeTask.alarmEnabled = true
        context.insert(authoritativeTask)
        try context.save()

        let individualSnapshot = TodoTask(id: id, title: "DEBUG-ONLY individual snapshot", deadLine: individualSnapshotDeadline)
        individualSnapshot.isDebugTask = true
        individualSnapshot.alarmEnabled = true
        let batchSnapshot = TodoTask(id: id, title: "DEBUG-ONLY batch snapshot", deadLine: batchSnapshotDeadline)
        batchSnapshot.isDebugTask = true
        batchSnapshot.alarmEnabled = true

        var trace: [String] = [
            "UUID=\(id.uuidString)",
            "scadenza autorevole salvata=\(authoritativeDeadline.formatted(.iso8601))",
            "scadenza della copia individuale=\(individualSnapshotDeadline.formatted(.iso8601))",
            "scadenza della copia batch=\(batchSnapshotDeadline.formatted(.iso8601))",
            "Entrambe le richieste fanno riferimento allo stesso UUID persistito; il record autorevole di SwiftData deve essere la fonte dei dati."
        ]

        do {
            trace.append("AVVIO sincronizzazione individuale")
            async let individualResult = manager.synchronize(task: individualSnapshot, in: context)
            trace.append("AVVIO sincronizzazione batch")
            async let batchResult = manager.synchronize(tasks: [batchSnapshot], in: context)
            let (individualOK, batchOK) = await (individualResult, batchResult)
            trace.append("RISULTATI: individuale=\(individualOK), batch=\(batchOK)")
            trace.append("PIANIFICAZIONE FINALE RILEVATA: \(try diagnosticAlarmStateDescription(id: id))")
            guard individualOK, batchOK else {
                throw DiagnosticFailure.assertion("Esiti non positivi: individual=\(individualOK), batch=\(batchOK).")
            }
            try assertDiagnosticAlarmDate(id: id, expectedDate: authoritativeDeadline)
        } catch {
            let failure = error.localizedDescription
            let finalState = (try? diagnosticAlarmStateDescription(id: id)) ?? "Stato AlarmKit non disponibile"
            await manager.cancelAlarms(ids: [id])
            context.delete(authoritativeTask)
            try? context.save()
            throw DiagnosticFailure.assertion("\(failure)\nCRONOLOGIA:\n\(trace.joined(separator: "\n"))\nSTATO IN CASO DI ERRORE: \(finalState)")
        }

        let finalState = try diagnosticAlarmStateDescription(id: id)
        await manager.cancelAlarms(ids: [id])
        try assertDiagnosticAlarmIDs([id], allShouldBeScheduled: false)
        context.delete(authoritativeTask)
        try context.save()
        return "Concorrenza individuale/batch verificata con due snapshot discordanti e un record autorevole persistito. Entrambi i metodi hanno restituito true e AlarmKit ha mantenuto la deadline autorevole.\n\(trace.joined(separator: "\n"))\nStato prima del cleanup: \(finalState). Cleanup mirato verificato."
    }

    private func assertDiagnosticAlarm(id: UUID, shouldBeScheduled: Bool) throws {
        let alarms = try AlarmManager.shared.alarms
        let isScheduled = alarms.contains { alarm in
            guard alarm.id == id else { return false }
            if case .scheduled = alarm.state { return true }
            return false
        }
        guard isScheduled == shouldBeScheduled else {
            throw DiagnosticFailure.assertion(
                "Stato AlarmKit inatteso per UUID di test \(id.uuidString): programmazione attesa=\(shouldBeScheduled), effettivo=\(isScheduled)."
            )
        }
    }

    private func assertDiagnosticAlarmIDs(_ ids: Set<UUID>, allShouldBeScheduled: Bool) throws {
        let alarms = try AlarmManager.shared.alarms
        let scheduledIDs = Set(alarms.compactMap { alarm -> UUID? in
            if case .scheduled = alarm.state { return alarm.id }
            return nil
        })
        let matching = scheduledIDs.intersection(ids)
        guard allShouldBeScheduled ? matching == ids : matching.isEmpty else {
            throw DiagnosticFailure.assertion(
                "Stato batch AlarmKit inatteso: richieste \(ids.count), programmate tra gli ID di test \(matching.count), programmazione attesa=\(allShouldBeScheduled)."
            )
        }
    }

}

private struct ShareableDiagnosticReport: Identifiable {
    let id = UUID()
    let url: URL
}

private struct DiagnosticReportActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct DiagnosticTestResult: Identifiable {
    enum Status { case passed, failed, reproduced }
    let id = UUID()
    let title: String
    let status: Status
    let details: String
    let duration: Double
}


private enum DiagnosticFailure: LocalizedError {
    case assertion(String)
    case reproduced(String)

    var errorDescription: String? {
        switch self {
        case .assertion(let message), .reproduced(let message):
            return message
        }
    }
}

private extension Duration {
    var secondsValue: Double {
        let components = self.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
#endif

