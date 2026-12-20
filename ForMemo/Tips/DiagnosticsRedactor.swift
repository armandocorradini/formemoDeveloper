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
    
    private static func redactSensitiveDiagnosticFields(
        in text: String
    ) -> String {
        let fields = #"(?im)((?<!APP )\b(?:relativePath|filePath|fileURL|originalName|filename|fileName|attachmentID|taskID|attachment|task|reason|details|last\s*event|session(?:ID)?)\s*[:=]\s*)[^\r\n]*"#
        guard let regex = try? NSRegularExpression(pattern: fields) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: "$1[redacted]"
        )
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
        pattern: #"[^\s/]+\.(jpg|jpeg|png|heic|heif|gif|webp|tif|tiff|pdf|doc|docx|pages|xls|xlsx|numbers|csv|zip|txt|rtf|md|json|xml|plist|sqlite|db|m4a|mp3|aac|wav|caf|mov|mp4|m4v)\b"#,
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
                #"/(?:private/)?var/mobile/Containers/Data/Application/[A-Fa-f0-9-]{36}(?:/[^\r\n]*)?"#,
                "/[App Sandbox]"
            ),
            (
                #"/(?:private/)?var/mobile/Containers/Shared/AppGroup/[A-Fa-f0-9-]{36}(?:/[^\r\n]*)?"#,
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

            ("/Library/Mobile Documents/", "/[Mobile Documents]/"),

            ("/Library/GroupContainersAlias/", "/[App Group]/"),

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
