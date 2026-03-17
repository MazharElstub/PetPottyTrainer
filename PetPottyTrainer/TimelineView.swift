import SwiftUI

struct TimelineView: View {
    @EnvironmentObject private var appState: AppState

    @State private var filter: EventFilter = .all
    @State private var editingEvent: CareEventRecord?
    @State private var editingCoverage: CareCoveragePeriod?
    @State private var addSheet: TimelineAddDestination?
    @State private var selectedDay: Date = Date().startOfDay(using: .pet)
    @State private var viewedPetID: UUID?
    @State private var showingDayPicker = false

    enum EventFilter: String, CaseIterable {
        case all = "All"
        case away = "Away"
        case pee = "Pee"
        case poo = "Poo"
        case accident = "Accident"
        case litterClean = "Litter Clean"

        var eventType: CareEventType? {
            switch self {
            case .all, .away:
                return nil
            case .pee:
                return .pee
            case .poo:
                return .poo
            case .accident:
                return .accident
            case .litterClean:
                return .litterClean
            }
        }

        func includes(_ event: CareEventRecord) -> Bool {
            switch self {
            case .all:
                return true
            case .away:
                return false
            case .pee:
                return event.eventType == .pee
            case .poo:
                return event.eventType == .poo
            case .accident:
                return event.eventType == .accident
            case .litterClean:
                return event.eventType == .litterClean
            }
        }

        func includes(_ coverage: CareCoveragePeriod) -> Bool {
            switch self {
            case .all, .away:
                return true
            case .pee, .poo, .accident, .litterClean:
                return false
            }
        }
    }

