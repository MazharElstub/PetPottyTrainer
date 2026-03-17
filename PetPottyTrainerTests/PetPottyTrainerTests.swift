import XCTest
@testable import PetPottyTrainer

final class PetPottyTrainerTests: XCTestCase {
    func testInviteTokenParsingAcceptsRawCode() {
        XCTAssertEqual(
            AppState.inviteToken(fromInviteInput: "abc-123"),
            "abc-123"
        )
    }

    func testInviteTokenParsingAcceptsDeepLink() {
        XCTAssertEqual(
            AppState.inviteToken(fromInviteInput: "petpottytrainer://invite?token=abc-123"),
            "abc-123"
        )
    }

    func testInviteTokenParsingAcceptsPastedQueryString() {
        XCTAssertEqual(
            AppState.inviteToken(fromInviteInput: "token=abc-123&source=share"),
            "abc-123"
        )
    }

    func testPetPhotoUploadFailureMessageUsesFriendlyBucketCopy() {
        let message = AppState.petPhotoUploadFailureMessage(
            from: SyncError.server("Bucket not found")
        )

        XCTAssertEqual(
            message,
            "Pet details were saved, but the photo couldn't be uploaded because the pet photo storage bucket is missing."
        )
    }

    func testPetPhotoUploadFailureMessageUsesFriendlyPolicyCopy() {
        let message = AppState.petPhotoUploadFailureMessage(
            from: SyncError.server("new row violates row-level security policy")
        )

        XCTAssertEqual(
            message,
            "Pet details were saved, but the photo couldn't be uploaded because the pet photo storage permissions are blocking this upload."
        )
    }

    func testPetPhotoUploadFailureMessageFallsBackToUnderlyingDetail() {
        let message = AppState.petPhotoUploadFailureMessage(
            from: SyncError.server("Something unexpected happened")
        )

        XCTAssertEqual(
            message,
            "Pet details were saved, but the photo couldn't be uploaded. Supabase said: Something unexpected happened"
        )
    }

    func testPetProfileDecodesProfileImagePathFromSnakeCase() throws {
        let householdID = UUID()
        let petID = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_100)

