import AppKit
import ServiceManagement
import SwiftUI

private enum SettingsSection: String, CaseIterable, Identifiable {
    case habits
    case focus
    case canvas
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .habits: return "Habits"
        case .focus: return "Focus"
        case .canvas: return "Canvas"
        case .general: return "General"
        }
    }

    var icon: String {
        switch self {
        case .habits: return "checklist"
        case .focus: return "timer"
        case .canvas: return "photo.on.rectangle.angled"
        case .general: return "gearshape"
        }
    }
}

struct SettingsView: View {
    @MainActor
    private static let headerLogoImage: NSImage? = BrandAssets.appIconImage()

    private static let appVersionText: String = {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(short) (\(build))"
    }()

    @Bindable var settings: DaymarkSettings
    @Bindable var habitStore: HabitStore
    @Bindable var reminderStore: ReminderStore
    @Bindable var calendarStore: CalendarStore
    @Bindable var focusTimerStore: FocusTimerStore
    let wallpaperManager: DesktopWallpaperManager
    let onOpenOnboarding: () -> Void

    @State private var selectedSection: SettingsSection? = .habits

    // New habit inputs
    @State private var newHabitName: String = ""
    @State private var newHabitCategory: String = "Daily"
    @State private var newHabitAccent: HabitAccentColor = .gold
    @State private var newHabitTargetDays: Int = 7

    // Editing / deleting state
    @State private var editingHabitID: UUID?
    @State private var habitPendingDelete: Habit?