    private enum TimelineAddDestination: String, Identifiable, CaseIterable {
        case event
        case toiletBreak
        case litterClean

        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            Color.appPageBackground
                .ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        petSelectorCard
                        if viewedPet?.careCapabilities.supportsCoverageTracking == true {
                            filterBar
                        }
                        if isCatTimeline {
                            catHistorySection
                        } else {
                            selectedDayTrackCard(scrollProxy: proxy)
                            selectedDayEventSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
                }
            }
        }
        .navigationTitle("Timeline")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingEvent) { event in
            EditEventSheet(event: event, allowedTypes: allowedEventTypes) { type, occurredAt, note in
                Task {
                    await appState.updateEvent(event, newType: type, occurredAt: occurredAt, note: note)
                }
            } onDelete: {
                Task {
                    await appState.deleteEvent(event)
                }
            }
        }
        .sheet(item: $editingCoverage) { coverage in
            if let pet = viewedPet {
                CoverageEditorSheet(
                    pet: pet,
                    existingPeriod: coverage,
                    onSave: { category, startedAt, endedAt, note in
                        Task {
                            await appState.updateCoverage(
                                coverage,
                                category: category,
                                startedAt: startedAt,
                                endedAt: endedAt,
                                note: note
                            )
                        }
                    },
                    onDelete: {
                        Task {
                            await appState.deleteCoverage(coverage)
                        }
                    }
                )
            }
        }
        .sheet(item: $addSheet) { destination in
            switch destination {
            case .event:
                TimelineCoverageEntrySheet(
                    pets: coverageEligiblePets,
                    initialPetID: preferredPetID(for: coverageEligiblePets)
                ) { petID, category, startedAt, endedAt, note in
                    Task {
                        await appState.logCoverage(
                            category: category,
                            for: petID,
                            startedAt: startedAt,
                            endedAt: endedAt,
                            note: note
                        )
                    }
                }
            case .toiletBreak:
                TimelineEventEntrySheet(
                    title: "Add Toilet Break",
                    pets: toiletBreakEligiblePets,
                    initialPetID: preferredPetID(for: toiletBreakEligiblePets),
                    allowedTypes: { pet in
                        pet.careCapabilities.timelineEventTypes.filter { [.pee, .poo, .accident].contains($0) }
                    }
                ) { petID, eventType, occurredAt, note in
                    Task {
                        await appState.logEvent(
                            type: eventType,
                            for: petID,
                            occurredAt: occurredAt,
                            note: note
                        )
                    }
                }
            case .litterClean:
                TimelineEventEntrySheet(
                    title: "Add Litter Clean",
                    pets: litterCleanEligiblePets,
                    initialPetID: preferredPetID(for: litterCleanEligiblePets),
                    fixedType: .litterClean,
                    allowedTypes: { _ in [.litterClean] }
                ) { petID, eventType, occurredAt, note in
                    Task {
                        await appState.logEvent(
                            type: eventType,
                            for: petID,
                            occurredAt: occurredAt,
                            note: note
                        )
                    }
                }
            }
        }
        .sheet(isPresented: $showingDayPicker) {
            TimelineDayPickerSheet(selectedDay: $selectedDay, maxDate: todayStart)
        }
        .toolbar {
            if !availableAddDestinations.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if availableAddDestinations.contains(.event) {
                            Button {
                                addSheet = .event
                            } label: {
                                Label("Event", systemImage: "figure.walk")
                            }
                        }

                        if availableAddDestinations.contains(.toiletBreak) {
                            Button {
                                addSheet = .toiletBreak
                            } label: {
                                Label("Toilet Break", systemImage: CareEventType.pee.systemImage)
                            }
                        }

                        if availableAddDestinations.contains(.litterClean) {
                            Button {
                                addSheet = .litterClean
                            } label: {
                                Label("Litter Clean", systemImage: CareEventType.litterClean.systemImage)
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .onAppear {
            selectedDay = todayStart
            if viewedPetID == nil {
                viewedPetID = appState.selectedPet?.id
            }
        }
        .onChange(of: appState.selectedPet?.id) { _, newValue in
            if viewedPet == nil {
                viewedPetID = newValue
            }
            if !availableFilters.contains(filter) {
                filter = .all
            }
        }
    }

    private var todayStart: Date {
        Date().startOfDay(using: .pet)
    }

    private var viewedPet: PetProfile? {
        appState.pet(for: viewedPetID)
    }

    private var isCatTimeline: Bool {
        viewedPet?.species == .cat
    }

    private var filteredEvents: [CareEventRecord] {
        appState.events(for: viewedPet?.id).filter(filter.includes)
    }

    private var filteredCoveragePeriods: [CareCoveragePeriod] {
        appState.coveragePeriods(for: viewedPet?.id).filter(filter.includes)
    }

    private var allowedEventTypes: [CareEventType] {
        viewedPet?.careCapabilities.timelineEventTypes ?? []
    }

    private var availableFilters: [EventFilter] {
        var filters: [EventFilter] = [.all]
        if viewedPet?.careCapabilities.supportsCoverageTracking == true {
            filters.append(.away)
        }
        let typeFilters = allowedEventTypes.compactMap { type -> EventFilter? in
            switch type {
            case .pee:
                return .pee
            case .poo:
                return .poo
            case .accident:
                return .accident
            case .litterClean:
                return .litterClean
            }
        }
        return filters + typeFilters
    }

    private var coverageEligiblePets: [PetProfile] {
        appState.pets.filter(\.careCapabilities.supportsCoverageTracking)
    }

    private var toiletBreakEligiblePets: [PetProfile] {
        appState.pets.filter { pet in
            pet.careCapabilities.timelineEventTypes.contains { [.pee, .poo, .accident].contains($0) }
        }
    }

    private var litterCleanEligiblePets: [PetProfile] {
        appState.pets.filter { $0.careCapabilities.timelineEventTypes.contains(.litterClean) }
    }

    private var availableAddDestinations: [TimelineAddDestination] {
        var destinations: [TimelineAddDestination] = []
        if !coverageEligiblePets.isEmpty {
            destinations.append(.event)
        }
        if !toiletBreakEligiblePets.isEmpty {
            destinations.append(.toiletBreak)
        }
        if !litterCleanEligiblePets.isEmpty {
            destinations.append(.litterClean)
        }
        return destinations
    }

    private func preferredPetID(for pets: [PetProfile]) -> UUID? {
        if let viewedPet, pets.contains(where: { $0.id == viewedPet.id }) {
            return viewedPet.id
        }
        if let selectedPet = appState.selectedPet, pets.contains(where: { $0.id == selectedPet.id }) {
            return selectedPet.id
        }
        return pets.first?.id
    }

    private var petSelectorCard: some View {
        HStack {
            Spacer(minLength: 0)

            Menu {
                ForEach(appState.pets, id: \.id) { pet in
                    Button {
                        viewedPetID = pet.id
                        filter = .all
                        selectedDay = todayStart
                    } label: {
                        Text(pet.name)
                    }
                }
            } label: {
                CenteredPetSelectorLabel(pet: viewedPet)
            }
            .disabled(appState.pets.isEmpty)

            Spacer(minLength: 0)
        }
    }

    private var selectedDayData: TimelineDayViewData {
        TimelineViewDataBuilder.dayData(events: filteredEvents, for: selectedDay)
    }

    private var selectedDayCoveragePeriods: [CareCoveragePeriod] {
        let dayInterval = DateInterval(
            start: selectedDay.startOfDay(using: .pet),
            end: Calendar.pet.date(byAdding: .day, value: 1, to: selectedDay.startOfDay(using: .pet)) ?? selectedDay.addingTimeInterval(86400)
        )
        return filteredCoveragePeriods
            .filter { CareCoverageEngine.clip(period: $0, to: dayInterval, now: .now) != nil }
            .sorted { $0.startedAt > $1.startedAt }
    }

    private var selectedDayTimelineItems: [TimelineListItem] {
        (selectedDayData.events.map { TimelineListItem.event($0) } +
         selectedDayCoveragePeriods.map { TimelineListItem.coverage($0) })
            .sorted { $0.sortDate > $1.sortDate }
    }

    private var selectedDayVisibleItemCount: Int {
        selectedDayTimelineItems.count
    }

    private var recentCatDaySummaries: [CatTimelineDaySummary] {
        TimelineViewDataBuilder.recentDayStarts(referenceDate: .now)
            .map { dayStart in
                let events = filteredEvents
                    .filter { Calendar.pet.isDate($0.occurredAt, inSameDayAs: dayStart) }
                    .sorted { $0.occurredAt > $1.occurredAt }
                return CatTimelineDaySummary(dayStart: dayStart, events: events)
            }
    }

    private var visibleDogTrackTypes: [CareEventType] {
        allowedEventTypes.filter { type in
            type != .accident || (viewedPet?.showsAccidentTimeline ?? true)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableFilters, id: \.self) { item in
                    Button {
                        filter = item
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(filter == item ? Color.accentColor : Color.appCardBackground)
                            )
                            .foregroundStyle(filter == item ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func selectedDayTrackCard(scrollProxy: ScrollViewProxy) -> some View {
        SwiftUI.TimelineView(PeriodicTimelineSchedule(from: .now, by: 60)) { context in
            let currentTimeMarker = Calendar.pet.isDate(selectedDayData.dayStart, inSameDayAs: context.date) ? context.date : nil

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Button {
                            showingDayPicker = true
                        } label: {
                            HStack(spacing: 6) {
                                Text(dayPickerTitle(for: selectedDayData.dayStart))
                                    .font(.headline.weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)

                        Text(dayPickerSubtitle(for: selectedDayData.dayStart))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    Text("\(selectedDayVisibleItemCount)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.appNeutralPanelBackground))
                }

                if selectedDayVisibleItemCount == 0 {
                    Text("No timeline items logged yet for this day.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if viewedPet?.careCapabilities.supportsCoverageTracking == true && (filter == .all || filter == .away) {
                    CoverageTimelineTrackRow(
                        dayStart: selectedDayData.dayStart,
                        periods: selectedDayCoveragePeriods,
                        currentTime: currentTimeMarker
                    ) { coverageID in
                        if let period = selectedDayCoveragePeriods.first(where: { $0.id == coverageID }) {
                            editingCoverage = period
                            withAnimation(.easeInOut(duration: 0.24)) {
                                scrollProxy.scrollTo(coverageID, anchor: .center)
                            }
                        }
                    }
                }

                ForEach(visibleDogTrackTypes, id: \.self) { eventType in
                    DogTimelineTrackRow(
                        eventType: eventType,
                        events: selectedDayData.events.filter { $0.eventType == eventType },
                        currentTime: currentTimeMarker
                    ) { eventID in
                        withAnimation(.easeInOut(duration: 0.24)) {
                            scrollProxy.scrollTo(eventID, anchor: .center)
                        }
                    }
                }

                TimelineAxisLabels()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.appCardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.black.opacity(0.04), lineWidth: 1)
            )
        }
    }

    private var selectedDayEventSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Events")
                    .font(.headline.weight(.semibold))

                Spacer()

                Text("\(selectedDayVisibleItemCount)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.appNeutralPanelBackground))
            }

            if selectedDayTimelineItems.isEmpty {
                Text("No timeline items logged yet for this day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(selectedDayTimelineItems, id: \.id) { item in
                    switch item {
                    case .event(let event):
                        eventRow(event)
                            .id(event.id)
                    case .coverage(let coverage):
                        coverageRow(coverage)
                            .id(coverage.id)
                    }
                }
            }
        }
    }

    private var catHistorySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Litter History")
                        .font(.headline.weight(.semibold))
                    Text("Past 7 days")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(recentCatDaySummaries.reduce(0) { $0 + $1.events.count }) clean\(recentCatDaySummaries.reduce(0) { $0 + $1.events.count } == 1 ? "" : "s") total")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.appNeutralPanelBackground))
            }

            if recentCatDaySummaries.allSatisfy(\.events.isEmpty) {
                Text("No litter cleans logged this week.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.appCardBackground)
                    )
            }

            VStack(spacing: 0) {
                ForEach(Array(recentCatDaySummaries.enumerated()), id: \.element.id) { index, summary in
                    CatTimelineDayRow(
                        summary: summary,
                        isLast: index == recentCatDaySummaries.count - 1,
                        timeText: timeText(for:),
                        onSelectEvent: { event in
                            editingEvent = event
                        }
                    )
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 1)
        )
    }

    private func eventRow(_ event: CareEventRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                EventTypeBadge(type: event.eventType.displayName)
                if event.syncState == .pending || event.syncState == .failed {
                    Text(event.syncState.rawValue.capitalized)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(event.occurredAt, style: .time)
                    .font(.headline)
            }

            Text("Logged by \(appState.memberDisplayName(for: event.createdByUserID))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if event.syncState == .failed, let syncError = event.lastSyncError, !syncError.isEmpty {
                Text(syncError)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            if !event.note.isEmpty {
                Text(event.note)
                    .font(.subheadline)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            editingEvent = event
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                Task {
                    await appState.deleteEvent(event)
                }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func coverageRow(_ coverage: CareCoveragePeriod) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                CoverageCategoryBadge(category: coverage.category)

                if coverage.endedAt == nil {
                    Text("Away now")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(coverageDurationText(for: coverage))
                    .font(.headline)
                    .foregroundStyle(coverage.category.tintColor)
            }

            Text(coverageTimeRangeText(for: coverage))
                .font(.subheadline.weight(.semibold))

            Text("Logged by \(appState.memberDisplayName(for: coverage.createdByUserID))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if !coverage.note.isEmpty {
                Text(coverage.note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(coverage.category.softBackgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(coverage.category.tintColor.opacity(0.15), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            editingCoverage = coverage
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                Task {
                    await appState.deleteCoverage(coverage)
                }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func dayTitle(for day: Date) -> String {
        let calendar = Calendar.pet
        if calendar.isDateInToday(day) {
            return "Today"
        }
        if calendar.isDateInYesterday(day) {
            return "Yesterday"
        }
        return day.formatted(date: .abbreviated, time: .omitted)
    }

    private func daySubtitle(for day: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "EEEE"
        return formatter.string(from: day)
    }

    private func dayPickerTitle(for day: Date) -> String {
        let calendar = Calendar.pet
        if calendar.isDateInToday(day) {
            return "Today"
        }
        return day.formatted(date: .abbreviated, time: .omitted)
    }

    private func dayPickerSubtitle(for day: Date) -> String {
        day.formatted(.dateTime.weekday(.wide))
    }

    private func timeText(for date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

private enum TimelineListItem: Identifiable, Hashable {
    case event(CareEventRecord)
    case coverage(CareCoveragePeriod)

    var id: UUID {
        switch self {
        case .event(let event):
            return event.id
        case .coverage(let coverage):
            return coverage.id
        }
    }

    var sortDate: Date {
        switch self {
        case .event(let event):
            return event.occurredAt
        case .coverage(let coverage):
            return coverage.startedAt
        }
    }
}

struct TimelineDayViewData: Hashable {
    let dayStart: Date
    let events: [CareEventRecord]
    let count: Int
}

enum TimelineViewDataBuilder {
    static func recentDayStarts(referenceDate: Date = .now, count: Int = 7, calendar: Calendar = .pet) -> [Date] {
        let today = referenceDate.startOfDay(using: calendar)
        return (0..<count).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today)
        }
    }

    static func dayData(events: [CareEventRecord], for dayStart: Date, calendar: Calendar = .pet) -> TimelineDayViewData {
        let dayEvents = events
            .filter { calendar.isDate($0.occurredAt, inSameDayAs: dayStart) }
            .sorted { $0.occurredAt > $1.occurredAt }

        return TimelineDayViewData(
            dayStart: dayStart,
            events: dayEvents,
            count: dayEvents.count
        )
    }
}

private struct CatTimelineDaySummary: Identifiable {
    let dayStart: Date
    let events: [CareEventRecord]

    var id: Date { dayStart }
}

private struct CatTimelineDayRow: View {
    let summary: CatTimelineDaySummary
    let isLast: Bool
    let timeText: (Date) -> String
    let onSelectEvent: (CareEventRecord) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.dayStart.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(summary.dayStart.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .frame(width: 68, alignment: .leading)

            VStack(spacing: 0) {
                Circle()
                    .fill(summary.events.isEmpty ? Color.appNeutralPanelBackground : Color.green)
                    .frame(width: 12, height: 12)
                    .overlay(
                        Circle()
                            .stroke(summary.events.isEmpty ? Color.black.opacity(0.06) : Color.green.opacity(0.25), lineWidth: 1)
                    )
                    .padding(.top, 6)

                if !isLast {
                    Rectangle()
                        .fill(summary.events.isEmpty ? Color.appNeutralPanelBackground : Color.green.opacity(0.22))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .padding(.top, 6)
                }
            }
            .frame(width: 14)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    if summary.events.isEmpty {
                        Text("No clean logged")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 8) {
                            ForEach(summary.events, id: \.id) { event in
                                Button {
                                    onSelectEvent(event)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: CareEventType.litterClean.systemImage)
                                            .font(.caption2.weight(.bold))
                                        Text(timeText(event.occurredAt))
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .foregroundStyle(Color.green)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(Color.green.opacity(0.10))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    Text("\(summary.events.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.appNeutralPanelBackground)
                        )
                }

                if let firstNote = summary.events.first(where: { !$0.note.isEmpty })?.note {
                    Text(firstNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 12)
    }
}

private struct CoverageTimelineTrackRow: View {
    let dayStart: Date
    let periods: [CareCoveragePeriod]
    let currentTime: Date?
    let onSelectCoverage: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Away / Care")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Text("\(periods.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            CoverageTimelineTrackBar(
                dayStart: dayStart,
                periods: periods,
                currentTime: currentTime,
                onSelectCoverage: onSelectCoverage
            )
        }
    }
}

private struct CoverageTimelineTrackBar: View {
    let dayStart: Date
    let periods: [CareCoveragePeriod]
    let currentTime: Date?
    let onSelectCoverage: (UUID) -> Void

    private let timelineMinutes = 1439.0
    private let currentTimeMarkerWidth: CGFloat = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                let size = geometry.size
                let dayEnd = Calendar.pet.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
                let dayInterval = DateInterval(start: dayStart, end: dayEnd)

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.appNeutralPanelBackground)

                    ForEach([360.0, 720.0, 1080.0], id: \.self) { minute in
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(Color.black.opacity(0.08))
                            .frame(width: 1, height: size.height)
                            .position(
                                x: max(0, min(size.width, size.width * (minute / timelineMinutes))),
                                y: size.height / 2
                            )
                    }

                    if let currentTime {
                        TimelineCurrentTimeMarker(height: size.height + 8)
                            .frame(width: currentTimeMarkerWidth, height: size.height + 8)
                            .position(
                                x: minutePosition(for: currentTime, width: size.width, markerWidth: currentTimeMarkerWidth),
                                y: size.height / 2
                            )
                            .allowsHitTesting(false)
                    }

                    ForEach(periods, id: \.id) { period in
                        if let clipped = CareCoverageEngine.clip(period: period, to: dayInterval) {
                            Button {
                                onSelectCoverage(period.id)
                            } label: {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(period.category.tintColor)
                                    .frame(
                                        width: max(8, segmentWidth(start: clipped.start, end: clipped.end, width: size.width)),
                                        height: size.height + 4
                                    )
                            }
                            .buttonStyle(.plain)
                            .position(
                                x: segmentMidpoint(start: clipped.start, end: clipped.end, width: size.width),
                                y: size.height / 2
                            )
                            .accessibilityLabel("\(period.category.displayName) from \(coverageTimeRangeText(for: period))")
                        }
                    }
                }
            }
            .frame(height: 26)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func minutePosition(for date: Date, width: CGFloat, markerWidth: CGFloat) -> CGFloat {
        let elapsedMinutes = min(timelineMinutes, max(0, date.timeIntervalSince(dayStart) / 60))
        let rawPosition = width * (elapsedMinutes / timelineMinutes)
        return min(max(rawPosition, markerWidth / 2), max(markerWidth / 2, width - markerWidth / 2))
    }

    private func segmentWidth(start: Date, end: Date, width: CGFloat) -> CGFloat {
        let startX = minutePosition(for: start, width: width, markerWidth: 0)
        let endX = minutePosition(for: end, width: width, markerWidth: 0)
        return max(0, endX - startX)
    }

    private func segmentMidpoint(start: Date, end: Date, width: CGFloat) -> CGFloat {
        let startX = minutePosition(for: start, width: width, markerWidth: 0)
        let endX = minutePosition(for: end, width: width, markerWidth: 0)
        return startX + max(4, endX - startX) / 2
    }
}

private struct DogTimelineTrackRow: View {
    let eventType: CareEventType
    let events: [CareEventRecord]
    let currentTime: Date?
    let onSelectEvent: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(eventType.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(eventType.timelineColor)

                Spacer()

                Text("\(events.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            DogTimelineTrackBar(
                eventType: eventType,
                events: events,
                currentTime: currentTime,
                onSelectEvent: onSelectEvent
            )
        }
    }
}

private struct DogTimelineTrackBar: View {
    let eventType: CareEventType
    let events: [CareEventRecord]
    let currentTime: Date?
    let onSelectEvent: (UUID) -> Void

    private let timelineMinutes = 1439.0
    private let markerWidth: CGFloat = 5
    private let currentTimeMarkerWidth: CGFloat = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                let size = geometry.size

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.appNeutralPanelBackground)

                    ForEach([360.0, 720.0, 1080.0], id: \.self) { minute in
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(Color.black.opacity(0.08))
                            .frame(width: 1, height: size.height)
                            .position(
                                x: max(0, min(size.width, size.width * (minute / timelineMinutes))),
                                y: size.height / 2
                            )
                    }

                    if let currentTime {
                        TimelineCurrentTimeMarker(height: size.height + 8)
                            .frame(width: currentTimeMarkerWidth, height: size.height + 8)
                            .position(
                                x: markerX(for: currentTime, width: size.width, markerWidth: currentTimeMarkerWidth),
                                y: size.height / 2
                            )
                            .allowsHitTesting(false)
                    }

                    ForEach(events, id: \.id) { event in
                        Button {
                            onSelectEvent(event.id)
                        } label: {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(eventType.timelineColor)
                                .frame(width: markerWidth, height: size.height + 6)
                        }
                        .buttonStyle(.plain)
                        .position(
                            x: markerX(for: event.occurredAt, width: size.width, markerWidth: markerWidth),
                            y: size.height / 2
                        )
                        .accessibilityLabel("\(eventType.displayName) at \(event.occurredAt.formatted(date: .omitted, time: .shortened))")
                    }
                }
            }
            .frame(height: 26)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func markerX(for date: Date, width: CGFloat, markerWidth: CGFloat) -> CGFloat {
        let components = Calendar.pet.dateComponents([.hour, .minute], from: date)
        let hour = Double(components.hour ?? 0)
        let minute = Double(components.minute ?? 0)
        let elapsedMinutes = min(timelineMinutes, max(0, hour * 60 + minute))
        let rawPosition = width * (elapsedMinutes / timelineMinutes)
        return min(max(rawPosition, markerWidth / 2), max(markerWidth / 2, width - markerWidth / 2))
    }

}

private struct TimelineCurrentTimeMarker: View {
    let height: CGFloat

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 1.5, y: 0))
            path.addLine(to: CGPoint(x: 1.5, y: height))
        }
        .stroke(
            Color.orange,
            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [4, 4])
        )
        .shadow(color: Color.orange.opacity(0.18), radius: 1, y: 0)
    }
}

