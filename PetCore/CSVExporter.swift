import Foundation

public enum CSVExporter {
    public static func exportEvents(_ events: [PottyEventRecord], timezone: TimeZone = .current) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = timezone

        var rows = ["id,pet_id,household_id,event_type,occurred_at,source,note,is_deleted,created_at,updated_at"]

        for event in events.sorted(by: { $0.occurredAt < $1.occurredAt }) {
            rows.append([
                event.id.uuidString,
                event.petID.uuidString,
                event.householdID.uuidString,
                event.eventType.rawValue,
                formatter.string(from: event.occurredAt),
                event.source.rawValue,
                escape(event.note),
                String(event.isDeleted),
                formatter.string(from: event.createdAt),
                formatter.string(from: event.updatedAt)
            ].joined(separator: ","))
        }

        return rows.joined(separator: "\n")
    }

    private static func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