    // Personalization & startup state
    @State private var draftUserName: String = ""
    @State private var userNameSyncTask: Task<Void, Never>?
    @State private var didRestoreDefaults = false
    @State private var didRestoreFocusDefaults = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 500, idealHeight: 560)
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            draftUserName = settings.userName
        }
        .onDisappear {
            flushUserNameNow()
        }
        .onChange(of: settings.userName) { _, newValue in
            if draftUserName != newValue {
                draftUserName = newValue
            }
        }
        .confirmationDialog(
            "Delete Habit?",
            isPresented: Binding(
                get: { habitPendingDelete != nil },
                set: { if !$0 { habitPendingDelete = nil } }
            ),
            presenting: habitPendingDelete
        ) { habit in
            Button("Delete \"\(habit.name)\"", role: .destructive) {
                if editingHabitID == habit.id {
                    editingHabitID = nil
                }
                habitStore.deleteHabit(id: habit.id)
                habitPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                habitPendingDelete = nil
            }
        } message: { habit in
            Text("This permanently deletes \"\(habit.name)\" and all of its logged check-ins. Archive it instead to keep its history.")
        }
    }

    // MARK: - Native Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let logo = Self.headerLogoImage {
                    Image(nsImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.6)
                        }
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Daymark")
                        .font(.system(size: 14, weight: .semibold))
                    Text(Self.appVersionText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            List(SettingsSection.allCases, selection: $selectedSection) { section in
                Label(section.title, systemImage: section.icon)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            VStack(alignment: .leading, spacing: 3) {
                Divider()
                    .padding(.bottom, 6)
                Text("\(habitStore.activeHabits.count) active habit\(habitStore.activeHabits.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if reminderStore.accessState == .authorized {
                    Text("\(reminderStore.totalIncompleteCount) open reminder\(reminderStore.totalIncompleteCount == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .frame(width: 204)
        .daymarkSidebarBackground()
    }

    // MARK: - Native Grouped Detail Form

    @ViewBuilder
    private var detailPane: some View {
        switch selectedSection ?? .habits {
        case .habits:
            habitsForm
        case .focus:
            focusForm
        case .canvas:
            canvasForm
        case .general:
            generalForm
        }
    }

    // MARK: - Habits Section

    private var habitsForm: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    TextField("", text: $newHabitName, prompt: Text("Habit name (e.g. Drink 3L water)"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .onSubmit {
                            addNewHabit()
                        }

                    Button("Add Habit") {
                        addNewHabit()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newHabitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                LabeledContent("Tag") {
                    TextField("", text: $newHabitCategory, prompt: Text("Daily"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 160)
                }

                Stepper(
                    "Weekly Goal: \(newHabitTargetDays) day\(newHabitTargetDays == 1 ? "" : "s") / week",
                    value: $newHabitTargetDays,
                    in: 1...7
                )

                LabeledContent("Color") {
                    HabitColorSwatches(selection: $newHabitAccent)
                }
            } header: {
                Text("Add New Habit")
            }

            Section {
                if habitStore.activeHabits.isEmpty {
                    Text("No active habits yet. Add one above to start tracking on your desktop.")
                        .foregroundStyle(.secondary)
                } else {
                    let ordered = habitStore.activeHabits
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { index, habit in
                        let stats = habitStore.todayStats(for: habit.id)
                        ActiveHabitFormRow(
                            habit: habit,
                            currentStreak: stats.currentStreak,
                            index: index,
                            totalCount: ordered.count,
                            isEditing: editingHabitID == habit.id,
                            onStartEditing: {
                                editingHabitID = habit.id
                            },
                            onCancelEditing: {
                                editingHabitID = nil
                            },
                            onSave: { updated in
                                habitStore.updateHabit(updated)
                                editingHabitID = nil
                            },
                            onMoveUp: {
                                habitStore.moveActiveHabits(fromOffsets: IndexSet(integer: index), toOffset: max(0, index - 1))
                            },
                            onMoveDown: {
                                habitStore.moveActiveHabits(fromOffsets: IndexSet(integer: index), toOffset: min(ordered.count, index + 2))
                            },
                            onArchive: {
                                if editingHabitID == habit.id {
                                    editingHabitID = nil
                                }
                                habitStore.setArchived(true, habitId: habit.id)
                            },
                            onRequestDelete: {
                                habitPendingDelete = habit
                            }
                        )
                    }
                }
            } header: {
                Text("Active Habits (\(habitStore.activeHabits.count))")
            }

            if !habitStore.archivedHabits.isEmpty {
                Section {
                    ForEach(habitStore.archivedHabits) { habit in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(habit.accentColor.swiftUIColor.opacity(0.6))
                                .frame(width: 8, height: 8)
                            Text(habit.name)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Restore") {
                                habitStore.setArchived(false, habitId: habit.id)
                            }
                            .controlSize(.small)
                            Button("Delete", role: .destructive) {
                                habitPendingDelete = habit
                            }
                            .controlSize(.small)
                        }
                    }
                } header: {
                    Text("Archived Habits (\(habitStore.archivedHabits.count))")
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Focus Section

    private var focusForm: some View {
        Form {
            Section {
                LabeledContent("Focus Session") {
                    HStack(spacing: 8) {
                        Text("\(focusTimerStore.focusMinutes) min")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper(
                            "",
                            value: Binding(
                                get: { focusTimerStore.focusMinutes },
                                set: { focusTimerStore.selectFocusDuration(minutes: $0) }
                            ),
                            in: 5...120,
                            step: 5
                        )
                        .labelsHidden()
                    }
                }

                LabeledContent("Short Break") {
                    HStack(spacing: 8) {
                        Text("\(focusTimerStore.shortBreakMinutes) min")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper(
                            "",
                            value: Binding(
                                get: { focusTimerStore.shortBreakMinutes },
                                set: { focusTimerStore.selectShortBreakDuration(minutes: $0) }
                            ),
                            in: 1...30,
                            step: 1
                        )
                        .labelsHidden()
                    }
                }

                LabeledContent("Long Break") {
                    HStack(spacing: 8) {
                        Text("\(focusTimerStore.longBreakMinutes) min")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper(
                            "",
                            value: Binding(
                                get: { focusTimerStore.longBreakMinutes },
                                set: { focusTimerStore.selectLongBreakDuration(minutes: $0) }
                            ),
                            in: 5...60,
                            step: 5
                        )
                        .labelsHidden()
                    }
                }
            } header: {
                Text("Timer Durations")
            } footer: {
                Text("Updates immediately when idle, or applies to the next session if a timer is running.")
            }

            Section {
                Toggle("Auto-complete Linked Habit", isOn: $focusTimerStore.autoCompleteLinkedHabit)
                Toggle("Auto-start Break After Focus", isOn: $focusTimerStore.autoStartBreak)
                Toggle("Auto-start Focus After Break", isOn: $focusTimerStore.autoStartNextFocus)
            } header: {
                Text("Automation & Habit Sync")
            } footer: {
                Text("Automatically marks the habit linked in the Focus tab as done when a focus session finishes.")
            }

            Section {
                Toggle("Play Completion Chime", isOn: $focusTimerStore.soundEnabled)
                Toggle("Send Completion Notifications", isOn: $focusTimerStore.notificationsEnabled)
            } header: {
                Text("Alerts & Sound")
            }

            Section {
                LabeledContent("Focused Today") {
                    Text("\(focusTimerStore.completedSessionsToday) session\(focusTimerStore.completedSessionsToday == 1 ? "" : "s") · \(focusTimerStore.focusedMinutesToday) min")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                HStack {
                    if didRestoreFocusDefaults {
                        Label("Defaults restored", systemImage: "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset Focus Defaults") {
                        focusTimerStore.resetSettingsToDefaults()
                        didRestoreFocusDefaults = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            didRestoreFocusDefaults = false
                        }
                    }
                }
            } header: {
                Text("Summary & Reset")
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Canvas Section

    private var canvasForm: some View {
        Form {
            Section {
                WallpaperGalleryView(
                    settings: settings,
                    wallpaperManager: wallpaperManager,
                    columns: 4,
                    tileHeight: 78
                )

                HStack {
                    Button("Add Wallpaper...") {
                        WallpaperGalleryView.pickCustomWallpaper(
                            wallpaperManager: wallpaperManager,
                            settings: settings
                        )
                    }

                    Spacer()

                    Button("Match Text to Wallpaper") {
                        _ = wallpaperManager.matchTextStyleToCurrentMacWallpaper(settings: settings)
                    }
                }
            } header: {
                Text("Desktop Wallpaper")
            } footer: {
                Text("Select a wallpaper for your Mac desktop or add your own. Any selection stays applied even after quitting Daymark.")
            }

            Section {
                WallpaperPromptGuideView()
            } header: {
                Text("Create Your Own Wallpaper with AI")
            } footer: {
                Text("Works with ChatGPT, Gemini, or any reference-image generator. Daymark automatically adjusts text contrast for your finished wallpaper.")
            }

            Section {
                LabeledContent("Text Style") {
                    Picker("", selection: $settings.textStyle) {
                        ForEach(CanvasTextStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                }

                Toggle("Subtle Frosted Backdrop", isOn: $settings.showCanvasBackdrop)

                LabeledContent("Desktop Icon Space") {
                    Picker("", selection: $settings.desktopIconSpace) {
                        ForEach(DesktopIconSpace.allCases) { space in
                            Text(space.displayName).tag(space)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 250)
                }
            } header: {
                Text("Overlay & Layout")
            } footer: {
                Text("Daymark floats transparently on your Mac wallpaper. Enable the subtle backdrop for busy photos.")
            }

            Section {
                Toggle("Show Reminders Below Habits", isOn: $settings.showRemindersOnCanvas)
                Toggle("Show Up Next Calendar", isOn: $settings.showCalendarOnCanvas)
            } header: {
                Text("Desktop Integrations")
            } footer: {
                Text("Shows upcoming Apple Calendar events and Reminders directly below your monthly habit grid.")
            }

            Section {
                HStack {
                    if didRestoreDefaults {
                        Label("Defaults restored", systemImage: "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset Canvas Defaults") {
                        settings.resetCanvasDefaults()
                        didRestoreDefaults = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            didRestoreDefaults = false
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - General Section

    private var generalForm: some View {
        Form {
            Section {
                LabeledContent("Your Name") {
                    TextField("", text: $draftUserName, prompt: Text("Enter your name"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 220)
                        .onChange(of: draftUserName) { _, nextValue in
                            scheduleUserNameSync(nextValue)
                        }
                        .onSubmit {
                            flushUserNameNow()
                        }
                }
            } header: {
                Text("Personalization")
            } footer: {
                Text("Used in the greeting at the top of your desktop dashboard.")
            }

            Section {
                Toggle("Launch at Login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))

                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Startup")
            } footer: {
                Text(
                    Bundle.main.bundlePath.hasPrefix("/Volumes/") || Bundle.main.bundlePath.contains("/AppTranslocation/")
                        ? "Move Daymark into your Applications folder so Launch at Login works reliably."
                        : "Enabled by default so Daymark starts automatically when you log in."
                )
            }

            Section {
                LabeledContent("Apple Calendar") {
                    switch calendarStore.accessState {
                    case .authorized:
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .notDetermined:
                        Button("Connect...") {
                            Task { await calendarStore.requestAccess() }
                        }
                        .controlSize(.small)
                    case .denied, .restricted:
                        Button("System Settings...") {
                            calendarStore.openSystemPrivacySettings()
                        }
                        .controlSize(.small)
                    }
                }

                LabeledContent("Apple Reminders") {
                    switch reminderStore.accessState {
                    case .authorized:
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .notDetermined:
                        Button("Connect...") {
                            Task { await reminderStore.requestAccess() }
                        }
                        .controlSize(.small)
                    case .denied, .restricted:
                        Button("System Settings...") {
                            reminderStore.openSystemPrivacySettings()
                        }
                        .controlSize(.small)
                    }
                }

                LabeledContent("Onboarding Guide") {
                    Button("Open Setup Guide...") {
                        onOpenOnboarding()
                    }
                }
            } header: {
                Text("Permissions & Setup")
            }

            Section {
                LabeledContent("Local Habit Data") {
                    Button("Open Data Folder") {
                        NSWorkspace.shared.open(habitStore.storageDirectory)
                    }
                }
            } header: {
                Text("Data & Privacy")
            } footer: {
                Text("100% offline — habits and check-ins stay locally on your Mac.")
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func addNewHabit() {
        let trimmed = newHabitName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        habitStore.addHabit(
            name: trimmed,
            category: newHabitCategory,
            targetDaysPerWeek: newHabitTargetDays,
            accentColor: newHabitAccent
        )
        newHabitName = ""
    }

    private func scheduleUserNameSync(_ value: String) {
        userNameSyncTask?.cancel()
        userNameSyncTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            if settings.userName != value {
                settings.userName = value
            }
        }
    }

    private func flushUserNameNow() {
        userNameSyncTask?.cancel()
        userNameSyncTask = nil
        if settings.userName != draftUserName {
            settings.userName = draftUserName
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        settings.hasConfiguredLaunchAtLogin = true
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLoginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - Subviews

private struct HabitColorSwatches: View {
    @Binding var selection: HabitAccentColor

    var body: some View {
        HStack(spacing: 7) {
            ForEach(HabitAccentColor.allCases) { accent in
                let isSelected = selection == accent
                Button {
                    selection = accent
                } label: {
                    Circle()
                        .fill(accent.swiftUIColor)
                        .frame(width: 14, height: 14)
                        .overlay {
                            if isSelected {
                                Circle()
                                    .strokeBorder(Color.primary, lineWidth: 1.8)
                                    .padding(-2.5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(accent.displayName)
            }
        }
    }
}

private struct ActiveHabitFormRow: View {
    let habit: Habit
    let currentStreak: Int
    let index: Int
    let totalCount: Int
    let isEditing: Bool
    let onStartEditing: () -> Void
    let onCancelEditing: () -> Void
    let onSave: (Habit) -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onArchive: () -> Void
    let onRequestDelete: () -> Void

    @State private var draftName = ""
    @State private var draftCategory = ""
    @State private var draftTargetDays = 7
    @State private var draftAccent: HabitAccentColor = .gold

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill((isEditing ? draftAccent : habit.accentColor).swiftUIColor)
                    .frame(width: 10, height: 10)

                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name)
                        .fontWeight(.medium)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text("\(habit.category) · \(habit.targetDaysPerWeek)d/wk")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if currentStreak > 0 {
                            HStack(spacing: 2.5) {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 9.5))
                                Text("\(currentStreak)d")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                            }
                            .foregroundStyle(Color.orange)
                        }
                    }
                }

                Spacer(minLength: 10)

                if !isEditing {
                    HStack(spacing: 4) {
                        Button(action: onMoveUp) {
                            Image(systemName: "chevron.up")
                        }
                        .controlSize(.small)
                        .disabled(index == 0)
                        .help("Move up")

                        Button(action: onMoveDown) {
                            Image(systemName: "chevron.down")
                        }
                        .controlSize(.small)
                        .disabled(index >= totalCount - 1)
                        .help("Move down")

                        Button("Edit") {
                            loadDraft()
                            onStartEditing()
                        }
                        .controlSize(.small)

                        Button(action: onArchive) {
                            Image(systemName: "archivebox")
                        }
                        .controlSize(.small)
                        .help("Archive habit")
                    }
                }
            }

            if isEditing {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        TextField("Habit name", text: $draftName)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveDraft() }

                        TextField("Tag", text: $draftCategory)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 100)
                            .onSubmit { saveDraft() }
                    }

                    HStack(spacing: 12) {
                        Stepper("Goal: \(draftTargetDays)d / wk", value: $draftTargetDays, in: 1...7)
                            .font(.callout)
                            .fixedSize()

                        Spacer()

                        HabitColorSwatches(selection: $draftAccent)
                    }

                    HStack {
                        Button("Delete", role: .destructive, action: onRequestDelete)
                            .controlSize(.small)

                        Spacer()

                        Button("Cancel", action: onCancelEditing)
                            .controlSize(.small)

                        Button("Save", action: saveDraft)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 2)
        .onChange(of: isEditing) { _, editing in
            if editing {
                loadDraft()
            }
        }
    }

    private func loadDraft() {
        draftName = habit.name
        draftCategory = habit.category
        draftTargetDays = habit.targetDaysPerWeek
        draftAccent = habit.accentColor
    }

    private func saveDraft() {
        let trimmedName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let trimmedCategory = draftCategory.trimmingCharacters(in: .whitespacesAndNewlines)

        var updated = habit
        updated.name = trimmedName
        updated.category = trimmedCategory.isEmpty ? "Daily" : trimmedCategory
        updated.targetDaysPerWeek = min(max(draftTargetDays, 1), 7)
        updated.accentColor = draftAccent
        onSave(updated)
    }
}

private extension View {
    @ViewBuilder
    func daymarkSidebarBackground() -> some View {
        if #available(macOS 26.0, *) {
            self
        } else {
            self.background(.ultraThinMaterial)
        }
    }
}
