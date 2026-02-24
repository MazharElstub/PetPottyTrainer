import XCTest
@testable import PetPottyTrainer

final class PetPottyTrainerTests: XCTestCase {
    func testReminderBaselineRangeForPuppy() {
        let range = ReminderEngine.baselineMinutesRange(forAgeWeeks: 10)
        XCTAssertEqual(range.lowerBound, 60)
        XCTAssertEqual(range.upperBound, 90)
    }

    func testReminderRecommendedIntervalBlendsHistory() {
        let value = ReminderEngine.recommendedIntervalMinutes(ageWeeks: 20, recentIntervalsMinutes: [150, 160, 170])
        XCTAssertGreaterThanOrEqual(value, 150)
        XCTAssertLessThanOrEqual(value, 210)
    }

    func testInsightSnapshotComputesTotalsAndTrend() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()

        let now = Date()
        let events: [PottyEventRecord] = [
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: Calendar.pet.date(byAdding: .hour, value: -6, to: now)!,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .poo,
                occurredAt: Calendar.pet.date(byAdding: .hour, value: -4, to: now)!,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .accident,
                occurredAt: Calendar.pet.date(byAdding: .hour, value: -2, to: now)!,
                source: .app
            )
        ]

        let query = InsightRangeQuery(
            petID: petID,
            startDate: Calendar.pet.date(byAdding: .day, value: -2, to: now)!,
            endDate: now
        )

        let snapshot = InsightsEngine.snapshot(events: events, query: query)

        XCTAssertEqual(snapshot.totals.pee, 1)
        XCTAssertEqual(snapshot.totals.poo, 1)
        XCTAssertEqual(snapshot.totals.accident, 1)
        XCTAssertFalse(snapshot.trendPoints.isEmpty)
        XCTAssertFalse(snapshot.accidentTrend.isEmpty)
    }

    func testSyncBackoffCapsAtMax() {
        let delay = SyncBackoff.delay(forAttempt: 50)
        XCTAssertEqual(delay, AppConstants.eventRetryMaxSeconds)
    }
}