private struct TimelineAxisLabels: View {
    private let fractions: [Double] = [0, 0.25, 0.5, 0.75, 1]
    private let labels = ["00:00", "06:00", "12:00", "18:00", "23:59"]

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let edgeInset: CGFloat = 8

            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(fractions, labels)), id: \.0) { fraction, label in
                    Text(label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .position(x: edgeInset + ((width - (edgeInset * 2)) * fraction), y: 8)
                        .fixedSize()
                }
            }
        }
        .frame(height: 16)
    }
}

private struct TimelineDayPickerSheet: View {
    @Binding var selectedDay: Date
    let maxDate: Date

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                DatePicker(
                    "Selected Day",
                    selection: Binding(
                        get: { selectedDay },
                        set: { selectedDay = $0.startOfDay(using: .pet) }
                    ),
                    in: ...maxDate,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()

                Spacer()
            }
            .padding()
            .navigationTitle("Select Day")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private extension CareEventType {
    var timelineColor: Color {
        switch self {
        case .pee:
            return .blue
        case .poo:
            return .brown
        case .accident:
            return .red
        case .litterClean:
            return .green
        }
    }
}

private struct TimelineEventEntrySheet: View {
    let title: String
    let pets: [PetProfile]
    let initialPetID: UUID?
    let fixedType: CareEventType?
    let allowedTypes: (PetProfile) -> [CareEventType]
    let onSave: (UUID, CareEventType, Date, String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedPetID: UUID
    @State private var eventType: CareEventType
    @State private var occurredAt: Date
    @State private var note: String

    init(
        title: String,
        pets: [PetProfile],
        initialPetID: UUID?,
        fixedType: CareEventType? = nil,
        allowedTypes: @escaping (PetProfile) -> [CareEventType],
        onSave: @escaping (UUID, CareEventType, Date, String) -> Void
    ) {
        self.title = title
        self.pets = pets
        self.initialPetID = initialPetID
        self.fixedType = fixedType
        self.allowedTypes = allowedTypes
        self.onSave = onSave

        let initialPet = pets.first(where: { $0.id == initialPetID }) ?? pets.first
        let initialType = fixedType ?? initialPet.flatMap { allowedTypes($0).first } ?? .pee

        _selectedPetID = State(initialValue: initialPet?.id ?? UUID())
        _eventType = State(initialValue: initialType)
        _occurredAt = State(initialValue: .now)
        _note = State(initialValue: "")
    }

    private var selectedPet: PetProfile? {
        pets.first(where: { $0.id == selectedPetID })
    }

    private var availableTypes: [CareEventType] {
        selectedPet.map(allowedTypes) ?? []
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Pet") {
                    Picker("Pet", selection: $selectedPetID) {
                        ForEach(pets) { pet in
                            Text(pet.name).tag(pet.id)
                        }
                    }
                }

                Section("Details") {
                    if fixedType == nil {
                        Picker("Type", selection: $eventType) {
                            ForEach(availableTypes, id: \.self) { type in
                                Text(type.displayName).tag(type)
                            }
                        }
                    } else {
                        LabeledContent("Type") {
                            Text(eventType.displayName)
                                .foregroundStyle(.secondary)
                        }
                    }

                    DatePicker("Occurred", selection: $occurredAt)
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onSave(selectedPetID, eventType, occurredAt, note)
                        dismiss()
                    }
                    .disabled(selectedPet == nil || availableTypes.isEmpty)
                }
            }
            .onChange(of: selectedPetID) { _, _ in
                if !availableTypes.contains(eventType), let fallback = fixedType ?? availableTypes.first {
                    eventType = fallback
                }
            }
        }
    }
}

