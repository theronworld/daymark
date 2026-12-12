import AppKit
import CoreGraphics
import Foundation

struct DisplayPowerState: Sendable, Equatable {
    let paused: Bool
    let targetFps: Int
    let reduceMotion: Bool
}

@MainActor
final class PowerMonitor {
    private static let occlusionPollInterval: TimeInterval = 1.0

    private var isScreenAsleep = false
    private var isScreenLocked = false
    private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    private var coveredDisplays: Set<CGDirectDisplayID> = []
    private var lastStates: [CGDirectDisplayID: DisplayPowerState] = [:]

    private var occlusionTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var defaultObservers: [NSObjectProtocol] = []

    var activeDisplaysProvider: () -> [(CGDirectDisplayID, NSRect)] = { [] }
    var onPowerStateChanged: ([CGDirectDisplayID: DisplayPowerState]) -> Void = { _ in }

    func start(
        activeDisplaysProvider: @escaping () -> [(CGDirectDisplayID, NSRect)],
        onChange: @escaping ([CGDirectDisplayID: DisplayPowerState]) -> Void
    ) {
        self.activeDisplaysProvider = activeDisplaysProvider
        self.onPowerStateChanged = onChange

        registerObservers()
        startOcclusionTimer()
        refreshOcclusionAndNotify(force: true)
    }

    func stop() {
        occlusionTimer?.invalidate()
        occlusionTimer = nil

        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers {
            distCenter.removeObserver(observer)
        }
        distributedObservers.removeAll()

        for observer in defaultObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        defaultObservers.removeAll()
    }

    func powerState(for displayID: CGDirectDisplayID) -> DisplayPowerState {
        let covered = coveredDisplays.contains(displayID)
        let paused = isScreenAsleep || isScreenLocked || covered
        let targetFps = isLowPowerMode ? 15 : 30
        return DisplayPowerState(paused: paused, targetFps: targetFps, reduceMotion: reduceMotion)
    }

    var isGloballyPaused: Bool {
        isScreenAsleep || isScreenLocked
    }

    nonisolated static func convertCGWindowRectToAppKit(_ cgRect: CGRect, primaryScreenHeight: CGFloat) -> NSRect {
        let akY = primaryScreenHeight - (cgRect.origin.y + cgRect.size.height)
        return NSRect(x: cgRect.origin.x, y: akY, width: cgRect.size.width, height: cgRect.size.height)
    }

    nonisolated static func isFrameCovered(_ targetFrame: NSRect, by windowRects: [NSRect]) -> Bool {
        guard targetFrame.width > 16, targetFrame.height > 16 else { return false }
        let sampleRect = targetFrame.insetBy(dx: 8, dy: 8)
        guard sampleRect.width > 0, sampleRect.height > 0 else { return false }

        let relevantRects = windowRects.filter { $0.intersects(sampleRect) }
        if relevantRects.isEmpty {
            return false
        }

        let cols = 15
        let rows = 9
        for r in 0..<rows {
            let fy = (Double(r) + 0.5) / Double(rows)
            let y = sampleRect.minY + sampleRect.height * fy
            for c in 0..<cols {
                let fx = (Double(c) + 0.5) / Double(cols)
                let x = sampleRect.minX + sampleRect.width * fx
                let point = NSPoint(x: x, y: y)
                if !relevantRects.contains(where: { $0.contains(point) }) {
                    return false
                }
            }
        }
        return true
    }

    func refreshOcclusionAndNotify(force: Bool = false) {
        updateOcclusion()
        evaluateAndNotify(force: force)
    }

    private func registerObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isScreenAsleep = true
                    self.syncOcclusionTimerState()
                    self.evaluateAndNotify(force: false)
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isScreenAsleep = false
                    self.syncOcclusionTimerState()
                    self.refreshOcclusionAndNotify(force: false)
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    self.evaluateAndNotify(force: false)
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshOcclusionAndNotify(force: false)
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshOcclusionAndNotify(force: false)
                }
            }
        )

        let distCenter = DistributedNotificationCenter.default()
        distributedObservers.append(
            distCenter.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isScreenLocked = true
                    self.syncOcclusionTimerState()
                    self.evaluateAndNotify(force: false)
                }
            }
        )
        distributedObservers.append(
            distCenter.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isScreenLocked = false
                    self.syncOcclusionTimerState()
                    self.refreshOcclusionAndNotify(force: false)
                }
            }
        )

        defaultObservers.append(
            NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
                    self.evaluateAndNotify(force: false)
                }
            }
        )
    }

    private func syncOcclusionTimerState() {
        if isGloballyPaused {
            occlusionTimer?.invalidate()
            occlusionTimer = nil
        } else if occlusionTimer == nil {
            startOcclusionTimer()
        }
    }

    private func startOcclusionTimer() {
        occlusionTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: Self.occlusionPollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshOcclusionAndNotify(force: false)
            }
        }
        timer.tolerance = 0.25
        occlusionTimer = timer
    }

    private func updateOcclusion() {
        let displays = activeDisplaysProvider()
        guard !displays.isEmpty else {
            coveredDisplays.removeAll()
            return
        }

        if isGloballyPaused {
            return
        }

        let windowRects = fetchCoveringWindowRects()
        var nextCovered: Set<CGDirectDisplayID> = []
        for (displayID, visibleFrame) in displays {
            if Self.isFrameCovered(visibleFrame, by: windowRects) {
                nextCovered.insert(displayID)
            }
        }
        coveredDisplays = nextCovered
    }

    /// Reads strictly bounds, layer, alpha, and ownerPID (never kCGWindowName) so Screen Recording permission is never requested.
    private func fetchCoveringWindowRects() -> [NSRect] {
        guard let primaryScreenHeight = NSScreen.screens.first?.frame.height,
              let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let minLayer = Int(CGWindowLevelForKey(.normalWindow))
        let maxLayer = Int(CGWindowLevelForKey(.dockWindow))

        var rects: [NSRect] = []
        rects.reserveCapacity(infoList.count)

        for entry in infoList {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID != ownPID,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  layer >= minLayer,
                  layer < maxLayer,
                  let alpha = entry[kCGWindowAlpha as String] as? Double,
                  alpha >= 0.95,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict),
                  cgRect.width > 1,
                  cgRect.height > 1 else {
                continue
            }

            let appKitRect = Self.convertCGWindowRectToAppKit(cgRect, primaryScreenHeight: primaryScreenHeight)
            rects.append(appKitRect)
        }

        return rects
    }

    private func evaluateAndNotify(force: Bool) {
        let displays = activeDisplaysProvider()
        var currentStates: [CGDirectDisplayID: DisplayPowerState] = [:]
        for (displayID, _) in displays {
            currentStates[displayID] = powerState(for: displayID)
        }

        if force || currentStates != lastStates {
            lastStates = currentStates
            onPowerStateChanged(currentStates)
        }
    }
}
