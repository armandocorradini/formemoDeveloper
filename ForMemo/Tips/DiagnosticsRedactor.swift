import Foundation




enum DiagnosticsRedactor {
    


    // MARK: - Public

    static func redact(_ text: String) -> String {

        var result = text

        result = redactContainerIdentifiers(in: result)
        result = redactAppleContainerPaths(in: result)
        if result.contains("/Users/") ||
           result.contains("/Library/") {

            result = redactUserPaths(in: result)

        }

        result = redactKnownLocations(in: result)
        result = redactBundleIdentifiers(in: result)
        result = redactSensitiveDiagnosticFields(in: result)
        result = redactEmailAddresses(in: result)
        result = redactSecrets(in: result)
        result = redactUUIDs(in: result)
        result = removeEncodedFilenameRecords(in: result)

        if result.contains(".") {
            result = redactKnownFileNames(in: result)
        }

        if result.localizedCaseInsensitiveContains("task") ||
           result.localizedCaseInsensitiveContains("title") {
            result = redactTaskFields(in: result)
        }

        return result
    }

    // Standard diagnostics use an allowlist, not heuristic redaction. This is
    // intentionally restrictive: unknown and free-form messages are discarded.
    static func isStandardSafeMessage(_ message: String) -> Bool {
        let approvedPatterns = [
            #"^🔔\s*🔔\s*🔔\s*🔔\s*AlarmKit alarms: [0-9]+$"#,
            #"^\s*AlarmKit total: [0-9]+$"#,
            #"^🔔 Pending notifications: [0-9]+$"#,
            #"^\s*(Global|Reminder|Deadline|Alarm badge|Snooze|Manual snooze|Documents|Other): [0-9]+$"#,
            #"^⏱️ (Open|Completed) Tasks fetchCount: [0-9]+(?:\.[0-9]+)? s$"#,
            #"^📊 (Open|Completed) Tasks: [0-9]+$"#,
            #"^🚀 Diagnostics initialized$"#,
            #"^⚠️ Previous session terminated unexpectedly$"#,
            #"^(Cards|Tickets|Logo Images|Gallery Images|Total Images|Orphan Assets|Duplicate Logo References|Duplicate Asset References): [0-9]+$"#,
            #"^(Files without record|Records without file): (?:[0-9]+|Not evaluated(?: \([A-Za-z /-]+\))?)$"#,
            #"^WalletAssets files — (local Documents|iCloud canonical|iCloud conflict folders): (?:[0-9]+|Not evaluated)$"#,
            #"^WalletAssets (unique filenames|physical file copies) across folders: (?:[0-9]+|Not evaluated)$"#,
            #"^Unmatched files — (local Documents|iCloud canonical|iCloud conflict folders): (?:[0-9]+|Not evaluated)$"#,
            #"^Legacy LoyaltyCardLogos files: (?:[0-9]+|Not evaluated)$"#
        ]
        return approvedPatterns.contains {
            message.range(of: $0, options: .regularExpression) != nil
        }
    }

    /// Returns only explicitly approved aggregate messages. Timestamps, app paths,
    /// identifiers and every unknown/free-form diagnostic line are discarded.
    static func standardSafeReport(_ text: String) -> String {
        let linePattern = try? NSRegularExpression(
            pattern: #"^\[[^\]\r\n]+\] \[v[^\]\r\n]+\] (.+)$"#
        )
        guard let linePattern else { return "" }

        return text.components(separatedBy: .newlines).compactMap { line in
            let range = NSRange(line.startIndex..., in: line)
            let message: String
            if let match = linePattern.firstMatch(in: line, range: range),
               let messageRange = Range(match.range(at: 1), in: line) {
                message = String(line[messageRange])
            } else {
                // Also accept already-filtered messages when the export stage
                // applies the allowlist a second time.
                message = line
            }
            return isStandardSafeMessage(message) ? message : nil
        }.joined(separator: "\n")
    }