private struct TimelineCoverageEntrySheet: View {
    let pets: [PetProfile]
    let initialPetID: UUID?
    let onSave: (UUID, CareCoverageCategory, Date, Date?, String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedPetID: UUID
    @State private var category: CareCoverageCategory
    @State private var startedAt: Date
    @State private var isOngoing: Bool
    @State private var endedAt: Date
    @State private var note: String

    init(
        pets: [PetProfile],
        initialPetID: UUID?,
        onSave: @escaping (UUID, CareCoverageCategory, Date, Date?, String) -> Void
    ) {
        self.pets = pets
        self.initialPetID = initialPetID
        self.onSave = onSave
        _selectedPetID = State(initialValue: initialPetID ?? pets.first?.id ?? UUID())
        _category = State(initialValue: .longWalk)
        _startedAt = State(initialValue: .now)
        _isOngoing = State(initialValue: true)
        _endedAt = State(initialValue: .now)
        _note = State(initialValue: "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Pet") {
                    Picker("Pet", selection: $selectedPetID) {
                        ForEach(pets) { pet in
                            Text(pet.name).tag(pet.id)
                        }
                    }
                }

                Section("Category") {
                    Picker("Event", selection: $category) {
                        ForEach(CareCoverageCategory.allCases, id: \.self) { category in
                            Label(category.displayName, systemImage: category.systemImage)
                                .tag(category)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }

                Section("Timing") {
                    Button("Start now") {
                        startedAt = .now
                        isOngoing = true
                    }

                    DatePicker("Start", selection: $startedAt)

                    Toggle("Still away", isOn: $isOngoing)

                    if !isOngoing {
                        Button("End now") {
                            endedAt = .now
                        }

                        DatePicker("End", selection: $endedAt, in: startedAt...)
                    }
                }

                Section("Notes") {
                    TextField(category == .other ? "Required for Other" : "Optional details", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("Add Event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onSave(selectedPetID, category, startedAt, isOngoing ? nil : endedAt, note)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }

    private var isValid: Bool {
        if pets.isEmpty {
            return false
        }
        if category == .other && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        if !isOngoing && endedAt <= startedAt {
            return false
        }
        return true
    }
}

private struct EditEventSheet: View {
    let event: CareEventRecord
    let allowedTypes: [CareEventType]
    let onSave: (CareEventType, Date, String) -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var type: CareEventType
    @State private var occurredAt: Date
    @State private var note: String

    init(
        event: CareEventRecord,
        allowedTypes: [CareEventType],
        onSave: @escaping (CareEventType, Date, String) -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.event = event
        self.allowedTypes = allowedTypes
        self.onSave = onSave
        self.onDelete = onDelete
        _type = State(initialValue: event.eventType)
        _occurredAt = State(initialValue: event.occurredAt)
        _note = State(initialValue: event.note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $type) {
                    ForEach(allowedTypes, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }

                DatePicker("Occurred", selection: $occurredAt)
                TextField("Note", text: $note, axis: .vertical)

                Section {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Label("Delete Event", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Edit Event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(type, occurredAt, note)
                        dismiss()
                    }
                }
            }
        }
    }
}