        let json = """
        {
          "id": "\(petID.uuidString)",
          "household_id": "\(householdID.uuidString)",
          "name": "Yuki",
          "profile_image_path": "pets/\(petID.uuidString)/123.jpg",
          "birth_date": "2024-01-01T00:00:00Z",
          "sex": "female",
          "species": "dog",
          "shows_accident_timeline": true,
          "breed": "Shiba",
          "weight_kg": 9.3,
          "training_start_date": "2024-01-10T00:00:00Z",
          "is_active": true,
          "created_at": "\(ISO8601DateFormatter().string(from: createdAt))",
          "updated_at": "\(ISO8601DateFormatter().string(from: updatedAt))"
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pet = try decoder.decode(PetProfile.self, from: Data(json.utf8))

        XCTAssertEqual(pet.profileImagePath, "pets/\(petID.uuidString)/123.jpg")
    }

    func testLocalStorePersistsPetProfileImagePathUpdates() async throws {
        let store = PetLocalStore()
        let user = UserProfile(id: UUID(), email: "owner@example.com", displayName: "Owner")
        try await store.storeUser(user)

        let created = try await store.createHouseholdWithPet(
            householdName: "Home",
            petName: "Yuki",
            birthDate: Date(),
            sex: .female,
            species: .dog,
            breed: "Shiba",
            weightKg: nil
        )

        var updatedPet = created.1
        updatedPet.profileImagePath = "pets/\(updatedPet.id.uuidString)/456.jpg"
        try await store.updatePet(updatedPet)

        let snapshot = try await store.snapshot()
        XCTAssertEqual(snapshot.pets.first?.profileImagePath, "pets/\(updatedPet.id.uuidString)/456.jpg")
    }

    func testLocalStorePrefersRemoteCurrentUserProfileWhenSyncingHouseholdData() async throws {
        let store = PetLocalStore()
        let userID = UUID()
        let localUser = UserProfile(id: userID, email: "owner@example.com", displayName: "Old Name")
        let remoteUser = UserProfile(id: userID, email: "owner@example.com", displayName: "New Name")

        try await store.storeUser(localUser)
        try await store.replaceRemoteHouseholdData(
            users: [remoteUser],
            households: [],
            householdMembers: [],
            pets: [],
            reminderConfigs: [],
            careStatusConfigs: [],
            invitations: []
        )

        let snapshot = try await store.snapshot()
        XCTAssertEqual(snapshot.user?.displayName, "New Name")
        XCTAssertEqual(snapshot.knownUsers.first?.displayName, "New Name")
    }

    @MainActor
    func testAppStateUpdatesEditableCurrentUserDisplayName() async throws {
        let store = PetLocalStore()
        let session = AuthSession(
            userID: UUID(),
            email: "owner@example.com",
            displayName: "Original Name",
            accessToken: "local-dev-token",
            refreshToken: nil,
            expiresAt: nil
        )
        let authService = MockAuthService(session: session)
        let appState = AppState(localStore: store, authService: authService)

        await appState.bootstrap()
        await appState.updateCurrentUserDisplayName("Updated Name")

        let snapshot = try await store.snapshot()
        XCTAssertEqual(appState.currentUser?.displayName, "Updated Name")
        XCTAssertEqual(appState.memberDisplayName(for: session.userID), "Updated Name")
        XCTAssertEqual(snapshot.user?.displayName, "Updated Name")
        XCTAssertEqual(authService.storedSession?.displayName, "Updated Name")
    }

    func testHouseholdRoleDecodesLegacyAndNewValues() throws {
        XCTAssertEqual(try JSONDecoder().decode(HouseholdRole.self, from: Data("\"owner\"".utf8)), .admin)
        XCTAssertEqual(try JSONDecoder().decode(HouseholdRole.self, from: Data("\"caregiver\"".utf8)), .logger)
        XCTAssertEqual(try JSONDecoder().decode(HouseholdRole.self, from: Data("\"viewer\"".utf8)), .viewer)
    }

    func testLocalStoreReplacesRemoteHouseholdGraphAndCachesKnownUsers() async throws {
        let store = PetLocalStore()
        let currentUser = UserProfile(id: UUID(), email: "owner@example.com", displayName: "Owner")
        let spouse = UserProfile(id: UUID(), email: "wife@example.com", displayName: "Wife")
        try await store.storeUser(currentUser)

        let household = Household(name: "Home", billingOwnerUserID: currentUser.id)
        let pet = PetProfile(
            householdID: household.id,
            name: "Poppy",
            birthDate: Date(),
            sex: .female,
            species: .dog,
            breed: "Cockapoo"
        )
        let members = [
            HouseholdMember(householdID: household.id, userID: currentUser.id, role: .admin),
            HouseholdMember(householdID: household.id, userID: spouse.id, role: .logger)
        ]
        let invite = Invitation(
            householdID: household.id,
            email: "friend@example.com",
            role: .viewer,
            tokenHash: "invite-token",
            expiresAt: Date().addingTimeInterval(3600),
            createdByUserID: currentUser.id
        )

        try await store.replaceRemoteHouseholdData(
            users: [currentUser, spouse],
            households: [household],
            householdMembers: members,
            pets: [pet],
            reminderConfigs: [ReminderConfig(petID: pet.id)],
            careStatusConfigs: [CareStatusConfig(petID: pet.id, metricKey: .pee)],
            invitations: [invite]
        )

        let snapshot = try await store.snapshot()
        XCTAssertEqual(snapshot.households.count, 1)
        XCTAssertEqual(snapshot.householdMembers.count, 2)
        XCTAssertEqual(snapshot.pets.first?.name, "Poppy")
        XCTAssertEqual(snapshot.knownUsers.count, 2)
        XCTAssertEqual(snapshot.selectedPetID, pet.id)
        XCTAssertEqual(snapshot.invitations.first?.email, "friend@example.com")
    }

    func testElapsedTextUsesDayHourFormatBeyond24Hours() {
        XCTAssertEqual(WidgetSupport.elapsedText(fromMinutes: 24 * 60), "1d 00hr")
        XCTAssertEqual(WidgetSupport.elapsedText(fromMinutes: (2 * 24 * 60) + (5 * 60) + 42), "2d 05hr")
    }

    func testHourScaleTextUsesDayHourFormatForLongDurations() {
        XCTAssertEqual(WidgetSupport.hourScaleText(fromMinutes: 25 * 60, rounding: .down), "1d 01hr")
        XCTAssertEqual(WidgetSupport.hourScaleText(fromMinutes: (49 * 60) - 1, rounding: .up), "2d 01hr")
    }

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

        let calendar = Calendar.pet
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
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
            startDate: calendar.date(byAdding: .day, value: -2, to: now.startOfDay(using: calendar))!,
            endDate: now.startOfDay(using: calendar)
        )

        let snapshot = InsightsEngine.snapshot(events: events, query: query)

        XCTAssertEqual(snapshot.totals.pee, 1)
        XCTAssertEqual(snapshot.totals.poo, 1)
        XCTAssertEqual(snapshot.totals.accident, 1)
        XCTAssertEqual(snapshot.averagePeesPerDay ?? 0, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.averagePoosPerDay ?? 0, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertFalse(snapshot.trendPoints.isEmpty)
        XCTAssertEqual(snapshot.dailyPeeTrend.count, 3)
        XCTAssertEqual(snapshot.dailyPooTrend.count, 3)
        XCTAssertFalse(snapshot.accidentTrend.isEmpty)
    }

    func testInsightSnapshotComputesMedianIntervalsAndAccidentDaypart() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let base = calendar.startOfDay(for: Date())

        let events: [PottyEventRecord] = [
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .pee, occurredAt: calendar.date(byAdding: .hour, value: 6, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .pee, occurredAt: calendar.date(byAdding: .hour, value: 8, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .pee, occurredAt: calendar.date(byAdding: .hour, value: 11, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .pee, occurredAt: calendar.date(byAdding: .hour, value: 15, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .poo, occurredAt: calendar.date(byAdding: .hour, value: 7, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .poo, occurredAt: calendar.date(byAdding: .hour, value: 12, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .poo, occurredAt: calendar.date(byAdding: .hour, value: 18, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .accident, occurredAt: calendar.date(byAdding: .hour, value: 19, to: base)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .accident, occurredAt: calendar.date(byAdding: .hour, value: 21, to: base)!, source: .app)
        ]

        let query = InsightRangeQuery(
            petID: petID,
            startDate: base,
            endDate: calendar.date(byAdding: .day, value: 2, to: base)!
        )

        let snapshot = InsightsEngine.snapshot(events: events, query: query)

        XCTAssertEqual(snapshot.averagePeeIntervalMinutes, 180)
        XCTAssertEqual(snapshot.medianPeeIntervalMinutes, 180)
        XCTAssertEqual(snapshot.averagePooIntervalMinutes, 330)
        XCTAssertEqual(snapshot.medianPooIntervalMinutes, 330)
        XCTAssertEqual(snapshot.accidentLikelyDaypart?.daypart, .evening)
        XCTAssertEqual(snapshot.accidentLikelyDaypart?.accidentCount, 2)
    }

    func testInsightSnapshotBuildsFullWeekAccidentStatsOnly() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let start = calendar.startOfDay(for: Date())

        var events: [PottyEventRecord] = []
        for offset in 0..<14 {
            let accidentCount = offset < 7 ? 2 : 1
            for accidentIndex in 0..<accidentCount {
                events.append(
                    PottyEventRecord(
                        petID: petID,
                        householdID: householdID,
                        createdByUserID: userID,
                        eventType: .accident,
                        occurredAt: calendar.date(byAdding: .day, value: offset, to: start)!.addingTimeInterval(TimeInterval(3600 * (accidentIndex + 1))),
                        source: .app
                    )
                )
            }
        }

        let query = InsightRangeQuery(
            petID: petID,
            startDate: start,
            endDate: calendar.date(byAdding: .day, value: 13, to: start)!
        )

        let snapshot = InsightsEngine.snapshot(events: events, query: query)

        XCTAssertEqual(snapshot.weeklyAccidentStats.count, 2)
        XCTAssertEqual(snapshot.weeklyAccidentStats[0].accidentCount, 14)
        XCTAssertEqual(snapshot.weeklyAccidentStats[1].accidentCount, 7)
        XCTAssertEqual(snapshot.weeklyAccidentStats[1].deltaFromPreviousWeek, -7)
        XCTAssertEqual(snapshot.weeklyAccidentStats[1].trendDirection, .improving)
    }

    func testInsightSnapshotNormalizesDailyAveragesByTrackedDaysAndSummarizesCoverage() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let dayStart = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10))!
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart)!

        let events: [CareEventRecord] = [
            makeCareEvent(
                petID: petID,
                householdID: householdID,
                userID: userID,
                type: .pee,
                occurredAt: calendar.date(byAdding: .hour, value: 8, to: dayStart)!
            ),
            makeCareEvent(
                petID: petID,
                householdID: householdID,
                userID: userID,
                type: .poo,
                occurredAt: calendar.date(byAdding: .hour, value: 10, to: dayStart)!
            )
        ]
        let coverage = [
            makeCoveragePeriod(
                petID: petID,
                householdID: householdID,
                userID: userID,
                category: .parkVisit,
                startedAt: calendar.date(byAdding: .hour, value: 12, to: dayStart)!,
                endedAt: nextDay
            )
        ]

        let snapshot = InsightsEngine.snapshot(
            events: events,
            coveragePeriods: coverage,
            query: InsightRangeQuery(petID: petID, startDate: dayStart, endDate: dayStart),
            calendar: calendar
        )

        XCTAssertEqual(snapshot.coverageMinutes, 719)
        XCTAssertEqual(snapshot.equivalentTrackedDays, 0.5, accuracy: 0.001)
        XCTAssertEqual(snapshot.averagePeesPerDay ?? 0, 2.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.averagePoosPerDay ?? 0, 2.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.coverageCategoryBreakdown.count, 1)
        XCTAssertEqual(snapshot.coverageCategoryBreakdown.first?.category, .parkVisit)
        XCTAssertEqual(snapshot.coverageCategoryBreakdown.first?.count, 1)
        XCTAssertEqual(snapshot.coverageCategoryBreakdown.first?.totalMinutes, 719)
        XCTAssertEqual(snapshot.coverageTrend.count, 1)
        XCTAssertEqual(snapshot.coverageTrend.first?.minutes, 12 * 60)
    }

    func testInsightSnapshotExcludesIntervalsThatOverlapCoverage() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let dayStart = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10))!

        let events: [CareEventRecord] = [
            makeCareEvent(
                petID: petID,
                householdID: householdID,
                userID: userID,
                type: .pee,
                occurredAt: calendar.date(byAdding: .hour, value: 8, to: dayStart)!
            ),
            makeCareEvent(
                petID: petID,
                householdID: householdID,
                userID: userID,
                type: .pee,
                occurredAt: calendar.date(byAdding: .hour, value: 12, to: dayStart)!
            )
        ]
        let coverage = [
            makeCoveragePeriod(
                petID: petID,
                householdID: householdID,
                userID: userID,
                category: .longWalk,
                startedAt: calendar.date(byAdding: .hour, value: 9, to: dayStart)!,
                endedAt: calendar.date(byAdding: .hour, value: 11, to: dayStart)!
            )
        ]

        let snapshot = InsightsEngine.snapshot(
            events: events,
            coveragePeriods: coverage,
            query: InsightRangeQuery(petID: petID, startDate: dayStart, endDate: dayStart),
            calendar: calendar
        )
        let recentIntervals = InsightsEngine.recentIntervalsMinutes(
            events: events,
            coveragePeriods: coverage,
            petID: petID,
            type: .pee
        )

        XCTAssertNil(snapshot.averagePeeIntervalMinutes)
        XCTAssertNil(snapshot.medianPeeIntervalMinutes)
        XCTAssertTrue(recentIntervals.isEmpty)
    }

    func testTimelineDayDataKeepsSelectedDayEventsAndSortsNewestFirst() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let dayStart = calendar.startOfDay(for: Date())

        let events: [PottyEventRecord] = [
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: calendar.date(byAdding: .minute, value: 7, to: dayStart)!,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: calendar.date(byAdding: .minute, value: 9, to: dayStart)!,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .accident,
                occurredAt: calendar.date(byAdding: .minute, value: 9, to: dayStart)!,
                source: .app
            )
        ]

        let dayData = TimelineViewDataBuilder.dayData(events: events, for: dayStart, calendar: calendar)

        XCTAssertEqual(dayData.count, 3)
        XCTAssertEqual(dayData.events.first?.occurredAt, calendar.date(byAdding: .minute, value: 9, to: dayStart))
        XCTAssertEqual(dayData.events.last?.occurredAt, calendar.date(byAdding: .minute, value: 7, to: dayStart))
        XCTAssertEqual(Set(dayData.events.map(\.eventType)), Set([.pee, .accident]))
        XCTAssertEqual(Set(dayData.events.map(\.id)).count, 3)
    }

    func testTimelineDayDataKeepsOnlySelectedDayEvents() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let dayStart = calendar.startOfDay(for: Date())

        let events: [PottyEventRecord] = [
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .poo,
                occurredAt: calendar.date(byAdding: .hour, value: 8, to: dayStart)!,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: calendar.date(byAdding: .day, value: 1, to: dayStart)!,
                source: .app
            )
        ]

        let dayData = TimelineViewDataBuilder.dayData(events: events, for: dayStart, calendar: calendar)

        XCTAssertEqual(dayData.count, 1)
        XCTAssertEqual(dayData.events.first?.eventType, .poo)
        XCTAssertTrue(dayData.events.allSatisfy { calendar.isDate($0.occurredAt, inSameDayAs: dayStart) })
        XCTAssertFalse(dayData.events.contains { $0.eventType == .pee })
    }

    func testTimelineRecentDayStartsIncludesTodayAndTrailingWindow() {
        let calendar = Calendar.pet
        let reference = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 15, minute: 0))!

        let dayStarts = TimelineViewDataBuilder.recentDayStarts(referenceDate: reference, count: 7, calendar: calendar)

        XCTAssertEqual(dayStarts.count, 7)
        XCTAssertEqual(dayStarts.first, reference.startOfDay(using: calendar))
        XCTAssertEqual(dayStarts.last, calendar.date(byAdding: .day, value: -6, to: reference.startOfDay(using: calendar)))
    }

    func testInsightSnapshotBuildsSeparatedDailyPeeAndPooTrends() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let start = calendar.startOfDay(for: Date())

        let events: [PottyEventRecord] = [
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .pee, occurredAt: calendar.date(byAdding: .hour, value: 8, to: start)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .pee, occurredAt: calendar.date(byAdding: .hour, value: 9, to: start)!, source: .app),
            PottyEventRecord(petID: petID, householdID: householdID, createdByUserID: userID, eventType: .poo, occurredAt: calendar.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(3600), source: .app)
        ]

        let query = InsightRangeQuery(
            petID: petID,
            startDate: start,
            endDate: calendar.date(byAdding: .day, value: 2, to: start)!
        )

        let snapshot = InsightsEngine.snapshot(events: events, query: query)

        XCTAssertEqual(snapshot.dailyPeeTrend.map(\.count), [2, 0, 0])
        XCTAssertEqual(snapshot.dailyPooTrend.map(\.count), [0, 1, 0])
    }

    func testAccidentPulseResolvesNoAccidentsWithoutFullWeek() {
        let summary = InsightsPresentation.accidentPulse(from: makeInsightSnapshot())

        XCTAssertEqual(summary.state, .noAccidents)
        XCTAssertEqual(summary.value, "No accidents")
    }

    func testAccidentPulseResolvesInsufficientDataWhenAccidentsExistWithoutFullWeek() {
        let summary = InsightsPresentation.accidentPulse(
            from: makeInsightSnapshot(
                totals: DailyCounts(pee: 0, poo: 0, accident: 2)
            )
        )

        XCTAssertEqual(summary.state, .insufficientData)
        XCTAssertEqual(summary.value, "Need 7 days")
    }

    func testAccidentPulseResolvesTrendStatesFromLatestWeek() {
        let improving = InsightsPresentation.accidentPulse(
            from: makeInsightSnapshot(
                weeklyAccidentStats: [
                    makeWeeklyAccidentStat(accidentCount: 4, delta: nil, direction: .stable),
                    makeWeeklyAccidentStat(accidentCount: 2, delta: -2, direction: .improving)
                ]
            )
        )
        let worsening = InsightsPresentation.accidentPulse(
            from: makeInsightSnapshot(
                weeklyAccidentStats: [
                    makeWeeklyAccidentStat(accidentCount: 1, delta: nil, direction: .stable),
                    makeWeeklyAccidentStat(accidentCount: 3, delta: 2, direction: .worsening)
                ]
            )
        )
        let stable = InsightsPresentation.accidentPulse(
            from: makeInsightSnapshot(
                weeklyAccidentStats: [
                    makeWeeklyAccidentStat(accidentCount: 2, delta: nil, direction: .stable),
                    makeWeeklyAccidentStat(accidentCount: 2, delta: 0, direction: .stable)
                ]
            )
        )
        let noAccidents = InsightsPresentation.accidentPulse(
            from: makeInsightSnapshot(
                weeklyAccidentStats: [
                    makeWeeklyAccidentStat(accidentCount: 1, delta: nil, direction: .stable),
                    makeWeeklyAccidentStat(accidentCount: 0, delta: -1, direction: .improving)
                ]
            )
        )

        XCTAssertEqual(improving.state, .improving)
        XCTAssertEqual(worsening.state, .worsening)
        XCTAssertEqual(stable.state, .stable)
        XCTAssertEqual(noAccidents.state, .noAccidents)
    }

    func testReminderDatesPauseDuringActiveCoverage() {
        let calendar = Calendar.pet
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let lastPee = calendar.date(byAdding: .hour, value: -3, to: now)!
        let petID = UUID()
        let coverage = [
            makeCoveragePeriod(
                petID: petID,
                householdID: UUID(),
                userID: UUID(),
                category: .doggyDayCare,
                startedAt: calendar.date(byAdding: .hour, value: -1, to: now)!,
                endedAt: nil
            )
        ]
        let config = ReminderConfig(
            petID: petID,
            mode: .manual,
            manualIntervalMinutes: 120,
            quietHoursStartMinutes: 22 * 60,
            quietHoursEndMinutes: 7 * 60,
            enabled: true
        )

        XCTAssertEqual(
            CareCoverageEngine.observedMinutes(between: lastPee, and: now, excluding: coverage),
            120
        )
        XCTAssertNil(
            ReminderEngine.nextReminderDate(
                now: now,
                lastPottyAt: lastPee,
                ageWeeks: 20,
                config: config,
                recentIntervalsMinutes: [120, 135],
                coveragePeriods: coverage
            )
        )
        XCTAssertNil(
            ReminderEngine.nextStatusAlertDate(
                now: now,
                lastEventAt: lastPee,
                thresholdMinutes: 180,
                coveragePeriods: coverage
            )
        )
    }

    func testReminderDateJumpsToQuietHoursEndForLongOvernightWindow() {
        let calendar = Calendar.pet
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 19, minute: 30))!
        let lastPee = calendar.date(byAdding: .minute, value: -30, to: now)!
        let config = ReminderConfig(
            petID: UUID(),
            mode: .manual,
            manualIntervalMinutes: 60,
            quietHoursStartMinutes: 20 * 60,
            quietHoursEndMinutes: 10 * 60,
            enabled: true
        )

        let reminder = ReminderEngine.nextReminderDate(
            now: now,
            lastPottyAt: lastPee,
            ageWeeks: 20,
            config: config,
            recentIntervalsMinutes: []
        )

        XCTAssertEqual(
            reminder,
            calendar.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 10, minute: 0))
        )
    }

    func testDashboardSnapshotUsesObservedDogTimersDuringActiveCoverage() async throws {
        let store = PetLocalStore()
        try await store.clearAllLocalData()

        do {
            let now = Calendar.pet.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
            let (user, household, pet) = try await makeDogFixture(in: store, referenceDate: now)
            _ = try await store.logCareEvent(
                input: CareEventInput(
                    petID: pet.id,
                    householdID: household.id,
                    eventType: .pee,
                    occurredAt: Calendar.pet.date(byAdding: .hour, value: -3, to: now)!,
                    source: .app
                ),
                userID: user.id
            )
            _ = try await store.logCareCoverage(
                input: CareCoverageInput(
                    petID: pet.id,
                    householdID: household.id,
                    category: .withFriend,
                    startedAt: Calendar.pet.date(byAdding: .hour, value: -1, to: now)!
                ),
                userID: user.id
            )

            let snapshot = try await store.dashboardSnapshot(for: pet.id, now: now)

            XCTAssertEqual(snapshot?.minutesSinceLastPee, 180)
            XCTAssertEqual(snapshot?.observedMinutesSinceLastPee, 120)
            XCTAssertEqual(snapshot?.activeCoveragePeriod?.category, .withFriend)
            XCTAssertNil(snapshot?.nextReminderAt)
            XCTAssertNil(snapshot?.nextPeeCriticalAt)
        } catch {
            try? await store.clearAllLocalData()
            throw error
        }

        try await store.clearAllLocalData()
    }

    func testDashboardSnapshotSkipsDisabledCriticalAlerts() async throws {
        let store = PetLocalStore()
        try await store.clearAllLocalData()

        do {
            let now = Calendar.pet.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
            let (user, household, pet) = try await makeDogFixture(in: store, referenceDate: now)
            _ = try await store.logCareEvent(
                input: CareEventInput(
                    petID: pet.id,
                    householdID: household.id,
                    eventType: .pee,
                    occurredAt: Calendar.pet.date(byAdding: .hour, value: -2, to: now)!,
                    source: .app
                ),
                userID: user.id
            )
            _ = try await store.logCareEvent(
                input: CareEventInput(
                    petID: pet.id,
                    householdID: household.id,
                    eventType: .poo,
                    occurredAt: Calendar.pet.date(byAdding: .hour, value: -3, to: now)!,
                    source: .app
                ),
                userID: user.id
            )

            var peeConfig = try await store.careStatusConfig(for: pet.id, metric: .pee)
            peeConfig.warningMinutes = 60
            peeConfig.criticalMinutes = 90
            peeConfig.notificationsEnabled = false
            try await store.upsertCareStatusConfig(peeConfig)

            var pooConfig = try await store.careStatusConfig(for: pet.id, metric: .poo)
            pooConfig.warningMinutes = 180
            pooConfig.criticalMinutes = 240
            pooConfig.notificationsEnabled = true
            try await store.upsertCareStatusConfig(pooConfig)

            let snapshot = try await store.dashboardSnapshot(for: pet.id, now: now)

            XCTAssertNil(snapshot?.nextPeeCriticalAt)
            XCTAssertNotNil(snapshot?.nextPooCriticalAt)
        } catch {
            try? await store.clearAllLocalData()
            throw error
        }

        try await store.clearAllLocalData()
    }

    func testCareCoverageCRUDValidatesOverlapAndSupportsEndingActivePeriod() async throws {
        let store = PetLocalStore()
        try await store.clearAllLocalData()

        do {
            let referenceDate = Calendar.pet.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
            let (user, household, pet) = try await makeDogFixture(in: store, referenceDate: referenceDate)
            let start = Calendar.pet.date(byAdding: .hour, value: -2, to: referenceDate)!

            let active = try await store.logCareCoverage(
                input: CareCoverageInput(
                    petID: pet.id,
                    householdID: household.id,
                    category: .longWalk,
                    startedAt: start
                ),
                userID: user.id
            )

            let stored = try await store.careCoveragePeriods(for: pet.id)
            XCTAssertEqual(stored.count, 1)
            XCTAssertEqual(stored.first?.id, active.id)

            await assertLocalStoreError(.coverageAlreadyActive) {
                try await store.logCareCoverage(
                    input: CareCoverageInput(
                        petID: pet.id,
                        householdID: household.id,
                        category: .parkVisit,
                        startedAt: Calendar.pet.date(byAdding: .minute, value: 15, to: start)!
                    ),
                    userID: user.id
                )
            }

            let ended = try await store.endActiveCareCoverage(
                for: pet.id,
                endedAt: Calendar.pet.date(byAdding: .minute, value: 90, to: start)!
            )
            XCTAssertEqual(ended.endedAt, Calendar.pet.date(byAdding: .minute, value: 90, to: start))

            await assertLocalStoreError(.coverageOverlapsExisting) {
                try await store.logCareCoverage(
                    input: CareCoverageInput(
                        petID: pet.id,
                        householdID: household.id,
                        category: .withFriend,
                        startedAt: Calendar.pet.date(byAdding: .minute, value: 30, to: start)!,
                        endedAt: Calendar.pet.date(byAdding: .minute, value: 120, to: start)!
                    ),
                    userID: user.id
                )
            }

            await assertLocalStoreError(.coverageRequiresNote) {
                try await store.logCareCoverage(
                    input: CareCoverageInput(
                        petID: pet.id,
                        householdID: household.id,
                        category: .other,
                        startedAt: Calendar.pet.date(byAdding: .minute, value: 120, to: start)!,
                        endedAt: Calendar.pet.date(byAdding: .minute, value: 180, to: start)!,
                        note: "   "
                    ),
                    userID: user.id
                )
            }

            let deleted = try await store.softDeleteCareCoverage(periodID: active.id)
            XCTAssertTrue(deleted.isDeleted)
        } catch {
            try? await store.clearAllLocalData()
            throw error
        }

        try await store.clearAllLocalData()
    }

    func testMetricDrillDownUsesDailyBucketsForSevenDayRange() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!

        let events: [PottyEventRecord] = [
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: calendar.date(byAdding: .hour, value: -2, to: now)!,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: calendar.date(byAdding: .hour, value: -1, to: now)!,
                source: .app
            )
        ]

        let payload = InsightsMetricDrillDownBuilder.build(
            metric: .medianPeeGap,
            events: events,
            coveragePeriods: [],
            snapshot: makeInsightSnapshot(medianPeeIntervalMinutes: 60),
            selectedRangeDays: 7,
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(payload.chartStyle, InsightDrillDownChartStyle.singleLine)
        XCTAssertEqual(payload.bucket, InsightDrillDownBucket.daily)
    }

    func testMetricDrillDownUsesWeeklyBucketsForFourteenDayRange() {
        let payload = InsightsMetricDrillDownBuilder.build(
            metric: .meanPooGap,
            events: [],
            coveragePeriods: [],
            snapshot: makeInsightSnapshot(averagePooIntervalMinutes: 240),
            selectedRangeDays: 14,
            now: Date(),
            calendar: .pet
        )

        XCTAssertEqual(payload.chartStyle, InsightDrillDownChartStyle.singleLine)
        XCTAssertEqual(payload.bucket, InsightDrillDownBucket.weekly)
    }

    func testMetricDrillDownBuildsDualSeriesForDailyFrequency() {
        let payload = InsightsMetricDrillDownBuilder.build(
            metric: .dailyFrequency,
            events: [],
            coveragePeriods: [],
            snapshot: makeInsightSnapshot(averagePeesPerDay: 3.0, averagePoosPerDay: 1.0),
            selectedRangeDays: 30,
            now: Date(),
            calendar: .pet
        )

        XCTAssertEqual(payload.chartStyle, InsightDrillDownChartStyle.dualLine)
        XCTAssertEqual(payload.series.count, 2)
    }

    func testMetricDrillDownBuildsGroupedBarsForAccidentRiskWindow() {
        let payload = InsightsMetricDrillDownBuilder.build(
            metric: .accidentRiskWindow,
            events: [],
            coveragePeriods: [],
            snapshot: makeInsightSnapshot(
                totals: DailyCounts(pee: 0, poo: 0, accident: 0),
                accidentLikelyDaypart: nil
            ),
            selectedRangeDays: 7,
            now: Date(),
            calendar: .pet
        )

        XCTAssertEqual(payload.chartStyle, InsightDrillDownChartStyle.groupedBars)
        XCTAssertEqual(payload.series.count, 4)
        XCTAssertEqual(payload.headlineValue, "No accident pattern")
    }

    func testSyncBackoffCapsAtMax() {
        let delay = SyncBackoff.delay(forAttempt: 50)
        XCTAssertEqual(delay, AppConstants.eventRetryMaxSeconds)
    }

    func testElapsedTextUsesMinutesHoursAndDays() {
        XCTAssertEqual(WidgetSupport.elapsedText(fromMinutes: 42), "42m")
        XCTAssertEqual(WidgetSupport.elapsedText(fromMinutes: 90), "1h 30m")
        XCTAssertEqual(WidgetSupport.elapsedText(fromMinutes: 1700), "1d 04hr")
    }

    func testStatusThresholdsNormalizeCriticalAboveWarning() {
        let config = CareStatusConfig(
            petID: UUID(),
            metricKey: .pee,
            warningMinutes: 80,
            criticalMinutes: 60
        )
        let normalized = config.thresholds

        XCTAssertEqual(normalized.warningMinutes, 80)
        XCTAssertEqual(normalized.criticalMinutes, 85)
    }

    func testAccidentStreak_NoEvents_IsEmpty() {
        let snapshot = AccidentStreakEngine.snapshot(events: [], petID: UUID(), now: .now)

        XCTAssertFalse(snapshot.hasData)
        XCTAssertEqual(snapshot.streakDisplayText, "--")
        XCTAssertEqual(snapshot.currentTier, .starter)
        XCTAssertEqual(snapshot.nextMilestoneDays, 1)
    }

    func testAccidentStreak_UsesEarliestEventWhenNoAccidents() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let now = Date()
        let earliest = Calendar.pet.date(byAdding: .day, value: -2, to: now)!

        let events: [PottyEventRecord] = [
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: earliest,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .poo,
                occurredAt: Calendar.pet.date(byAdding: .hour, value: -12, to: now)!,
                source: .app
            )
        ]

        let snapshot = AccidentStreakEngine.snapshot(events: events, petID: petID, now: now)

        XCTAssertTrue(snapshot.hasData)
        XCTAssertEqual(snapshot.currentTier, .bronze)
        XCTAssertEqual(snapshot.currentMilestoneDays, 1)
        XCTAssertEqual(snapshot.nextMilestoneDays, 3)
        XCTAssertGreaterThanOrEqual(snapshot.progressToNextMilestone, 0.0)
        XCTAssertLessThan(snapshot.progressToNextMilestone, 1.0)
    }

    func testAccidentStreak_UsesLatestAccidentAndResetsImmediately() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let now = Date()
        let recentAccident = Calendar.pet.date(byAdding: .minute, value: -10, to: now)!

        let events: [PottyEventRecord] = [
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .pee,
                occurredAt: Calendar.pet.date(byAdding: .day, value: -4, to: now)!,
                source: .app
            ),
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .accident,
                occurredAt: recentAccident,
                source: .app
            )
        ]

        let snapshot = AccidentStreakEngine.snapshot(events: events, petID: petID, now: now)

        XCTAssertTrue(snapshot.hasData)
        XCTAssertEqual(snapshot.currentTier, .starter)
        XCTAssertNil(snapshot.currentMilestoneDays)
        XCTAssertEqual(snapshot.nextMilestoneDays, 1)
        XCTAssertEqual(snapshot.streakMinutes, 10)
    }

    func testAccidentStreak_DiamondTierAtThirtyDays() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let now = Date()

        let events: [PottyEventRecord] = [
            PottyEventRecord(
                petID: petID,
                householdID: householdID,
                createdByUserID: userID,
                eventType: .accident,
                occurredAt: Calendar.pet.date(byAdding: .day, value: -31, to: now)!,
                source: .app
            )
        ]

        let snapshot = AccidentStreakEngine.snapshot(events: events, petID: petID, now: now)

        XCTAssertTrue(snapshot.hasData)
        XCTAssertEqual(snapshot.currentTier, .diamond)
        XCTAssertEqual(snapshot.currentMilestoneDays, 30)
        XCTAssertNil(snapshot.nextMilestoneDays)
        XCTAssertEqual(snapshot.progressToNextMilestone, 1.0)
    }

    func testAccidentTierAnalyticsTracksBestLevelMostTimeAndTierHistory() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        let end = calendar.date(byAdding: .day, value: 10, to: start)!

        let events = [
            makeCareEvent(
                petID: petID,
                householdID: householdID,
                userID: userID,
                type: .pee,
                occurredAt: start
            )
        ]

        let analytics = AccidentStreakEngine.analytics(
            events: events,
            petID: petID,
            range: DateInterval(start: start, end: end),
            calendar: calendar
        )

        XCTAssertEqual(analytics.bestTier, .gold)
        XCTAssertEqual(analytics.mostTimeSpentTier?.tier, .silver)
        XCTAssertEqual(analytics.mostTimeSpentTier?.minutes, 4 * 24 * 60)
        XCTAssertEqual(analytics.tierHistory.map(\.tier), [.starter, .bronze, .silver, .gold])
        XCTAssertEqual(analytics.tierHistory.map(\.minutes), [1, 2, 4, 3].map { $0 * 24 * 60 })
        XCTAssertEqual(analytics.tierHistory.map(\.reachedCount), [1, 1, 1, 1])
        XCTAssertEqual(analytics.currentAverageScore ?? 0, 2.9, accuracy: 0.01)
        XCTAssertEqual(analytics.trend.count, 10)
    }

    func testAccidentTierAnalyticsComputesImprovementAgainstPreviousWindow() {
        let petID = UUID()
        let householdID = UUID()
        let userID = UUID()
        let calendar = Calendar.pet
        let earliest = calendar.date(from: DateComponents(year: 2026, month: 2, day: 20))!
        let accident = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!
        let currentStart = calendar.date(from: DateComponents(year: 2026, month: 3, day: 5))!
        let currentEnd = calendar.date(byAdding: .day, value: 5, to: currentStart)!

        let events = [
            makeCareEvent(
                petID: petID,
                householdID: householdID,
                userID: userID,
                type: .pee,
                occurredAt: earliest
            ),
            makeCareEvent(
                petID: petID,
                householdID: householdID,
                userID: userID,
                type: .accident,
                occurredAt: accident
            )
        ]

        let analytics = AccidentStreakEngine.analytics(
            events: events,
            petID: petID,
            range: DateInterval(start: currentStart, end: currentEnd),
            calendar: calendar
        )

        XCTAssertEqual(analytics.bestTier, .gold)
        XCTAssertEqual(analytics.currentAverageScore ?? 0, 3.2, accuracy: 0.01)
        XCTAssertEqual(analytics.previousAverageScore ?? 0, 2.6, accuracy: 0.01)
        XCTAssertEqual(analytics.scoreDelta ?? 0, 0.6, accuracy: 0.01)
        XCTAssertGreaterThan(analytics.scoreDelta ?? 0, 0)
    }

    private func makeInsightSnapshot(
        totals: DailyCounts = DailyCounts(),
        averagePeeIntervalMinutes: Int? = nil,
        averagePooIntervalMinutes: Int? = nil,
        averageLitterCleanIntervalMinutes: Int? = nil,
        medianPeeIntervalMinutes: Int? = nil,
        medianPooIntervalMinutes: Int? = nil,
        medianLitterCleanIntervalMinutes: Int? = nil,
        averagePeesPerDay: Double? = 0,
        averagePoosPerDay: Double? = 0,
        averageLitterCleansPerDay: Double? = 0,
        accidentLikelyDaypart: AccidentDaypartInsight? = nil,
        weeklyAccidentStats: [WeeklyAccidentStat] = [],
        coverageMinutes: Int = 0,
        equivalentTrackedDays: Double = 0,
        coverageCategoryBreakdown: [CoverageCategorySummary] = [],
        coverageTrend: [CoverageTrendPoint] = [],
        bestAccidentTier: AccidentStreakTier? = nil,
        mostTimeSpentAccidentTier: AccidentTierDurationSummary? = nil,
        accidentTierHistory: [AccidentTierDurationSummary] = [],
        accidentTierTrend: [AccidentTierTrendPoint] = [],
        accidentTierAverageScore: Double? = nil,
        previousAccidentTierAverageScore: Double? = nil,
        accidentTierScoreDelta: Double? = nil
    ) -> InsightSnapshot {
        InsightSnapshot(
            totals: totals,
            averagePeeIntervalMinutes: averagePeeIntervalMinutes,
            averagePooIntervalMinutes: averagePooIntervalMinutes,
            averageLitterCleanIntervalMinutes: averageLitterCleanIntervalMinutes,
            medianPeeIntervalMinutes: medianPeeIntervalMinutes,
            medianPooIntervalMinutes: medianPooIntervalMinutes,
            medianLitterCleanIntervalMinutes: medianLitterCleanIntervalMinutes,
            averagePeesPerDay: averagePeesPerDay,
            averagePoosPerDay: averagePoosPerDay,
            averageLitterCleansPerDay: averageLitterCleansPerDay,
            longestGapMinutes: nil,
            accidentLikelyDaypart: accidentLikelyDaypart,
            weeklyAccidentStats: weeklyAccidentStats,
            trendPoints: [],
            dailyPeeTrend: [],
            dailyPooTrend: [],
            dailyLitterCleanTrend: [],
            accidentTrend: [],
            coverageMinutes: coverageMinutes,
            equivalentTrackedDays: equivalentTrackedDays,
            coverageCategoryBreakdown: coverageCategoryBreakdown,
            coverageTrend: coverageTrend,
            bestAccidentTier: bestAccidentTier,
            mostTimeSpentAccidentTier: mostTimeSpentAccidentTier,
            accidentTierHistory: accidentTierHistory,
            accidentTierTrend: accidentTierTrend,
            accidentTierAverageScore: accidentTierAverageScore,
            previousAccidentTierAverageScore: previousAccidentTierAverageScore,
            accidentTierScoreDelta: accidentTierScoreDelta
        )
    }

    private func makeCareEvent(
        petID: UUID,
        householdID: UUID,
        userID: UUID,
        type: CareEventType,
        occurredAt: Date
    ) -> CareEventRecord {
        CareEventRecord(
            petID: petID,
            householdID: householdID,
            createdByUserID: userID,
            eventType: type,
            occurredAt: occurredAt,
            source: .app
        )
    }

    private func makeCoveragePeriod(
        petID: UUID,
        householdID: UUID,
        userID: UUID,
        category: CareCoverageCategory,
        startedAt: Date,
        endedAt: Date?,
        note: String = ""
    ) -> CareCoveragePeriod {
        CareCoveragePeriod(
            petID: petID,
            householdID: householdID,
            createdByUserID: userID,
            category: category,
            startedAt: startedAt,
            endedAt: endedAt,
            note: note
        )
    }

    private func makeDogFixture(
        in store: PetLocalStore,
        referenceDate: Date
    ) async throws -> (UserProfile, Household, PetProfile) {
        let user = UserProfile(id: UUID(), email: "tester@example.com", displayName: "Tester")
        try await store.storeUser(user)
        let birthDate = Calendar.pet.date(byAdding: .weekOfYear, value: -20, to: referenceDate) ?? referenceDate
        let (household, pet) = try await store.createHouseholdWithPet(
            householdName: "Test Home",
            petName: "Buddy",
            birthDate: birthDate,
            sex: .male,
            species: .dog,
            breed: "Test Breed",
            weightKg: 12
        )
        return (user, household, pet)
    }

    private func assertLocalStoreError<T>(
        _ expected: LocalStoreError,
        file: StaticString = #filePath,
        line: UInt = #line,
        operation: () async throws -> T
    ) async {
        do {
            _ = try await operation()
            XCTFail("Expected LocalStoreError \(expected)", file: file, line: line)
        } catch let error as LocalStoreError {
            XCTAssertEqual(error.errorDescription, expected.errorDescription, file: file, line: line)
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }

    private func makeWeeklyAccidentStat(
        accidentCount: Int,
        delta: Int?,
        direction: WeeklyTrendDirection
    ) -> WeeklyAccidentStat {
        WeeklyAccidentStat(
            weekStart: Date(),
            weekEnd: Date(),
            accidentCount: accidentCount,
            accidentsPerDay: Double(accidentCount) / 7.0,
            deltaFromPreviousWeek: delta,
            trendDirection: direction
        )
    }
}

private final class MockAuthService: AuthServicing {
    var storedSession: AuthSession?
    var refreshedSession: AuthSession?

    init(session: AuthSession?) {
        self.storedSession = session
    }

    func restoreSession() async throws -> AuthSession? {
        storedSession
    }

    func refreshSession(afterUnauthorized currentSession: AuthSession?) async throws -> AuthSession? {
        if let refreshedSession {
            storedSession = refreshedSession
            return refreshedSession
        }
        return storedSession
    }

    func signUp(email: String, password: String, displayName: String) async throws -> AuthSession {
        let session = AuthSession(
            userID: UUID(),
            email: email,
            displayName: displayName,
            accessToken: "local-dev-token",
            refreshToken: nil,
            expiresAt: nil
        )
        storedSession = session
        return session
    }

    func signIn(email: String, password: String) async throws -> AuthSession {
        let session = AuthSession(
            userID: UUID(),
            email: email,
            displayName: email,
            accessToken: "local-dev-token",
            refreshToken: nil,
            expiresAt: nil
        )
        storedSession = session
        return session
    }

    func signInWithApple(idToken: String, nonce: String?, displayName: String?) async throws -> AuthSession {
        let session = AuthSession(
            userID: UUID(),
            email: "apple@example.com",
            displayName: displayName ?? "Pet Owner",
            accessToken: "local-dev-token",
            refreshToken: nil,
            expiresAt: nil
        )
        storedSession = session
        return session
    }

    func updateStoredSessionDisplayName(_ displayName: String, currentSession: AuthSession?) async throws -> AuthSession? {
        let baseSession = currentSession ?? storedSession
        guard let baseSession else { return nil }
        let updatedSession = AuthSession(
            userID: baseSession.userID,
            email: baseSession.email,
            displayName: displayName,
            accessToken: baseSession.accessToken,
            refreshToken: baseSession.refreshToken,
            expiresAt: baseSession.expiresAt
        )
        storedSession = updatedSession
        return updatedSession
    }

    func signOut(currentAccessToken: String?) async {
        storedSession = nil
    }
}
