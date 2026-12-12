import SwiftUI

enum PopoverTab: String, CaseIterable, Identifiable {
    case habits
    case reminders
    case schedule
    case focus

    var id: String { rawValue }
}

struct PopoverView: View {
    @MainActor
    private static let headerLogoImage: NSImage? = BrandAssets.menuBarTemplateImage()

    private static let headerDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter
    }()

    @Environment(\.colorScheme) private var colorScheme
    @Bindable var habitStore: HabitStore
    @Bindable var reminderStore: ReminderStore
    @Bindable var calendarStore: CalendarStore
    @Bindable var focusTimerStore: FocusTimerStore
    @Bindable var settings: DaymarkSettings
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    @State private var selectedTab: PopoverTab = .habits

    @State private var isShowingQuickAddHabit = false
    @State private var quickHabitName = ""
    @FocusState private var quickHabitFocused: Bool

    @State private var isShowingQuickAddReminder = false
    @State private var quickReminderTitle = ""
    @State private var quickReminderHasDate = true
    @State private var quickReminderHasTime = false
    @State private var quickReminderDate = Self.defaultQuickDueDate()
    @State private var editingReminderID: String?
    @FocusState private var quickReminderFocused: Bool

    private var activeHabits: [Habit] {
        habitStore.activeHabits
    }

    private var completedTodayCount: Int {
        habitStore.completedCountToday()
    }

    private var todayCompletionRatio: Double {
        guard !activeHabits.isEmpty else { return 0 }
        return Double(completedTodayCount) / Double(activeHabits.count)
    }

    private var todayPercentText: String {
        "\(Int((todayCompletionRatio * 100).rounded()))%"
    }

    private var openReminderCount: Int {
        reminderStore.totalIncompleteCount
    }

    private var overdueReminderCount: Int {
        reminderStore.incompleteReminders.filter(\.isOverdue).count
    }

    private var isAddingInCurrentTab: Bool {
        selectedTab == .habits ? isShowingQuickAddHabit : isShowingQuickAddReminder
    }

    private var supportsQuickAddInCurrentTab: Bool {
        selectedTab == .habits || (selectedTab == .reminders && reminderStore.accessState == .authorized)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            Picker("", selection: $selectedTab) {
                ForEach(PopoverTab.allCases) { tab in
                    Text(tabLabel(for: tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: selectedTab) { _, newTab in
                if newTab != .habits {
                    isShowingQuickAddHabit = false
                }
                if newTab != .reminders {
                    isShowingQuickAddReminder = false
                    editingReminderID = nil
                }
            }

            Group {
                switch selectedTab {
                case .habits:
                    habitsTabContent
                case .schedule:
                    scheduleTabContent
                case .reminders:
                    remindersTabContent
                case .focus:
                    focusTabContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()

            footerSection
        }
        .padding(16)
        .frame(width: 470, height: 580)
    }

    // MARK: - Header & Tabs

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .center, spacing: 9) {
                if let logo = Self.headerLogoImage {
                    Image(nsImage: logo)
                        .renderingMode(.template)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                        .foregroundStyle(.primary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Daymark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(Self.headerDateFormatter.string(from: Date()))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if supportsQuickAddInCurrentTab {
                Button {
                    toggleQuickAddForCurrentTab()
                } label: {
                    Label(
                        isAddingInCurrentTab
                            ? "Close"
                            : (selectedTab == .habits ? "New Habit" : "New Reminder"),
                        systemImage: isAddingInCurrentTab ? "xmark" : "plus"
                    )
                    .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else if selectedTab == .schedule && calendarStore.accessState == .authorized {
                Button {
                    calendarStore.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Refresh schedule")
            }
        }
    }

    private func tabLabel(for tab: PopoverTab) -> String {
        switch tab {
        case .habits:
            return "Habits \(completedTodayCount)/\(activeHabits.count)"
        case .schedule:
            return "Up Next"
        case .reminders:
            if reminderStore.accessState == .authorized {
                return "Reminders \(openReminderCount)"
            }
            return "Reminders"
        case .focus:
            return focusTimerStore.isRunning ? focusTimerStore.formattedRemaining : "Focus"
        }
    }

    // MARK: - Habits Tab

    private var habitsTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            habitsProgressSummary

            if isShowingQuickAddHabit {
                quickAddHabitBar
            }

            if activeHabits.isEmpty {
                emptyHabitsState
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(activeHabits) { habit in
                            let stats = habitStore.todayStats(for: habit.id)
                            PopoverHabitRow(
                                habit: habit,
                                completedToday: stats.completedToday,
                                currentStreak: stats.currentStreak,
                                onToggle: {
                                    _ = habitStore.toggleHabit(id: habit.id)
                                }
                            )
                        }
                    }
                    .padding(.trailing, 2)
                }
            }
        }
    }

    private var habitsProgressSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(
                    activeHabits.isEmpty
                        ? "No active habits"
                        : (completedTodayCount == activeHabits.count
                            ? "All habits completed today"
                            : "\(completedTodayCount) of \(activeHabits.count) completed today")
                )
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

                Spacer()

                Text(todayPercentText)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: todayCompletionRatio)
                .progressViewStyle(.linear)
                .tint(BrandAssets.ink(for: colorScheme))
        }
    }

    private var quickAddHabitBar: some View {
        HStack(spacing: 8) {
            TextField("New habit name...", text: $quickHabitName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
                .focused($quickHabitFocused)
                .onSubmit { addQuickHabit() }

            Button("Add") {
                addQuickHabit()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(quickHabitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var emptyHabitsState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No active habits yet")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
            Text("Click New Habit above or open Settings to add your first habit.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Up Next (Apple Calendar) Tab

    private var scheduleTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch calendarStore.accessState {
            case .notDetermined:
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "calendar")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("Connect Apple Calendar")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("See your upcoming events on your desktop wallpaper and in the Up Next tab.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)

                    Button("Allow Calendar Access") {
                        Task { await calendarStore.requestAccess() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    Spacer()
                }
                .frame(maxWidth: .infinity)

            case .denied, .restricted:
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.orange)
                    Text("Calendar Access Disabled")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("Enable Calendars permission in System Settings to show upcoming events here.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)

                    Button("Open System Settings") {
                        calendarStore.openSystemPrivacySettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    Spacer()
                }
                .frame(maxWidth: .infinity)

            case .authorized:
                HStack(spacing: 6) {
                    Text("\(calendarStore.events.count) upcoming event\(calendarStore.events.count == 1 ? "" : "s")")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Today & Tomorrow")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                if calendarStore.events.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "calendar.badge.checkmark")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(.tertiary)
                        Text("Clear schedule")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("No upcoming events remaining for today or tomorrow.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(calendarStore.events.prefix(25)) { event in
                                PopoverCalendarRow(event: event)
                            }
                        }
                        .padding(.trailing, 2)
                    }
                }
            }
        }
    }

    // MARK: - Reminders Tab

    private var remindersTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if reminderStore.accessState == .authorized {
                remindersSummaryBar
            }

            if isShowingQuickAddReminder && reminderStore.accessState == .authorized {
                quickAddReminderBar
            }

            switch reminderStore.accessState {
            case .notDetermined:
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "checklist")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("Connect Apple Reminders")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("View and check off your upcoming reminders directly from the menu bar.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)

                    Button("Allow Reminders Access") {
                        Task { await reminderStore.requestAccess() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    Spacer()
                }
                .frame(maxWidth: .infinity)

            case .denied, .restricted:
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.orange)
                    Text("Reminders Access Disabled")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("Enable Reminders permission in System Settings to manage reminders here.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)

                    Button("Open System Settings") {
                        reminderStore.openSystemPrivacySettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    Spacer()
                }
                .frame(maxWidth: .infinity)

            case .authorized:
                if reminderStore.reminders.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "tray")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(.tertiary)
                        Text("All caught up")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("No open reminders right now.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(reminderStore.reminders.prefix(30)) { item in
                                PopoverReminderRow(
                                    item: item,
                                    isEditing: editingReminderID == item.id,
                                    onToggle: {
                                        _ = reminderStore.toggleReminder(id: item.id)
                                    },
                                    onStartEditing: {
                                        isShowingQuickAddReminder = false
                                        editingReminderID = item.id
                                    },
                                    onCancelEditing: {
                                        editingReminderID = nil
                                    },
                                    onSaveEdit: { updatedTitle, updatedDueDate, updatedHasTime in
                                        if reminderStore.updateReminder(
                                            id: item.id,
                                            title: updatedTitle,
                                            dueDate: updatedDueDate,
                                            hasTime: updatedHasTime
                                        ) {
                                            editingReminderID = nil
                                        }
                                    },
                                    onDelete: {
                                        if reminderStore.deleteReminder(id: item.id) {
                                            editingReminderID = nil
                                        }
                                    }
                                )
                            }
                        }
                        .padding(.trailing, 2)
                    }
                }
            }
        }
    }

    private var remindersSummaryBar: some View {
        HStack(spacing: 6) {
            Text("\(openReminderCount) open")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

            if overdueReminderCount > 0 {
                Text("· \(overdueReminderCount) overdue")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.orange)
            }

            Spacer()
        }
    }

    private var quickAddReminderBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("New reminder...", text: $quickReminderTitle)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .focused($quickReminderFocused)
                    .onSubmit { addQuickReminder() }

                Button("Add") {
                    addQuickReminder()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(quickReminderTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ReminderDueEditorControls(
                hasDueDate: $quickReminderHasDate,
                hasDueTime: $quickReminderHasTime,
                dueDate: $quickReminderDate
            )
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        }
    }

    // MARK: - Focus Timer Tab

    private var focusTabContent: some View {
        let phaseColor: Color = focusTimerStore.phase == .focus
            ? BrandAssets.ink(for: colorScheme)
            : BrandAssets.silver

        return VStack(spacing: 14) {
            Picker("", selection: Binding(
                get: { focusTimerStore.phase },
                set: { focusTimerStore.selectPhase($0) }
            )) {
                ForEach(FocusPhase.allCases) { phase in
                    Text(phase.title).tag(phase)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 7)

                Circle()
                    .trim(from: 0, to: focusTimerStore.progress)
                    .stroke(phaseColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: focusTimerStore.progress)

                VStack(spacing: 3) {
                    Text(focusTimerStore.formattedRemaining)
                        .font(.system(size: 32, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.primary)

                    Text(
                        focusTimerStore.isRunning
                            ? (focusTimerStore.phase == .focus ? "Focusing" : "On Break")
                            : (focusTimerStore.hasActiveSessionInProgress ? "Paused" : focusTimerStore.phase.title)
                    )
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                }
            }
            .frame(width: 152, height: 152)
            .padding(.top, 2)

            if focusTimerStore.phase == .focus && !focusTimerStore.isRunning {
                HStack(spacing: 6) {
                    ForEach(FocusTimerStore.focusDurationPresets, id: \.self) { mins in
                        let selected = focusTimerStore.focusMinutes == mins
                        Button("\(mins)m") {
                            focusTimerStore.selectFocusDuration(minutes: mins)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(selected ? BrandAssets.ink(for: colorScheme) : nil)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    if focusTimerStore.isRunning {
                        focusTimerStore.pause()
                    } else {
                        focusTimerStore.startOrResume()
                    }
                } label: {
                    Label(
                        focusTimerStore.isRunning
                            ? "Pause"
                            : (focusTimerStore.hasActiveSessionInProgress ? "Resume" : "Start"),
                        systemImage: focusTimerStore.isRunning ? "pause.fill" : "play.fill"
                    )
                    .frame(minWidth: 94)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    focusTimerStore.reset()
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                .disabled(!focusTimerStore.hasActiveSessionInProgress)

                Button {
                    focusTimerStore.skipPhase()
                } label: {
                    Image(systemName: "forward.end")
                }
                .buttonStyle(.bordered)
                .help("Switch between Focus and Break")
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Link to habit")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Picker("", selection: $focusTimerStore.linkedHabitID) {
                        Text("None").tag(Optional<UUID>.none)
                        ForEach(activeHabits) { habit in
                            Text(habit.name).tag(Optional(habit.id))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                if focusTimerStore.linkedHabitID != nil {
                    Text(
                        focusTimerStore.autoCompleteLinkedHabit
                            ? "Automatically completes the linked habit when the Focus timer finishes."
                            : "Auto-complete on finish is turned off in Focus Settings."
                    )
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            }

            Spacer(minLength: 0)

            HStack {
                Text("\(focusTimerStore.completedSessionsToday) session\(focusTimerStore.completedSessionsToday == 1 ? "" : "s") · \(focusTimerStore.focusedMinutesToday)m focused today")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    focusTimerStore.soundEnabled.toggle()
                } label: {
                    Image(systemName: focusTimerStore.soundEnabled ? "speaker.wave.2" : "speaker.slash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(focusTimerStore.soundEnabled ? "Mute completion chime" : "Enable completion chime")
            }
        }
        .onAppear {
            clearStaleLinkedHabitIfNeeded(validIDs: activeHabits.map(\.id))
        }
        .onChange(of: activeHabits.map(\.id)) { _, validIDs in
            clearStaleLinkedHabitIfNeeded(validIDs: validIDs)
        }
    }

    private func clearStaleLinkedHabitIfNeeded(validIDs: [UUID]) {
        if let selected = focusTimerStore.linkedHabitID, !validIDs.contains(selected) {
            focusTimerStore.linkedHabitID = nil
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Button {
                onOpenSettings()
            } label: {
                Label("Settings...", systemImage: "gearshape")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)

            Spacer()

            Button("Quit Daymark") {
                onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Actions

    private func toggleQuickAddForCurrentTab() {
        switch selectedTab {
        case .habits:
            isShowingQuickAddHabit.toggle()
            if isShowingQuickAddHabit {
                quickHabitFocused = true
            } else {
                quickHabitName = ""
            }
        case .reminders:
            isShowingQuickAddReminder.toggle()
            if isShowingQuickAddReminder {
                editingReminderID = nil
                quickReminderHasDate = true
                quickReminderHasTime = false
                quickReminderDate = Self.defaultQuickDueDate()
                quickReminderFocused = true
            } else {
                quickReminderTitle = ""
            }
        case .schedule, .focus:
            break
        }
    }

    private func addQuickHabit() {
        let trimmed = quickHabitName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        habitStore.addHabit(name: trimmed)
        quickHabitName = ""
        isShowingQuickAddHabit = false
    }

    private func addQuickReminder() {
        let trimmed = quickReminderTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let targetDueDate: Date? = quickReminderHasDate ? quickReminderDate : nil
        let targetHasTime = quickReminderHasDate && quickReminderHasTime
        if reminderStore.addReminder(title: trimmed, dueDate: targetDueDate, hasTime: targetHasTime) {
            quickReminderTitle = ""
            quickReminderHasDate = true
            quickReminderHasTime = false
            quickReminderDate = Self.defaultQuickDueDate()
            isShowingQuickAddReminder = false
        }
    }

    private static func defaultQuickDueDate() -> Date {
        let calendar = Calendar.current
        let now = Date()
        let nextHour = calendar.date(byAdding: .hour, value: 1, to: now) ?? now
        return calendar.date(bySetting: .minute, value: 0, of: nextHour) ?? nextHour
    }
}

// MARK: - Isolated Row Subviews

private struct PopoverHabitRow: View {
    let habit: Habit
    let completedToday: Bool
    let currentStreak: Int
    let onToggle: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                ZStack {
                    if completedToday {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(BrandAssets.ink(for: colorScheme))
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(BrandAssets.contrastInk(for: colorScheme))
                    } else {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(isHovered ? 0.36 : 0.22), lineWidth: 1.3)
                    }
                }
                .frame(width: 17, height: 17)

                Text(habit.name)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if currentStreak > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 9.5))
                        Text("\(currentStreak)d")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(Color.orange)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background {
                        Capsule()
                            .fill(Color.orange.opacity(0.12))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0.035))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct PopoverCalendarRow: View {
    let event: CalendarEventItem

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(event.isHappeningNow ? AnyShapeStyle(BrandAssets.ink(for: colorScheme)) : AnyShapeStyle(.tertiary))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 13, weight: event.isHappeningNow ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(event.timeLabel)
                    if let location = event.location {
                        Text("· \(location)")
                            .lineLimit(1)
                    } else {
                        Text("· \(event.calendarTitle)")
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Text(event.relativeLabel)
                .font(.system(size: 11, weight: event.isHappeningNow ? .semibold : .regular))
                .foregroundStyle(event.isHappeningNow ? AnyShapeStyle(BrandAssets.ink(for: colorScheme)) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background {
                    Capsule()
                        .fill(event.isHappeningNow ? BrandAssets.ink(for: colorScheme).opacity(0.11) : Color.primary.opacity(0.055))
                }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isHovered ? 0.07 : 0.035))
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct ReminderDueEditorControls: View {
    @Binding var hasDueDate: Bool
    @Binding var hasDueTime: Bool
    @Binding var dueDate: Date

    var body: some View {
        HStack(spacing: 8) {
            Toggle("Date", isOn: $hasDueDate)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            if hasDueDate {
                DatePicker(
                    "",
                    selection: $dueDate,
                    displayedComponents: .date
                )
                .labelsHidden()
                .datePickerStyle(.compact)
                .controlSize(.small)

                Toggle("Time", isOn: $hasDueTime)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                if hasDueTime {
                    DatePicker(
                        "",
                        selection: $dueDate,
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .controlSize(.small)
                }
            }

            Spacer(minLength: 0)
        }
        .onChange(of: hasDueDate) { _, enabled in
            if !enabled {
                hasDueTime = false
            }
        }
    }
}

private struct PopoverReminderRow: View {
    let item: ReminderItem
    let isEditing: Bool
    let onToggle: () -> Void
    let onStartEditing: () -> Void
    let onCancelEditing: () -> Void
    let onSaveEdit: (String, Date?, Bool) -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var draftTitle = ""
    @State private var draftHasDate = false
    @State private var draftHasTime = false
    @State private var draftDate = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isEditing {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Reminder title...", text: $draftTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .onSubmit { saveDraft() }

                    ReminderDueEditorControls(
                        hasDueDate: $draftHasDate,
                        hasDueTime: $draftHasTime,
                        dueDate: $draftDate
                    )

                    HStack(spacing: 8) {
                        Button("Delete", role: .destructive, action: onDelete)
                            .controlSize(.small)

                        Spacer()

                        Button("Cancel", action: onCancelEditing)
                            .controlSize(.small)

                        Button("Save", action: saveDraft)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(10)
            } else {
                HStack(alignment: .center, spacing: 10) {
                    Button(action: onToggle) {
                        HStack(alignment: .center, spacing: 10) {
                            ZStack {
                                if item.isCompleted {
                                    Circle()
                                        .fill(BrandAssets.ink(for: colorScheme))
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(BrandAssets.contrastInk(for: colorScheme))
                                } else {
                                    Circle()
                                        .strokeBorder(
                                            item.isOverdue ? Color.orange : Color.primary.opacity(isHovered ? 0.38 : 0.24),
                                            lineWidth: 1.3
                                        )
                                }
                            }
                            .frame(width: 17, height: 17)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 13))
                                    .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                    .strikethrough(item.isCompleted)
                                    .lineLimit(2)

                                Text(item.listTitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)

                            if let dueLabel = item.dueLabel {
                                Text(dueLabel)
                                    .font(.system(size: 11, weight: item.isOverdue ? .medium : .regular))
                                    .foregroundStyle(
                                        item.isCompleted
                                            ? AnyShapeStyle(.tertiary)
                                            : (item.isOverdue ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
                                    )
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.055))
                                    }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button(action: {
                        loadDraft()
                        onStartEditing()
                    }) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered ? 0.95 : 0.35)
                    .help("Edit reminder")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isEditing ? 0.06 : (isHovered ? 0.08 : 0.035)))
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .onChange(of: isEditing) { _, editing in
            if editing {
                loadDraft()
            }
        }
    }

    private func loadDraft() {
        draftTitle = item.title
        draftHasDate = item.dueDate != nil
        draftHasTime = item.dueDate != nil && item.hasTime
        if let existing = item.dueDate {
            draftDate = existing
        } else {
            let calendar = Calendar.current
            let now = Date()
            let nextHour = calendar.date(byAdding: .hour, value: 1, to: now) ?? now
            draftDate = calendar.date(bySetting: .minute, value: 0, of: nextHour) ?? nextHour
        }
    }

    private func saveDraft() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onSaveEdit(
            trimmed,
            draftHasDate ? draftDate : nil,
            draftHasDate && draftHasTime
        )
    }
}