    private static func redactSensitiveDiagnosticFields(
        in text: String
    ) -> String {
        let fields = #"(?im)((?<!APP )\b(?:relativePath|filePath|fileURL|originalName|filename|fileName|attachmentID|taskID|recordName|zoneName|attachment|task|reason|details|errorDescription|localizedDescription|error|last\s*event|session(?:ID)?|email|phone|address)\s*[:=]\s*)[^\r\n]*"#
        guard let regex = try? NSRegularExpression(pattern: fields) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: "$1[redacted]"
        )
    }

    private static func redactEmailAddresses(in text: String) -> String {
        let pattern = #"(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: "[email]"
        )
    }

    private static func redactSecrets(in text: String) -> String {
        let patterns = [
            #"(?i)\b(Bearer\s+)[A-Za-z0-9._~+/-]+=*"#,
            #"(?i)\b(api[_-]?key|access[_-]?token|refresh[_-]?token|authorization|password|passwd|secret|cookie)\s*[:=]\s*[^,;\s]+"#
        ]
        var result = text
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                continue
            }
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "[redacted]"
            )
        }
        return result
    }

    private static func redactUUIDs(in text: String) -> String {
        let pattern = #"\b[A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12}\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: "[ID]"
        )
    }

    private static func removeEncodedFilenameRecords(in text: String) -> String {
        text
            .components(separatedBy: .newlines)
            .filter { !$0.contains("ORPHAN_FILENAME_BASE64=") }
            .joined(separator: "\n")
    }

    private static func redactKnownLocations(
        in text: String
    ) -> String {

        var result = text

        let mappings: [(String, String)] = [

            ("TaskAttachments_Trash", "[Cloud Trash]"),
            ("TaskAttachments", "[Cloud Attachments]"),
            ("DocumentAssets", "[Document Assets]"),
            ("WalletAssets", "[Wallet Assets]"),
            ("GroupContainersAlias", "[App Group]"),
            ("Mobile Documents", "[Mobile Documents]"),
            ("Library/Containers", "[Sandbox]")

        ]

        for (source, destination) in mappings {

            result = result.replacingOccurrences(
                of: source,
                with: destination
            )

        }

        return result

    }
    
    private static let knownFileNameRegex = try? NSRegularExpression(
        pattern: #"[^\s/]+\.(jpg|jpeg|png|heic|heif|gif|webp|tif|tiff|pdf|doc|docx|pages|xls|xlsx|numbers|csv|zip|txt|rtf|md|json|xml|plist|sqlite|db|m4a|mp3|aac|wav|caf|mov|mp4|m4v|fmtrip|ics|vcf|key|pem|cer|p12|mobileprovision|log)\b"#,
        options: [.caseInsensitive]
    )
    
    private static func redactKnownFileNames(
        in text: String
    ) -> String {
        var result = text

        guard let regex = knownFileNameRegex else {
            return result
        }

        let matches = regex.matches(
            in: result,
            range: NSRange(result.startIndex..., in: result)
        )

        for match in matches.reversed() {
            guard
                let range = Range(match.range, in: result)
            else {
                continue
            }

            let original = String(result[range])
            let replacement = redactFileName(original)

            result.replaceSubrange(
                range,
                with: replacement
            )
        }

        return result
    }
    
    private static func redactTaskFields(
        in text: String
    ) -> String {
        let pattern = #"(?im)((?<!APP )\b(?:Task(?:\s+Title)?|task|title)\s*[:=]\s*)[^\r\n]*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: "$1[redacted]"
        )
    }

    
    
    
    
}

// MARK: - Private

private extension DiagnosticsRedactor {

    static func redactContainerIdentifiers(
        in text: String
    ) -> String {

        text
            .replacingOccurrences(
                of: "iCloud~corradini~armando~",
                with: "iCloud~***~***~"
            )
            .replacingOccurrences(
                of: "iCloud.corradini.armando.",
                with: "iCloud.***.***."
            )

    }

    static func redactBundleIdentifiers(
        in text: String
    ) -> String {

        text
            .replacingOccurrences(
                of: "corradini.armando.",
                with: "***.***."
            )

    }

    static func redactAppleContainerPaths(
        in text: String
    ) -> String {
        var result = text

        let replacements: [(String, String)] = [
            (
                #"/(?:private/)?var/mobile/Containers/Data/Application/[A-Fa-f0-9-]{36}"#,
                "/[App Sandbox]"
            ),
            (
                #"/(?:private/)?var/mobile/Containers/Shared/AppGroup/[A-Fa-f0-9-]{36}"#,
                "/[App Group]"
            )
        ]

        for (pattern, replacement) in replacements {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                continue
            }

            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: replacement
            )
        }

        return result
    }

    static func redactUserPaths(
        in text: String
    ) -> String {

        var result = text

        let replacements: [(String, String)] = [

            ("/Library/Mobile Documents/", "/Mobile Documents/"),

            ("/Library/GroupContainersAlias/", "/GroupContainersAlias/"),

            ("/Library/Containers/", "/[Sandbox]/")

        ]

        for (source, destination) in replacements {

            result = result.replacingOccurrences(
                of: source,
                with: destination
            )

        }

        let pattern = #"/Users/[^/]+"#

        if let regex = try? NSRegularExpression(
            pattern: pattern
        ) {

            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(
                    result.startIndex...,
                    in: result
                ),
                withTemplate: "/Users/***"
            )

        }

        return result

    }

    static func redactFileName(_ fileName: String) -> String {
        guard !fileName.isEmpty,
              let dot = fileName.lastIndex(of: "."),
              dot != fileName.startIndex,
              dot != fileName.index(before: fileName.endIndex) else {
            return "[File]"
        }

        let ext = String(fileName[fileName.index(after: dot)...])
        return "[File].\(ext.lowercased())"
    }
    
    
}
