import AppKit
import SwiftUI

private enum OnboardingStep: Int, CaseIterable {
    case welcome = 0
    case desktop = 1
    case integrations = 2

    var title: String {
        switch self {
        case .welcome: return "Welcome to Daymark"
        case .desktop: return "Wallpaper & Overlay"
        case .integrations: return "Apple Integrations"
        }
    }

    var subtitle: String {
        switch self {
        case .welcome:
            return "A minimalist habit dashboard right on your desktop wallpaper, paired with a menu bar checklist and focus timer."
        case .desktop:
            return "Pick a wallpaper or keep your current Mac wallpaper, then choose light or dark overlay text."
        case .integrations:
            return "Optionally connect Apple Calendar and Reminders, then start tracking right away."
        }
    }
}

struct OnboardingView: View {
    @MainActor
    private static let headerLogoImage: NSImage? = BrandAssets.appIconImage()

    @Environment(\.colorScheme) private var colorScheme
    @Bindable var settings: DaymarkSettings
    @Bindable var reminderStore: ReminderStore
    @Bindable var calendarStore: CalendarStore
    let wallpaperManager: DesktopWallpaperManager
    let onOpenSettings: () -> Void
    let onComplete: () -> Void

    @State private var step: OnboardingStep = .welcome
    @State private var draftUserName: String = ""

    private var greetingPreview: String {
        let trimmed = draftUserName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Good morning" : "Good morning, \(trimmed)"
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            stepContent
            Divider()
            footerSection
        }
        .frame(width: 560, height: 530)
        .onAppear {
            draftUserName = settings.userName
        }
        .onDisappear {
            commitUserName()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 14) {
            Group {
                if let logo = Self.headerLogoImage {
                    Image(nsImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(BrandAssets.obsidian)
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(step.title)
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Text("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Text(step.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    // MARK: - Step Body

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .welcome:
            welcomeStep
        case .desktop:
            desktopStep
        case .integrations:
            integrationsStep
        }
    }

    private var welcomeStep: some View {
        Form {
            Section {
                LabeledContent("Personal Greeting") {
                    TextField("", text: $draftUserName, prompt: Text("Your name (e.g. Alex)"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 220)
                        .onSubmit {
                            advanceStep()
                        }
                }
            } header: {
                Text("Personalize")
            } footer: {
                Text("Preview on your desktop: \"\(greetingPreview)\"")
            }

            Section {
                featureRow(
                    icon: "rectangle.grid.2x2",
                    title: "Directly on Your Wallpaper",
                    detail: "Floats transparently on your real Mac wallpaper so your Menu Bar, Dock, and Spaces stay native."
                )
                featureRow(
                    icon: "timer",
                    title: "Quick Menu Bar & Focus Timer",
                    detail: "Check off habits, track Pomodoro sessions, and triage tasks from one popover."
                )
                featureRow(
                    icon: "lock.shield",
                    title: "100% Local & Private",
                    detail: "Your habits and check-ins stay locally on your Mac with zero accounts or cloud sync."
                )
            } header: {
                Text("Highlights")
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var desktopStep: some View {
        Form {
            Section {
                WallpaperGalleryView(
                    settings: settings,
                    wallpaperManager: wallpaperManager,
                    columns: 4,
                    tileHeight: 60,
                    showUserHeaderWhenEmpty: false
                )

                HStack {
                    Button("Add Wallpaper...") {
                        WallpaperGalleryView.pickCustomWallpaper(
                            wallpaperManager: wallpaperManager,
                            settings: settings
                        )
                    }
                    .controlSize(.small)

                    Spacer()

                    Button("Match Current Mac Wallpaper") {
                        settings.selectedWallpaperID = nil
                        _ = wallpaperManager.matchTextStyleToCurrentMacWallpaper(settings: settings)
                    }
                    .controlSize(.small)
                }
            } header: {
                Text("Desktop Wallpaper (Optional)")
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
                    .frame(width: 200)
                }

                LabeledContent("Desktop Icon Space") {
                    Picker("", selection: $settings.desktopIconSpace) {
                        ForEach(DesktopIconSpace.allCases) { space in
                            Text(space.displayName).tag(space)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }

                Toggle("Subtle Frosted Backdrop", isOn: $settings.showCanvasBackdrop)
                Toggle("Show Apple Reminders Below Habits", isOn: $settings.showRemindersOnCanvas)
                Toggle("Show Up Next Calendar", isOn: $settings.showCalendarOnCanvas)
            } header: {
                Text("Overlay & Layout")
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var integrationsStep: some View {
        Form {
            Section {
                LabeledContent {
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
                } label: {
                    Label("Apple Calendar", systemImage: "calendar")
                    Text("Shows upcoming meetings and schedule in Up Next.")
                }

                LabeledContent {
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
                } label: {
                    Label("Apple Reminders", systemImage: "checklist")
                    Text("Lets you view, complete, and add reminders from the menu bar.")
                }
            } header: {
                Text("Optional Apple Integrations")
            }

            Section {
                LabeledContent("Menu Bar Icon") {
                    Text("Top-right status bar")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Launch at Login") {
                    Text("Enabled by default")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("How to Access Daymark")
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(BrandAssets.ink(for: colorScheme))
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                Button("Back") {
                    commitUserName()
                    if let previous = OnboardingStep(rawValue: step.rawValue - 1) {
                        step = previous
                    }
                }
            }

            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases, id: \.rawValue) { item in
                    Capsule()
                        .fill(item == step ? BrandAssets.ink(for: colorScheme) : BrandAssets.silver.opacity(0.35))
                        .frame(width: item == step ? 18 : 6, height: 6)
                        .animation(.easeInOut(duration: 0.18), value: step)
                }
            }

            Spacer()

            if step == .integrations {
                Button("Customize Habits...") {
                    finishSetup(openSettingsAfter: true)
                }

                Button("Get Started") {
                    finishSetup(openSettingsAfter: false)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Continue") {
                    advanceStep()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    // MARK: - Helpers

    private func advanceStep() {
        commitUserName()
        if let next = OnboardingStep(rawValue: step.rawValue + 1) {
            step = next
        }
    }

    private func commitUserName() {
        let trimmed = draftUserName.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.userName != trimmed {
            settings.userName = trimmed
        }
    }

    private func finishSetup(openSettingsAfter: Bool) {
        commitUserName()
        settings.hasCompletedOnboarding = true
        onComplete()
        if openSettingsAfter {
            onOpenSettings()
        }
    }
}
