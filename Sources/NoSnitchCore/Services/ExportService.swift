import Foundation

public enum ExportFormat: String, CaseIterable, Sendable {
    case csv
    case json

    public var fileExtension: String { rawValue }
}

public struct ExportService: Sendable {
    public static func exportCSV(events: [PermissionEvent]) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var lines: [String] = []
        lines.append([
            "id", "timestamp", "end_timestamp", "duration_seconds", "kind",
            "category", "raw_service", "app_name", "app_bundle_id", "app_path",
            "pid", "is_system_process", "outcome", "source", "raw_event_count", "details",
        ].joined(separator: ","))

        for event in events {
            let fields: [String] = [
                event.id,
                iso.string(from: event.timestamp),
                event.endTimestamp.map { iso.string(from: $0) } ?? "",
                event.durationSeconds.map { String(format: "%.2f", $0) } ?? "",
                event.kind.rawValue,
                event.category.rawValue,
                event.rawService,
                event.appName,
                event.appBundleID,
                event.appPath ?? "",
                event.pid.map(String.init) ?? "",
                event.isSystemProcess ? "true" : "false",
                event.outcome.rawValue,
                event.source.rawValue,
                String(event.rawEventCount),
                event.details,
            ]
            lines.append(fields.map(escapeCSV).joined(separator: ","))
        }

        // Prepend UTF-8 BOM so Excel / Numbers display Chinese headers cleanly
        return "\u{FEFF}" + lines.joined(separator: "\n") + "\n"
    }

    public static func exportJSON(events: [PermissionEvent]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(events)
    }

    private static func escapeCSV(_ field: String) -> String {
        // Neutralize spreadsheet formula injection (OWASP CSV Injection: leading =, +, -, @, tab, CR)
        var sanitized = field
        if let first = sanitized.first,
           first == "=" || first == "+" || first == "-" || first == "@" || first == "\t" || first == "\r"
        {
            sanitized = "'" + sanitized
        }
        if sanitized.contains(",") || sanitized.contains("\"") || sanitized.contains("\n") || sanitized.contains("\r") {
            let escaped = sanitized.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return sanitized
    }
}
