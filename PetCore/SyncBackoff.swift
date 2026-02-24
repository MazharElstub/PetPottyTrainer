import Foundation

public enum SyncBackoff {
    public static func delay(forAttempt attempt: Int) -> TimeInterval {
        let exponent = min(max(attempt - 1, 0), 8)
        let raw = AppConstants.eventRetryBaseSeconds * pow(2.0, Double(exponent))
        return min(raw, AppConstants.eventRetryMaxSeconds)
    }
}
